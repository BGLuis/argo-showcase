#!/usr/bin/env bash
# ==============================================================================
# scripts/tunnel-mac.sh
# Encaminha todos os painéis do showcase de arch-jhonny para localhost no jao-mac
# usando SSH padrão (suas chaves ~/.ssh) sobre a rede Tailscale.
#
# Uso (no jao-mac):
#   bash scripts/tunnel-mac.sh [usuario@host]
# ==============================================================================

set -euo pipefail

resolve_remote_host() {
    if [ -n "${1:-}" ]; then
        echo "$1"
        return 0
    fi

    local ts_bin=""
    if command -v tailscale &>/dev/null; then
        ts_bin="tailscale"
    elif [ -x "/Applications/Tailscale.app/Contents/MacOS/Tailscale" ]; then
        ts_bin="/Applications/Tailscale.app/Contents/MacOS/Tailscale"
    fi

    if [ -n "$ts_bin" ] && command -v jq &>/dev/null; then
        local detected
        detected=$("$ts_bin" status --json 2>/dev/null | jq -r '
            .Peer // {} | to_entries[] | .value
            | select((.HostName // "" | ascii_downcase) == "arch-jhonny")
            | (.DNSName // .TailscaleIPs[0] // empty)
        ' | head -n1 | sed 's/\.$//' || true)
        if [ -n "$detected" ]; then
            echo "$detected"
            return 0
        fi
    fi

    echo "arch-jhonny"
}

REMOTE_HOST=$(resolve_remote_host "${1:-}")

echo "Abrindo túnel SSH de port-forward para '${REMOTE_HOST}'..."
echo "  Argo CD UI:        https://localhost:8080"
echo "  Argo Workflows UI: https://localhost:2746"
echo "  Gitea Git UI:      http://localhost:3030"
echo "  PUCMaps Web (dev): http://localhost:4200"
echo "  Traces Zipkin:     http://localhost:9411"
echo ""
echo "Pressione Ctrl+C para encerrar o túnel."

exec ssh -N \
    -o ExitOnForwardFailure=yes \
    -o ServerAliveInterval=30 \
    -L 8080:127.0.0.1:8080 \
    -L 2746:127.0.0.1:2746 \
    -L 3030:127.0.0.1:3030 \
    -L 4200:127.0.0.1:4200 \
    -L 9411:127.0.0.1:9411 \
    "${REMOTE_HOST}"
