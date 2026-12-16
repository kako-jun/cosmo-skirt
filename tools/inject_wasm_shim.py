"""Insert a fetch shim into the exported index.html (run by deploy.yml).

The deploy ships the wasm as index.wasm.gz (Pages' 25MiB per-file limit).
Godot's loader does fetch('index.wasm'); this shim, placed before the engine
script, redirects that request to index.wasm.gz and decompresses it in the
browser. The Response has no Content-Length: Godot reads progress totals from
GODOT_CONFIG.fileSizes (uncompressed sizes) and counts decompressed bytes.
"""
import sys

SHIM = """<script>
(function () {
  var origFetch = window.fetch.bind(window);
  window.fetch = function (input, init) {
    var url = typeof input === 'string' ? input : (input && input.url) || '';
    var path = url.split('?')[0].split('#')[0];
    if (/(^|\\/)index\\.wasm$/.test(path)) {
      return origFetch(path + '.gz', init).then(function (res) {
        if (!res.ok || !res.body) { return res; }
        var stream = res.body.pipeThrough(new DecompressionStream('gzip'));
        return new Response(stream, {
          status: 200,
          headers: { 'Content-Type': 'application/wasm' }
        });
      });
    }
    return origFetch(input, init);
  };
})();
</script>
"""

path = sys.argv[1]
html = open(path, encoding="utf-8").read()
if "DecompressionStream" in html:
    sys.exit("shim already present")
marker = "<head>"
if marker not in html:
    sys.exit("<head> not found in " + path)
html = html.replace(marker, marker + "\n" + SHIM, 1)
open(path, "w", encoding="utf-8").write(html)
print("shim injected into", path)
