"""Serve a small WASM download on static hosts with no compression configuration."""

import gzip
from html import escape
from os import environ
from pathlib import Path
import shutil
import sys
from urllib.parse import urlsplit

target = Path(sys.argv[1])
wasm = target / "index.wasm"
compressed = target / "index.wasm.gz"
with wasm.open("rb") as source, gzip.GzipFile(compressed, "wb", compresslevel=6, mtime=0) as output:
    shutil.copyfileobj(source, output)

engine = target / "index.js"
code = engine.read_text(encoding="utf-8")
before = 'loadPromise = preloader.loadPromise(`${loadPath}.wasm`, size, true);'
after = """if (typeof DecompressionStream === 'function') {
                loadPromise = preloader.loadPromise(`${loadPath}.wasm.gz`, 0, true)
                    .then((response) => new Response(
                        response.body.pipeThrough(new DecompressionStream('gzip')),
                        { headers: { 'content-type': 'application/wasm' } }
                    ))
                    .catch(() => preloader.loadPromise(`${loadPath}.wasm`, size, true));
            } else {
                loadPromise = preloader.loadPromise(`${loadPath}.wasm`, size, true);
            }"""
if code.count(before) != 1:
    raise SystemExit("Godot's Web loader changed. Check the WASM compression patch.")
engine.write_text(code.replace(before, after), encoding="utf-8")

signaling_url = environ.get("ATOMIC_GORILLAS_SIGNALING_URL", "").strip().rstrip("/")
if signaling_url:
    url = urlsplit(signaling_url)
    local_origin = url.scheme == "http" and url.hostname in {"localhost", "127.0.0.1", "::1"}
    if (url.scheme != "https" and not local_origin) or not url.hostname or url.username is not None or url.query or url.fragment:
        raise SystemExit("ATOMIC_GORILLAS_SIGNALING_URL must be an HTTPS base URL or a loopback development URL.")
    index = target / "index.html"
    html = index.read_text(encoding="utf-8")
    marker = '<meta name="atomic-gorillas-signaling" content="">'
    if html.count(marker) != 1:
        raise SystemExit("Missing or duplicated signaling meta tag in the Web shell.")
    html = html.replace(marker, f'<meta name="atomic-gorillas-signaling" content="{escape(signaling_url, quote=True)}">')
    index.write_text(html, encoding="utf-8")
