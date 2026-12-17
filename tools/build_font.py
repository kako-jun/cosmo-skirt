"""Build fonts/NotoSansJP-subset.woff2 from the official Noto Sans JP variable font.

Usage:
  uv run --with fonttools --with brotli python3 tools/build_font.py SRC_TTF   # regenerate
  uv run --with fonttools --with brotli python3 tools/build_font.py --check                                  # coverage check only

Source: https://github.com/google/fonts/tree/main/ofl/notosansjp (SIL OFL 1.1,
see LICENSES/OFL-NotoSansJP.txt). Glyph set = ASCII + kana + CJK/full-width
punctuation + JIS X 0208 level-1 kanji + every non-ASCII char used in *.gd/*.tscn (comments included).
--check only inspects string literals (what can reach the screen).
"""
import pathlib, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "fonts" / "NotoSansJP-subset.woff2"
EXTRA = "–—…↓↑→←•·・！？（）「」『』【】、。〜～％＋－×÷°←→↑↓□■▲▼◆◇○●"


def _sources():
    skip = ("shots", "tools_shots", "addons", "build", ".godot")
    for p in sorted(ROOT.rglob("*")):
        rel = p.relative_to(ROOT).parts
        if p.suffix in (".gd", ".tscn") and rel[0] not in skip:
            yield p


def _literals(text: str, comments: bool) -> str:
    """Return only the text inside "..." / '...' (GDScript '#' comments skipped)."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if comments and c == "#":
            while i < n and text[i] != "\n":
                i += 1
        elif c in "\"'":
            q = c * 3 if text.startswith(c * 3, i) else c
            i += len(q)
            while i < n and not text.startswith(q, i):
                if text[i] == "\\":
                    i += 1
                elif len(q) == 1 and text[i] == "\n":
                    break
                else:
                    out.append(text[i])
                i += 1
            i += len(q)
        else:
            i += 1
    return "".join(out)


def code_chars(literals_only: bool = False) -> set:
    s = set()
    for p in _sources():
        t = p.read_text(encoding="utf-8")
        if literals_only:
            t = _literals(t, p.suffix == ".gd")
        s |= {c for c in t if ord(c) > 127}
    return s


def wanted() -> set:
    s = {chr(c) for c in range(0x20, 0x7F)}
    s |= {chr(c) for c in range(0x3040, 0x3100)}  # hiragana + katakana
    s |= {chr(c) for c in range(0xFF01, 0xFF5F)}  # full-width ASCII
    s |= set(EXTRA)
    # JIS X 0208 level 1 kanji (Shift_JIS lead 0x88-0x98)
    for lead in range(0x88, 0x99):
        for trail in range(0x40, 0xFD):
            if trail == 0x7F:
                continue
            try:
                ch = bytes([lead, trail]).decode("shift_jis")
            except UnicodeDecodeError:
                continue
            if len(ch) == 1 and "\u4e00" <= ch <= "\u9fff":
                s.add(ch)
    return s | code_chars()


def check() -> int:
    from fontTools.ttLib import TTFont
    cmap = TTFont(OUT).getBestCmap()
    used = code_chars(literals_only=True)
    missing = sorted(c for c in used if ord(c) not in cmap)
    if missing:
        print("MISSING glyphs in subset:", "".join(missing))
        return 1
    print(f"OK: all {len(used)} non-ASCII chars in string literals are in the subset")
    return 0


def build(src: str) -> None:
    from fontTools.ttLib import TTFont
    from fontTools.varLib.instancer import instantiateVariableFont
    from fontTools import subset
    f = TTFont(src)
    if "fvar" in f:
        f = instantiateVariableFont(f, {"wght": 500}, updateFontNames=True)
    f["OS/2"].usWeightClass = 500
    opts = subset.Options()
    opts.layout_features = ["kern", "vert", "palt"]
    opts.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]
    opts.notdef_outline = True
    sub = subset.Subsetter(opts)
    sub.populate(text="".join(sorted(wanted())))
    sub.subset(f)
    OUT.parent.mkdir(exist_ok=True)
    f.flavor = "woff2"
    f.save(OUT)
    print("wrote", OUT, OUT.stat().st_size, "bytes")


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "--check":
        sys.exit(check())
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    build(sys.argv[1])
    sys.exit(check())
