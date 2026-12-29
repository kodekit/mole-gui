#!/bin/bash
# Clicks through every feature of the built app against the real Mole CLI and takes screenshots.
#
# DESTRUCTIVE: really cleans, purges, uninstalls and removes Mole, and changes sudo settings.
# Only for disposable CI machines, after scripts/build-app.sh.
# Usage: CI=true scripts/ui-test.sh <output folder> <system|files>
set -uo pipefail
cd "$(dirname "$0")/.."

if [[ "${CI:-}" != "true" ]]; then
    echo "Refusing to run outside CI: this test deletes files for real." >&2
    exit 2
fi

OUT="${1:?output folder}"
GROUP="${2:?system or files}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
APP="$PWD/build/Mole GUI.app"
DRIVER="$PWD/build/UIDriver"
RESULTS="$OUT/results.txt"
: > "$RESULTS"
FAILED=0
SHOT=0

ui() { "$DRIVER" "$@"; }
shot() { SHOT=$((SHOT + 1)); sleep "${2:-0.6}"
    local file; file="$OUT/$(printf %02d $SHOT)-$1.png"
    # The window server sometimes refuses a capture right after a redraw.
    ui shot "$file" 2> /dev/null || { sleep 1; ui shot "$file"; }
}
go() { ui click "sidebar.$1" && ui wait page.title; }
finish() { ui wait session.done "${1:-300}"; }
succeeded() { finish "${1:-300}" && [[ "$(ui text session.result)" != *"stopped with status"* ]]; }
# Previews ask the same questions as the real run. Accepts them until the command ends.
confirm_all() {
    for _ in {1..90}; do
        ui wait session.done 1 2> /dev/null && return
        ui click menu.confirm 1 2> /dev/null || ui click prompt.confirm 1 2> /dev/null || true
    done
    return 1
}
done_() { ui click session.done && ui gone session.done; }
row() { ui tree | awk -F'\t' -v want="$1" '$1 ~ /^menu\.row\./ && index($3, want) { print $1; exit }'; }

# check <name> <function>: a failed step fails the check, not the whole run.
check() {
    local name="$1" log start=$SECONDS
    # Not inside `if`: bash ignores `set -e` there.
    log="$(set -e; "$2" 2>&1)"
    if [[ $? -eq 0 ]]; then
        echo "PASS  $name ($((SECONDS - start))s)" | tee -a "$RESULTS"
    else
        echo "FAIL  $name ($((SECONDS - start))s): $log" | tee -a "$RESULTS"
        FAILED=1
        sample MoleGUI 2 -mayDie -file "$OUT/failed-$2-sample.txt" > /dev/null 2>&1
        ui tree > "$OUT/failed-$2.txt" 2>&1
        echo "::group::Screen and main thread when \"$name\" failed"
        head -60 "$OUT/failed-$2.txt"
        grep -A 70 "Call graph" "$OUT/failed-$2-sample.txt" | cut -c1-200
        echo "::endgroup::"
        ui shot "$OUT/failed-$2.png"
        restart_app
    fi
    # Subshells cannot advance the counter.
    SHOT=$(find "$OUT" -name '[0-9][0-9]-*.png' | wc -l | tr -d ' ')
}
restart_app() {
    pkill -x MoleGUI; pkill -f analyze-go; sleep 1
    open "$APP"
    for _ in {1..40}; do ui wait page.title 1 2> /dev/null && return; sleep 0.5; done
}

# --- Fixtures ---------------------------------------------------------------

make_fixtures() {
    mkdir -p "$HOME/Library/Caches/com.example.moletest" "$HOME/Projects/old-app/node_modules/pkg" "$HOME/Downloads"
    dd if=/dev/zero of="$HOME/Library/Caches/com.example.moletest/blob" bs=1m count=20 2> /dev/null
    # Mole keeps node_modules it cannot restore: a lock file and npm's install record are needed.
    echo '{}' | tee "$HOME/Projects/old-app/package.json" "$HOME/Projects/old-app/package-lock.json" \
        "$HOME/Projects/old-app/node_modules/.package-lock.json" > /dev/null
    dd if=/dev/zero of="$HOME/Projects/old-app/node_modules/pkg/blob" bs=1m count=30 2> /dev/null
    find "$HOME/Projects/old-app" -exec touch -t 202501010000 {} +
    dd if=/dev/zero of="$HOME/Downloads/MoleTestInstaller.dmg" bs=1m count=12 2> /dev/null
    local app="/Applications/Mole Test Dummy.app"
    mkdir -p "$app/Contents/MacOS" "$HOME/Library/Application Support/com.example.moledummy"
    cp /bin/echo "$app/Contents/MacOS/dummy"
    plutil -create xml1 "$app/Contents/Info.plist"
    plutil -insert CFBundleIdentifier -string com.example.moledummy "$app/Contents/Info.plist"
    plutil -insert CFBundleName -string "Mole Test Dummy" "$app/Contents/Info.plist"
    plutil -insert CFBundleExecutable -string dummy "$app/Contents/Info.plist"
    plutil -insert CFBundlePackageType -string APPL "$app/Contents/Info.plist"
    echo data > "$HOME/Library/Application Support/com.example.moledummy/state"
}

# --- Checks -----------------------------------------------------------------

missing_cli() {
    ui expect page.title "Mole CLI not found" 30
    shot cli-missing
    ui click install.run
    finish 300
    shot cli-installed-session
    done_
    ui wait cli.version 60
    [[ -x "$(command -v mo)" ]]
}
overview() {
    go overview
    ui expect cli.version "$(mo --version | awk '/Mole version/ {print $3}')" 30
    ui click overview.scan; sleep 1; ui disabled overview.scan
    for _ in {1..300}; do ui disabled overview.scan 2> /dev/null || break; sleep 1; done
    shot overview 1
}
clean_preview() {
    go clean; ui click clean.preview; succeeded 300; shot clean-preview; done_
    [[ -s "$HOME/.config/mole/clean-list.txt" ]]
    [[ -d "$HOME/Library/Caches/com.example.moletest" ]]
    shot clean
}
clean_whitelist() {
    go clean; ui click clean.whitelist; ui wait menu.row.0 30
    local before after
    before="$(ui text menu.row.1)"
    ui click menu.row.1; sleep 1.5
    after="$(ui text menu.row.1)"
    [[ "$before" != "$after" ]]
    shot clean-whitelist
    ui click menu.confirm; succeeded 60; done_
    [[ -s "$HOME/.config/mole/whitelist" ]]
}
clean_real() {
    go clean; ui click clean.run; shot clean-confirm 1
    ui click "title:Clean Now"
    ui wait session.stop 10
    # Mole asks for administrator access only when sudo needs a password.
    succeeded 600; shot clean-result; done_
    [[ ! -e "$HOME/Library/Caches/com.example.moletest/blob" ]]
}
uninstall_app() {
    # Rows outside the visible part of a list do not exist for Accessibility, so search first.
    go uninstall; ui type uninstall.search "Mole Test"; ui wait "app.Mole Test Dummy" 300
    ui click "app.Mole Test Dummy"
    shot uninstall
    ui click uninstall.preview; ui wait session.stop 10
    confirm_all
    [[ -d "/Applications/Mole Test Dummy.app" ]]
    done_
    ui type uninstall.search "Mole Test"; ui wait "app.Mole Test Dummy" 300
    ui click uninstall.run 5 2> /dev/null || { ui click "app.Mole Test Dummy"; ui click uninstall.run; }
    ui wait prompt.confirm 90; shot uninstall-review
    ui click prompt.confirm; succeeded 180; shot uninstall-result; done_
    # The full list with every icon must not block the window.
    ui wait uninstall.search 5; ui gone "app.Mole Test Dummy" 10
    ui type uninstall.search ""; shot uninstall-list 4
    [[ ! -d "/Applications/Mole Test Dummy.app" ]]
    [[ ! -e "$HOME/Library/Application Support/com.example.moledummy" ]]
}
analyzer() {
    go analyzer; ui wait analyzer.total 240; shot analyzer
    ui click entry.Home 5; ui wait entry.Library 240; ui wait analyzer.total 240; shot analyzer-home
    ui click entry.Library; sleep 1; ui wait analyzer.total 240
    ui click analyzer.overview
    ui click analyzer.explorer; sleep 6; shot analyzer-explorer
    ui click session.stop; finish 20; done_
}
optimize_preview() { go optimize; shot optimize; ui click optimize.preview; succeeded 300; shot optimize-preview; done_; }
optimize_whitelist() { go optimize; ui click optimize.whitelist; ui wait menu.row.0 30; shot optimize-exclusions; ui click menu.cancel; finish 20; done_; }
optimize_real() { go optimize; ui click optimize.run; ui wait session.stop 10; succeeded 600; shot optimize-result; done_; }
app_icons() { go uninstall; ui wait uninstall.search; ui wait app.IDLE 200; shot app-icons-early 1; shot app-icons 25; }
status() { go status; ui wait status.health 40; shot status 5; }
purge() {
    go purge; shot purge
    ui click purge.preview; ui wait menu.row.0 180; confirm_all; shot purge-preview; done_
    [[ -d "$HOME/Projects/old-app/node_modules" ]]
    ui click purge.run; ui wait menu.row.0 180
    local target; target="$(row old-app)"
    [[ -n "$target" ]]
    # Old projects come preselected; make sure this one is.
    if [[ "$(ui text "$target")" == *"not selected"* ]]; then ui click "$target"; sleep 1.5; fi
    shot purge-choose
    ui click menu.confirm; ui wait prompt.confirm 30; shot purge-review
    ui click prompt.confirm; succeeded 180; shot purge-result; done_
    [[ ! -d "$HOME/Projects/old-app/node_modules" && -f "$HOME/Projects/old-app/package.json" ]]
}
purge_paths() { go purge; ui click purge.paths; finish 30; done_; pgrep -x TextEdit > /dev/null; pkill -x TextEdit || true; }
installers() {
    go installers; shot installers
    ui click installers.run; ui wait menu.row.0 180
    ui disabled menu.confirm
    local target; target="$(row MoleTestInstaller)"
    [[ -n "$target" ]]
    ui click "$target"; ui expect menu.count "1 selected"; shot installers-choose
    ui click menu.confirm; ui wait prompt.confirm 30; ui click prompt.confirm
    succeeded 120; shot installers-result; done_
    [[ ! -e "$HOME/Downloads/MoleTestInstaller.dmg" ]]
}
slim() { go slim; ui wait slim.unsupported; ui disabled slim.run; ui disabled slim.preview; shot slim; }
history() { go history; ui wait history.table; shot history 2; [[ "$(mo history --json | plutil -extract sessions raw - 2> /dev/null || echo 1)" != 0 ]]; }
terminal() { go terminal; ui wait page.title; shot terminal 4; }
settings() { go settings; ui expect settings.version "$(mo --version | awk '/Mole version/ {print $3}')"; ui wait settings.updateStatus 30; shot settings 1; }
touchid() { go settings; ui click touchid.status; succeeded 30; shot touchid; done_; }
completion() { go settings; ui click completion.preview; succeeded 30; done_; }
update() { go settings; ui click settings.update; succeeded 300; shot update; done_; ui wait settings.version 60; }
password() {
    # From here on sudo asks for a password, as on a normal Mac. It checks root's, because
    # the password of the runner's own account is not known.
    sudo dscl . -passwd /Users/root "$CI_PASSWORD"
    printf 'Defaults rootpw\n%s ALL=(ALL) PASSWD: ALL\n' "$USER" | sudo tee /etc/sudoers.d/zz-mole-gui-test > /dev/null
    sudo -k
    if sudo -n true 2> /dev/null; then echo "sudo still works without a password"; false; fi
    go optimize; ui click optimize.run; ui wait prompt.password 90; shot password
    ui type prompt.password "$CI_PASSWORD"; ui click prompt.authenticate
    succeeded 600; done_
}
remove_preview() { go settings; ui click remove.preview; ui wait session.stop 10; for _ in {1..30}; do ui wait session.done 1 2> /dev/null && break; ui click prompt.confirm 1 2> /dev/null || true; done; shot remove-preview; done_; command -v mo; }

# --- Run --------------------------------------------------------------------

# A throwaway password for a throwaway account, never printed.
CI_PASSWORD="$(uuidgen)"
make_fixtures
open "$APP"
for _ in {1..40}; do ui wait page.title 1 2> "$OUT/launch.txt" && break; sleep 0.5; done
cat "$OUT/launch.txt"

check "Install Mole from the app" missing_cli
command -v mo > /dev/null || { echo "No mo, stopping."; exit 1; }

if [[ "$GROUP" == system ]]; then
    check "Overview and scan" overview
    check "Clean: preview" clean_preview
    check "Clean: protected caches" clean_whitelist
    check "Clean: real run" clean_real
    check "Optimize: preview" optimize_preview
    check "Optimize: exclusions" optimize_whitelist
    check "Optimize: real run" optimize_real
    check "Administrator password" password
else
    check "System Status, live" status
    check "Uninstall: preview and real run" uninstall_app
    check "Project Purge: preview, choose, real run" purge
    check "Project Purge: scan folders" purge_paths
    check "Installers: choose, real run" installers
    check "Slim: explained and disabled on Intel" slim
    check "History" history
    check "Terminal" terminal
    check "Settings: version" settings
    check "Settings: Touch ID status" touchid
    check "Settings: completion preview" completion
    check "Settings: update Mole" update
    check "Settings: remove preview" remove_preview
    check "Disk Analyzer" analyzer
    check "Uninstall: app icons" app_icons
fi

pkill -x MoleGUI
echo; cat "$RESULTS"
exit $FAILED
