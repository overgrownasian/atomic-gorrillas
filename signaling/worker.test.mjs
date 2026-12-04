import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import worker, { Room } from './worker.mjs';

const allowedOrigin = 'https://overgrownasian.github.io';

function harness(t) {
	const rooms = new Map();
	const env = {
		ROOMS: {
			idFromName: (code) => code,
			get(code) {
				if (!rooms.has(code)) {
					const database = new DatabaseSync(':memory:');
					t.after(() => database.close());
					const storage = {
						async setAlarm(time) { this.alarm = time; },
						sql: { exec(sql, ...args) {
							const rows = database.prepare(sql).all(...args);
							return { toArray: () => rows };
						} },
					};
					rooms.set(code, { room: new Room({ storage }), storage, database });
				}
				return rooms.get(code).room;
			},
		},
	};
	function send(path, { method = 'GET', json, token, origin = allowedOrigin } = {}) {
		const headers = { Origin: origin };
		if (token) headers.Authorization = `Bearer ${token}`;
		if (json !== undefined) headers['Content-Type'] = 'application/json';
		const body = json === undefined ? undefined : JSON.stringify(json);
		return worker.fetch(new Request(`https://signaling.test${path}`, { method, headers, body }), env);
	}
	return { send, rooms };
}

test('creates a room, claims exactly one guest answer, authenticates polling, and expires', async (t) => {
	const now = 2_000_000_000_000;
	t.mock.timers.enable({ apis: ['Date'], now });
	const { send, rooms } = harness(t);
	const creation = await send('/rooms', { method: 'POST', json: { offer: 'sample opaque offer' } });
	assert.equal(creation.status, 201);
	assert.equal(creation.headers.get('Access-Control-Allow-Origin'), allowedOrigin);
	assert.equal(creation.headers.get('Cache-Control'), 'no-store');
	const { code, hostToken, expiresAt } = await creation.json();
	assert.match(code, /^[0-9A-HJKMNP-TV-Z]{6}$/);
	assert.match(hostToken, /^[0-9a-f]{48}$/);
	assert.equal(expiresAt, now + 600_000);
	const stored = rooms.get(code);
	assert.equal(stored.storage.alarm, expiresAt);
	assert.notEqual(stored.database.prepare('SELECT host_digest FROM active_room').get().host_digest, hostToken);

	const path = `/rooms/${code.toLowerCase()}`;
	const answerPath = `${path}/answer`;
	assert.equal((await send(path, { method: 'POST', json: { offer: 'replacement' } })).status, 405);
	assert.deepEqual(await (await send(path)).json(), { offer: 'sample opaque offer', expiresAt });
	assert.equal((await send(answerPath)).status, 401);
	assert.equal((await send(answerPath, { token: 'f'.repeat(48) })).status, 401);
	assert.deepEqual(await (await send(answerPath, { token: hostToken })).json(), { answer: null, expiresAt });

	const candidates = ['first opaque answer', 'second opaque answer'];
	const join = (answer) => send(answerPath, { method: 'POST', json: { answer } });
	const claims = await Promise.all(candidates.map(join));
	assert.deepEqual(claims.map((claim) => claim.status).sort(), [200, 409]);
	const winner = candidates[claims.findIndex((claim) => claim.status === 200)];
	assert.deepEqual(await (await join(winner)).json(), { expiresAt });
	assert.equal((await send(path)).status, 409);
	assert.deepEqual(await (await send(answerPath, { token: hostToken })).json(), { answer: winner, expiresAt });

	t.mock.timers.setTime(expiresAt);
	assert.equal((await send(path)).status, 404);
	assert.equal((await send(answerPath, { token: hostToken })).status, 404);
	assert.equal((await join(winner)).status, 404);
	stored.room.alarm();
	assert.equal(stored.database.prepare('SELECT COUNT(*) AS count FROM active_room').get().count, 0);
});

test('restricts browser origins and rejects oversized descriptions', async (t) => {
	const { send, rooms } = harness(t);
	const outside = await send('/rooms', { method: 'POST', json: { offer: 'sample offer' }, origin: 'https://other.test' });
	assert.equal(outside.status, 403);
	assert.equal(outside.headers.get('Access-Control-Allow-Origin'), null);
	const preflight = await send('/rooms', { method: 'OPTIONS' });
	assert.equal(preflight.status, 204);
	assert.equal(preflight.headers.get('Access-Control-Allow-Origin'), allowedOrigin);
	assert.match(preflight.headers.get('Access-Control-Allow-Headers'), /Authorization/);
	assert.equal((await send('/rooms', { method: 'POST', json: { offer: '' } })).status, 400);
	assert.equal((await send('/rooms', { method: 'POST', json: { offer: 'x'.repeat(32 * 1024 + 1) } })).status, 413);
	assert.equal((await send('/rooms', { method: 'POST', json: { offer: 'x'.repeat(64 * 1024 + 1) } })).status, 413);
	assert.equal(rooms.size, 0);
});
