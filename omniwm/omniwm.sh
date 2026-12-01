# Shared by install.sh and uninstall.sh, and the top-level install.sh: where
# OmniWM and Kadomo's pieces for it live, the record of what Kadomo installed,
# and whether this Mac can run it.

OMNIWM_APP_NAME="OmniWM.app"
OMNIWM_ID="com.barut.OmniWM"
OMNIWM_CASK="omniwm"
# OmniWM 0.8 and later draw their own menu bar, which is why Kadomo no longer
# installs SketchyBar (remove-sketchybar.sh removes what an older Kadomo did).
OMNIWM_MIN_VERSION="0.8"
OMNIWM_BIN="$HOME/.local/bin/kadomo-omniwm"
# The login agent older Kadomo installs used to start OmniWM (kadomo-omniwm login).
# OmniWM now starts at login by its own setting; install.sh and uninstall.sh remove this.
OMNIWM_AGENT_LABEL="tech.kadomo.omniwm-login"
OMNIWM_AGENT_PLIST="$HOME/Library/LaunchAgents/$OMNIWM_AGENT_LABEL.plist"
OMNIWM_MENU_FILE="${KADOMO_CONFIG:-$HOME/.config/kadomo}/menu/commands/omniwm.toml"
OMNIWM_SETTINGS="${XDG_CONFIG_HOME:-$HOME/.config}/omniwm/settings.toml"

# Kadomo's widgets for OmniWM's menu bar, each in the shell's top-level widgets
# folder, where OmniWM uses it over its own widget of the same name: apple-menu
# (a Kadomo logo for the Apple menu) and volume (the speaker icon
# without the percentage). A widget's first line marks it as Kadomo's, so a
# widget of yours by that name is never replaced or removed.
OMNIWM_WIDGETS_SOURCE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/shell"
OMNIWM_WIDGETS_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omniwm/shell/widgets"
OMNIWM_LOGO_SOURCE="$OMNIWM_WIDGETS_SOURCE/apple-menu/init.luau"
OMNIWM_LOGO_WIDGET="$OMNIWM_WIDGETS_DIR/apple-menu/init.luau"
OMNIWM_IMAGE_LOGO_SOURCE="$OMNIWM_WIDGETS_SOURCE/colorful-apple-menu"
OMNIWM_IMAGE_LOGO_MODULE="kadomo-image-button.luau"
OMNIWM_LOGO_OPTIONS=(omarchy apple colorful-apple rainbow-blinds white-blinds black-apple black-blinds)
OMNIWM_LOGO_KEYS=(logo apple-logo colorful-apple-logo rainbow-blinds-logo white-blinds-logo black-apple-logo black-blinds-logo)
OMNIWM_LOGO_LABELS=("Omarchy logo" "Built-in Apple logo" "Colorful Apple logo" "Rainbow Blinds" "White Blinds" "Black Apple logo" "Black Blinds")
OMNIWM_VOLUME_WIDGET="$OMNIWM_WIDGETS_DIR/volume/init.luau"

# One <key>|<value> line per fact: cask (Kadomo installed OmniWM with Homebrew).
# borders-before.toml is the border colors settings.toml had before Kadomo's
# theme first changed them, and text-before.toml the workspace bar's text color
# (empty when there was none); kadomo-omniwm restore-borders puts them back.
OMNIWM_STATE_DIR="${KADOMO_STATE_DIR:-$HOME/Library/Application Support/kadomo}"
OMNIWM_MANIFEST="$OMNIWM_STATE_DIR/omniwm-installed.txt"
OMNIWM_BORDERS_BEFORE="$OMNIWM_STATE_DIR/omniwm-borders-before.toml"
OMNIWM_TEXT_BEFORE="$OMNIWM_STATE_DIR/omniwm-text-before.toml"
# The shell theme, bar fill, and appearance from before Kadomo's bar background.
OMNIWM_SHELL_BEFORE="$OMNIWM_STATE_DIR/omniwm-shell-before.tsv"
# The next / previous workspace keys Kadomo set; kadomo-omniwm restore-workspace-keys takes them off.
OMNIWM_WORKSPACE_KEYS="$OMNIWM_STATE_DIR/omniwm-workspace-keys.txt"

# OmniWM runs on Apple silicon with macOS 26 or later.
omniwm_supported() {
    local major
    [[ "$(uname -m)" == arm64 ]] || return 1
    major="$(sw_vers -productVersion 2>/dev/null)"; major="${major%%.*}"
    [[ "$major" =~ ^[0-9]+$ ]] && ((major >= 26))
}
omniwm_requirement() { printf 'needs macOS 26 or later on Apple silicon'; }

# Where OmniWM.app is installed, or nothing.
omniwm_app() {
    local dir
    for dir in /Applications "$HOME/Applications"; do
        [[ -d "$dir/$OMNIWM_APP_NAME" ]] && { printf '%s' "$dir/$OMNIWM_APP_NAME"; return 0; }
    done
    return 1
}

# The installed OmniWM's own version (CFBundleShortVersionString), or nothing.
omniwm_app_version() {
    local app
    app="$(omniwm_app)" || return 1
    /usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist" 2>/dev/null
}

# Whether dotted, numeric version $1 is $2 or later.
omniwm_version_at_least() {
    local IFS=.
    local a=($1) b=($2) i n
    n=${#a[@]}; ((${#b[@]} <= n)) || n=${#b[@]}
    for ((i=0; i<n; i++)); do
        ((10#${a[i]:-0} == 10#${b[i]:-0})) || { ((10#${a[i]:-0} > 10#${b[i]:-0})); return; }
    done
    return 0
}

# Whether the installed OmniWM is $OMNIWM_MIN_VERSION or later, which Kadomo
# needs for its own menu bar.
omniwm_version_ok() {
    local v
    v="$(omniwm_app_version)" && [[ -n "$v" ]] && omniwm_version_at_least "$v" "$OMNIWM_MIN_VERSION"
}

# Whether everything install.sh puts in place is there and current.
omniwm_up_to_date() {
    [[ -n "${OMNIWM_SOURCE_BIN:-}" ]] || return 1
    omniwm_app >/dev/null && omniwm_version_ok && cmp -s "$OMNIWM_SOURCE_BIN/kadomo-omniwm" "$OMNIWM_BIN" \
        && [[ -f "$OMNIWM_MENU_FILE" && ! -e "$OMNIWM_AGENT_PLIST" ]]
}

# Whether widget $1 there is Kadomo's, and whether it is the current one.
omniwm_widget_ours() {
    local file="$OMNIWM_WIDGETS_DIR/$1/init.luau"
    [[ -f "$file" ]] && head -n 1 "$file" | grep -q '^-- Kadomo:'
}
omniwm_widget_up_to_date() { cmp -s "$OMNIWM_WIDGETS_SOURCE/$1/init.luau" "$OMNIWM_WIDGETS_DIR/$1/init.luau"; }
# Whether a widget of yours named $1 is there, which Kadomo leaves alone.
omniwm_widget_yours() { [[ -e "$OMNIWM_WIDGETS_DIR/$1/init.luau" ]] && ! omniwm_widget_ours "$1"; }

# Puts Kadomo's widget $1 in place. A source init file and asset paths can
# follow the widget name. Publish the assets before activating init.luau.
omniwm_widget_install() (
    local dir="$OMNIWM_WIDGETS_DIR/$1" init="${2:-$OMNIWM_WIDGETS_SOURCE/$1/init.luau}" file name stage
    if omniwm_widget_yours "$1"; then return 1; fi
    mkdir -p "$dir" || return 1
    stage="$(mktemp -d "$dir/.kadomo-widget.XXXXXX")" || return 1
    trap 'rm -rf -- "$stage"' EXIT
    shift
    if (($#)); then shift; fi
    [[ ! -d "$dir/init.luau" ]] && install -m 644 "$init" "$stage/init.luau" || return 1
    for file in "$@"; do
        name="${file##*/}"
        [[ ! -d "$dir/$name" ]] && install -m 644 "$file" "$stage/$name" || return 1
    done
    for file in "$@"; do
        name="${file##*/}"
        mv -f -- "$stage/$name" "$dir/$name" || return 1
    done
    mv -f -- "$stage/init.luau" "$dir/init.luau"
)
# Takes Kadomo's widget $1 away, so OmniWM's own is back; one of yours stays.
omniwm_widget_remove() {
    local file="$OMNIWM_WIDGETS_DIR/$1/init.luau"
    omniwm_widget_ours "$1" || return 0
    shift
    rm -f -- "$file" "$@" || return 1
    rmdir "$(dirname "$file")" 2>/dev/null || true
}

# Kadomo's apple-menu widget. Older Kadomo widgets used the Omarchy logo.
omniwm_logo_option_index() {
    local i
    for ((i=0; i<${#OMNIWM_LOGO_OPTIONS[@]}; i++)); do
        if [[ "${OMNIWM_LOGO_OPTIONS[i]}" == "$1" ]]; then printf '%s' "$i"; return 0; fi
    done
    return 1
}
omniwm_logo_ours() { omniwm_widget_ours apple-menu; }
omniwm_logo_current() {
    local mark i
    if ! omniwm_logo_ours; then printf apple; return; fi
    mark="$(head -n 1 "$OMNIWM_LOGO_WIDGET")"
    for ((i=0; i<${#OMNIWM_LOGO_OPTIONS[@]}; i++)); do
        if [[ "$mark" == "-- Kadomo: ${OMNIWM_LOGO_LABELS[i]}" ]]; then
            printf '%s' "${OMNIWM_LOGO_OPTIONS[i]}"
            return 0
        fi
    done
    printf omarchy
}
omniwm_image_logo_init() {
    omniwm_logo_option_index "$1" >/dev/null || return 1
    case "$1" in
        omarchy|apple) return 1 ;;
        colorful-apple) printf '%s/init.luau' "$OMNIWM_IMAGE_LOGO_SOURCE" ;;
        *) printf '%s/%s.luau' "$OMNIWM_IMAGE_LOGO_SOURCE" "$1" ;;
    esac
}
omniwm_logo_up_to_date() {
    local choice="${1:-omarchy}" dir="${OMNIWM_LOGO_WIDGET%/*}" init image
    if [[ "$choice" == omarchy ]]; then
        cmp -s "$OMNIWM_LOGO_SOURCE" "$OMNIWM_LOGO_WIDGET"
        return
    fi
    init="$(omniwm_image_logo_init "$choice")" || return 1
    image="kadomo-$choice.png"
    cmp -s "$init" "$OMNIWM_LOGO_WIDGET" &&
        cmp -s "$OMNIWM_IMAGE_LOGO_SOURCE/$image" "$dir/$image" &&
        cmp -s "$OMNIWM_IMAGE_LOGO_SOURCE/$OMNIWM_IMAGE_LOGO_MODULE" "$dir/$OMNIWM_IMAGE_LOGO_MODULE"
}
omniwm_logo_change() (
    local choice="$1" lock="$OMNIWM_WIDGETS_DIR/.kadomo-apple-menu.lock" dir="${OMNIWM_LOGO_WIDGET%/*}"
    local init option obsolete=()
    if [[ "$choice" == apple ]] && ! omniwm_logo_ours; then return 0; fi
    mkdir -p "$OMNIWM_WIDGETS_DIR" || return 1
    # Keep another installer from removing the PNG while this one publishes the widget.
    /usr/bin/shlock -f "$lock" -p "$$" || return 1
    trap 'rm -f -- "$lock"' EXIT
    for option in "${OMNIWM_LOGO_OPTIONS[@]}"; do
        [[ "$option" == "$choice" || "$option" == omarchy || "$option" == apple ]] || obsolete+=("$dir/kadomo-$option.png")
    done
    if [[ "$choice" == apple || "$choice" == omarchy ]]; then obsolete+=("$dir/$OMNIWM_IMAGE_LOGO_MODULE"); fi
    if [[ "$choice" == apple ]]; then
        omniwm_widget_remove apple-menu "${obsolete[@]}"
        return
    elif [[ "$choice" == omarchy ]]; then
        omniwm_widget_install apple-menu || return 1
    else
        init="$(omniwm_image_logo_init "$choice")" || return 1
        omniwm_widget_install apple-menu "$init" "$OMNIWM_IMAGE_LOGO_SOURCE/$OMNIWM_IMAGE_LOGO_MODULE" \
            "$OMNIWM_IMAGE_LOGO_SOURCE/kadomo-$choice.png" || return 1
    fi
    rm -f -- "${obsolete[@]}"
)
omniwm_logo_install() { omniwm_logo_change "${1:-omarchy}"; }
omniwm_logo_remove() { omniwm_logo_change apple; }

omniwm_record() {
    mkdir -p "$OMNIWM_STATE_DIR"
    omniwm_forget "$1"
    printf '%s|%s\n' "$1" "$2" >>"$OMNIWM_MANIFEST"
}
omniwm_forget() {
    [[ -f "$OMNIWM_MANIFEST" ]] || return 0
    awk -F'|' -v k="$1" '$1 != k' "$OMNIWM_MANIFEST" >"$OMNIWM_MANIFEST.tmp"
    mv "$OMNIWM_MANIFEST.tmp" "$OMNIWM_MANIFEST"
}
omniwm_recorded() {
    [[ -f "$OMNIWM_MANIFEST" ]] || return 0
    awk -F'|' -v k="$1" '$1 == k { print $2; exit }' "$OMNIWM_MANIFEST"
}

# Whether an older Kadomo left anything for AeroSpace on this Mac: its build,
# commands, login agents, menu entries, saved choices, or (in the dotfiles'
# records) AeroSpace's config and JankyBorders. remove-aerospace.sh and
# dotfiles/uninstall.sh --retired remove them.
aerospace_leftovers() {
    local state="${KADOMO_STATE_DIR:-$HOME/Library/Application Support/kadomo}" path
    for path in "/Applications/AeroSpace Kadomo.app" "$HOME/.local/bin/kadomo-aerospace" \
        "$HOME/.local/bin/kadomo-workspace-layout" "$HOME/Library/LaunchAgents/tech.kadomo.aerospace-login.plist" \
        "$HOME/Library/LaunchAgents/tech.kadomo.aerospace-scrolling.plist" \
        "${KADOMO_CONFIG:-$HOME/.config/kadomo}/menu/commands/aerospace.toml" \
        "${XDG_STATE_HOME:-$HOME/.local/state}/kadomo/window-manager" \
        "${XDG_STATE_HOME:-$HOME/.local/state}/kadomo/aerospace-build" \
        "$state/aerospace-installed.txt" "$state/packages-installed.txt"; do
        [[ -e "$path" ]] && return 0
    done
    [[ -f "$state/dotfiles-installed.txt" ]] && grep -qE '/\.config/(aerospace|borders)/' "$state/dotfiles-installed.txt"
}

# Whether an older Kadomo left anything for SketchyBar on this Mac: it no
# longer ships it, OmniWM's own menu bar does its job. remove-sketchybar.sh
# removes what install.sh put there.
sketchybar_leftovers() {
    local state="${KADOMO_STATE_DIR:-$HOME/Library/Application Support/kadomo}"
    [[ -s "$state/sketchybar-installed.txt" ]]
}
