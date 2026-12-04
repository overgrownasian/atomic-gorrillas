"""Serve a small WASM download on static hosts with no compression configuration."""

import gzip
from pathlib import Path
import shutil
import sys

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
