(() => {
	"use strict";

	const CHANNEL_NAME = "atomic-gorillas-1";
	const CODE_PREFIX = { offer: "AG1I.", answer: "AG1A." };
	const MAX_CODE_LENGTH = 8192;
	const MAX_MESSAGE_BYTES = 65536;
	const MAX_BUFFERED_BYTES = 262144;
	const GATHER_TIMEOUT = 10000;
	const CONNECTION_TIMEOUT = 25000;
	const ANSWER_SHARE_TIMEOUT = 120000;
	const DISCONNECT_GRACE = 8000;
	const encoder = new TextEncoder();
	let active = null;
	let receiver = null;

	class PairingError extends Error {}

	function supported() {
		return window.isSecureContext && typeof window.RTCPeerConnection === "function";
	}

	function emit(kind, data) {
		try {
			receiver?.(kind, data);
		} finally {
			if (kind !== "message") {
				window.dispatchEvent(new CustomEvent("atomic-gorillas-rtc", { detail: { kind, data } }));
			}
		}
	}

	function close() {
		const session = active;
		if (!session) return;
		active = null;
		session.abort.abort();
		clearTimeout(session.connectionTimer);
		clearTimeout(session.disconnectTimer);
		session.channel?.close();
		session.peer.close();
	}

	function end(session, reason) {
		if (active !== session) return;
		close();
		emit("disconnected", reason);
	}

	function requireActive(session) {
		if (active !== session) throw new PairingError("Pairing was canceled.");
	}

	async function step(session, operation) {
		requireActive(session);
		const { signal } = session.abort;
		let canceled;
		const stopped = new Promise((_, reject) => {
			canceled = () => reject(new PairingError("Pairing was canceled."));
			signal.addEventListener("abort", canceled, { once: true });
		});
		try {
			const result = await Promise.race([operation(), stopped]);
			requireActive(session);
			return result;
		} finally {
			signal.removeEventListener("abort", canceled);
		}
	}

	function watchConnection(session) {
		if (active !== session) return;
		const { connectionState, iceConnectionState } = session.peer;
		if (connectionState === "failed" || iceConnectionState === "failed") {
			end(session, "The peer could not be reached. Check that both players are on the same network.");
			return;
		}
		if (connectionState === "disconnected" || iceConnectionState === "disconnected") {
			if (!session.disconnectTimer) {
				session.disconnectTimer = setTimeout(() => end(session, "The peer connection was lost."), DISCONNECT_GRACE);
			}
		} else {
			clearTimeout(session.disconnectTimer);
			session.disconnectTimer = null;
		}
	}

	function watchChannel(session, channel) {
		session.channel = channel;
		function opened() {
			if (active !== session || session.open) return;
			session.open = true;
			clearTimeout(session.connectionTimer);
			emit("connected", session.role);
		}

		channel.addEventListener("open", opened);
		channel.addEventListener("close", () => end(session, "The other player closed the connection."));
		channel.addEventListener("error", () => end(session, "The game connection encountered an error."));
		channel.addEventListener("message", ({ data }) => {
			if (active !== session) return;
			if (typeof data !== "string" || encoder.encode(data).byteLength > MAX_MESSAGE_BYTES) {
				end(session, "The peer sent an invalid game message.");
				return;
			}
			emit("message", data);
		});
		if (channel.readyState === "open") opened();
	}

	function start(role) {
		if (!supported()) throw new PairingError("Direct multiplayer needs WebRTC in a secure browser tab.");
		close();
		let peer;
		try {
			peer = new RTCPeerConnection({ iceServers: [], bundlePolicy: "max-bundle" });
		} catch {
			throw new PairingError("The browser could not start a direct connection.");
		}
		const session = { role, peer, abort: new AbortController(), channel: null, open: false };
		active = session;
		peer.addEventListener("connectionstatechange", () => watchConnection(session));
		peer.addEventListener("iceconnectionstatechange", () => watchConnection(session));
		peer.addEventListener("datachannel", ({ channel }) => {
			if (role !== "guest" || session.channel || channel.label !== CHANNEL_NAME || !channel.ordered ||
				channel.maxRetransmits !== null || channel.maxPacketLifeTime !== null) {
				channel.close();
				return;
			}
			watchChannel(session, channel);
		});
		return session;
	}

	function waitForCandidates(session) {
		const { peer, abort } = session;
		if (peer.iceGatheringState === "complete") return Promise.resolve();
		return new Promise((resolve, reject) => {
			function finish(error) {
				clearTimeout(timer);
				abort.signal.removeEventListener("abort", canceled);
				peer.removeEventListener("icegatheringstatechange", check);
				if (error) reject(error);
				else resolve();
			}
			function canceled() { finish(new PairingError("Pairing was canceled.")); }
			function check() {
				if (peer.iceGatheringState === "complete") finish();
			}
			const timer = setTimeout(() => finish(new PairingError("The browser took too long to prepare the connection.")), GATHER_TIMEOUT);
			abort.signal.addEventListener("abort", canceled, { once: true });
			peer.addEventListener("icegatheringstatechange", check);
		});
	}

	function validHostAddress(address) {
		if (/^(?:[a-z0-9-]{1,63}\.)+local\.?$/i.test(address)) return true;
		if (/^\d{1,3}(?:\.\d{1,3}){3}$/.test(address)) {
			return address.split(".").every((part) => Number(part) <= 255);
		}
		if (!address.includes(":") || !/^[a-f\d:.]{2,45}$/i.test(address)) return false;
		try {
			new URL(`http://[${address}]/`);
			return true;
		} catch {
			return false;
		}
	}

	function validCandidate(line) {
		const parts = line.slice("a=candidate:".length).split(/ +/);
		const [, component, protocol, priority, address, port, key, type] = parts;
		return parts.length >= 8 && component === "1" && /^(udp|tcp)$/i.test(protocol) && /^\d{1,10}$/.test(priority) &&
			validHostAddress(address) && /^\d{1,5}$/.test(port) && Number(port) > 0 && Number(port) <= 65535 && key === "typ" && type === "host";
	}

	function validDescription(sdp, type) {
		if (!sdp.startsWith("v=0\n") || !/^[\n\x20-\x7e]+$/.test(sdp)) return false;
		const lines = sdp.trimEnd().split("\n");
		const media = lines.filter((line) => line.startsWith("m="));
		const candidates = lines.filter((line) => line.startsWith("a=candidate:"));
		return media.length === 1 && /^m=application [1-9]\d* (?:UDP\/DTLS\/SCTP|DTLS\/SCTP) (?:webrtc-datachannel|\d+)$/.test(media[0]) &&
			candidates.length > 0 && candidates.every(validCandidate) &&
			lines.some((line) => /^a=ice-ufrag:[a-z\d+/]{4,256}$/i.test(line)) &&
			lines.some((line) => /^a=ice-pwd:[a-z\d+/]{22,256}$/i.test(line)) &&
			lines.some((line) => /^a=fingerprint:[a-z\d-]+ (?:[a-f\d]{2}:){15,}[a-f\d]{2}$/i.test(line)) &&
			(type === "offer" ? lines.includes("a=setup:actpass") : lines.some((line) => /^a=setup:(active|passive)$/.test(line)));
	}

	function encodeDescription({ sdp, type }) {
		const payload = sdp.replace(/\r\n/g, "\n");
		if (!validDescription(payload, type)) {
			throw new PairingError("The browser did not provide a usable direct network address.");
		}
		const code = CODE_PREFIX[type] + btoa(payload).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
		if (code.length > MAX_CODE_LENGTH) throw new PairingError("The browser produced a pairing code that was too long.");
		return code;
	}

	function decodeDescription(value, type) {
		const advice = `Paste a valid Atomic Gorillas ${type === "offer" ? "invite" : "answer"} code.`;
		if (typeof value !== "string" || value.length > MAX_CODE_LENGTH) throw new PairingError(advice);
		const code = value.replace(/\s/g, "");
		const prefix = CODE_PREFIX[type];
		const payload = code.slice(prefix.length);
		if (!code.startsWith(prefix) || !/^[A-Za-z0-9_-]+$/.test(payload)) throw new PairingError(advice);
		let sdp;
		try {
			sdp = atob(payload.replace(/-/g, "+").replace(/_/g, "/"));
		} catch {
			throw new PairingError(advice);
		}
		if (!validDescription(sdp, type)) throw new PairingError(advice);
		return { type, sdp: sdp.trimEnd().replace(/\n/g, "\r\n") + "\r\n" };
	}

	async function makeLocalCode(session, description) {
		await step(session, () => session.peer.setLocalDescription(description));
		await waitForCandidates(session);
		requireActive(session);
		return encodeDescription(session.peer.localDescription);
	}

	async function createOffer() {
		const session = start("host");
		try {
			watchChannel(session, session.peer.createDataChannel(CHANNEL_NAME, { ordered: true }));
			const code = await makeLocalCode(session, await step(session, () => session.peer.createOffer()));
			session.offerReady = true;
			return code;
		} catch (error) {
			if (active === session) close();
			throw error instanceof PairingError ? error : new PairingError("The browser could not create a direct invite.");
		}
	}

	async function createAnswer(invite) {
		const offer = decodeDescription(invite, "offer");
		const session = start("guest");
		try {
			await step(session, () => session.peer.setRemoteDescription(offer));
			const code = await makeLocalCode(session, await step(session, () => session.peer.createAnswer()));
			if (!session.open) {
				session.connectionTimer = setTimeout(() => end(session, "The invite expired. Ask the host to make a new code."), ANSWER_SHARE_TIMEOUT);
			}
			return code;
		} catch (error) {
			if (active === session) close();
			throw error instanceof PairingError ? error : new PairingError("The browser could not respond to this invite.");
		}
	}

	async function acceptAnswer(value) {
		const answer = decodeDescription(value, "answer");
		const session = active;
		if (!session?.offerReady || session.peer.signalingState !== "have-local-offer") {
			throw new PairingError("Create a fresh invite before accepting an answer.");
		}
		session.offerReady = false;
		try {
			await step(session, () => session.peer.setRemoteDescription(answer));
			if (!session.open) {
				session.connectionTimer = setTimeout(() => end(session, "Pairing timed out. Check that both players are on the same network."), CONNECTION_TIMEOUT);
			}
		} catch (error) {
			if (active === session) session.offerReady = session.peer.signalingState === "have-local-offer";
			throw error instanceof PairingError ? error : new PairingError("The browser could not use this answer. Ask the guest for a fresh code.");
		}
	}

	function send(message) {
		const channel = active?.channel;
		if (channel?.readyState !== "open" || typeof message !== "string" || message.length > MAX_MESSAGE_BYTES) return false;
		const size = encoder.encode(message).byteLength;
		const negotiatedMax = active.peer.sctp?.maxMessageSize || Infinity;
		if (size > Math.min(MAX_MESSAGE_BYTES, negotiatedMax) || channel.bufferedAmount + size > MAX_BUFFERED_BYTES) return false;
		try {
			channel.send(message);
			return true;
		} catch {
			return false;
		}
	}

	window.AtomicGorillasRTC = {
		supported,
		attach(callback) { receiver = typeof callback === "function" ? callback : null; },
		createOffer,
		createAnswer,
		acceptAnswer,
		send,
		close
	};
})();
