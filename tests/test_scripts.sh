#!/usr/bin/env bash
# Tests for install.sh, update.sh, uninstall.sh and configure.sh against fake
# Zen folders (no real Zen needed).
#
#   tests/test_scripts.sh [bash-to-test-with] [awk-to-test-with]
#
# The second argument lets the scripts run with another awk (for example
# original-awk, the BSD awk macOS is based on). Interactive questions are
# answered through `script`, which gives the scripts a terminal.

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TEST_BASH=${1:-bash}
TEST_AWK=${2:-}
PASS=0
FAIL=0
T=$(mktemp -d "${TMPDIR:-/tmp}/zcub-tests.XXXXXX")
trap 'rm -rf "$T"' EXIT

SHIM="$T/shim"
mkdir -p "$SHIM" "$T/tmp"
if [ -n "$TEST_AWK" ]; then
    case "$TEST_AWK" in
        "busybox awk") printf '#!/bin/sh\nexec busybox awk "$@"\n' >"$SHIM/awk" ;;
        *) printf '#!/bin/sh\nexec %s "$@"\n' "$(command -v "$TEST_AWK")" >"$SHIM/awk" ;;
    esac
    chmod +x "$SHIM/awk"
fi
# No Zen process exists in the test world unless a test creates one.
printf '#!/bin/sh\nexit 1\n' >"$SHIM/pgrep"
chmod +x "$SHIM/pgrep"

pass() { PASS=$((PASS + 1)); }
fail() {
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s\n' "$*"
    [ -f "$T/out" ] && sed 's/^/    | /' "$T/out" | tail -25
}
check() { # check "description" command...
    local desc=$1
    shift
    if "$@"; then pass; else fail "$desc"; fi
}

new_home() {
    HOME_DIR="$T/home$((++HOME_N))"
    mkdir -p "$HOME_DIR"
}
HOME_N=0

# make_profile ROOT RELPATH [prefs lines...] -> creates a profile folder
make_profile() {
    local dir="$1/$2"
    shift 2
    mkdir -p "$dir"
    {
        echo '// Mozilla User Preferences'
        echo 'user_pref("zen.mods.last-update", 1792688010);'
        echo 'user_pref("browser.urlbar.suggest.searches", false);'
        printf '%s\n' "$@"
    } >"$dir/prefs.js"
    chmod 600 "$dir/prefs.js"
    echo '{}' >"$dir/times.json"
}

# run SCRIPT ARGS... (non-interactive: no terminal at all)
run() {
    local script=$1
    shift
    (cd "$T" && HOME=$HOME_DIR XDG_CONFIG_HOME="" PATH="$SHIM:$PATH" NO_COLOR=1 TMPDIR="$T/tmp" \
        "$TEST_BASH" "${PROJ:-$ROOT}/$script" "$@" </dev/null >"$T/out" 2>&1)
}

# run_tty "answers" SCRIPT ARGS... (answers fed to a terminal, one per line)
run_tty() {
    local answers=$1 script=$2 cmd
    shift 2
    cmd=$(printf '%q ' "$TEST_BASH" "${PROJ:-$ROOT}/$script" "$@")
    (cd "$T" && printf '%s' "$answers" | HOME=$HOME_DIR XDG_CONFIG_HOME="" PATH="$SHIM:$PATH" NO_COLOR=1 TMPDIR="$T/tmp" \
        script -qec "$cmd" /dev/null >"$T/out" 2>&1)
    sed -i 's/\r$//' "$T/out"
}

has_line() { grep -qxF "$2" "$1"; }
no_line() { ! grep -qF "$2" "$1"; }
out_has() { grep -qF -- "$1" "$T/out"; }
out_lacks() { ! grep -qF -- "$1" "$T/out"; }
json_ok() { python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$1" 2>/dev/null; }
json_eval() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$1" "$2"; }
mode_of() { ls -l "$1" | cut -c2-10; }
# Zen's combined mod stylesheet of profile $1 lists exactly the mods named $2..., in this order.
css_mods() {
    local css="$1/chrome/zen-themes.css" want=""
    shift
    [ $# -gt 0 ] && want=$(printf '/* Name: %s */\n' "$@")
    [ -f "$css" ] && [ "$(grep '^/\* Name: ' "$css")" = "$want" ] && tail -n 1 "$css" | grep -qxF '/* End of Zen Mods */'
}
# The stylesheet of profile $1 holds this project's chrome.css, whole.
css_has_mod() { python3 -c 'import sys; sys.exit(open(sys.argv[2]).read() not in open(sys.argv[1]).read())' "$1/chrome/zen-themes.css" "$ROOT/chrome.css"; }
# Number of this mod's options that have a default in preferences.json.
N_DEFAULTS=$(python3 -c 'import json,sys; print(sum("defaultValue" in p for p in json.load(open(sys.argv[1]))))' "$ROOT/preferences.json")
mod_pref_count() { grep -v questions-seen "$1/prefs.js" | grep -c '^user_pref("mod\.cleanedurlbarext\.'; }


# ---------------------------------------------------------------- tests ----

test_bootstrap_blocks_identical() {
    local f first=""
    for f in install.sh update.sh uninstall.sh configure.sh; do
        sed -n '/^# ---- bootstrap/,/^# ---- end of bootstrap/p' "$ROOT/$f" >"$T/boot-$f"
        [ -s "$T/boot-$f" ] || { fail "bootstrap block missing in $f"; return; }
        if [ -z "$first" ]; then first=$f; continue; fi
        check "bootstrap block of $f matches $first" cmp -s "$T/boot-$first" "$T/boot-$f"
    done
}

test_install_legacy_root() {
    new_home
    local zen="$HOME_DIR/.zen" p
    make_profile "$zen" "Profiles/abc.Default (release)" 'user_pref("mod.cleanedurlbarext.panel.blur", "3px");'
    make_profile "$zen" "Profiles/old.Other"
    cat >"$zen/profiles.ini" <<'EOF'
[Profile1]
Name=Other
IsRelative=1
Path=Profiles/old.Other
Default=1

[Profile0]
Name=Default (release)
IsRelative=1
Path=Profiles/abc.Default (release)

[General]
StartWithLastProfile=1
Version=2

[Install4F96D1932A9F858E]
Default=Profiles/abc.Default (release)
Locked=1
EOF
    p="$zen/Profiles/abc.Default (release)"
    # Two other mods: one enabled, one turned off in Zen.
    echo '{"other-mod":{"id":"other-mod","name":"Other","enabled":true},"off-mod":{"id":"off-mod","name":"Off","enabled":false}}' >"$p/zen-themes.json"
    mkdir -p "$p/chrome/zen-themes/other-mod" "$p/chrome/zen-themes/off-mod"
    echo '/* other mod */' >"$p/chrome/zen-themes/other-mod/chrome.css"
    echo '/* off mod */' >"$p/chrome/zen-themes/off-mod/chrome.css"
    run install.sh --no-configure
    check "install (legacy ~/.zen) succeeds" [ $? -eq 0 ]
    check "install picks the [Install] default over Default=1" out_has "Using Zen profile \"Default (release)\""
    check "mod files copied" [ -f "$p/chrome/zen-themes/zen-cleaned-url-bar-extended/chrome.css" ]
    check "preferences.json copied" cmp -s "$ROOT/preferences.json" "$p/chrome/zen-themes/zen-cleaned-url-bar-extended/preferences.json"
    check "only the files Zen reads are installed" [ "$(ls "$p/chrome/zen-themes/zen-cleaned-url-bar-extended" | tr '\n' ' ')" = "chrome.css preferences.json " ]
    check "zen-themes.json valid" json_ok "$p/zen-themes.json"
    check "other mod kept" [ "$(json_eval "$p/zen-themes.json" 'd["other-mod"]["name"]')" = Other ]
    check "entry enabled" [ "$(json_eval "$p/zen-themes.json" 'd["zen-cleaned-url-bar-extended"]["enabled"]')" = True ]
    check "entry has preferences url" [ "$(json_eval "$p/zen-themes.json" 'd["zen-cleaned-url-bar-extended"]["preferences"].startswith("https://")')" = True ]
    check "user's own mod value kept" has_line "$p/prefs.js" 'user_pref("mod.cleanedurlbarext.panel.blur", "3px");'
    check "option defaults written for the options without a value" [ "$(mod_pref_count "$p")" -eq "$N_DEFAULTS" ]
    check "string default written" has_line "$p/prefs.js" 'user_pref("mod.cleanedurlbarext.panel.radius", "15px");'
    check "checkbox defaults written" has_line "$p/prefs.js" 'user_pref("mod.cleanedurlbarext.panel.hideseparator", true);' &&
        has_line "$p/prefs.js" 'user_pref("mod.cleanedurlbarext.panel.noshadow", false);'
    check "dropdown default written" has_line "$p/prefs.js" 'user_pref("mod.cleanedurlbarext.panel.background", "accent");'
    check "no browser preference written" no_line "$p/prefs.js" 'zen.urlbar.behavior'
    check "install records the questions as seen" has_line "$p/prefs.js" "user_pref(\"mod.cleanedurlbarext.questions-seen\", $REV);"
    check "stylesheet built with the enabled mods, in order" css_mods "$p" Other "Cleaned URL Bar Extended"
    check "stylesheet holds the whole chrome.css" css_has_mod "$p"
    check "stylesheet leaves out the disabled mod" no_line "$p/chrome/zen-themes.css" '/* off mod */'
    check "zen.mods.last-update left alone" has_line "$p/prefs.js" 'user_pref("zen.mods.last-update", 1792688010);'
    check "unrelated pref kept" has_line "$p/prefs.js" 'user_pref("browser.urlbar.suggest.searches", false);'
    check "prefs.js permissions kept" [ "$(mode_of "$p/prefs.js")" = "rw-------" ]
    check "prefs.js backup made" grep -q 'zen.mods.last-update' "$p/prefs.js.cleanedurlbarext.bak"
    check "zen-themes.json backup made" grep -q other-mod "$p/zen-themes.json.cleanedurlbarext.bak"
    check "other profile untouched" no_line "$zen/Profiles/old.Other/prefs.js" cleanedurlbarext

    # Reinstall keeps a disabled state and the user's values.
    python3 - "$p/zen-themes.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1])); d["zen-cleaned-url-bar-extended"]["enabled"] = False
json.dump(d, open(sys.argv[1], "w"), indent=2)
EOF
    run install.sh --no-configure
    check "reinstall succeeds" [ $? -eq 0 ]
    check "reinstall reports previous version" out_has "Reinstalled"
    check "reinstall keeps disabled mod disabled" [ "$(json_eval "$p/zen-themes.json" 'd["zen-cleaned-url-bar-extended"]["enabled"]')" = False ]
    check "reinstall keeps user value" has_line "$p/prefs.js" 'user_pref("mod.cleanedurlbarext.panel.blur", "3px");'
    check "no duplicate pref lines" [ "$(grep -c 'mod.cleanedurlbarext.panel.blur' "$p/prefs.js")" -eq 1 ]
    check "a disabled mod is left out of the stylesheet" css_mods "$p" Other

    # update: nothing at all happens when the installed mod is current.
    rm -f "$p"/*.cleanedurlbarext.bak
    cp "$p/prefs.js" "$T/prefs-before"
    cp "$p/zen-themes.json" "$T/themes-before"
    run update.sh
    check "update succeeds when up to date" [ $? -eq 0 ]
    check "update says up to date" out_has "already up to date"
    check "up-to-date update leaves prefs.js alone" cmp -s "$T/prefs-before" "$p/prefs.js"
    check "up-to-date update leaves zen-themes.json alone" cmp -s "$T/themes-before" "$p/zen-themes.json"
    check "up-to-date update makes no backups" [ ! -e "$p/prefs.js.cleanedurlbarext.bak" ]

    # update: an older installed copy is replaced and the stylesheet rebuilt.
    m="$p/chrome/zen-themes/zen-cleaned-url-bar-extended"
    echo '/* old */' >>"$m/chrome.css"
    python3 - "$p/zen-themes.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1])); d["zen-cleaned-url-bar-extended"]["version"] = "0.9.0"
json.dump(d, open(sys.argv[1], "w"))
EOF
    sed '/mod\.cleanedurlbarext\.panel\.radius/d' "$p/prefs.js" >"$T/prefs" && cat "$T/prefs" >"$p/prefs.js"
    run update.sh
    check "update succeeds" [ $? -eq 0 ]
    check "update reports the versions" out_has "0.9.0 -> "
    check "update replaces chrome.css" cmp -s "$ROOT/chrome.css" "$m/chrome.css"
    check "update writes the new version" [ "$(json_eval "$p/zen-themes.json" 'd["zen-cleaned-url-bar-extended"]["version"]')" = "$(json_eval "$ROOT/theme.json" 'd["version"]')" ]
    check "update keeps the mod disabled" [ "$(json_eval "$p/zen-themes.json" 'd["zen-cleaned-url-bar-extended"]["enabled"]')" = False ]
    check "update keeps other mods" [ "$(json_eval "$p/zen-themes.json" '"other-mod" in d')" = True ]
    check "update rebuilds the stylesheet (mod still disabled)" css_mods "$p" Other
    check "update keeps user value" has_line "$p/prefs.js" 'user_pref("mod.cleanedurlbarext.panel.blur", "3px");'
    check "a disabled mod gets no defaults" no_line "$p/prefs.js" 'mod.cleanedurlbarext.panel.radius'

    # update: once enabled again, a stylesheet that does not have the current look
    # (what Zen 1.24.3b+ keeps after an install by an older version) is rebuilt,
    # and missing defaults are written.
    python3 - "$p/zen-themes.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1])); d["zen-cleaned-url-bar-extended"]["enabled"] = True
json.dump(d, open(sys.argv[1], "w"))
EOF
    : >"$p/chrome/zen-themes.css"
    run update.sh
    check "update repairs a stale stylesheet" out_has "Updated the files" && css_mods "$p" Other "Cleaned URL Bar Extended" && css_has_mod "$p"
    check "update writes a missing default" has_line "$p/prefs.js" 'user_pref("mod.cleanedurlbarext.panel.radius", "15px");'
    check "update keeps the user value over the default" has_line "$p/prefs.js" 'user_pref("mod.cleanedurlbarext.panel.blur", "3px");'
    run update.sh
    check "update is then up to date" out_has "already up to date"

    # update: changed files with the same version are refreshed too.
    echo '{}' >"$m/preferences.json"
    run update.sh
    check "same-version file change is refreshed" cmp -s "$ROOT/preferences.json" "$m/preferences.json"
    check "same-version refresh is reported" out_has "Updated the files"

    # uninstall keeps browser prefs unless --reset-prefs.
    echo 'user_pref("browser.urlbar.maxRichResults", 5);' >>"$p/prefs.js"
    run uninstall.sh
    check "uninstall without terminal needs -y" [ $? -ne 0 ]
    check "uninstall without -y changes nothing" [ -d "$p/chrome/zen-themes/zen-cleaned-url-bar-extended" ]
    check "backups are kept until uninstall" [ -f "$p/prefs.js.cleanedurlbarext.bak" ] && [ -f "$p/zen-themes.json.cleanedurlbarext.bak" ]
    run uninstall.sh -y
    check "uninstall succeeds" [ $? -eq 0 ]
    check "uninstall removes the backups" [ ! -e "$p/prefs.js.cleanedurlbarext.bak" ] && [ ! -e "$p/zen-themes.json.cleanedurlbarext.bak" ]
    check "mod folder removed" [ ! -e "$p/chrome/zen-themes/zen-cleaned-url-bar-extended" ]
    check "entry removed" [ "$(json_eval "$p/zen-themes.json" '"zen-cleaned-url-bar-extended" in d')" = False ]
    check "other mod still there" [ "$(json_eval "$p/zen-themes.json" '"other-mod" in d')" = True ]
    check "uninstall rebuilds the stylesheet without the mod" css_mods "$p" Other
    check "mod prefs removed" no_line "$p/prefs.js" 'mod.cleanedurlbarext.'
    check "browser pref kept" has_line "$p/prefs.js" 'user_pref("browser.urlbar.maxRichResults", 5);'
    run uninstall.sh -y --reset-prefs
    check "reset-prefs succeeds when not installed" [ $? -eq 0 ]
    check "reset-prefs removes browser urlbar prefs" no_line "$p/prefs.js" 'browser.urlbar.maxRichResults'
    check "reset-prefs removes suggest.searches" no_line "$p/prefs.js" 'browser.urlbar.suggest.searches'
    check "reset-prefs lists what it reset" out_has "browser.urlbar.maxRichResults"
    check "reset-prefs leaves no backup" [ ! -e "$p/prefs.js.cleanedurlbarext.bak" ]

    # A stylesheet that still has the mod (Zen 1.24.3b+ never rebuilt it) is cleaned up.
    printf '/* Name: Cleaned URL Bar Extended */\n' >>"$p/chrome/zen-themes.css"
    run uninstall.sh -y
    check "leftover stylesheet part removed" css_mods "$p" Other

    # Leftover backups (configure.sh works without the mod) go with uninstall too.
    echo 'x' >"$p/prefs.js.cleanedurlbarext.bak"
    cp "$p/prefs.js" "$T/prefs-before"
    run uninstall.sh -y
    check "uninstall without the mod removes leftover backups" [ ! -e "$p/prefs.js.cleanedurlbarext.bak" ]
    check "leftover backups are reported" out_has "removed its leftover backups"
    check "removing leftovers leaves prefs.js alone" cmp -s "$T/prefs-before" "$p/prefs.js"
    run uninstall.sh -y
    check "nothing left: nothing to do" out_has "nothing to do"
    run update.sh
    check "update refuses when not installed" [ $? -ne 0 ]
    check "update explains" out_has "not installed"
}

test_xdg_flatpak_and_ambiguity() {
    new_home
    local xdg="$HOME_DIR/.config/zen" flat="$HOME_DIR/.var/app/app.zen_browser.zen/.zen"
    make_profile "$xdg" "Profiles/x1.Default (release)"
    printf '[Profile0]\nName=Default (release)\nIsRelative=1\nPath=Profiles/x1.Default (release)\nDefault=1\n' >"$xdg/profiles.ini"
    printf '[AAAA]\nDefault=Profiles/x1.Default (release)\nLocked=1\n' >"$xdg/installs.ini"
    run install.sh --no-configure
    check "XDG root found" [ -f "$xdg/Profiles/x1.Default (release)/chrome/zen-themes/zen-cleaned-url-bar-extended/chrome.css" ]

    make_profile "$flat" "Profiles/f1.Default (release)"
    printf '[Profile0]\nName=Flatpak\nIsRelative=1\nPath=Profiles/f1.Default (release)\n\n[InstallBBBB]\nDefault=Profiles/f1.Default (release)\n' >"$flat/profiles.ini"
    run install.sh --no-configure
    check "two default profiles without a terminal fail" [ $? -ne 0 ]
    check "ambiguity lists both" out_has "$flat/Profiles/f1.Default (release)"
    check "ambiguity suggests -p" out_has "-p <folder>"

    run_tty $'2\nn\n' install.sh
    check "interactive choice works" [ -f "$flat/Profiles/f1.Default (release)/chrome/zen-themes/zen-cleaned-url-bar-extended/chrome.css" ]

    run install.sh --no-configure -p "$flat"
    check "-p with a Zen root folder selects inside it" [ $? -eq 0 ]
    run install.sh --no-configure -p "$HOME_DIR"
    check "-p with an unrelated folder fails" [ $? -ne 0 ]
    check "-p error mentions about:support" out_has "about:support"
    run install.sh --no-configure -p "$HOME_DIR/does-not-exist"
    check "-p with a missing folder fails" [ $? -ne 0 ]
}

test_absolute_profile_and_fresh_files() {
    new_home
    local zen="$HOME_DIR/.zen" abs="$T/elsewhere/My Profile"
    mkdir -p "$zen" "$T/elsewhere"
    mkdir -p "$abs"
    echo '{}' >"$abs/times.json"
    printf '[Profile0]\nName=Abs\nIsRelative=0\nPath=%s\nDefault=1\n' "$abs" >"$zen/profiles.ini"
    run install.sh --no-configure
    check "absolute profile path works" [ $? -eq 0 ]
    check "zen-themes.json created when missing" [ "$(json_eval "$abs/zen-themes.json" 'list(d)')" = "['zen-cleaned-url-bar-extended']" ]
    # A second profiles.ini listing the same profile must not make it ambiguous.
    mkdir -p "$HOME_DIR/.config/zen"
    printf '[Profile0]\nName=Same\nIsRelative=0\nPath=%s\nDefault=1\n' "$abs" >"$HOME_DIR/.config/zen/profiles.ini"
    run install.sh --no-configure
    check "same profile listed twice is not ambiguous" [ $? -eq 0 ]
}

test_macos_layout() {
    new_home
    local mac="$HOME_DIR/Library/Application Support/zen"
    make_profile "$mac" "Profiles/m1.Default (release)"
    printf '[Profile0]\nName=Default (release)\nIsRelative=1\nPath=Profiles/m1.Default (release)\n\n[Install1234]\nDefault=Profiles/m1.Default (release)\n' >"$mac/profiles.ini"
    printf '#!/bin/sh\necho Darwin\n' >"$SHIM/uname"
    chmod +x "$SHIM/uname"
    : >"$mac/Profiles/m1.Default (release)/.parentlock"
    run install.sh --no-configure
    check "macOS path with spaces works" [ -f "$mac/Profiles/m1.Default (release)/chrome/zen-themes/zen-cleaned-url-bar-extended/chrome.css" ]
    rm -f "$SHIM/uname"
}

test_invalid_themes_json() {
    new_home
    local zen="$HOME_DIR/.zen" p
    make_profile "$zen" "Profiles/a.b"
    printf '[Profile0]\nName=A\nIsRelative=1\nPath=Profiles/a.b\nDefault=1\n' >"$zen/profiles.ini"
    p="$zen/Profiles/a.b"
    echo '{"broken": ' >"$p/zen-themes.json"
    cp "$p/prefs.js" "$T/prefs-before"
    run install.sh --no-configure
    check "invalid zen-themes.json stops the install" [ $? -ne 0 ]
    check "error names the file" out_has "zen-themes.json is not valid JSON"
    check "broken file left as it was" [ "$(cat "$p/zen-themes.json")" = '{"broken": ' ]
    check "prefs.js untouched on failure" cmp -s "$T/prefs-before" "$p/prefs.js"
    check "failed install leaves no mod folder" [ ! -e "$p/chrome/zen-themes/zen-cleaned-url-bar-extended" ]

    # The same on update: the installed files must stay as they were.
    echo '{}' >"$p/zen-themes.json"
    run install.sh --no-configure
    echo '/* old */' >>"$p/chrome/zen-themes/zen-cleaned-url-bar-extended/chrome.css"
    cp "$p/chrome/zen-themes/zen-cleaned-url-bar-extended/chrome.css" "$T/css-before"
    echo '{"broken": ' >"$p/zen-themes.json"
    run update.sh
    check "invalid zen-themes.json stops the update" [ $? -ne 0 ]
    check "failed update leaves the installed files alone" cmp -s "$T/css-before" "$p/chrome/zen-themes/zen-cleaned-url-bar-extended/chrome.css"
    check "failed update leaves the stylesheet alone" css_mods "$p" "Cleaned URL Bar Extended"

    # uninstall still removes the mod, but leaves the file and the stylesheet:
    # rebuilding from a broken list would drop the user's other mods.
    cp "$p/chrome/zen-themes.css" "$T/stylesheet-before"
    run uninstall.sh -y
    check "uninstall works with a broken zen-themes.json" [ $? -eq 0 ] && [ ! -e "$p/chrome/zen-themes/zen-cleaned-url-bar-extended" ]
    check "and warns that it left it alone" out_has "zen-themes.json is not valid JSON, so it and Zen's mod stylesheet were left"
    check "stylesheet kept" cmp -s "$T/stylesheet-before" "$p/chrome/zen-themes.css"
}

# How the stylesheet treats mods Zen would skip, and Zen's "all mods off" switch.
test_mods_stylesheet() {
    new_home
    local zen="$HOME_DIR/.zen" p
    make_profile "$zen" "Profiles/s.s"
    printf '[Profile0]\nName=S\nIsRelative=1\nPath=Profiles/s.s\nDefault=1\n' >"$zen/profiles.ini"
    p="$zen/Profiles/s.s"
    # A mod whose files are missing, and one whose id would point outside its folder.
    echo '{"gone":{"id":"gone","name":"Gone"},"sneaky":{"id":"../x","name":"Sneaky"}}' >"$p/zen-themes.json"
    run install.sh --no-configure
    check "install works with broken mods in the list" [ $? -eq 0 ]
    check "a mod without chrome.css is left out with a warning" out_has 'The mod "gone"' && out_has 'The mod "sneaky"'
    check "the rest of the stylesheet is built" css_mods "$p" "Cleaned URL Bar Extended" && css_has_mod "$p"

    # With every mod turned off in Zen, Zen builds an empty stylesheet.
    echo '{}' >"$p/zen-themes.json"
    echo 'user_pref("zen.themes.disable-all", true);' >>"$p/prefs.js"
    run install.sh --no-configure
    check "all mods off: empty stylesheet" css_mods "$p"
    run update.sh
    check "all mods off: update has nothing to repair" out_has "already up to date"
}

# A newer release of the project: Zen renamed a preference and a question was added.
# The catalogue revision of this project (the highest "since").
REV=$(grep -v '^#' "$ROOT/lib/catalogue.txt" | awk -F'|' 'NF == 8 && $8 > m { m = $8 } END { print m }')

make_newer_project() {
    NEWER="$T/newer-project"
    rm -rf "$NEWER"
    cp -R "$ROOT" "$NEWER"
    python3 - "$NEWER/lib/catalogue.txt" "$((REV + 1))" <<'EOF'
import sys
p = sys.argv[1]; lines = open(p).read().split("\n")
out = []
for l in lines:
    if l.startswith("@section|Opening"):
        out.append("@renamed|browser.urlbar.oldTrimWww|browser.urlbar.trimWww")
    out.append(l)
    if l.startswith("bool|browser.urlbar.suggest.bookmark|"):
        out.append("bool|browser.urlbar.suggest.newthing|true||Suggest the new thing?|||" + sys.argv[2])
open(p, "w").write("\n".join(out))
EOF
}

test_update_behaviour() {
    new_home
    local zen="$HOME_DIR/.zen" p fakezen pid
    make_profile "$zen" "Profiles/u.u"
    printf '[Profile0]\nName=U\nIsRelative=1\nPath=Profiles/u.u\nDefault=1\n' >"$zen/profiles.ini"
    p="$zen/Profiles/u.u"
    run install.sh --no-configure
    make_newer_project

    # Without a terminal: renames are moved, new questions only announced.
    echo 'user_pref("browser.urlbar.oldTrimWww", true);' >>"$p/prefs.js"
    PROJ=$NEWER run configure.sh --list
    check "--list shows a value saved under the old name" grep -q 'browser.urlbar.trimWww  *on$' "$T/out"
    PROJ=$NEWER run update.sh
    check "update with a rename succeeds" [ $? -eq 0 ]
    check "renamed value moved to the new name" has_line "$p/prefs.js" 'user_pref("browser.urlbar.trimWww", true);'
    check "old name removed" no_line "$p/prefs.js" 'oldTrimWww'
    check "rename reported" out_has "browser.urlbar.oldTrimWww -> browser.urlbar.trimWww"
    check "new question announced" out_has "1 new URL bar behaviour question(s)"
    check "new question listed" out_has "Suggest the new thing?"
    check "without a terminal it points to configure.sh" out_has "run configure.sh"
    check "unanswered questions are not marked seen" has_line "$p/prefs.js" "user_pref(\"mod.cleanedurlbarext.questions-seen\", $REV);"

    # A value already saved under the new name wins over the old one.
    echo 'user_pref("browser.urlbar.oldTrimWww", false);' >>"$p/prefs.js"
    PROJ=$NEWER run update.sh
    check "new name keeps its own value" has_line "$p/prefs.js" 'user_pref("browser.urlbar.trimWww", true);'
    check "old name dropped anyway" no_line "$p/prefs.js" 'oldTrimWww'

    # Only new questions, Zen running, no terminal: nothing to write, so it works.
    fakezen="$T/bin/zen"
    mkdir -p "$T/bin"
    cp "$(command -v sleep)" "$fakezen"
    "$fakezen" 30 &
    pid=$!
    ln -sf "127.0.0.1:+$pid" "$p/lock"
    cp "$p/prefs.js" "$T/prefs-before"
    PROJ=$NEWER run update.sh
    check "only-new-questions update works while Zen runs" [ $? -eq 0 ]
    check "and writes nothing" cmp -s "$T/prefs-before" "$p/prefs.js"
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    rm -f "$p/lock"

    # Declining keeps them for the next update.
    PROJ=$NEWER run_tty $'n\n' update.sh
    check "declined questions are offered again later" out_has "offered again at the next update"
    check "declining does not mark them seen" has_line "$p/prefs.js" "user_pref(\"mod.cleanedurlbarext.questions-seen\", $REV);"

    # Answering: only the new question is asked, then saved and marked seen.
    PROJ=$NEWER run_tty $'y\nn\ny\n' update.sh
    check "only the new question is asked" [ "$(grep -c 'Currently:' "$T/out")" -eq 1 ]
    check "new answer saved" has_line "$p/prefs.js" 'user_pref("browser.urlbar.suggest.newthing", false);'
    check "questions marked seen" has_line "$p/prefs.js" "user_pref(\"mod.cleanedurlbarext.questions-seen\", $((REV + 1)));"
    PROJ=$NEWER run update.sh
    check "afterwards everything is up to date" out_has "already up to date"

    # configure.sh also marks questions seen and moves renamed values.
    sed -i '/questions-seen/d' "$p/prefs.js"
    echo 'user_pref("browser.urlbar.oldTrimWww", true);' >>"$p/prefs.js"
    sed -i '/browser.urlbar.trimWww/d' "$p/prefs.js"
    PROJ=$NEWER run_tty $'1\nq\n' configure.sh
    check "configure marks questions seen" has_line "$p/prefs.js" "user_pref(\"mod.cleanedurlbarext.questions-seen\", $((REV + 1)));"
    check "configure moves renamed values" has_line "$p/prefs.js" 'user_pref("browser.urlbar.trimWww", true);'

    # uninstall --reset-prefs resets old names too; leftovers go without the mod.
    echo 'user_pref("browser.urlbar.oldTrimWww", true);' >>"$p/prefs.js"
    PROJ=$NEWER run uninstall.sh -y --reset-prefs
    check "reset covers old names" no_line "$p/prefs.js" 'oldTrimWww'
    check "reset lists the old name" out_has "browser.urlbar.oldTrimWww"
    echo "user_pref(\"mod.cleanedurlbarext.questions-seen\", $((REV + 1)));" >>"$p/prefs.js"
    PROJ=$NEWER run uninstall.sh -y
    check "leftover mod settings removed without the mod" no_line "$p/prefs.js" 'mod.cleanedurlbarext.'
    check "leftover removal reported" out_has "Removed the settings"
}

test_backup_removal_failure() {
    new_home
    local zen="$HOME_DIR/.zen" p
    make_profile "$zen" "Profiles/b.b"
    printf '[Profile0]\nName=B\nIsRelative=1\nPath=Profiles/b.b\nDefault=1\n' >"$zen/profiles.ini"
    p="$zen/Profiles/b.b"
    run install.sh --no-configure
    # An rm that cannot delete the backups (the tests run as root, so permissions cannot do it).
    printf '#!/bin/sh\nfor a in "$@"; do case "$a" in *.bak) echo "rm: cannot remove $a" >&2; exit 1 ;; esac; done\nexec %s "$@"\n' "$(command -v rm)" >"$SHIM/rm"
    chmod +x "$SHIM/rm"
    run uninstall.sh -y
    check "uninstall reports a backup it cannot remove" [ $? -ne 0 ]
    check "the error names the backup" out_has "Cannot remove $p/prefs.js.cleanedurlbarext.bak"
    run uninstall.sh -y
    check "leftover backup that cannot be removed is an error" [ $? -ne 0 ]
    check "not reported as nothing to do" out_lacks "nothing to do"
    rm -f "$SHIM/rm"
    run uninstall.sh -y
    check "leftover backups removed once possible" [ ! -e "$p/prefs.js.cleanedurlbarext.bak" ]
}

test_zen_running() {
    new_home
    local zen="$HOME_DIR/.zen" p fakezen pid
    make_profile "$zen" "Profiles/r.r"
    printf '[Profile0]\nName=R\nIsRelative=1\nPath=Profiles/r.r\nDefault=1\n' >"$zen/profiles.ini"
    p="$zen/Profiles/r.r"
    # A process called "zen" holding the profile lock.
    fakezen="$T/bin/zen"
    mkdir -p "$T/bin"
    cp "$(command -v sleep)" "$fakezen"
    "$fakezen" 30 &
    pid=$!
    ln -s "127.0.0.1:+$pid" "$p/lock"
    cp "$p/prefs.js" "$T/prefs-before"
    run install.sh --no-configure
    check "running Zen stops a non-interactive install" [ $? -ne 0 ]
    check "message says Zen is running" out_has "Zen is running"
    check "nothing changed while Zen runs" cmp -s "$T/prefs-before" "$p/prefs.js"
    check "no mod folder while Zen runs" [ ! -e "$p/chrome" ]
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    run install.sh --no-configure
    check "stale lock (no Zen process) does not block" [ $? -eq 0 ]

    "$fakezen" 30 &
    pid=$!
    ln -sf "127.0.0.1:+$pid" "$p/lock"
    run update.sh
    check "up-to-date update works while Zen runs" [ $? -eq 0 ]
    echo '/* old */' >>"$p/chrome/zen-themes/zen-cleaned-url-bar-extended/chrome.css"
    run update.sh
    check "a real update waits for Zen to be closed" [ $? -ne 0 ]
    check "update explains Zen is running" out_has "Zen is running"
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
}

test_configure() {
    new_home
    local zen="$HOME_DIR/.zen" p answers
    make_profile "$zen" "Profiles/c.c" 'user_pref("browser.urlbar.trimWww", true);' 'user_pref("zen.urlbar.behavior", "float");'
    printf '[Profile0]\nName=C\nIsRelative=1\nPath=Profiles/c.c\nDefault=1\n' >"$zen/profiles.ini"
    p="$zen/Profiles/c.c"

    run configure.sh --list
    check "--list works without a terminal" [ $? -eq 0 ]
    check "--list shows the choice label" out_has "Always float in the centre"
    check "--list marks defaults" out_has "(Zen default)"

    # Sections 1 and 4.
    answers=$'1 4\n'
    # Section 1: behaviour -> 1 (normal); replace-newtab -> n, so wait-to-clear is
    # skipped; open-on-startup keep; openintab -> y; the 4 remaining keep.
    answers+=$'1\nn\n\ny\n\n\n\n\n'
    # Section 4: history -> n; bookmark -> d; 18 x keep; maxRichResults -> 007.
    answers+=$'n\nd\n'
    answers+=$'\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n'
    answers+=$'007\n'
    # Save.
    answers+=$'y\n'
    run_tty "$answers" configure.sh
    check "configure succeeds" grep -q "Saved" "$T/out"
    check "choice saved as string" has_line "$p/prefs.js" 'user_pref("zen.urlbar.behavior", "normal");'
    check "bool saved" has_line "$p/prefs.js" 'user_pref("zen.urlbar.replace-newtab", false);'
    check "dependent question skipped" out_has "Skipped"
    check "openintab saved" has_line "$p/prefs.js" 'user_pref("browser.urlbar.openintab", true);'
    check "history off saved" has_line "$p/prefs.js" 'user_pref("browser.urlbar.suggest.history", false);'
    check "int saved without leading zeros" has_line "$p/prefs.js" 'user_pref("browser.urlbar.maxRichResults", 7);'
    check "keep leaves other values" has_line "$p/prefs.js" 'user_pref("browser.urlbar.trimWww", true);'
    check "unanswered section untouched" has_line "$p/prefs.js" 'user_pref("browser.urlbar.suggest.searches", false);'
    check "summary printed" out_has "zen.urlbar.behavior: Always float in the centre -> Expand in place, never float"
    check "configure keeps a backup of prefs.js" grep -q 'zen.urlbar.behavior", "float"' "$p/prefs.js.cleanedurlbarext.bak"

    # Answering the default value removes the user value; q stops early; "d" resets.
    run_tty $'2\n\n\n\nd\nq\ny\n' configure.sh
    check "d resets to Zen default" no_line "$p/prefs.js" 'browser.urlbar.trimWww'
    check "q finishes and saves" grep -q "Saved" "$T/out"

    run_tty $'1\n2\nq\ny\n' configure.sh
    check "picking Zen's default value means no user value" no_line "$p/prefs.js" 'zen.urlbar.behavior'

    run_tty $'3\nq\n' configure.sh
    check "no answers -> nothing to change" out_has "Nothing to change"

    run_tty $'1\n3\nq\nn\n' configure.sh
    check "declining the summary saves nothing" out_has "Nothing was saved"
    check "declined change not written" no_line "$p/prefs.js" 'zen.urlbar.behavior'

    run_tty $'9\nx\n1\nbogus\n\nq\n' configure.sh
    check "bad section and bad answer are re-asked" [ "$(grep -c 'Please enter numbers from the list' "$T/out")" -ge 2 ] && out_has "not a valid answer"

    # user.js overriding a changed pref is reported.
    echo 'user_pref("zen.urlbar.behavior", "float");' >"$p/user.js"
    run_tty $'1\n1\nq\ny\n' configure.sh
    check "user.js override warned" out_has "user.js sets these preferences again"

    # install --configure goes straight into the questions.
    run_tty $'q\n' install.sh --configure
    check "install --configure asks the questions" out_has "Which parts?"
    check "install --configure does not ask whether to configure" out_lacks "Configure the URL bar behaviour now?"

    # Without a flag install asks; yes runs the questions right away.
    run_tty $'y\n1\n3\nq\ny\n' install.sh
    check "install asks whether to configure" out_has "Configure the URL bar behaviour now?"
    check "answering yes configures right away" has_line "$p/prefs.js" 'user_pref("zen.urlbar.behavior", "float");'
    run_tty $'n\n' install.sh
    check "answering no skips the questions" out_lacks "Which parts?"
    run_tty '' install.sh --no-configure
    check "--no-configure neither asks nor configures" out_lacks "Configure the URL bar"
}

# A default Zen changed (zen.theme.acrylic-urlbar: off before 1.24.2b, on from it)
# follows the Zen version that last opened the profile.
test_version_dependent_default() {
    new_home
    local zen="$HOME_DIR/.zen" p acrylic=zen.theme.acrylic-urlbar
    # Section 3 ("Buttons and icons"): Enter (keep) for each question before the acrylic one.
    local skip5=$'3\n' k n
    n=$(awk -F'|' '/^@section/ { s++; next } /^#/ || NF != 8 { next }
        s == 3 && $2 == "zen.theme.acrylic-urlbar" { print c + 0; exit } s == 3 { c++ }' "$ROOT/lib/catalogue.txt")
    for ((k = 0; k < n; k++)); do skip5="$skip5"$'\n'; done
    make_profile "$zen" "Profiles/v.v"
    printf '[Profile0]\nName=V\nIsRelative=1\nPath=Profiles/v.v\nDefault=1\n' >"$zen/profiles.ini"
    p="$zen/Profiles/v.v"
    zen_version() { printf '[Compatibility]\nLastVersion=%s_20261111122308/20261111122308\n' "$1" >"$p/compatibility.ini"; }
    listed() { grep -qE "^  $acrylic +$1\$" "$T/out"; }

    (
        ROOT_DIR=$ROOT
        # shellcheck source=../lib/common.sh
        . "$ROOT/lib/common.sh"
        version_at_least 1.24.2b 1.24.2b && version_at_least 1.24.10b 1.24.2b &&
            version_at_least 1.25t 1.24.2b && version_at_least 2 1.99.9 && version_at_least 1.24 1.24.0 &&
            version_at_least 1.08 1.8 && ! version_at_least 1.24.1b 1.24.2b && ! version_at_least 1.9 1.24.2b &&
            ! version_at_least "" 1.24.2b &&
            [ "$(catalogue_default 'false;1.24.2b=true' 1.24.1b)" = false ] &&
            [ "$(catalogue_default 'false;1.24.2b=true' 1.24.2b)" = true ] &&
            [ "$(catalogue_default 'false;1.24.2b=true' '')" = true ] &&
            [ "$(catalogue_default 'a;1.2=b;1.5=c' 1.1)" = a ] &&
            [ "$(catalogue_default 'a;1.2=b;1.5=c' 1.3)" = b ] &&
            [ "$(catalogue_default 'a;1.2=b;1.5=c' 1.5.1)" = c ]
    )
    check "version comparison and per-version defaults" [ $? -eq 0 ]

    # Zen 1.24.1b: off is the default, so "no" saves nothing and "yes" is saved.
    zen_version 1.24.1b
    run configure.sh --list
    check "1.24.1b: acrylic default shown as off" listed 'off \(Zen default\)'
    run_tty "${skip5}n"$'\ny\n' configure.sh
    check "1.24.1b: answering off (the default) saves nothing" out_has "Nothing to change"
    run_tty "${skip5}y"$'\ny\n' configure.sh
    check "1.24.1b: answering on is saved" has_line "$p/prefs.js" "user_pref(\"$acrylic\", true);"

    # Zen 1.24.2b: on is the default now.
    zen_version 1.24.2b
    run_tty "${skip5}y"$'\ny\n' configure.sh
    check "1.24.2b: answering on (the new default) removes the user value" no_line "$p/prefs.js" "$acrylic"
    run configure.sh --list
    check "1.24.2b: acrylic default shown as on" listed 'on \(Zen default\)'
    run_tty "${skip5}n"$'\ny\n' configure.sh
    check "1.24.2b: answering off is saved" has_line "$p/prefs.js" "user_pref(\"$acrylic\", false);"

    # Twilight 1.25t counts as newer; an unknown version uses the newest default.
    zen_version 1.25t
    run_tty "${skip5}d"$'\ny\n' configure.sh
    run configure.sh --list
    check "twilight 1.25t: acrylic default shown as on" listed 'on \(Zen default\)'
    rm -f "$p/compatibility.ini"
    run configure.sh --list
    check "unknown version: newest default shown" listed 'on \(Zen default\)'
}

# Top sites (unlocked in Zen 1.25.1b): turning them off skips the questions
# about the pinned and sponsored shortcuts among them.
test_topsites_question() {
    new_home
    local zen="$HOME_DIR/.zen" p answers=$'4\n' k n
    # Section 4 ("Suggestions"): Enter (keep) for each question before the top sites one.
    n=$(awk -F'|' '/^@section/ { s++; next } /^#/ || NF != 8 { next }
        s == 4 && $2 == "browser.urlbar.suggest.topsites" { print c + 0; exit } s == 4 { c++ }' "$ROOT/lib/catalogue.txt")
    for ((k = 0; k < n; k++)); do answers="$answers"$'\n'; done
    make_profile "$zen" "Profiles/t.t"
    printf '[Profile0]\nName=T\nIsRelative=1\nPath=Profiles/t.t\nDefault=1\n' >"$zen/profiles.ini"
    p="$zen/Profiles/t.t"

    run_tty "${answers}n"$'\nq\ny\n' configure.sh
    check "top sites question asked" out_has "When the URL bar is empty, show your top sites?"
    check "top sites off saved" has_line "$p/prefs.js" 'user_pref("browser.urlbar.suggest.topsites", false);'
    check "pinned shortcuts skipped with top sites off" out_has 'Skipped "When the URL bar is empty, include your pinned shortcuts?"'
    check "sponsored shortcuts skipped with top sites off" out_has 'Skipped "When the URL bar is empty, include sponsored shortcuts?"'

    run_tty "${answers}y"$'\nq\ny\n' configure.sh
    check "top sites on (Zen's default) removes the user value" no_line "$p/prefs.js" 'browser.urlbar.suggest.topsites'
    check "pinned shortcuts asked with top sites on" out_lacks 'Skipped "When the URL bar is empty, include your pinned shortcuts?"'
}

# Zen 1.25b moved the mod settings behind Settings > Mods (its own settings
# window); older versions have Settings > Zen Mods. The scripts name the right one.
test_mods_settings_path() {
    new_home
    local zen="$HOME_DIR/.zen" p
    make_profile "$zen" "Profiles/s.s"
    printf '[Profile0]\nName=S\nIsRelative=1\nPath=Profiles/s.s\nDefault=1\n' >"$zen/profiles.ini"
    p="$zen/Profiles/s.s"
    settings_version() { printf '[Compatibility]\nLastVersion=%s_20261129013403/20261129013403\n' "$1" >"$p/compatibility.ini"; }

    settings_version 1.24.3b
    run install.sh --no-configure
    check "1.24.3b: install names Settings > Zen Mods" out_has "Settings > Zen Mods > Cleaned URL Bar Extended."
    run_tty $'1\nq\n' configure.sh
    check "1.24.3b: configure names Settings > Zen Mods" out_has "changed later in Settings > Zen Mods > Cleaned URL Bar Extended;"

    settings_version 1.25b
    run install.sh --no-configure
    check "1.25b: install names Settings > Mods" out_has "Settings > Mods > Cleaned URL Bar Extended."
    run_tty $'1\nq\n' configure.sh
    check "1.25b: configure names Settings > Mods" out_has "changed later in Settings > Mods > Cleaned URL Bar Extended;"

    rm -f "$p/compatibility.ini"
    run install.sh --no-configure
    check "unknown version: install names the newest path" out_has "Settings > Mods > Cleaned URL Bar Extended."
}

test_nothing_left_behind() {
    local left
    left=$(ls -A "$T/tmp")
    check "no temporary files left by any script run" [ -z "$left" ]
    [ -z "$left" ] || printf '    left: %s\n' "$left"
}

test_pref_string_escaping() {
    (
        ROOT_DIR=$ROOT
        # shellcheck source=../lib/common.sh
        . "$ROOT/lib/common.sh"
        PREFS_JS="$T/escape-prefs.js"
        USER_JS=/dev/null
        : >"$PREFS_JS"
        pref_set "a.b" "$(pref_string 'say "hi" \ there')"
        prefs_apply
        raw=$(pref_get "$PREFS_JS" a.b)
        [ "$raw" = '"say \"hi\" \\ there"' ] && [ "$(pref_display "$raw")" = 'say "hi" \ there' ]
    )
    check "prefs.js string escaping round trip" [ $? -eq 0 ]
}

# ----------------------------------------------------------------- main ----

for t in test_bootstrap_blocks_identical test_install_legacy_root test_xdg_flatpak_and_ambiguity \
    test_absolute_profile_and_fresh_files test_macos_layout test_invalid_themes_json test_mods_stylesheet test_zen_running \
    test_configure test_version_dependent_default test_pref_string_escaping test_backup_removal_failure \
    test_update_behaviour test_mods_settings_path test_topsites_question test_nothing_left_behind; do
    $t
done

printf '%s: %d passed, %d failed (bash: %s, awk: %s)\n' "$(basename "$0")" "$PASS" "$FAIL" \
    "$("$TEST_BASH" -c 'echo $BASH_VERSION')" "${TEST_AWK:-default}"
[ "$FAIL" -eq 0 ]
