# Atomic Gorillas room codes

The optional room service exchanges the WebRTC offer and answer so two players can connect with a six-character code. The game moves match traffic over the peer connection after setup. The service deletes expired descriptions after ten minutes. The code admits one guest and the host token authorizes polling for that guest’s answer.

## Run or deploy

From the repository root, run the service with the Cloudflare Workers CLI. The included configuration creates one SQLite-backed Durable Object per room code.

```sh
cd signaling
npx wrangler dev --port 8787
```

To allow a local browser preview, set `ALLOWED_ORIGINS` in `signaling/.dev.vars` to the preview’s exact origin, for example `ALLOWED_ORIGINS=http://localhost:3000`. For production, the default configuration allows `https://overgrownasian.github.io`. Set `ALLOWED_ORIGINS` to a comma-separated list when serving the game from multiple origins.

Deploy once with a Cloudflare account, then set the GitHub Actions repository variable `ATOMIC_GORILLAS_SIGNALING_URL` to the HTTPS Worker URL printed by the CLI. Re-run the GitHub Pages deployment to apply it. For a local export, pass `ATOMIC_GORILLAS_SIGNALING_URL=http://127.0.0.1:8787` to `scripts/export-web.sh` from the repository root. With the variable unset, the manual invite and reply flow is available.

```sh
cd signaling
npx wrangler login
npx wrangler deploy
```

## HTTP API

The `offer` and `answer` are opaque strings of at most 32 KiB each. Write requests use `Content-Type: application/json`. `expiresAt` is a Unix timestamp in milliseconds.

| Request | Success response |
| --- | --- |
| `POST /rooms` with `{ offer }` | `201 { code, hostToken, expiresAt }` |
| `GET /rooms/{code}` | `200 { offer, expiresAt }` |
| `POST /rooms/{code}/answer` with `{ answer }` | `200 { expiresAt }` |
| `GET /rooms/{code}/answer` with `Authorization: Bearer {hostToken}` | `200 { answer, expiresAt }` with `answer` set to `null` while waiting |

Unknown or expired rooms return `404`. Once one guest answers, fetching the offer or submitting a different answer returns `409`. The first guest can retry submitting its original answer. Errors have an `{ error }` JSON body. Use the `hostToken` only in the authorization header to keep it out of shared links.

## Tests

Run the API tests on Node.js 22.13 or later. The harness uses in-memory SQLite and covers room creation, offer retrieval, concurrent guest claims, host authorization, expiration, cleanup, origin controls, and request limits.

```sh
node --test signaling/worker.test.mjs
```
