# Web build, deploy and bundled font

## Web build

`export_presets.cfg` holds a Web preset (GL Compatibility, thread support off) exporting to `build/web/index.html`. The single-threaded web template needs no cross-origin isolation headers, but the page must be served over HTTP(S) (or localhost), not opened as `file://`. Godot 4.8 with the web export templates (`~/.local/share/godot/export_templates/4.8.stable/`):

```sh
~/workspace/tools/godot/godot --headless --path ~/workspace/cosmo-skirt --export-release "Web" build/web/index.html
```

## Deploy (Cloudflare Pages, `.github/workflows/deploy.yml`)

Every push to `main` (or a manual dispatch) builds and deploys to the Cloudflare Pages project `cosmo-skirt` (`wrangler pages deploy build/web`). Steps: download Godot 4.8-stable and its export templates, font coverage check (below), headless import, Web export, wasm compression, fetch shim, deploy.

- **wasm gzip**: `index.wasm` (~30.5 MiB) exceeds the Pages 25 MiB per-file limit, so it ships as `index.wasm.gz` (~9 MiB). A `.gz` name is not re-compressed by Cloudflare (declaring Content-Encoding on `index.wasm` made it gzip twice and the browser could not read it as wasm). The workflow deletes `build/web/_headers` and fails if any file is still over 25 MiB.
- **Fetch shim** (`tools/inject_wasm_shim.py`, injected into `index.html` before the engine script): redirects Godot's `fetch('index.wasm')` to `index.wasm.gz` and decompresses it with `DecompressionStream`. It reads the first bytes and only gunzips on the gzip magic `1f 8b` (an intermediary may already have decompressed). The Response has no Content-Length; Godot reads progress totals from `GODOT_CONFIG.fileSizes` (uncompressed sizes) and counts decompressed bytes. A browser without `DecompressionStream` gets a Japanese/English "please update your browser" overlay.

## Japanese font (bundled)

Web builds have no system CJK font, so Japanese would render as tofu. The project theme font (`gui/theme/custom_font` in `project.godot`) is a subset of Noto Sans JP, so every Label / Button / `draw_string` falls back to it.

- Font: Noto Sans JP, Copyright 2014-2021 Adobe (http://www.adobe.com/), with Reserved Font Name 'Source'. SIL Open Font License 1.1 (`LICENSES/OFL-NotoSansJP.txt`). The bundled file is a subsetted derivative (static wght 500 instance, glyphs removed) redistributed under the same OFL 1.1. Source: https://github.com/google/fonts/tree/main/ofl/notosansjp
- `fonts/NotoSansJP-subset.woff2` (~470 KB, wght 500): ASCII, kana, full-width forms, JIS X 0208 level-1 kanji, plus every non-ASCII character used in `*.gd` / `*.tscn`. Adds ~470 KB to `index.pck`.
- Regenerate (after downloading `NotoSansJP[wght].ttf` from the source into any scratch dir):

```sh
uv run --with fonttools --with brotli python3 tools/build_font.py /path/to/NotoSansJP[wght].ttf
```

- Coverage check (runs in CI before the export; fails if code uses a glyph the subset lacks, so a new Japanese string or a full-width character in code needs regenerating or an escape):

```sh
uv run --with fonttools --with brotli python3 tools/build_font.py --check
```
