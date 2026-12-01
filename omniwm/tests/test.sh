#!/bin/bash
# Checks kadomo-omniwm's workspace keys, theme colors, and widgets in a
# throwaway HOME. OmniWM is not
# started, and no real setting is read or changed.
#
# Usage: omniwm/tests/test.sh
set -uo pipefail

OW="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/kadomo-omniwm-test.XXXXXX")"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$WORK"' EXIT
PASS=0
FAIL=0

check() {
    local what="$1"; shift
    if "$@"; then PASS=$((PASS + 1)); printf '  ✓ %s\n' "$what"
    else FAIL=$((FAIL + 1)); printf '  ✗ %s\n' "$what"; fi
}
same() { cmp -s "$1" "$2"; }
bound() { # <id> <binding>
    awk -v id="id = \"$1\"" '$0 == id { print prev; exit } { prev = $0 }' "$S" | grep -qxF "binding = \"$2\""
}

# A fresh world, with the hotkeys OmniWM writes on its first start. $2 is the
# binding of switchWorkspace.next, $3 of an unrelated hotkey.
setup() {
    W="$WORK/$1"; H="$W/home"; S="$H/.config/omniwm/settings.toml"
    rm -rf -- "$W"; mkdir -p "$H/.config/omniwm"
    cat >"$S" <<TOML
schemaVersion = 4

[general]
hotkeysEnabled = true

[[hotkeys]]
binding = "${2:-Unassigned}"
id = "switchWorkspace.next"

[[hotkeys]]
binding = "Unassigned"
id = "switchWorkspace.previous"

[[hotkeys]]
binding = "${3:-Option+Left Arrow}"
id = "focus.left"
TOML
    cp "$S" "$W/before.toml"
}
kw() { HOME="$H" XDG_CONFIG_HOME="$H/.config" KADOMO_STATE_DIR="$H/state" "$OW/bin/kadomo-omniwm" "$@"; }

echo "Setting the keys"
setup fresh
kw workspace-keys
check "next is on Ctrl+Option+Right" bound switchWorkspace.next "Control+Option+Right Arrow"
check "previous is on Ctrl+Option+Left" bound switchWorkspace.previous "Control+Option+Left Arrow"
check "other hotkeys stay" bound focus.left "Option+Left Arrow"
kw restore-workspace-keys
check "uninstalling leaves the file as it was" same "$S" "$W/before.toml"

echo "Your own choices"
setup assigned "Option+N"
kw workspace-keys
check "a hotkey you assigned stays" bound switchWorkspace.next "Option+N"
check "  and the other one is still set" bound switchWorkspace.previous "Control+Option+Left Arrow"
kw restore-workspace-keys
check "  uninstalling leaves yours alone" bound switchWorkspace.next "Option+N"

setup taken "" "Control+Option+Left Arrow"
kw workspace-keys
check "a key another hotkey uses is not taken" bound switchWorkspace.previous "Unassigned"

setup once
kw workspace-keys
sed -i '' 's/binding = "Control+Option+Right Arrow"/binding = "Unassigned"/' "$S"
kw workspace-keys
check "a key you took off stays off" bound switchWorkspace.next "Unassigned"

setup changed
kw workspace-keys
sed -i '' 's/binding = "Control+Option+Left Arrow"/binding = "Option+P"/' "$S"
kw restore-workspace-keys
check "uninstalling leaves a key you changed" bound switchWorkspace.previous "Option+P"
check "  and takes off the one you did not" bound switchWorkspace.next "Unassigned"

echo "No settings yet"
setup none
rm -f "$S"
check "nothing happens before OmniWM has written them" kw workspace-keys
check "  and it can still run later" test ! -e "$H/state/omniwm-workspace-keys.txt"

setup missing
printf 'schemaVersion = 4\n' >"$S"
kw workspace-keys 2>"$W/err"
check "a hotkey that is not there is reported" grep -q 'no switchWorkspace.next hotkey' "$W/err"
check "  and the file stays as it was" grep -qx 'schemaVersion = 4' "$S"

echo "The theme's colors"
# settings.toml and shell.toml as OmniWM writes them. $2 goes at the end of
# shell.toml: a text color set before Kadomo, or nothing.
colors_setup() {
    W="$WORK/$1"; H="$W/home"; S="$H/.config/omniwm/settings.toml"; SH="$H/.config/omniwm/shell/shell.toml"
    rm -rf -- "$W"; mkdir -p "$H/.config/omniwm/shell" "$H/kadomo/current/theme"
    cat >"$S" <<TOML
schemaVersion = 5

[borders]
enabled = true
width = 2.0

[borders.color]
alpha = 1.0
blue = 0.1
green = 0.1
red = 0.1

[appearance]
mode = "dark"

[workspaceBar]
height = 24.0
TOML
    cat >"$SH" <<TOML
[profiles]

[profiles.default]
leading = ["workspaces"]

[profiles.default.workspaceBar]
fullWidth = true
TOML
    [[ -z "$2" ]] || printf '%s\n' "$2" >>"$SH"
    cp "$S" "$W/settings-before.toml"; cp "$SH" "$W/shell-before.toml"
    cat >"$H/kadomo/current/theme/omniwm.toml" <<TOML
# A theme.
[borders.color]
alpha = 1.0000
blue = 0.9000
green = 0.9000
red = 0.9000

[workspaceBar.textColor]
alpha = 1.0000
blue = 0.6784
green = 0.8078
red = 1.0000

[shell.theme]
mode = "light"
background = "#ffffff"
foreground = "#222222"
TOML
}
kc() { KADOMO_CONFIG_DIR="$H/kadomo" kw "$@"; }
in_table() { # <file> <table> <line>: the line is in that table
    awk -v t="[$2]" '$0 == t { on = 1; next } /^\[/ { on = 0 } on' "$1" | grep -qxF "$3"
}
TEXT=profiles.default.workspaceBar.textColor

colors_setup fresh ""
kc theme
check "the bar text gets the theme's color" in_table "$SH" "$TEXT" "red = 1.0000"
check "  in the default shell profile only" bash -c "! grep -q textColor '$S'"
check "  and the border still gets its color" in_table "$S" borders.color "red = 0.9000"
check "  and the profile's other settings stay" in_table "$SH" profiles.default.workspaceBar "fullWidth = true"
kc theme
check "a second switch keeps one text color" test "$(grep -c "^\[$TEXT\]$" "$SH")" = 1
kc restore-borders
check "uninstalling turns Custom Text Color off again" same "$SH" "$W/shell-before.toml"
check "  and puts the border back" same "$S" "$W/settings-before.toml"

colors_setup yours $'\n[profiles.default.workspaceBar.textColor]\nalpha = 1.0\nblue = 1.0\ngreen = 0.2\nred = 0.1'
kc theme
check "a text color you set gives way to the theme's" in_table "$SH" "$TEXT" "green = 0.8078"
kc restore-borders
check "  and comes back on uninstall" in_table "$SH" "$TEXT" "green = 0.2"
check "  as the only one" test "$(grep -c "^\[$TEXT\]$" "$SH")" = 1

colors_setup bar ""
KT="$H/.config/omniwm/shell/themes/kadomo.toml"
kc theme
check "the bar gets a shell theme of its own" in_table "$KT" light 'background = "#ffffff"'
check "  the same on OmniWM's dark side" in_table "$KT" dark 'background = "#ffffff"'
check "  which the default profile uses" in_table "$SH" profiles.default 'theme = "kadomo"'
check "  and fills the bar with" in_table "$SH" profiles.default.workspaceBar 'barFill = "background"'
check "  and OmniWM turns light with a light theme" in_table "$S" appearance 'mode = "light"'
check "  and the border tables stay border colors only" bash -c "! grep -q 'shell.theme' '$S'"
kc theme
check "a second switch keeps one theme line" test "$(grep -c '^theme = ' "$SH")" = 1
check "  and one bar fill" test "$(grep -c '^barFill = ' "$SH")" = 1
sed -i '' -e 's/^mode = "light"$/mode = "dark"/' -e 's/#ffffff/#000000/' "$H/kadomo/current/theme/omniwm.toml"
kc theme
check "a dark theme turns the bar black" in_table "$KT" dark 'background = "#000000"'
check "  and OmniWM dark again" in_table "$S" appearance 'mode = "dark"'
kc restore-borders
check "uninstalling takes the shell theme away" test ! -e "$KT"
check "  and the theme and bar fill out of shell.toml" same "$SH" "$W/shell-before.toml"
check "  and leaves settings.toml as it was" same "$S" "$W/settings-before.toml"

colors_setup bar-yours ""
sed -i '' -e 's/^leading = .*/&\'$'\n''theme = "dracula"/' -e 's/^mode = "dark"$/mode = "automatic"/' "$SH" "$S"
cp "$S" "$W/settings-before.toml"; cp "$SH" "$W/shell-before.toml"
kc theme
check "a shell theme you chose gives way to Kadomo's" in_table "$SH" profiles.default 'theme = "kadomo"'
check "  an appearance that follows macOS stays" in_table "$S" appearance 'mode = "automatic"'
kc restore-borders
check "  and your theme comes back on uninstall" same "$SH" "$W/shell-before.toml"

colors_setup bar-old ""
sed -i '' '/^\[shell\.theme\]$/,$d' "$H/kadomo/current/theme/omniwm.toml"
kc theme
check "a theme without a shell theme leaves the bar alone" bash -c "! grep -q -e '^theme = ' -e barFill '$SH'"
check "  and makes no shell theme" test ! -e "$H/.config/omniwm/shell/themes/kadomo.toml"

colors_setup bar-bad ""
printf 'background = "$(touch /tmp/x)"\n' >>"$H/kadomo/current/theme/omniwm.toml"
refused() { ! kc theme 2>/dev/null; }
check "a shell theme that is not colors is refused" refused
check "  and shell.toml stays as it was" bash -c "! grep -q -e '^theme = ' -e barFill '$SH'"

colors_setup noshell ""
rm -f "$SH"
check "no shell.toml yet: the border still changes" kc theme
check "  and none is made" test ! -e "$SH"

echo "The Omarchy logo"
# omniwm.sh's helpers in a throwaway HOME; OmniWM is not asked to reload.
logo() { HOME="$H" XDG_CONFIG_HOME="$H/.config" bash -c 'source "$1/omniwm.sh"; shift; "$@"' _ "$OW" "$@"; }
not() { ! "$@"; }
logo_setup() { W="$WORK/$1"; H="$W/home"; L="$H/.config/omniwm/shell/widgets/apple-menu/init.luau"; rm -rf -- "$W"; mkdir -p "$H/.config/omniwm/shell/widgets"; }

logo_setup fresh
check "it goes in the shell's widgets folder" logo omniwm_logo_install
check "  as Kadomo's apple-menu widget" same "$L" "$OW/shell/apple-menu/init.luau"
check "  and counts as up to date" logo omniwm_logo_up_to_date
check "it draws the logo, not Apple's symbol" bash -c "grep -q 'ui.path' '$L' && ! grep -q applelogo '$L'"
check "  and still opens the Apple menu" grep -q '"menu apple"' "$L"
check "installing again is fine" logo omniwm_logo_install
logo omniwm_logo_remove
check "uninstalling takes it away" test ! -e "$L"
check "  and its folder, so OmniWM's own is used" test ! -e "$(dirname "$L")"
check "  but the widgets folder stays" test -d "$H/.config/omniwm/shell/widgets"

logo_setup stale
mkdir -p "$(dirname "$L")"; printf -- '-- Kadomo: an older logo\n' >"$L"
check "an older Kadomo logo is not up to date" not logo omniwm_logo_up_to_date
logo omniwm_logo_install
check "  and installing replaces it" same "$L" "$OW/shell/apple-menu/init.luau"

logo_setup yours
mkdir -p "$(dirname "$L")"; printf -- '-- my own apple menu\n' >"$L"; cp "$L" "$W/yours.luau"
check "an apple-menu widget of yours is not replaced" not logo omniwm_logo_install
check "  and stays as it was" same "$L" "$W/yours.luau"
logo omniwm_logo_remove
check "  and uninstalling leaves it" same "$L" "$W/yours.luau"

echo "The colorful Apple logo"
logo_setup colorful
C="$OW/shell/colorful-apple-menu"; P="$(dirname "$L")/kadomo-colorful-apple.png"
logo omniwm_logo_install
check "it replaces Kadomo's Omarchy widget" logo omniwm_logo_install colorful-apple
check "  with the colorful widget" same "$L" "$C/init.luau"
check "  and its package-local image" same "$P" "$C/kadomo-colorful-apple.png"
check "  and the shared Apple menu button" same "$(dirname "$L")/kadomo-image-button.luau" "$C/kadomo-image-button.luau"
check "  which opens the Apple menu" grep -q '"menu apple"' "$(dirname "$L")/kadomo-image-button.luau"
check "it counts as up to date" logo omniwm_logo_up_to_date colorful-apple
check "it is identified as the colorful option" test "$(logo omniwm_logo_current)" = colorful-apple
rm -f -- "$P"
check "a missing image needs a reinstall" not logo omniwm_logo_up_to_date colorful-apple
check "reinstalling repairs the image" logo omniwm_logo_install colorful-apple
check "  and counts as up to date again" logo omniwm_logo_up_to_date colorful-apple
check "switching to Omarchy succeeds" logo omniwm_logo_install
check "  and restores the Omarchy widget" logo omniwm_logo_up_to_date omarchy
check "  with the PNG removed" test ! -e "$P"
logo omniwm_logo_install colorful-apple
check "restoring the built-in logo removes both files" logo omniwm_logo_remove
check "  and the empty widget folder" test ! -e "$(dirname "$L")"

logo_setup colorful-yours
mkdir -p "$(dirname "$L")"; printf -- '-- my own apple menu\n' >"$L"
check "a custom widget blocks the colorful option" not logo omniwm_logo_install colorful-apple
check "  before copying the PNG" test ! -e "$(dirname "$L")/kadomo-colorful-apple.png"

echo "The Apple blinds logos"
logo_setup blinds
D="$(dirname "$L")"
check "Rainbow Blinds installs its widget and image" logo omniwm_logo_install rainbow-blinds
check "  and counts as up to date" logo omniwm_logo_up_to_date rainbow-blinds
check "  with its own widget identity" test "$(logo omniwm_logo_current)" = rainbow-blinds
check "White Blinds replaces Rainbow Blinds" logo omniwm_logo_install white-blinds
check "  and counts as up to date" logo omniwm_logo_up_to_date white-blinds
check "  with its own widget identity" test "$(logo omniwm_logo_current)" = white-blinds
check "  and removes the previous PNG" test ! -e "$D/kadomo-rainbow-blinds.png"
rm -f -- "$D/kadomo-image-button.luau"
check "a missing shared button needs a reinstall" not logo omniwm_logo_up_to_date white-blinds
check "  while retaining the selected logo" test "$(logo omniwm_logo_current)" = white-blinds
check "  and reinstalling repairs the button" logo omniwm_logo_install white-blinds
check "restoring the built-in logo removes the blinds widget and assets" logo omniwm_logo_remove
check "  and the empty widget folder" test ! -e "$D"

echo "The black Apple logos"
logo_setup black
D="$(dirname "$L")"
check "Black Apple installs its widget and PNG" logo omniwm_logo_install black-apple
check "  and counts as up to date" logo omniwm_logo_up_to_date black-apple
check "  with its own widget identity" test "$(logo omniwm_logo_current)" = black-apple
check "Black Blinds replaces Black Apple" logo omniwm_logo_install black-blinds
check "  and counts as up to date" logo omniwm_logo_up_to_date black-blinds
check "  with its own widget identity" test "$(logo omniwm_logo_current)" = black-blinds
check "  and removes the solid black PNG" test ! -e "$D/kadomo-black-apple.png"
check "restoring the built-in logo removes Black Blinds" logo omniwm_logo_remove
check "  and the empty widget folder" test ! -e "$D"

echo "The volume icon"
logo_setup volume; V="$H/.config/omniwm/shell/widgets/volume/init.luau"
check "it goes in the shell's widgets folder" logo omniwm_widget_install volume
check "  as Kadomo's volume widget" same "$V" "$OW/shell/volume/init.luau"
check "  and counts as up to date" logo omniwm_widget_up_to_date volume
check "the bar shows the speaker icon, not the percentage" bash -c "sed -n '/^function render/,/^end/p' '$V' | grep -q 'm.symbol' && ! sed -n '/^function render/,/^end/p' '$V' | grep -q percent"
check "  and needs no require, which OmniWM keeps to its own widgets" not grep -q 'require(' "$V"
check "the logo is left alone" test ! -e "$L"
logo omniwm_widget_remove volume
check "uninstalling takes it away" test ! -e "$(dirname "$V")"

logo_setup volume-yours; V="$H/.config/omniwm/shell/widgets/volume/init.luau"
mkdir -p "$(dirname "$V")"; printf -- '-- my own volume\n' >"$V"; cp "$V" "$W/yours.luau"
check "a volume widget of yours is not replaced" not logo omniwm_widget_install volume
logo omniwm_widget_remove volume
check "  and uninstalling leaves it" same "$V" "$W/yours.luau"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
((FAIL == 0))
