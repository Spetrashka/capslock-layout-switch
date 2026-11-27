#!/usr/bin/env bash
# Installs the macOS-like Caps Lock behavior:
#   short tap -> switch to the previously used keyboard layout
#   long hold -> regular Caps Lock
set -euo pipefail

KEYD_VERSION="v2.6.0"
KEYD_REPO="https://github.com/rvaiya/keyd.git"
EXTENSION_UUID="capslock-layout-switch@spetrashka"
KEYD_CONFIG="/etc/keyd/default.conf"
MARKER="Managed by capslock-layout-switch"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TIMEOUT=300
WITH_KEYD=1
WITH_EXTENSION=1
DESKTOP_MODE=""

usage() {
    cat <<EOF
Usage: ./install.sh [options]

Options:
  --timeout MS        Hold time in ms after which Caps Lock acts as Caps Lock (default: ${TIMEOUT})
  --desktop NAME      Force desktop mode: cinnamon | gnome | other (default: auto-detect)
  --no-keyd           Do not install or configure keyd
  --no-extension      Do not install the Cinnamon extension
  -h, --help          Show this help
EOF
}

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWarning:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mError:\033[0m %s\n' "$*" >&2; exit 1; }

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --timeout) TIMEOUT="${2:-}"; shift 2 ;;
            --desktop) DESKTOP_MODE="${2:-}"; shift 2 ;;
            --no-keyd) WITH_KEYD=0; shift ;;
            --no-extension) WITH_EXTENSION=0; shift ;;
            -h|--help) usage; exit 0 ;;
            *) usage; die "Unknown option: $1" ;;
        esac
    done
    [[ "$TIMEOUT" =~ ^[0-9]+$ ]] && (( TIMEOUT >= 100 && TIMEOUT <= 2000 )) \
        || die "--timeout must be a number between 100 and 2000"
}

detect_desktop() {
    if [[ -n "$DESKTOP_MODE" ]]; then
        [[ "$DESKTOP_MODE" =~ ^(cinnamon|gnome|other)$ ]] || die "Unknown desktop: $DESKTOP_MODE"
        return
    fi
    case "${XDG_CURRENT_DESKTOP:-}" in
        *Cinnamon*) DESKTOP_MODE="cinnamon" ;;
        *GNOME*|*ubuntu*) DESKTOP_MODE="gnome" ;;
        *) DESKTOP_MODE="other" ;;
    esac
}

# Cinnamon: tap sends F14, the extension maps it to "previous layout".
# GNOME: its Super+Space switcher already keeps layouts in MRU order, so a tap sends Super+Space.
tap_action() {
    case "$DESKTOP_MODE" in
        gnome) echo "M-space" ;;
        *) echo "f14" ;;
    esac
}

tap_description() {
    case "$DESKTOP_MODE" in
        cinnamon) echo "F14 (XF86Launch5), handled by the Cinnamon extension ${EXTENSION_UUID}" ;;
        gnome) echo "Super+Space, GNOME switches to the most recently used layout" ;;
        *) echo "F14 (XF86Launch5), bind it to a layout switch in your desktop settings" ;;
    esac
}

install_keyd_binary() {
    if command -v keyd >/dev/null 2>&1; then
        log "keyd is already installed ($(keyd --version 2>&1 | head -1))"
        return
    fi

    if apt-cache policy keyd 2>/dev/null | grep -q 'Candidate: [0-9]'; then
        log "Installing keyd from apt"
        sudo apt-get install -y keyd
        return
    fi

    log "keyd is not packaged for this release, building ${KEYD_VERSION} from source"
    sudo apt-get install -y git build-essential
    local build_dir
    build_dir="$(mktemp -d)"
    git clone --quiet --depth 1 --branch "$KEYD_VERSION" "$KEYD_REPO" "$build_dir/keyd"
    make -C "$build_dir/keyd"
    sudo make -C "$build_dir/keyd" install
    rm -rf "$build_dir"
}

write_keyd_config() {
    local rendered
    rendered="$(mktemp)"
    sed -e "s|@TAP@|$(tap_action)|" \
        -e "s|@TAP_DESC@|$(tap_description)|" \
        -e "s|@TIMEOUT@|${TIMEOUT}|g" \
        "$REPO_DIR/keyd/default.conf.in" > "$rendered"
    keyd check "$rendered" >/dev/null || die "Generated keyd config is invalid: $rendered"

    sudo mkdir -p /etc/keyd
    if sudo test -f "$KEYD_CONFIG" && ! sudo grep -q "$MARKER" "$KEYD_CONFIG"; then
        local backup
        backup="${KEYD_CONFIG}.bak.$(date +%Y%m%d%H%M%S)"
        warn "Existing ${KEYD_CONFIG} is not managed by this project, saving it as ${backup}"
        sudo cp "$KEYD_CONFIG" "$backup"
    fi

    local other_configs
    other_configs="$(find /etc/keyd -maxdepth 1 -name '*.conf' ! -name 'default.conf' 2>/dev/null || true)"
    [[ -z "$other_configs" ]] || warn "Other keyd configs may also match your keyboard: ${other_configs//$'\n'/ }"

    log "Writing ${KEYD_CONFIG} (tap: $(tap_action), hold: ${TIMEOUT} ms)"
    sudo install -m 644 "$rendered" "$KEYD_CONFIG"
    rm -f "$rendered"

    sudo systemctl enable --now keyd
    sudo keyd reload
}

# Prints the gsettings list of enabled extensions with UUID added (action=add) or removed.
edit_extension_list() {
    local action="$1" uuid="$2"
    python3 - "$action" "$uuid" "$(gsettings get org.cinnamon enabled-extensions)" <<'PY'
import ast, sys
action, uuid, raw = sys.argv[1:]
raw = raw.removeprefix("@as ").strip()
items = [i for i in ast.literal_eval(raw) if i != uuid]
if action == "add":
    items.append(uuid)
print("[" + ", ".join(repr(i) for i in items) + "]")
PY
}

install_extension() {
    local target="$HOME/.local/share/cinnamon/extensions/${EXTENSION_UUID}"
    log "Installing Cinnamon extension to ${target}"
    mkdir -p "$target"
    install -m 644 "$REPO_DIR/cinnamon/${EXTENSION_UUID}/"{metadata.json,extension.js} "$target/"

    if gsettings get org.cinnamon enabled-extensions >/dev/null 2>&1; then
        # Re-enable so Cinnamon reloads an updated extension.js.
        gsettings set org.cinnamon enabled-extensions "$(edit_extension_list remove "$EXTENSION_UUID")"
        gsettings set org.cinnamon enabled-extensions "$(edit_extension_list add "$EXTENSION_UUID")"
        log "Extension enabled"
    else
        warn "Cinnamon settings are not available in this session; enable '${EXTENSION_UUID}' in System Settings > Extensions after login"
    fi
}

# Layout toggles defined directly in XKB (setxkbmap -option grp:...) switch layouts behind
# Cinnamon's back, so the extension cannot track them.
check_conflicts() {
    local options
    options="$(setxkbmap -query 2>/dev/null | awk '/^options:/ {print $2}' || true)"
    if [[ "$options" == *grp:* ]]; then
        warn "XKB layout toggle options are active (${options}). They bypass the desktop's layout switcher;"
        warn "remove them (look in ~/.config/autostart, ~/.xprofile, ~/.profile) if the tap switches to a wrong layout."
    fi
    if [[ "$options" == *caps* ]]; then
        warn "An XKB option remaps Caps Lock (${options}); it can conflict with keyd."
    fi
}

main() {
    parse_args "$@"
    [[ $EUID -ne 0 ]] || die "Run as your normal user; sudo is requested when needed."
    detect_desktop
    log "Desktop mode: ${DESKTOP_MODE}"

    if (( WITH_KEYD )); then
        install_keyd_binary
        write_keyd_config
    fi

    if (( WITH_EXTENSION )) && [[ "$DESKTOP_MODE" == "cinnamon" ]]; then
        install_extension
    fi

    check_conflicts

    log "Done. Tap Caps Lock to switch to the previous layout; hold it for Caps Lock."
    [[ "$DESKTOP_MODE" != "other" ]] || \
        warn "Unknown desktop: bind the F14 / XF86Launch5 key to your layout switch shortcut manually."
}

main "$@"
