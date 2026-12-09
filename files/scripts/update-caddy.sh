#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

BIN=/usr/bin/caddy.custom
BACKUP=/usr/bin/caddy.custom.previous
CONFIG=/etc/caddy/Caddyfile
BUILD_CONFIG=/etc/caddy/build.env
SERVICE=caddy.service
MODE="${1:---check}"

case "$MODE" in
    --check|--apply|--rollback) ;;
    *) echo "Usage: $0 [--check|--apply|--rollback]"
       exit 1 ;;
esac

[[ $EUID -eq 0 ]] || exit 1

exec 9>/run/lock/update-caddy.lock
flock -n 9 || {
    echo "Another update is running."
    exit 1
}

source "$BUILD_CONFIG"
: "${HEALTH_HOST:?Set HEALTH_HOST in build.env}"

[[ "$(readlink -f /usr/bin/caddy)" == "$BIN" ]]

build_info() {
    "$1" build-info |
        grep -E 'caddy/v2|forwardproxy|caddy-ratelimit'
}

healthy() {
    local pid

    for ((i=0; i<5; i++)); do
        sleep 2

        systemctl is-active --quiet "$SERVICE" || return 1

        pid=$(systemctl show "$SERVICE" \
            -p MainPID --value) || return 1

        [[ "$pid" -gt 0 ]] || return 1
        [[ "/proc/$pid/exe" -ef "$BIN" ]] || return 1

        curl --fail --silent --show-error \
            --max-time 5 \
            --resolve ${HEALTH_HOST}:443:127.0.0.1 \
            https://${HEALTH_HOST}/ \
            -o /dev/null || return 1
    done
}

validate() {
    "$1" validate \
        --config "$CONFIG" \
        --adapter caddyfile
}

echo "Installed build:"
build_info "$BIN"

if [[ "$MODE" == "--check" ]]; then
    echo
    echo "Configured versions:"
    cat "$BUILD_CONFIG"

    echo
    echo "Latest stable Caddy release:"
    curl -fsSL --max-time 30 \
        https://api.github.com/repos/caddyserver/caddy/releases/latest |
        python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])'

    echo
    echo "Latest Naive Forward Proxy commit:"
    git ls-remote \
        https://github.com/klzgrad/forwardproxy.git \
        refs/heads/naive

    echo
    echo "Latest Rate Limit commit:"
    git ls-remote \
        https://github.com/mholt/caddy-ratelimit.git HEAD

    exit 0
fi

WORKDIR=$(mktemp -d /var/tmp/caddy-build.XXXXXX)
STAGE=$(mktemp -d /usr/bin/.caddy-update.XXXXXX)
CANDIDATE="$STAGE/caddy"
REPLACED=0

cleanup() {
    local rc=$?
    trap - EXIT

    if (( rc != 0 && REPLACED == 1 )); then
        echo "Operation failed. Restoring original binary..."

        if cp -a "$STAGE/original" "$STAGE/restore" &&
           mv -fT "$STAGE/restore" "$BIN" &&
           systemctl restart "$SERVICE" &&
           healthy; then
            echo "Original binary restored."
        else
            echo "CRITICAL: automatic recovery failed!" >&2
            echo "Recovery files: $STAGE" >&2
            rm -rf -- "$WORKDIR"
            exit "$rc"
        fi
    fi

    rm -rf -- "$WORKDIR" "$STAGE"
    exit "$rc"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

cp -a "$BIN" "$STAGE/original"

if [[ "$MODE" == "--rollback" ]]; then
    [[ -f "$BACKUP" ]] || {
        echo "No previous binary available."
        exit 1
    }

    cp -a "$BACKUP" "$CANDIDATE"
else
    export GOCACHE="$WORKDIR/cache"
    export GOMODCACHE="$WORKDIR/modules"
    export GOTOOLCHAIN=auto
    export CGO_ENABLED=0

    "$XCADDY" build "$CADDY_VERSION" \
        --with "github.com/caddyserver/forwardproxy=github.com/klzgrad/forwardproxy@$FORWARDPROXY_VERSION" \
        --with "github.com/mholt/caddy-ratelimit@$RATELIMIT_VERSION" \
        --output "$CANDIDATE"

    echo "Candidate build:"
    build_info "$CANDIDATE"

    INFO=$("$CANDIDATE" build-info)

    awk -v version="$CADDY_VERSION" '
        $1=="dep" && $2=="github.com/caddyserver/caddy/v2" &&
        $3==version {found=1}
        END {exit !found}
    ' <<< "$INFO"

    awk -v commit="${FORWARDPROXY_VERSION:0:12}" '
        $1=="=>" && $2=="github.com/klzgrad/forwardproxy" &&
        index($3,commit) {found=1}
        END {exit !found}
    ' <<< "$INFO"

    awk -v commit="${RATELIMIT_VERSION:0:12}" '
        $1=="dep" && $2=="github.com/mholt/caddy-ratelimit" &&
        index($3,commit) {found=1}
        END {exit !found}
    ' <<< "$INFO"

    MODULES=$("$CANDIDATE" list-modules --skip-standard)

    grep -qx 'http.handlers.forward_proxy' <<< "$MODULES"
    grep -qx 'http.handlers.rate_limit' <<< "$MODULES"

    OLD_VERSION=$("$BIN" version | awk 'NR==1 {print $1}')
    NEW_VERSION=$("$CANDIDATE" version | awk 'NR==1 {print $1}')

    dpkg --compare-versions \
        "${NEW_VERSION#v}" ge "${OLD_VERSION#v}" || {
        echo "Unexpected Caddy downgrade."
        exit 1
    }

    if cmp -s \
        <(build_info "$BIN") \
        <(build_info "$CANDIDATE"); then
        echo "Configured versions are already installed."
        exit 0
    fi
fi

chown root:root "$CANDIDATE"
chmod 755 "$CANDIDATE"
setcap cap_net_bind_service=ep "$CANDIDATE"

validate "$CANDIDATE"

REPLACED=1
mv -fT "$CANDIDATE" "$BIN"

systemctl restart "$SERVICE"
healthy

# Keep the original binary as the next rollback target.
cp -a "$STAGE/original" "$STAGE/previous"
mv -fT "$STAGE/previous" "$BACKUP"

REPLACED=0

echo "Operation successful."
build_info "$BIN"

