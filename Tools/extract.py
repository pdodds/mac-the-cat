#!/usr/bin/env python3
"""Takes the animation code, the recordings and the icon out of a saved copy of https://cat-cursor-xi.vercel.app/.

    curl -fsSL https://cat-cursor-xi.vercel.app/ -o page.html
    curl -fsSL https://cat-cursor-xi.vercel.app/app.js -o app.js
    python3 -I Tools/extract.py page.html

build.sh does all of it. The page first had its scripts inline; it now has them minified into one app.js, which is looked for next to the
page. Both forms are understood. Writes to Resources/page: js/*.js (the code unchanged), sounds/*.mp3 with sounds.json, and glyph.svg, the page's icon as a
one-colour picture for the menu bar. The page is only read as text here, never run. None of it is kept in this repository: it belongs
to the author of the page.
"""
import base64, json, pathlib, re, sys, urllib.parse

root = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "page"
page = pathlib.Path(sys.argv[1])
html = page.read_text(encoding="utf-8")
blocks = re.findall(r"<script>\n(.*?)</script>", html, re.S)
minified = '<script src="app.js"' in html

WANTED = [("pose", "/* Shared pose schema"), ("rig", "/* CatRig:"), ("clips", "/* Animation clips"), ("dog", "/* The dog:"),
          ("hamster", "/* The hamster:"), ("rabbit", "/* The rabbit:"), ("controller", "/* CatController:")]


def literal(js):
    """A minified JavaScript literal (names, strings, numbers, arrays) as Python data."""
    js = re.sub(r"([{,])(\w+):", r'\1"\2":', js)
    return json.loads(re.sub(r"(?<![\w.])\.(\d)", r"0.\1", js))


(root / "js").mkdir(parents=True, exist_ok=True)
(root / "sounds").mkdir(parents=True, exist_ok=True)
if minified:
    # In app.js the animation code comes first, in one piece, then the recordings: const X={meow1:"...",...};X.loops={...},X.voices={...};
    app = page.with_name("app.js")
    if not app.exists():
        sys.exit(f"The page keeps its scripts in app.js: save {app.name} next to {page.name} too.")
    code = app.read_text(encoding="utf-8")
    hit = re.search(r'^\(\(\)=>\{("use strict";.*?)const (\w+)=(\{meow1:"[^}]*\});\2\.loops=(\{.*?\]\}),\2\.voices=(\{.*?\}\});', code, re.S)
    if not hit or any(f".{n}=" not in hit[1] for n in ("CatRig", "CatClips", "CatController")):
        sys.exit("app.js: the animation code and the recordings are not where they were. Has the page changed?")
    for name, _ in WANTED:
        (root / "js" / f"{name}.js").write_text(hit[1] if name == "pose" else "// in pose.js\n", encoding="utf-8")
    clips, loops, voices = literal(hit[3]).items(), literal(hit[4]), literal(hit[5])
    for name, data in clips:
        (root / "sounds" / f"{name}.mp3").write_bytes(base64.b64decode(data))
else:
    for name, start in WANTED:
        hit = [b for b in blocks if b.startswith(start)]
        if len(hit) != 1:
            sys.exit(f"{name}: expected one script starting with {start!r}, found {len(hit)}. Has the page changed?")
        (root / "js" / f"{name}.js").write_text(hit[0], encoding="utf-8")

    sound = next(b for b in blocks if "const CatSounds" in b)
    clips = re.findall(r"^\s+(\w+): '([A-Za-z0-9+/=]+)',?$", sound, re.M)
    for name, data in clips:
        (root / "sounds" / f"{name}.mp3").write_bytes(base64.b64decode(data))

    loops = {n: [float(a), float(b)] for n, a, b in re.findall(r"(\w+): \[([\d.]+), ([\d.]+)\]", re.search(r"CatSounds\.loops = \{(.*?)\};", sound, re.S)[1])}
    voices = {}
    for animal, body in re.findall(r"^  (\w+): \{ (.*?) \},?$", re.search(r"CatSounds\.voices = \{(.*?)\n\};", sound, re.S)[1], re.M):
        v = {k: re.findall(r"'(\w+)'", names) for k, names in re.findall(r"(\w+): \[(.*?)\]", body)}
        v.update(re.findall(r"(\w+): '(\w+)'", body))
        v.update({k: float(n) for k, n in re.findall(r"(\w+): ([\d.]+)", body)})
        voices[animal] = v
(root / "sounds" / "sounds.json").write_text(json.dumps({"loops": loops, "voices": voices}, indent=1) + "\n")
icon = urllib.parse.unquote(re.search(r'<link rel="icon"[^>]*href="data:image/svg\+xml,([^"]+)"', html)[1])
shape = re.search(r'<path d="([^"]+)"', icon)[1]
eyes = "".join(f"M{float(x) - 5.5} {y}a5.5 5.5 0 1 0 11 0a5.5 5.5 0 1 0 -11 0Z" for x, y in re.findall(r'<circle cx="([\d.]+)" cy="([\d.]+)"', icon))
(root / "glyph.svg").write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="3 3 58 60"><path fill-rule="evenodd" d="{shape}{eyes}"/></svg>\n')
print(f"{len(WANTED)} scripts, {len(clips)} recordings, {len(loops)} loops, voices: {', '.join(voices)}")
