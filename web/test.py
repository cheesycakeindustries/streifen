"""Testet die Web-App in Chrome (SwiftShader) gegen die Python-Referenz."""
import base64, json, subprocess, sys
from playwright.sync_api import sync_playwright

T = "/tmp/wt"
PAGE = "file:///home/claude/streifen-web/index.html"
P = {"zyl": 0, "rect": 1, "panini": 2, "fish": 3}
cases = [
    ("zyl", "plain.jpg", {"proj": 0}),
    ("rect", "plain.jpg", {"proj": 1}),
    ("panini", "plain.jpg", {"proj": 2}),
    ("fish", "plain.jpg", {"proj": 3}),
    ("mix", "plain.jpg", {"proj": 2, "staerke": 0.5, "pitch": 5, "roll": 2, "shift": 0.1, "aspect": 2}),
    ("eqd", "plain.jpg", {"proj": 0, "model": 1, "f": 15, "hfov": 100, "aspect": 3}),
    ("zyl", "rot6.jpg", {"proj": 0}),
]
fehler = 0
with sync_playwright() as pw:
    b = pw.chromium.launch(executable_path="/usr/bin/google-chrome", headless=True,
                           args=["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"])
    pg = b.new_page(viewport={"width": 1280, "height": 860})
    errs = []
    pg.on("pageerror", lambda e: errs.append(str(e)))
    pg.on("console", lambda m: m.type == "error" and errs.append(m.text))
    pg.goto(PAGE)
    pg.wait_for_timeout(1500)
    pg.screenshot(path=f"{T}/page_demo.png")
    for name, src, s in cases:
        data = base64.b64encode(open(f"{T}/{src}", "rb").read()).decode()
        res = pg.evaluate("""async ([d, s, n]) => {
            const u = Uint8Array.from(atob(d), c => c.charCodeAt(0));
            const f = new File([u], n, {type: 'image/jpeg'});
            window.streifen.setE({...s, q: 1});
            const o = await window.streifen.render(f);
            let b = ''; for (let i = 0; i < o.data.length; i += 32768) b += String.fromCharCode(...o.data.subarray(i, i + 32768));
            return {name: o.name, w: o.w, h: o.h, gps: o.gps, b64: btoa(b)};
        }""", [data, s, src])
        out = f"{T}/app_{name}_{src}"
        open(out, "wb").write(base64.b64decode(res["b64"]))
        r = subprocess.run([sys.executable, "/home/claude/streifen/tests/proto.py", "compare", f"{T}/ref_{name}.png", out],
                           capture_output=True, text=True)
        print(f"{name:7s} {src:9s} {res['name']}: {r.stdout.strip()}")
        if r.returncode:
            fehler = 1
    # Seite mit geladenem Foto
    pg.set_input_files("#pick", [f"{T}/plain.jpg", f"{T}/rot6.jpg"])
    pg.wait_for_timeout(1200)
    pg.click("#proj button[data-p='0']")
    pg.wait_for_timeout(400)
    pg.screenshot(path=f"{T}/page_loaded.png")
    print("Log:", pg.inner_text("#log").replace("\n", " | "))
    print("Info:", pg.inner_text("#info"))
    pg.set_viewport_size({"width": 390, "height": 844})
    pg.wait_for_timeout(500)
    pg.screenshot(path=f"{T}/page_phone.png", full_page=True)
    print("Fehler auf der Seite:", errs or "keine")
    b.close()
sys.exit(fehler)
