#!/usr/bin/env python3
"""Takes the animation code, the recordings and the icon out of a saved copy of https://cat-cursor-xi.vercel.app/.

    curl -fsSL https://cat-cursor-xi.vercel.app/ -o page.html
    python3 -I Tools/extract.py page.html

build.sh does both. Writes to Resources/page: js/*.js (unchanged), sounds/*.mp3 with sounds.json, and glyph.svg, the page's icon as a
one-colour picture for the menu bar. The page is only read as text here, never run. None of it is kept in this repository: it belongs
to the author of the page.
"""
import base64, json, pathlib, re, sys, urllib.parse

root = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "page"
html = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
blocks = re.findall(r"<script>\n(.*?)</script>", html, re.S)

WANTED = [("pose", "/* Shared pose schema"), ("rig", "/* CatRig:"), ("clips", "/* Animation clips"), ("dog", "/* The dog:"),
          ("hamster", "/* The hamster:"), ("rabbit", "/* The rabbit:"), ("controller", "/* CatController:")]
(root / "js").mkdir(parents=True, exist_ok=True)
for name, start in WANTED:
    hit = [b for b in blocks if b.startswith(start)]
    if len(hit) != 1:
        sys.exit(f"{name}: expected one script starting with {start!r}, found {len(hit)}. Has the page changed?")
    (root / "js" / f"{name}.js").write_text(hit[0], encoding="utf-8")

sound = next(b for b in blocks if "const CatSounds" in b)
(root / "sounds").mkdir(parents=True, exist_ok=True)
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
