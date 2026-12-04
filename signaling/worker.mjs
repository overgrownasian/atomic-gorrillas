const ROOM_ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
const DEFAULT_ORIGIN = 'https://overgrownasian.github.io';
const ROOM_TTL_MS = 10 * 60 * 1000;
const MAX_SIGNAL_BYTES = 32 * 1024;
const MAX_REQUEST_BYTES = 64 * 1024;
const encoder = new TextEncoder();

class RequestError extends Error {
	constructor(status, message) {
		super(message);
		this.status = status;
	}
}

const error = (status, message) => Response.json({ error: message }, { status });

function roomPath(path) {
	const match = /^\/rooms\/([A-Za-z0-9]{6})(\/answer)?$/.exec(path);
	if (!match) return null;
	const code = match[1].toUpperCase().replaceAll('O', '0').replace(/[IL]/g, '1');
	if (![...code].every((character) => ROOM_ALPHABET.includes(character))) return null;
	return { code, answer: Boolean(match[2]) };
}

function randomCode() {
	return [...crypto.getRandomValues(new Uint8Array(6))]
		.map((byte) => ROOM_ALPHABET[byte & 31]).join('');
}

function hex(bytes) {
	return [...bytes].map((byte) => byte.toString(16).padStart(2, '0')).join('');
}

async function tokenDigest(token) {
	return hex(new Uint8Array(await crypto.subtle.digest('SHA-256', encoder.encode(token))));
}

async function readSignal(request, key) {
	const mediaType = request.headers.get('Content-Type')?.split(';')[0].trim().toLowerCase();
	if (mediaType !== 'application/json') throw new RequestError(415, 'Send an application/json body.');
	if (Number(request.headers.get('Content-Length')) > MAX_REQUEST_BYTES) {
		throw new RequestError(413, 'The signaling request is too large.');
	}
	if (!request.body) throw new RequestError(400, 'A signaling body is required.');
	const reader = request.body.getReader();
	const decoder = new TextDecoder('utf-8', { fatal: true });
	let size = 0;
	let data = '';
	let body;
	try {
		while (true) {
			const { done, value } = await reader.read();
			if (done) break;
			size += value.byteLength;
			if (size > MAX_REQUEST_BYTES) {
				await reader.cancel();
				throw new RequestError(413, 'The signaling request is too large.');
			}
			data += decoder.decode(value, { stream: true });
		}
		body = JSON.parse(data + decoder.decode());
	} catch (failure) {
		if (failure instanceof RequestError) throw failure;
		throw new RequestError(400, 'The signaling body is invalid JSON.');
	} finally {
		reader.releaseLock();
	}
	const signal = body?.[key];
	if (typeof signal !== 'string' || signal.length === 0) {
		throw new RequestError(400, `A nonempty ${key} string is required.`);
	}
	if (encoder.encode(signal).byteLength > MAX_SIGNAL_BYTES) {
		throw new RequestError(413, `The ${key} is too large.`);
	}
	return signal;
}

async function respond(action) {
	try {
		return await action();
	} catch (failure) {
		if (failure instanceof RequestError) return error(failure.status, failure.message);
		// Never include room descriptions, authorization headers or request bodies in logs.
		console.error('Atomic Gorillas signaling operation failed', failure.name);
		return error(500, 'The room service could not complete this request.');
	}
}

function withCors(response, origin) {
	const headers = new Headers(response.headers);
	headers.set('Cache-Control', 'no-store');
	headers.set('Vary', 'Origin');
	if (origin) {
		headers.set('Access-Control-Allow-Origin', origin);
		headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
		headers.set('Access-Control-Allow-Headers', 'Content-Type, Authorization');
		headers.set('Access-Control-Max-Age', '600');
	}
	return new Response(response.body, { status: response.status, headers });
}

async function route(request, env) {
	const path = new URL(request.url).pathname;
	const room = roomPath(path);
	if (path !== '/rooms' && !room) return error(404, 'Unknown room endpoint.');
	if (request.method === 'OPTIONS') return new Response(null, { status: 204 });
	if (path === '/rooms' && request.method === 'POST') {
		const offer = await readSignal(request, 'offer');
		const body = JSON.stringify({ offer });
		for (let attempt = 0; attempt < 8; attempt++) {
			const code = randomCode();
			const stub = env.ROOMS.get(env.ROOMS.idFromName(code));
			const response = await stub.fetch(new Request(`https://room.internal/rooms/${code}`, {
				method: 'POST', headers: { 'Content-Type': 'application/json' }, body,
			}));
			if (response.status !== 409) return response;
		}
		return error(503, 'Room codes are busy. Try creating a new room.');
	}
	if (room && (request.method === 'GET' || (room.answer && request.method === 'POST'))) {
		const stub = env.ROOMS.get(env.ROOMS.idFromName(room.code));
		return stub.fetch(request);
	}
	return error(405, 'This room endpoint does not support that method.');
}

export default {
	async fetch(request, env) {
		const origin = request.headers.get('Origin');
		const permittedOrigins = (env.ALLOWED_ORIGINS ?? DEFAULT_ORIGIN).split(',').map((value) => value.trim());
		if (origin && !permittedOrigins.includes(origin)) {
			return withCors(error(403, 'The requesting origin is not allowed.'), null);
		}
		return withCors(await respond(() => route(request, env)), origin);
	},
};

export class Room {
	constructor(ctx) {
		this.storage = ctx.storage;
		this.sql = this.storage.sql;
		this.sql.exec(`CREATE TABLE IF NOT EXISTS active_room (
			id INTEGER PRIMARY KEY CHECK (id = 1),
			offer TEXT NOT NULL,
			answer TEXT,
			host_digest TEXT NOT NULL,
			expires_at INTEGER NOT NULL
		) STRICT`);
	}

	async fetch(request) {
		return respond(async () => {
			const room = roomPath(new URL(request.url).pathname);
			if (!room) return error(404, 'Unknown room endpoint.');
			if (request.method === 'POST') {
				return room.answer ? this.join(request) : this.create(request, room.code);
			}
			return room.answer ? this.poll(request) : this.offer();
		});
	}

	async create(request, code) {
		const offer = await readSignal(request, 'offer');
		const hostToken = hex(crypto.getRandomValues(new Uint8Array(24)));
		const digest = await tokenDigest(hostToken);
		const expiresAt = Date.now() + ROOM_TTL_MS;
		this.removeExpired();
		const [room] = this.sql.exec(`INSERT INTO active_room (id, offer, host_digest, expires_at)
			VALUES (1, ?, ?, ?) ON CONFLICT(id) DO NOTHING RETURNING id`, offer, digest, expiresAt).toArray();
		if (!room) return error(409, 'Room code in use.');
		await this.storage.setAlarm(expiresAt);
		return Response.json({ code, hostToken, expiresAt }, { status: 201 });
	}

	offer() {
		const room = this.currentRoom();
		if (!room) return error(404, 'Room not found or expired.');
		if (room.answer !== null) return error(409, 'A guest has already joined this room.');
		return Response.json({ offer: room.offer, expiresAt: room.expires_at });
	}

	async join(request) {
		const answer = await readSignal(request, 'answer');
		// The conditional update lets exactly one distinct answer claim a room.
		const [claimed] = this.sql.exec(`UPDATE active_room SET answer = ?
			WHERE id = 1 AND answer IS NULL AND expires_at > ? RETURNING expires_at`, answer, Date.now()).toArray();
		if (claimed) return Response.json({ expiresAt: claimed.expires_at });
		const room = this.currentRoom();
		if (!room) return error(404, 'Room not found or expired.');
		if (room.answer !== answer) return error(409, 'A guest has already joined this room.');
		return Response.json({ expiresAt: room.expires_at });
	}

	async poll(request) {
		const token = /^Bearer ([a-f0-9]{48})$/i.exec(request.headers.get('Authorization') ?? '')?.[1];
		if (!token) return error(401, 'A host authorization token is required.');
		const digest = await tokenDigest(token);
		const room = this.currentRoom();
		if (!room) return error(404, 'Room not found or expired.');
		if (room.host_digest !== digest) return error(401, 'Invalid host authorization token.');
		return Response.json({ answer: room.answer, expiresAt: room.expires_at });
	}

	currentRoom() {
		return this.sql.exec('SELECT offer, answer, host_digest, expires_at FROM active_room WHERE expires_at > ?',
			Date.now()).toArray()[0];
	}

	removeExpired() {
		this.sql.exec('DELETE FROM active_room WHERE expires_at <= ?', Date.now());
	}

	alarm() {
		this.removeExpired();
	}
}
