(() => {
	"use strict";

	const SCAN_INTERVAL = 150;
	const MAX_FRAME_EDGE = 640;
	const FIRST_FRAME_TIMEOUT = 8000;
	const CAMERA_OPTIONS = {
		audio: false,
		video: { facingMode: { ideal: "environment" }, width: { ideal: 960 }, height: { ideal: 720 } }
	};

	function supported() {
		return window.isSecureContext && typeof navigator.mediaDevices?.getUserMedia === "function" &&
			typeof window.jsQR === "function";
	}

	function cameraError(error) {
		switch (error?.name) {
			case "NotAllowedError":
			case "SecurityError":
				return "Camera access was blocked. Allow it in your browser or paste the code.";
			case "NotFoundError":
				return "No camera was found. You can paste the code.";
			default:
				return "The camera could not start. Close other apps using the camera or paste the code.";
		}
	}

	function start(video, onCode, onError) {
		let stopped = false;
		let stream;
		let frame;
		let startupTimer;
		let lastScan = -Infinity;
		const canvas = document.createElement("canvas");
		const context = canvas.getContext("2d", { willReadFrequently: true });

		function stop() {
			if (stopped) return;
			stopped = true;
			clearTimeout(startupTimer);
			cancelAnimationFrame(frame);
			window.removeEventListener("pagehide", stop);
			video.removeEventListener("error", cameraStopped);
			if (!stream) return;
			for (const track of stream.getTracks()) {
				track.removeEventListener("ended", cameraStopped);
				track.stop();
			}
			if (video.srcObject === stream) {
				video.pause();
				video.srcObject = null;
			}
		}

		function fail(message) {
			if (stopped) return;
			stop();
			onError(message);
		}

		function cameraStopped() {
			fail("The camera stopped. Reopen the scanner or paste the code.");
		}

		function scan(time) {
			if (stopped) return;
			if (video.readyState >= HTMLMediaElement.HAVE_CURRENT_DATA && video.videoWidth > 0 && video.videoHeight > 0 &&
				time - lastScan >= SCAN_INTERVAL) {
				clearTimeout(startupTimer);
				lastScan = time;
				const scale = Math.min(1, MAX_FRAME_EDGE / Math.max(video.videoWidth, video.videoHeight));
				const width = Math.max(1, Math.round(video.videoWidth * scale));
				const height = Math.max(1, Math.round(video.videoHeight * scale));
				if (canvas.width !== width || canvas.height !== height) {
					canvas.width = width;
					canvas.height = height;
				}
				try {
					context.drawImage(video, 0, 0, width, height);
					const { data } = context.getImageData(0, 0, width, height);
					const code = window.jsQR(data, width, height, { inversionAttempts: "attemptBoth" });
					if (code?.data && onCode(code.data) === true) stop();
				} catch {
					fail("The scanner could not read the camera image. Reopen it or paste the code.");
				}
			}
			if (!stopped) frame = requestAnimationFrame(scan);
		}

		async function openCamera() {
			if (stopped) return;
			if (!supported() || !context) {
				fail("Camera scanning is unavailable in this browser. You can paste the code.");
				return;
			}
			try {
				const acquired = await navigator.mediaDevices.getUserMedia(CAMERA_OPTIONS);
				if (stopped) {
					for (const track of acquired.getTracks()) track.stop();
					return;
				}
				stream = acquired;
				for (const track of stream.getVideoTracks()) track.addEventListener("ended", cameraStopped);
				video.muted = true;
				video.playsInline = true;
				video.addEventListener("error", cameraStopped);
				video.srcObject = stream;
				startupTimer = setTimeout(cameraStopped, FIRST_FRAME_TIMEOUT);
				await video.play();
				if (!stopped) frame = requestAnimationFrame(scan);
			} catch (error) {
				fail(cameraError(error));
			}
		}

		window.addEventListener("pagehide", stop, { once: true });
		queueMicrotask(openCamera);
		return { stop };
	}

	window.AtomicGorillasQRScanner = { start, supported };
})();
