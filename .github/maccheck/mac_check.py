"""End-to-end check of the mod and its scripts on a real Mac (GitHub macOS runner).

The scripts run as a user would run them: `curl ... | bash` with macOS's own
/bin/bash 3.2 and BSD tools (PATH limited to the system folders).
"""
import base64
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(__file__))
from marionette import Marionette  # noqa: E402

ZEN = "/Applications/Zen.app/Contents/MacOS/zen"
SHA = os.environ["SHA"]
SLUG = "andres-pixel35/zen-cleaned-url-bar-extended"
RAW = f"https://raw.githubusercontent.com/{SLUG}"
APPSUP = os.path.expanduser("~/Library/Application Support/zen")
OUT = os.environ.get("OUT", "/tmp/maccheck")
STOCK_PATH = "/usr/bin:/bin:/usr/sbin:/sbin"
os.makedirs(OUT, exist_ok=True)
RESULTS = []


def check(name, ok, detail=""):
    RESULTS.append((name, bool(ok), detail))
    print(f"{'PASS' if ok else 'FAIL'}: {name} {detail}", flush=True)


def sh(cmd, answers=None, timeout=300):
    env = dict(os.environ, PATH=STOCK_PATH, NO_COLOR="1")
    print(f"$ {cmd}", flush=True)
    p = subprocess.run(["/bin/bash", "-c", cmd], input=answers, capture_output=True, text=True,
                       env=env, timeout=timeout, stdin=None if answers is not None else subprocess.DEVNULL)
    print(p.stdout + p.stderr + f"[exit {p.returncode}]", flush=True)
    return p


def sh_tty(cmd, answers):
    """Runs cmd with a terminal (BSD script), feeding the answers."""
    return sh(f"script -q /dev/null /bin/bash -c {json.dumps(cmd)}", answers=answers)


def profile_dir():
    ini = open(os.path.join(APPSUP, "profiles.ini")).read()
    print(ini)
    for block in ini.split("\n["):
        if block.startswith("Install"):
            for line in block.splitlines():
                if line.startswith("Default="):
                    return os.path.join(APPSUP, line.split("=", 1)[1])
    raise SystemExit("no [Install] default profile")


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


def theme_version(prof):
    try:
        data = json.loads(read(os.path.join(prof, "zen-themes.json")))
        return data.get("zen-cleaned-url-bar-extended", {}).get("version")
    except ValueError:
        return "invalid json"


def start_zen():
    env = dict(os.environ, MOZ_REMOTE_ALLOW_SYSTEM_ACCESS="1")
    log = open(os.path.join(OUT, "zen-stdout.log"), "a")
    proc = subprocess.Popen([ZEN, "--marionette"], env=env, stdout=log, stderr=subprocess.STDOUT)
    m = Marionette()
    m.run("await new Promise(r => setTimeout(r, 8000)); return 1;")
    return proc, m


def stop_zen(proc, m):
    m.quit()
    try:
        proc.wait(120)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()
        print("Zen had to be killed")
    time.sleep(3)


def shot(name):
    subprocess.run(["osascript", "-e", 'tell application "Zen" to activate'], check=False)
    time.sleep(1.5)
    path = os.path.join(OUT, name + ".png")
    subprocess.run(["screencapture", "-x", path], check=False)
    small = os.path.join(OUT, name + ".jpg")
    subprocess.run(["sips", "-Z", "1000", "-s", "format", "jpeg", "-s", "formatOptions", "70",
                    path, "--out", small], capture_output=True, check=False)
    if os.path.exists(small):
        print(f"=====IMG {name} BEGIN=====")
        print(base64.b64encode(open(small, "rb").read()).decode())
        print(f"=====IMG {name} END=====", flush=True)


STRIPES = os.path.join(OUT, "stripes.html")
with open(STRIPES, "w") as f:
    f.write('<!doctype html><title>stripes</title><body style="margin:0;height:100vh;background:'
            'repeating-linear-gradient(45deg,#e00 0 40px,#06f 40px 80px,#fd0 80px 120px)"></body>')
STRIPES_URL = "file://" + STRIPES

JS_COMMON = r"""
const P = Services.prefs, D = document;
const sleep = ms => new Promise(r => setTimeout(r, ms));
const cs = el => el ? getComputedStyle(el) : null;
const modUpdate = async () => { gZenMods.triggerModsUpdate(); await sleep(2500); };
const openBar = async () => {
  if (!gURLBar.hasAttribute("breakout-extend")) {
    D.getElementById("Browser:OpenLocation").doCommand();
    await sleep(1500);
  }
};
const barState = () => {
  const bg = D.querySelector("#urlbar .urlbar-background");
  const u = D.getElementById("zen-urlbar-underlay");
  const r = gURLBar.getBoundingClientRect();
  return {
    open: gURLBar.hasAttribute("open"), breakout: gURLBar.hasAttribute("breakout-extend"),
    floating: gURLBar.getAttribute("zen-floating-urlbar"),
    rect: [r.left, r.top, r.width, r.height].map(Math.round),
    bgBackdrop: cs(bg)?.backdropFilter, bgRadius: cs(bg)?.borderTopLeftRadius,
    bgColor: cs(bg)?.backgroundColor,
    underlayExists: !!u, underlayShownAttr: u?.getAttribute("shown"),
    underlayDisplay: cs(u)?.display, underlayRadius: cs(u)?.borderTopLeftRadius,
    underlayColor: cs(u)?.backgroundColor,
  };
};
"""


def phase_running_check():
    """Zen running: the scripts must refuse (the macOS lsof check)."""
    proc, m = start_zen()
    info = m.run("""
      await new Promise(r => setTimeout(r, 25000));
      return {platform: AppConstants.platform, version: Services.appinfo.version,
              profile: PathUtils.profileDir, ff: Services.appinfo.platformVersion};
    """)
    print("Zen:", json.dumps(info), flush=True)
    check("Zen 1.26b runs on macOS", info.get("platform") == "macosx", json.dumps(info))
    prof = profile_dir()
    check("scripts' profile = Zen's default profile", os.path.realpath(prof) == os.path.realpath(info["profile"]),
          f"{prof} vs {info['profile']}")
    lock = os.path.join(prof, ".parentlock")
    p = sh(f"ls -la {json.dumps(prof)} | grep -i lock; lsof -t {json.dumps(lock)}")
    check("lsof sees Zen holding .parentlock", p.stdout.strip() != "", "")
    p = sh(f"curl -fsSL {RAW}/{SHA}/install.sh | bash -s -- --ref {SHA} --no-configure")
    check("install.sh refuses while Zen runs (no terminal)",
          p.returncode != 0 and "Zen is running with this profile" in p.stdout + p.stderr)
    check("nothing installed while Zen runs",
          not os.path.exists(os.path.join(prof, "chrome", "zen-themes", "zen-cleaned-url-bar-extended")))
    stop_zen(proc, m)
    p = sh(f"lsof -t {json.dumps(lock)}; echo rc=$?")
    check("after quitting, nothing holds .parentlock", p.stdout.strip().startswith("rc="), p.stdout.strip())
    return prof


def phase_install_update(prof):
    p = sh(f"curl -fsSL {RAW}/main/install.sh | bash -s -- --no-configure")
    check("install.sh from main (the published command) succeeds", p.returncode == 0)
    check("main installs 1.4.0", theme_version(prof) == "1.4.0", str(theme_version(prof)))
    p = sh(f"curl -fsSL {RAW}/{SHA}/update.sh | bash -s -- --ref {SHA}")
    check("update.sh to the PR's version succeeds", p.returncode == 0)
    check("update installs 1.5.0", theme_version(prof) == "1.5.0", str(theme_version(prof)))
    out = p.stdout + p.stderr
    check("update offers no questions (catalogue unchanged)", "new" not in out.lower() or "question" not in out.lower(), "")
    prefs = read(os.path.join(prof, "prefs.js"))
    for opt in ("littlezen.hideclose", "littlezen.hidecontainer"):
        line = f'user_pref("mod.cleanedurlbarext.{opt}", false);'
        check(f"default written for {opt}", line in prefs)
    css = read(os.path.join(prof, "chrome", "zen-themes.css"))
    check("zen-themes.css has the 1.5.0 chrome.css", "#zen-urlbar-underlay" in css and "littlezen.hideclose" in css)
    check("zen-themes.css ends with Zen's footer", css.rstrip("\n").endswith("/* End of Zen Mods */"))


def phase_look():
    proc, m = start_zen()
    m.run(f"openTrustedLinkIn({json.dumps(STRIPES_URL)}, 'current'); await new Promise(r => setTimeout(r, 3000)); return 1;")
    st = m.run(JS_COMMON + r"""
      const css = await IOUtils.readUTF8(PathUtils.join(PathUtils.profileDir, "chrome", "zen-themes.css"));
      await openBar();
      return {modInSheet: css.includes("littlezen.hidecontainer"),
              acrylic: P.getBoolPref("zen.theme.acrylic-urlbar", false),
              reducedTransparency: matchMedia("(prefers-reduced-transparency: reduce)").matches,
              blur: P.getStringPref("mod.cleanedurlbarext.panel.blur", "<unset>"),
              radius: P.getStringPref("mod.cleanedurlbarext.panel.radius", "<unset>"),
              ...barState()};
    """)
    print("default look:", json.dumps(st), flush=True)
    check("Zen applies the mod at startup (stylesheet built by the scripts)", st.get("modInSheet"))
    check("URL bar open and floating", st.get("breakout") and st.get("floating") == "true", json.dumps(st.get("rect")))
    check("mod blur applied (25px)", st.get("bgBackdrop") == "blur(25px)", str(st.get("bgBackdrop")))
    check("mod radius applied (15px)", st.get("bgRadius") == "15px", str(st.get("bgRadius")))
    check("Zen 1.26b creates the underlay", st.get("underlayExists"))
    check("underlay hidden while the mod's blur is set", st.get("underlayDisplay") == "none",
          f"display={st.get('underlayDisplay')} shown={st.get('underlayShownAttr')} acrylic={st.get('acrylic')} "
          f"reduced={st.get('reducedTransparency')}")
    shot("1-mod-default-blur")

    # What 1.4.0 showed: the same panel with Zen's underlay drawn under it.
    st = m.run(JS_COMMON + r"""
      const sss = Cc["@mozilla.org/content/style-sheet-service;1"].getService(Ci.nsIStyleSheetService);
      window.__uri = Services.io.newURI("data:text/css," + encodeURIComponent(
        "#zen-urlbar-underlay[shown] { display: block !important; }"));
      windowUtils.loadSheet(window.__uri, windowUtils.AGENT_SHEET);
      await sleep(800); await openBar();
      return barState();
    """)
    print("underlay forced (as 1.4.0):", json.dumps(st), flush=True)
    shot("2-as-1.4.0-underlay-shown")
    m.run("windowUtils.removeSheet(window.__uri, windowUtils.AGENT_SHEET); return 1;")

    # Zen's own blur (empty field): the underlay stays and takes the mod's radius.
    st = m.run(JS_COMMON + r"""
      P.setStringPref("mod.cleanedurlbarext.panel.blur", "");
      P.setStringPref("mod.cleanedurlbarext.panel.radius", "30px");
      await modUpdate(); await openBar();
      return barState();
    """)
    print("zen blur, radius 30px:", json.dumps(st), flush=True)
    check("empty blur field = Zen's blur", st.get("bgBackdrop") == "blur(40px)", str(st.get("bgBackdrop")))
    check("with Zen's blur the underlay shows", st.get("underlayDisplay") == "block", str(st.get("underlayDisplay")))
    check("underlay takes the mod's radius (30px)", st.get("underlayRadius") == "30px", str(st.get("underlayRadius")))
    check("panel takes the mod's radius (30px)", st.get("bgRadius") == "30px", str(st.get("bgRadius")))
    shot("3-zen-blur-radius-30")
    m.run(JS_COMMON + r"""
      P.setStringPref("mod.cleanedurlbarext.panel.blur", "25px");
      P.setStringPref("mod.cleanedurlbarext.panel.radius", "15px");
      await modUpdate(); gURLBar.view.close(); gURLBar.blur(); return 1;
    """)

    # Little Zen: the two new options, in both of its windows.
    st = m.run(JS_COMMON + f"const PAGE = {json.dumps(STRIPES_URL)};" + r"""
      const res = {};
      const all = () => [...Services.wm.getEnumerator("navigator:browser")];
      const before = new Set(all());
      D.getElementById("cmd_zenNewLittleWindow").doCommand();
      let lw = null;
      for (let i = 0; i < 40 && !lw; i++) { await sleep(250); lw = all().find(w => !before.has(w)); }
      if (!lw) return {error: "no Little Zen window"};
      await sleep(3000);
      const lcs = id => { const e = lw.document.getElementById(id); return e ? lw.getComputedStyle(e).display : "missing"; };
      res.urlbarOnly = lw.document.documentElement.hasAttribute("zen-little-window-urlbar-only");
      res.closeBefore = lcs("zen-little-window-urlbar-close");
      P.setBoolPref("mod.cleanedurlbarext.littlezen.hideclose", true); await modUpdate();
      res.closeHidden = lcs("zen-little-window-urlbar-close");
      res.stillOpen = !lw.closed;
      P.setBoolPref("mod.cleanedurlbarext.littlezen.hideclose", false); await modUpdate();
      res.closeRestored = lcs("zen-little-window-urlbar-close");
      lw.gURLBar.value = PAGE; lw.gURLBar.handleCommand();
      await sleep(4000);
      let pw = lw.closed ? all().find(w => !before.has(w)) : lw;
      res.pageWindowSame = pw === lw;
      res.pageUrlbarOnly = pw?.document.documentElement.hasAttribute("zen-little-window-urlbar-only");
      const pcs = id => { const e = pw.document.getElementById(id); return e ? pw.getComputedStyle(e).display : "missing"; };
      res.containerBefore = pcs("zen-little-window-container");
      P.setBoolPref("mod.cleanedurlbarext.littlezen.hidecontainer", true); await modUpdate();
      res.containerHidden = pcs("zen-little-window-container");
      const el = pw.document.getElementById("zen-little-window-container");
      res.containerRule = el ? InspectorUtils.getMatchingCSSRules(el).some(r =>
        (r.parentStyleSheet?.href || "").endsWith("zen-themes.css") && r.selectorText.includes("zen-little-window-container")) : false;
      P.setBoolPref("mod.cleanedurlbarext.littlezen.hidecontainer", false); await modUpdate();
      res.containerRestored = pcs("zen-little-window-container");
      res.closeInPageWindow = pcs("zen-little-window-urlbar-close");
      window.__lw = pw;
      return res;
    """)
    print("little zen:", json.dumps(st), flush=True)
    check("Little Zen opens URL-bar-only", st.get("urlbarOnly"), json.dumps(st))
    check("close (X) shown by default", st.get("closeBefore") not in (None, "none", "missing"), str(st.get("closeBefore")))
    check("hideclose hides the close (X)", st.get("closeHidden") == "none" and st.get("stillOpen"))
    check("close (X) back when off", st.get("closeRestored") == st.get("closeBefore"))
    check("container label shown by default in the page window",
          st.get("containerBefore") not in (None, "none", "missing"), str(st.get("containerBefore")))
    check("hidecontainer hides the container label", st.get("containerHidden") == "none" and st.get("containerRule"))
    check("container label back when off", st.get("containerRestored") == st.get("containerBefore"))
    shot("4-little-zen-page-window")
    stop_zen(proc, m)


def phase_configure(prof):
    p = sh(f"curl -fsSL {RAW}/{SHA}/configure.sh | bash -s -- --ref {SHA} --list")
    check("configure.sh --list works", p.returncode == 0 and "zen.urlbar.behavior" in p.stdout)
    cmd = f"curl -fsSL {RAW}/{SHA}/configure.sh | bash -s -- --ref {SHA}"
    p = sh_tty(cmd, "1\n3\n\n30000\nq\ny\n")
    check("configure.sh with a terminal saves", "Saved" in p.stdout)
    prefs = read(os.path.join(prof, "prefs.js"))
    check("answers in prefs.js", 'user_pref("zen.urlbar.behavior", "float");' in prefs
          and 'user_pref("zen.urlbar.wait-to-clear", 30000);' in prefs)
    proc, m = start_zen()
    st = m.run("""return {b: Services.prefs.getStringPref("zen.urlbar.behavior"),
                          w: Services.prefs.getIntPref("zen.urlbar.wait-to-clear")};""")
    check("Zen reads the answers back", st == {"b": "float", "w": 30000}, json.dumps(st))
    stop_zen(proc, m)


def phase_uninstall(prof):
    p = sh(f"curl -fsSL {RAW}/{SHA}/uninstall.sh | bash -s -- --ref {SHA} -y --reset-prefs")
    check("uninstall.sh succeeds", p.returncode == 0)
    prefs = read(os.path.join(prof, "prefs.js"))
    check("no mod prefs left", "mod.cleanedurlbarext." not in prefs)
    check("reset-prefs removed the answers", "zen.urlbar.behavior" not in prefs and "wait-to-clear" not in prefs)
    check("mod folder removed", not os.path.exists(os.path.join(prof, "chrome", "zen-themes", "zen-cleaned-url-bar-extended")))
    check("entry removed", theme_version(prof) is None)
    check("stylesheet without the mod", "Cleaned URL Bar" not in read(os.path.join(prof, "chrome", "zen-themes.css")))
    leftovers = [f for f in os.listdir(prof) if "cleanedurlbarext" in f]
    check("no backups left", not leftovers, str(leftovers))


def main():
    prof = phase_running_check()
    phase_install_update(prof)
    try:
        phase_look()
    except Exception as e:  # keep going: the script phases still matter
        check("look phase ran", False, repr(e))
        subprocess.run(["pkill", "-x", "zen"], check=False)
        time.sleep(5)
    phase_configure(prof)
    phase_uninstall(prof)
    failed = [r for r in RESULTS if not r[1]]
    print(f"\n==== {len(RESULTS) - len(failed)} passed, {len(failed)} failed ====")
    for name, ok, detail in RESULTS:
        print(f"{'PASS' if ok else 'FAIL'}: {name} {detail}")
    with open(os.path.join(OUT, "results.json"), "w") as f:
        json.dump(RESULTS, f, indent=1)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
