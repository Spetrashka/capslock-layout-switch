#!/usr/bin/env bash
# Removes the keyd config and the Cinnamon extension installed by install.sh.
set -euo pipefail

EXTENSION_UUID="capslock-layout-switch@spetrashka"
KEYD_CONFIG="/etc/keyd/default.conf"
MARKER="Managed by capslock-layout-switch"
REMOVE_KEYD=0

usage() {
    cat <<EOF
Usage: ./uninstall.sh [--remove-keyd]

  --remove-keyd   Also stop and disable the keyd service (keyd itself stays installed)
EOF
}

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWarning:\033[0m %s\n' "$*" >&2; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --remove-keyd) REMOVE_KEYD=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
done

[[ $EUID -ne 0 ]] || { echo "Run as your normal user; sudo is requested when needed." >&2; exit 1; }

if gsettings get org.cinnamon enabled-extensions >/dev/null 2>&1; then
    log "Disabling Cinnamon extension"
    list="$(python3 - "$EXTENSION_UUID" "$(gsettings get org.cinnamon enabled-extensions)" <<'PY'
import ast, sys
uuid, raw = sys.argv[1:]
items = [i for i in ast.literal_eval(raw.removeprefix("@as ").strip()) if i != uuid]
print("[" + ", ".join(repr(i) for i in items) + "]")
PY
)"
    gsettings set org.cinnamon enabled-extensions "$list"
fi
rm -rf "$HOME/.local/share/cinnamon/extensions/${EXTENSION_UUID}"

if [[ -f "$KEYD_CONFIG" ]]; then
    if grep -q "$MARKER" "$KEYD_CONFIG"; then
        log "Removing ${KEYD_CONFIG}"
        sudo rm -f "$KEYD_CONFIG"
        backup="$(ls -1t "${KEYD_CONFIG}".bak.* 2>/dev/null | head -1 || true)"
        if [[ -n "$backup" ]]; then
            log "Restoring previous keyd config from ${backup}"
            sudo mv "$backup" "$KEYD_CONFIG"
        fi
        if systemctl is-active --quiet keyd; then sudo keyd reload; fi
    else
        warn "${KEYD_CONFIG} was not created by this project, leaving it untouched"
    fi
fi

if (( REMOVE_KEYD )); then
    log "Stopping and disabling keyd"
    sudo systemctl disable --now keyd
fi

log "Done. Caps Lock behaves as a regular Caps Lock again."
