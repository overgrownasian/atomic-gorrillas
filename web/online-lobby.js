(() => {
	const field = (id) => document.querySelector(`#online-${id}`);
	const dialog = field("lobby");
	const canvas = document.querySelector("#canvas");
	const game = document.querySelector("#game");
	const nativeDialog = typeof dialog.showModal === "function" && typeof dialog.close === "function";
	const endpoint = document.querySelector('meta[name="atomic-gorillas-signaling"]')?.content.trim().replace(/\/+$/, "");
	const inviteParameter = "online-invite";
	const rtc = () => window.AtomicGorillasRTC;
	const qr = () => window.AtomicGorillasQR;
	const camera = () => window.AtomicGorillasQRScanner;
	let generation = 0;
	let panel = "choose";
	let signalController;
	let timer;
	let acceptingAnswer = false;
	let backgroundHidden;
	let scan;
	let scanKind = "";
	const isOpen = () => dialog.hasAttribute("open");

	function setStatus(message = "") {
		field("status").textContent = message;
	}

	function showError(message = "") {
		field("error").textContent = message;
	}

	function describeError(error, fallback) {
		return error?.message || (typeof error === "string" ? error : fallback);
	}

	function clearPending() {
		generation += 1;
		stopScanner();
		clearTimeout(timer);
		signalController?.abort();
		signalController = new AbortController();
		acceptingAnswer = false;
	}

	function current(attempt) {
		return isOpen() && generation === attempt;
	}

	function showPanel(next) {
		panel = next;
		field("choose").hidden = panel !== "choose";
		field("host-panel").hidden = panel !== "host";
		field("join-panel").hidden = panel !== "join";
		field("back").hidden = panel === "choose";
		field("title").textContent = { choose: "Online match", host: "Host match", join: "Join match" }[panel];
		setStatus();
		showError();
	}

	function open() {
		if (isOpen()) return;
		clearPending();
		showPanel("choose");
		const supported = Boolean(rtc()?.supported());
		field("host").disabled = !supported;
		field("join").disabled = !supported;
		if (!supported) showError("Online matches need a browser with WebRTC support.");
		if (nativeDialog) dialog.showModal();
		else {
			backgroundHidden = game.getAttribute("aria-hidden");
			field("overlay").hidden = false;
			dialog.setAttribute("data-fallback", "");
			dialog.setAttribute("open", "");
		}
		field("title").focus({ preventScroll: true });
		if (!nativeDialog) game.setAttribute("aria-hidden", "true");
	}

	function close(cancel) {
		if (!isOpen()) return;
		clearPending();
		if (cancel) rtc()?.close();
		for (const id of ["invite", "invite-link", "host-answer", "join-invite", "answer"]) field(id).value = "";
		if (nativeDialog) dialog.close();
		else {
			dialog.removeAttribute("open");
			field("overlay").hidden = true;
			if (backgroundHidden === null) game.removeAttribute("aria-hidden");
			else game.setAttribute("aria-hidden", backgroundHidden);
		}
		canvas.focus({ preventScroll: true });
	}

	function inviteLink(code) {
		const url = new URL(window.location.href);
		url.hash = new URLSearchParams({ [inviteParameter]: code }).toString();
		return url.href;
	}

	function showQR(side, text) {
		const figure = field(`${side}-qr-panel`);
		let shown = false;
		if (text) {
			figure.hidden = false;
			figure.parentElement.setAttribute("data-with-qr", "");
			try {
				qr().render(field(`${side}-qr`), text);
				shown = true;
			} catch { /* The original code remains available. */ }
		}
		figure.hidden = !shown;
		figure.parentElement.toggleAttribute("data-with-qr", shown);
		return shown;
	}

	function pack(code) {
		try { return qr()?.pack(code) || ""; }
		catch { return ""; }
	}

	function pairingCode(text, kind) {
		const token = (kind === "invite" ? inviteFrom(text) : text).trim();
		if (!token.startsWith("AGQ1")) return token;
		const prefix = kind === "invite" ? "AGQ1I." : "AGQ1A.";
		if (!token.startsWith(prefix) || !qr()) throw new Error(`Use a valid ${kind === "invite" ? "invite" : "reply"} code.`);
		return qr().unpack(token);
	}

	function stopScanner(restoreFocus = false) {
		if (!scanKind) return;
		const button = scanKind === "invite" ? "scan-invite" : "scan-reply";
		scanKind = "";
		scan?.stop();
		scan = null;
		delete dialog.dataset.scanning;
		field("scan-panel").hidden = true;
		if (restoreFocus) field(button).focus({ preventScroll: true });
	}

	function startScanner(kind) {
		if (scanKind || !camera()?.supported()) return;
		const attempt = generation;
		const label = field("scan-label");
		const instructions = kind === "invite" ? "Point your camera at the invite QR code." : "Point your camera at the reply QR code.";
		const expectedCode = kind === "invite" ? /^AG1I\.[A-Za-z0-9_-]+$/ : /^AG1A\.[A-Za-z0-9_-]+$/;
		const failed = (message) => {
			if (!current(attempt) || scanKind !== kind) return;
			stopScanner(true);
			showError(message);
		};
		label.textContent = instructions;
		showError();
		scanKind = kind;
		dialog.dataset.scanning = "";
		field("scan-panel").hidden = false;
		field("scan-cancel").focus();
		try {
			scan = camera().start(field("scan-video"), (text) => {
				if (!current(attempt) || scanKind !== kind) return true;
				let code;
				try {
					code = pairingCode(text, kind).replace(/\s/g, "");
					if (!expectedCode.test(code)) throw new Error();
				} catch {
					const reminder = kind === "invite" ? "Scan the host’s invite QR code." : "Scan your friend’s reply QR code.";
					if (label.textContent !== reminder) label.textContent = reminder;
					return false;
				}
				stopScanner(true);
				if (kind === "invite") {
					field("join-invite").value = code;
					void join(code);
				} else {
					field("host-answer").value = code;
					void connect(code, attempt);
				}
				return true;
			}, failed);
		} catch (error) {
			failed(describeError(error, "The camera is unavailable. You can paste the code."));
		}
	}

	async function request(path, options = {}) {
		const response = await fetch(`${endpoint}${path}`, { ...options, signal: signalController.signal });
		const result = await response.json();
		if (!response.ok) throw new Error(result.error || "The room service is unavailable.");
		return result;
	}

	function post(path, body) {
		return request(path, {
			method: "POST",
			headers: { "Content-Type": "application/json" },
			body: JSON.stringify(body),
		});
	}

	function pollAnswer(room, attempt) {
		timer = setTimeout(async () => {
			if (!current(attempt) || acceptingAnswer) return;
			if (Date.now() >= room.expiresAt) {
				field("room").hidden = true;
				setStatus("The room code expired. You can still share the invite link or code.");
				return;
			}
			try {
				const result = await request(`/rooms/${encodeURIComponent(room.code)}/answer`, {
					headers: { Authorization: `Bearer ${room.hostToken}` },
				});
				if (!current(attempt) || acceptingAnswer) return;
				if (result.answer) await connect(result.answer, attempt);
				else pollAnswer(room, attempt);
			} catch {
				if (!current(attempt) || acceptingAnswer) return;
				field("room").hidden = true;
				setStatus("Room codes are unavailable. Share the invite link or invite code.");
			}
		}, 1200);
	}

	async function host() {
		clearPending();
		rtc().close();
		const attempt = generation;
		showPanel("host");
		field("room").hidden = true;
		field("invite-label").hidden = true;
		field("invite").hidden = true;
		field("invite-link-label").hidden = true;
		field("invite-link").hidden = true;
		field("scan-reply").hidden = !camera()?.supported();
		field("scan-reply").disabled = false;
		field("host-answer").value = "";
		field("connect").disabled = false;
		field("host-content").hidden = true;
		field("title").focus();
		setStatus("Creating an invite…");
		let offer;
		try {
			offer = await rtc().createOffer();
		} catch (error) {
			if (current(attempt)) {
				setStatus();
				showError(describeError(error, "Could not create an invite. Go back and try again."));
			}
			return;
		}
		if (!current(attempt)) return;
		field("invite").value = offer;
		const compact = pack(offer);
		const inviteUrl = inviteLink(compact || offer);
		field("invite-link").value = inviteUrl;
		field("host-content").hidden = false;
		const shown = showQR("invite", compact ? inviteUrl : "");
		field("host-help").textContent = shown
			? "Have your friend scan the invite with their phone camera. Keep this game open."
			: "Send your friend the invite link or code. Keep this game open.";
		setStatus("Invite ready.");
		if (!endpoint) return;
		try {
			const room = await post("/rooms", { offer });
			if (!current(attempt) || acceptingAnswer) return;
			field("room-code").value = room.code;
			field("room").hidden = false;
			setStatus("Room code ready.");
			pollAnswer(room, attempt);
		} catch {
			if (current(attempt) && !acceptingAnswer) setStatus("Room codes are unavailable. Share the invite link or invite code.");
		}
	}

	async function connect(answer, attempt) {
		if (!current(attempt) || acceptingAnswer) return;
		stopScanner(true);
		acceptingAnswer = true;
		clearTimeout(timer);
		field("connect").disabled = true;
		field("scan-reply").disabled = true;
		showError();
		setStatus("Connecting…");
		try {
			await rtc().acceptAnswer(pairingCode(answer, "reply"));
		} catch (error) {
			if (!current(attempt)) return;
			acceptingAnswer = false;
			field("connect").disabled = false;
			field("scan-reply").disabled = false;
			setStatus();
			showError(describeError(error, "Could not connect. Ask your friend for their current answer."));
		}
	}

	function openJoin(invite = "") {
		clearPending();
		rtc().close();
		showPanel("join");
		field("join-form").hidden = false;
		field("join-submit").disabled = false;
		field("scan-invite").hidden = !camera()?.supported();
		field("scan-invite").disabled = false;
		field("answer-panel").hidden = true;
		field("answer").value = "";
		field("join-label").textContent = endpoint ? "Room code, invite link, or invite code" : "Paste your friend’s invite link or code";
		field("join-invite").value = invite;
		field(invite ? "join-submit" : "join-invite").focus({ preventScroll: true });
	}

	function inviteFrom(text) {
		try {
			const hash = new URL(text).hash;
			return new URLSearchParams(hash.slice(1)).get(inviteParameter) || text;
		} catch {
			return text;
		}
	}

	async function join(text) {
		clearPending();
		rtc().close();
		const attempt = generation;
		const room = endpoint && /^[0-9a-z]{6}$/i.test(text) ? text.toUpperCase() : "";
		field("join-submit").disabled = true;
		field("scan-invite").disabled = true;
		showError();
		setStatus(room ? "Looking up room…" : "Creating an answer…");
		let answer;
		try {
			const offer = room ? (await request(`/rooms/${encodeURIComponent(room)}`)).offer : pairingCode(text, "invite");
			if (!current(attempt)) return;
			setStatus("Creating an answer…");
			answer = await rtc().createAnswer(offer);
		} catch (error) {
			if (current(attempt)) {
				field("join-submit").disabled = false;
				field("scan-invite").disabled = false;
				setStatus();
				showError(describeError(error, "Could not join. Check the invite and try again."));
			}
			return;
		}
		if (!current(attempt)) return;
		field("join-form").hidden = true;
		field("answer").value = answer;
		field("answer-panel").hidden = false;
		const shown = showQR("answer", pack(answer));
		field("answer-help").textContent = shown
			? "Ask the host to scan your reply in the game. Keep this game open."
			: "Send this reply code to the host. Keep this game open.";
		field("title").focus({ preventScroll: true });
		setStatus("Reply ready.");
		if (!room) return;
		try {
			await post(`/rooms/${encodeURIComponent(room)}/answer`, { answer });
			if (!current(attempt)) return;
			field("answer-help").textContent = "Answer sent to the host. Keep this game open while they connect.";
			setStatus("Connecting…");
		} catch {
			if (current(attempt)) setStatus("Send the answer code directly to the host.");
		}
	}

	function openFromInviteLink() {
		const location = new URL(window.location.href);
		const invite = new URLSearchParams(location.hash.slice(1)).get(inviteParameter);
		if (!invite) return;
		open();
		location.hash = "";
		history.replaceState(history.state, "", location);
		if (rtc()?.supported()) {
			openJoin(invite);
			if (invite.startsWith("AGQ1I.")) void join(invite);
		}
	}

	async function copy(text, label, fallback) {
		const attempt = generation;
		try {
			await navigator.clipboard.writeText(text);
			if (current(attempt)) setStatus(`${label} copied.`);
		} catch {
			if (!current(attempt)) return;
			if (fallback) {
				dialog.querySelector(`label[for="${fallback.id}"]`).hidden = false;
				fallback.hidden = false;
				fallback.focus();
				fallback.select();
				setStatus("Use your browser’s Copy command for the selected text.");
			} else {
				setStatus("Select and copy the room code.");
			}
		}
	}

	field("host").addEventListener("click", host);
	field("join").addEventListener("click", () => openJoin());
	field("scan-reply").addEventListener("click", () => startScanner("reply"));
	field("scan-invite").addEventListener("click", () => startScanner("invite"));
	field("scan-cancel").addEventListener("click", () => stopScanner(true));
	field("back").addEventListener("click", () => {
		clearPending();
		rtc()?.close();
		showPanel("choose");
		field("title").focus();
	});
	field("cancel").addEventListener("click", () => close(true));
	field("connect-form").addEventListener("submit", (event) => {
		event.preventDefault();
		const answer = field("host-answer").value.trim();
		if (answer) connect(answer, generation);
		else showError("Paste your friend’s answer to connect.");
	});
	field("join-form").addEventListener("submit", (event) => {
		event.preventDefault();
		const invite = field("join-invite").value.trim();
		if (invite) join(invite);
		else showError("Paste your friend’s invite to join.");
	});
	field("copy-link").addEventListener("click", () => copy(field("invite-link").value, "Invite link", field("invite-link")));
	field("copy-invite").addEventListener("click", () => copy(field("invite").value, "Invite code", field("invite")));
	field("copy-answer").addEventListener("click", () => copy(field("answer").value, "Reply code", field("answer")));
	field("copy-room").addEventListener("click", () => copy(field("room-code").value, "Room code"));
	dialog.addEventListener("keydown", (event) => {
		event.stopPropagation();
		if (event.key === "Escape") {
			event.preventDefault();
			if (scanKind) stopScanner(true);
			else close(true);
		}
		if (!nativeDialog && event.key === "Tab") {
			const controls = [...dialog.querySelectorAll("button:not(:disabled), textarea:not(:disabled), summary")]
				.filter((control) => control.getClientRects().length > 0);
			const index = controls.indexOf(document.activeElement);
			if (index === -1 || (event.shiftKey ? index === 0 : index === controls.length - 1)) {
				event.preventDefault();
				controls[event.shiftKey ? controls.length - 1 : 0]?.focus();
			}
		}
	});
	dialog.addEventListener("keyup", (event) => event.stopPropagation());
	dialog.addEventListener("cancel", (event) => {
		event.preventDefault();
		if (scanKind) stopScanner(true);
		else close(true);
	});
	if (!nativeDialog) {
		document.addEventListener("focusin", (event) => {
			if (isOpen() && !dialog.contains(event.target)) field("title").focus({ preventScroll: true });
		});
	}
	window.addEventListener("atomic-gorillas-rtc", (event) => {
		if (!isOpen()) return;
		if (event.detail.kind === "connected") close(false);
		if (event.detail.kind === "disconnected" && panel !== "choose") {
			clearPending();
			showPanel("choose");
			showError(event.detail.data || "The connection ended. Host or join again.");
			field("title").focus();
		}
	});

	window.AtomicGorillasOnline = { open, openFromInviteLink };
})();
