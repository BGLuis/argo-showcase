#!/usr/bin/env bash
# ==============================================================================
# scripts/tunnel-mac.sh
# Forwards all showcase dashboards from arch-jhonny to localhost on jao-mac
# over Tailscale SSH.
#
# Usage (on jao-mac):
#   bash scripts/tunnel-mac.sh [ssh-host]
# ==============================================================================

set -euo pipefail

REMOTE_HOST="${1:-arch-jhonny}"

echo "Opening SSH port-forward tunnel to '${REMOTE_HOST}'..."
echo "  Argo CD UI:        https://localhost:8080"
echo "  Argo Workflows UI: https://localhost:2746"
echo "  Gitea Git UI:      http://localhost:3030"
echo "  PUCMaps Web (dev): http://localhost:4200"
echo "  Zipkin Traces:     http://localhost:9411"
echo ""
echo "Press Ctrl+C to close the tunnel."

exec ssh -N \
    -o ExitOnForwardFailure=yes \
    -o ServerAliveInterval=30 \
    -L 8080:127.0.0.1:8080 \
    -L 2746:127.0.0.1:2746 \
    -L 3030:127.0.0.1:3030 \
    -L 4200:127.0.0.1:4200 \
    -L 9411:127.0.0.1:9411 \
    "${REMOTE_HOST}"
