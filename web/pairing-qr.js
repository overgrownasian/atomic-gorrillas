(() => {
	"use strict";

	const BASE32 = "0123456789ABCDEFGHIJKLMNOPQRSTUV";
	const MAX_LEGACY_LENGTH = 8192;
	const MAX_SDP_BYTES = Math.floor((MAX_LEGACY_LENGTH - "AG1I.".length) * 3 / 4);
	// QR version 40-L fits 4,296 alphanumeric characters.
	const MAX_QR_LENGTH = 4296;
	const QUIET_ZONE = 4;
	const TARGET_PIXELS = 512;
	const MAX_DISPLAY_WIDTH = 320;
	const INVALID_CODE = "Use a valid Atomic Gorillas invite or reply.";
	const TOO_LONG = "This invite or reply is too long for a QR code. Use the text sharing option.";
	const QR_UNAVAILABLE = "QR codes are unavailable in this browser.";
	const observedFigures = new WeakMap();
	const sizeObserver = typeof ResizeObserver === "function" ? new ResizeObserver((entries) => {
		for (const { target, contentRect } of entries) {
			const layout = observedFigures.get(target);
			if (layout && contentRect.width > 0) fitDisplay(layout, contentRect.width);
		}
	}) : null;

	function fitDisplay({ canvas, modulesWithQuietZone }, available) {
		// Keep displayed modules aligned to device pixels as the lobby changes size.
		const density = window.devicePixelRatio || 1;
		const limit = Math.min(available, MAX_DISPLAY_WIDTH);
		const modulePixels = Math.max(1, Math.floor(limit * density / modulesWithQuietZone));
		const width = `${modulePixels * modulesWithQuietZone / density}px`;
		if (canvas.style.width !== width) canvas.style.width = width;
	}

	function encodeBase32(bytes) {
		let text = "";
		let value = 0;
		let bits = 0;
		for (const byte of bytes) {
			value = (value << 8) | byte;
			bits += 8;
			while (bits >= 5) {
				bits -= 5;
				text += BASE32[(value >> bits) & 31];
			}
			value &= (1 << bits) - 1;
		}
		if (bits) text += BASE32[(value << (5 - bits)) & 31];
		return text;
	}

	function decodeBase32(text) {
		const bytes = new Uint8Array(Math.floor(text.length * 5 / 8));
		let value = 0;
		let bits = 0;
		let offset = 0;
		for (const character of text) {
			value = (value << 5) | BASE32.indexOf(character);
			bits += 5;
			if (bits >= 8) {
				bits -= 8;
				bytes[offset++] = value >> bits;
				value &= (1 << bits) - 1;
			}
		}
		if (bits >= 5 || value !== 0) throw new Error(INVALID_CODE);
		return bytes;
	}

	function validateSdp(bytes) {
		if (bytes.length > MAX_SDP_BYTES) throw new Error(TOO_LONG);
		if (String.fromCharCode(...bytes.subarray(0, 4)) !== "v=0\n") {
			throw new Error(INVALID_CODE);
		}
		for (const byte of bytes) {
			if (byte !== 10 && (byte < 32 || byte > 126)) throw new Error(INVALID_CODE);
		}
	}

	function adler32(bytes) {
		let low = 1;
		let high = 0;
		for (const byte of bytes) {
			low = (low + byte) % 65521;
			high = (high + low) % 65521;
		}
		return ((high << 16) | low) >>> 0;
	}

	function pack(rawToken) {
		if (!window.fflate) throw new Error(QR_UNAVAILABLE);
		if (typeof rawToken !== "string") throw new Error(INVALID_CODE);
		if (rawToken.length > MAX_LEGACY_LENGTH) throw new Error(TOO_LONG);
		const token = /^AG1([IA])\.([A-Za-z0-9_-]+)$/.exec(rawToken.trim());
		if (!token) throw new Error(INVALID_CODE);
		let binary;
		try {
			binary = atob(token[2].replace(/-/g, "+").replace(/_/g, "/"));
		} catch {
			throw new Error(INVALID_CODE);
		}
		const sdp = Uint8Array.from(binary, (character) => character.charCodeAt(0));
		validateSdp(sdp);
		const compact = `AGQ1${token[1]}.${encodeBase32(window.fflate.zlibSync(sdp, { level: 9 }))}`;
		if (compact.length > MAX_QR_LENGTH) throw new Error(TOO_LONG);
		return compact;
	}

	function unpack(compactToken) {
		if (!window.fflate) throw new Error(QR_UNAVAILABLE);
		if (typeof compactToken !== "string") throw new Error(INVALID_CODE);
		if (compactToken.length > MAX_QR_LENGTH) throw new Error(TOO_LONG);
		const token = /^AGQ1([IA])\.([0-9A-V]+)$/.exec(compactToken.trim());
		if (!token) throw new Error(INVALID_CODE);
		const compressed = decodeBase32(token[2]);
		if (compressed.length < 8) throw new Error(INVALID_CODE);
		let sdp;
		try {
			// Reserve one extra byte to detect expansion beyond the legacy code limit.
			sdp = window.fflate.unzlibSync(compressed, { out: new Uint8Array(MAX_SDP_BYTES + 1) });
		} catch {
			throw new Error(INVALID_CODE);
		}
		validateSdp(sdp);
		const checksum = new DataView(compressed.buffer).getUint32(compressed.length - 4);
		if (adler32(sdp) !== checksum) throw new Error(INVALID_CODE);
		const payload = btoa(String.fromCharCode(...sdp)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
		return `AG1${token[1]}.${payload}`;
	}

	function encodeQr(text, correction) {
		const qr = window.qrcode(0, correction);
		// A share link has a short URL header followed by a much longer alphanumeric token.
		const token = /AGQ1[IA]\.[0-9A-V]+$/.exec(text);
		if (token) {
			if (token.index) qr.addData(text.slice(0, token.index), "Byte");
			qr.addData(token[0], "Alphanumeric");
		} else {
			qr.addData(text, /^[0-9A-Z $%*+./:-]+$/.test(text) ? "Alphanumeric" : "Byte");
		}
		qr.make();
		return qr;
	}

	function render(canvas, text) {
		if (!window.qrcode || typeof canvas?.getContext !== "function") throw new Error(QR_UNAVAILABLE);
		if (typeof text !== "string") throw new Error(INVALID_CODE);
		if (text.length > MAX_QR_LENGTH) throw new Error(TOO_LONG);
		if (!/^[\x20-\x7e]+$/.test(text)) throw new Error(INVALID_CODE);
		let qr;
		let errorCorrection = "M";
		try {
			qr = encodeQr(text, errorCorrection);
		} catch {
			errorCorrection = "L";
			try {
				qr = encodeQr(text, errorCorrection);
			} catch {
				throw new Error(TOO_LONG);
			}
		}
		const modules = qr.getModuleCount();
		const width = modules + 2 * QUIET_ZONE;
		const scale = Math.floor(TARGET_PIXELS / width);
		canvas.width = canvas.height = width * scale;
		const context = canvas.getContext("2d", { alpha: false });
		if (!context) throw new Error(QR_UNAVAILABLE);
		context.fillStyle = "#fff";
		context.fillRect(0, 0, canvas.width, canvas.height);
		context.fillStyle = "#000";
		for (let row = 0; row < modules; row++) {
			for (let column = 0; column < modules; column++) {
				if (qr.isDark(row, column)) {
					context.fillRect((column + QUIET_ZONE) * scale, (row + QUIET_ZONE) * scale, scale, scale);
				}
			}
		}
		if (canvas.style) {
			const figure = canvas.parentElement;
			const layout = { canvas, modulesWithQuietZone: width };
			fitDisplay(layout, figure?.clientWidth || MAX_DISPLAY_WIDTH);
			if (figure && sizeObserver) {
				const alreadyObserved = observedFigures.has(figure);
				observedFigures.set(figure, layout);
				if (!alreadyObserved) sizeObserver.observe(figure);
			}
		}
		return { modules, scale, errorCorrection };
	}

	window.AtomicGorillasQR = Object.freeze({ pack, unpack, render });
})();
