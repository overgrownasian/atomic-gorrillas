(() => {
	const field = (id) => document.querySelector(`#online-${id}`);
	const dialog = field("lobby");
	const canvas = document.querySelector("#canvas");
	const game = document.querySelector("#game");
	const nativeDialog = typeof dialog.showModal === "function" && typeof dialog.close === "function";
	const endpoint = document.querySelector('meta[name="atomic-gorillas-signaling"]')?.content.trim().replace(/\/+$/, "");
	const inviteParameter = "online-invite";
	const rtc = () => window.AtomicGorillasRTC;
	let generation = 0;
	let panel = "choose";
	let signalController;
	let timer;
	let acceptingAnswer = false;
	let backgroundHidden;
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
		for (const id of ["invite", "host-answer", "join-invite", "answer"]) field(id).value = "";
		if (nativeDialog) dialog.close();
		else {
			dialog.removeAttribute("open");
			field("overlay").hidden = true;
			if (backgroundHidden === null) game.removeAttribute("aria-hidden");
			else game.setAttribute("aria-hidden", backgroundHidden);
		}
		canvas.focus({ preventScroll: true });
	}

	function showManual() {
		field("room").hidden = true;
		field("manual-summary").hidden = true;
		field("manual").open = true;
		field("host-help").textContent = "Send your friend the invite. Keep this game open until they connect.";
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
				showManual();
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
				showManual();
				setStatus("Room codes are unavailable. Share the invite link or invite code.");
			}
		}, 1200);
	}

	async function host() {
		clearPending();
		rtc().close();
		const attempt = generation;
		showPanel("host");
		showManual();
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
		field("host-content").hidden = false;
		setStatus("Invite ready.");
		if (!endpoint) return;
		try {
			const room = await post("/rooms", { offer });
			if (!current(attempt) || acceptingAnswer) return;
			field("room-code").value = room.code;
			field("room").hidden = false;
			field("host-help").textContent = "Send the room code to your friend. Keep this game open until they connect.";
			field("manual-summary").hidden = false;
			if (!field("manual").contains(document.activeElement)) field("manual").open = false;
			setStatus("Room code ready.");
			pollAnswer(room, attempt);
		} catch {
			if (current(attempt) && !acceptingAnswer) setStatus("Room codes are unavailable. Share the invite link or invite code.");
		}
	}

	async function connect(answer, attempt) {
		if (!current(attempt) || acceptingAnswer) return;
		acceptingAnswer = true;
		clearTimeout(timer);
		field("connect").disabled = true;
		showError();
		setStatus("Connecting…");
		try {
			await rtc().acceptAnswer(answer);
		} catch (error) {
			if (!current(attempt)) return;
			acceptingAnswer = false;
			field("connect").disabled = false;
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
		showError();
		setStatus(room ? "Looking up room…" : "Creating an answer…");
		let answer;
		try {
			const offer = room ? (await request(`/rooms/${encodeURIComponent(room)}`)).offer : inviteFrom(text);
			if (!current(attempt)) return;
			setStatus("Creating an answer…");
			answer = await rtc().createAnswer(offer);
		} catch (error) {
			if (current(attempt)) {
				field("join-submit").disabled = false;
				setStatus();
				showError(describeError(error, "Could not join. Check the invite and try again."));
			}
			return;
		}
		if (!current(attempt)) return;
		field("join-form").hidden = true;
		field("answer").value = answer;
		field("answer-panel").hidden = false;
		field("answer-help").textContent = "Send this answer to the host. Keep this game open while they connect.";
		field("copy-answer").focus({ preventScroll: true });
		setStatus("Answer ready.");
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
		if (rtc()?.supported()) openJoin(invite);
		location.hash = "";
		history.replaceState(history.state, "", location);
	}

	async function copy(text, label, fallback) {
		const attempt = generation;
		try {
			await navigator.clipboard.writeText(text);
			if (current(attempt)) setStatus(`${label} copied.`);
		} catch {
			if (!current(attempt)) return;
			if (fallback) {
				fallback.focus();
				fallback.select();
				setStatus("Use your browser’s Copy command for the selected code.");
			} else {
				setStatus("Select and copy the room code.");
			}
		}
	}

	field("host").addEventListener("click", host);
	field("join").addEventListener("click", () => openJoin());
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
	field("copy-link").addEventListener("click", () => {
		const invite = field("invite");
		const url = new URL(window.location.href);
		url.hash = new URLSearchParams({ [inviteParameter]: invite.value }).toString();
		copy(url.href, "Invite link", invite);
	});
	field("copy-invite").addEventListener("click", () => copy(field("invite").value, "Invite code", field("invite")));
	field("copy-answer").addEventListener("click", () => copy(field("answer").value, "Answer code", field("answer")));
	field("copy-room").addEventListener("click", () => copy(field("room-code").value, "Room code"));
	dialog.addEventListener("keydown", (event) => {
		event.stopPropagation();
		if (event.key === "Escape") {
			event.preventDefault();
			close(true);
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
		close(true);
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
