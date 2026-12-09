#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

REPO="MakostaDev/UwURay"
ASSET="Xray-linux-64"
SERVICE="x-ui.service"

BIN="/usr/local/x-ui/bin/xray-linux-amd64"
BACKUP="${BIN}_backup"
LOG="/var/log/update-uwuray.log"

MODE="${1:---check}"

case "$MODE" in
    --check|--apply) ;;
    *)
        echo "Usage: $0 [--check|--apply]"
        exit 2
        ;;
esac

[[ $EUID -eq 0 ]] || exit 1

exec > >(tee -a "$LOG") 2>&1

log() {
    printf '[%s] %s\n' "$(date '+%F %T')" "$*"
}

exec 9>/run/lock/update-uwuray.lock

if ! flock -n 9; then
    log "Another update is running"
    exit 0
fi

WORK=$(mktemp -d "$(dirname "$BIN")/.uwuray-update.XXXXXX")
ROLLBACK=0

healthy() {
    local main pid

    systemctl is-active --quiet "$SERVICE" || return 1

    main=$(systemctl show "$SERVICE" -p MainPID --value)

    [[ "$main" =~ ^[1-9][0-9]*$ ]] || return 1

    for pid in $(pgrep -P "$main" || true); do
        if [[ "/proc/$pid/exe" -ef "$BIN" ]]; then
            return 0
        fi
    done

    return 1
}

wait_healthy() {
    local stable=0

    for ((i=0; i<30; i++)); do
        if healthy; then
            stable=$((stable + 1))

            if (( stable >= 5 )); then
                return 0
            fi
        else
            stable=0
        fi

        sleep 2
    done

    return 1
}

cleanup() {
    local rc=$?

    trap - EXIT INT TERM
    set +e

    if (( ROLLBACK == 1 )); then
        log "Update failed. Rolling back"

        if systemctl stop "$SERVICE" &&
           cp -a "$BACKUP" "$WORK/restore" &&
           mv -f "$WORK/restore" "$BIN"; then

            systemctl reset-failed "$SERVICE"

            if systemctl start "$SERVICE" &&
               wait_healthy; then
                log "Rollback successful"
            else
                log "CRITICAL: service failed after rollback"
            fi
        else
            log "CRITICAL: could not restore old binary"
        fi

        rc=1
    fi

    rm -rf -- "$WORK"
    exit "$rc"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

log "Checking latest UwURay release"

curl -fsSL \
    --retry 3 \
    --connect-timeout 10 \
    --max-time 60 \
    "https://api.github.com/repos/$REPO/releases/latest" \
    -o "$WORK/release.json"

python3 - "$WORK/release.json" "$ASSET" "$REPO" \
    > "$WORK/metadata" <<'PY'
import json
import re
import sys

path, name, repo = sys.argv[1:]

with open(path) as f:
    release = json.load(f)

if release.get("draft") or release.get("prerelease"):
    raise SystemExit("Unexpected release type")

assets = [
    a for a in release["assets"]
    if a["name"] == name
]

if len(assets) != 1:
    raise SystemExit("Expected exactly one matching asset")

asset = assets[0]
digest = asset.get("digest") or ""
url = asset["browser_download_url"]
size = asset["size"]
tag = release["tag_name"]

if not re.fullmatch(r"sha256:[a-f0-9]{64}", digest):
    raise SystemExit("Missing or invalid SHA-256 digest")

prefix = f"https://github.com/{repo}/releases/download/"

if not url.startswith(prefix):
    raise SystemExit("Unexpected download URL")

if not isinstance(size, int) or not 0 < size < 150_000_000:
    raise SystemExit("Unexpected asset size")

print(tag)
print(url)
print(digest.split(":", 1)[1])
print(size)
PY

mapfile -t META < "$WORK/metadata"

TAG="${META[0]}"
URL="${META[1]}"
EXPECTED="${META[2]}"
SIZE="${META[3]}"

CURRENT=$(sha256sum "$BIN" | awk '{print $1}')

log "Latest release: $TAG"
log "Installed SHA256: $CURRENT"
log "Published SHA256: $EXPECTED"

if [[ "$CURRENT" == "$EXPECTED" ]]; then
    log "Already up to date"
    exit 0
fi

if [[ "$MODE" == "--check" ]]; then
    log "Different binary available. Nothing changed"
    exit 0
fi

if ! healthy; then
    log "Current service is unhealthy. Refusing update"
    exit 1
fi

log "Downloading release"

curl -fsSL \
    --retry 3 \
    --connect-timeout 10 \
    --max-time 300 \
    --max-filesize "$SIZE" \
    "$URL" \
    -o "$WORK/xray"

[[ "$(stat -c %s "$WORK/xray")" == "$SIZE" ]]

printf '%s  %s\n' "$EXPECTED" "$WORK/xray" |
    sha256sum --check --status

log "Checksum verified"

chmod --reference="$BIN" "$WORK/xray"
chown --reference="$BIN" "$WORK/xray"

log "Saving current binary"

cp -a "$BIN" "$WORK/backup"
mv -f "$WORK/backup" "$BACKUP"

ROLLBACK=1

log "Stopping $SERVICE"
systemctl stop "$SERVICE"

log "Replacing binary"
mv -f "$WORK/xray" "$BIN"

log "Starting $SERVICE"
systemctl start "$SERVICE"

if ! wait_healthy; then
    log "Health check failed"
    exit 1
fi

ROLLBACK=0

log "Update successful: $TAG"
