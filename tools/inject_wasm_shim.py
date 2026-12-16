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
  function showError() {
    var msg = 'このブラウザは必要な機能に対応していません。ブラウザを最新版に更新してください。\\n' +
      'This browser lacks a required feature. Please update your browser.';
    document.addEventListener('DOMContentLoaded', function () {
      var d = document.createElement('div');
      d.style.cssText = 'position:fixed;inset:0;display:flex;align-items:center;justify-content:center;' +
        'background:#000;color:#fff;font:16px sans-serif;text-align:center;white-space:pre-line;z-index:99999;padding:1em';
      d.textContent = msg;
      document.body.appendChild(d);
    });
  }
  if (typeof DecompressionStream === 'undefined') { showError(); return; }
  // Read the first bytes: only gunzip when they are the gzip magic 1f 8b
  // (an intermediary may already have decompressed the response).
  function gunzipIfGzip(res) {
    var reader = res.body.getReader();
    var first = [];
    var have = 0;
    function peek() {
      return reader.read().then(function (r) {
        if (r.done) { return; }
        first.push(r.value); have += r.value.length;
        if (have < 2) { return peek(); }
      });
    }
    return peek().then(function () {
      var head = first.length ? first[0] : new Uint8Array(0);
      var b0 = head.length > 0 ? head[0] : first.length > 1 ? first[1][0] : -1;
      var b1 = head.length > 1 ? head[1] : first.length > 1 ? first[1][1] : -1;
      var isGzip = b0 === 0x1f && b1 === 0x8b;
      var replay = new ReadableStream({
        start: function (c) { first.forEach(function (v) { c.enqueue(v); }); },
        pull: function (c) {
          return reader.read().then(function (r) {
            if (r.done) { c.close(); } else { c.enqueue(r.value); }
          });
        },
        cancel: function (reason) { return reader.cancel(reason); }
      });
      var body = isGzip ? replay.pipeThrough(new DecompressionStream('gzip')) : replay;
      return new Response(body, { status: 200, headers: { 'Content-Type': 'application/wasm' } });
    });
  }
  window.fetch = function (input, init) {
    var url = typeof input === 'string' ? input : (input && input.url) || '';
    var path = url.split('?')[0].split('#')[0];
    if (/(^|\\/)index\\.wasm$/.test(path)) {
      return origFetch(path + '.gz', init).then(function (res) {
        if (!res.ok || !res.body) { return res; }
        return gunzipIfGzip(res);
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
assert html.count(marker) == 1, "expected exactly one <head>"
new_html = html.replace(marker, marker + "\n" + SHIM, 1)
assert new_html.count(SHIM) == 1, "shim must be inserted exactly once"
html = new_html
open(path, "w", encoding="utf-8").write(html)
print("shim injected into", path)
