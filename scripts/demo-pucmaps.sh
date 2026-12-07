#!/usr/bin/env bash
# ==============================================================================
# scripts/demo-pucmaps.sh
# Interactive & Guided Demonstration: PUCMaps CI/CD (Argo Workflows + Argo CD)
#
# Usage:
#   bash scripts/demo-pucmaps.sh          # Interactive step-by-step (resets screen & waits for ENTER)
#   bash scripts/demo-pucmaps.sh --auto   # Non-interactive automated run
# ==============================================================================

set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

BOLD="\033[1m"
GREEN="\033[1;32m"
BLUE="\033[1;34m"
CYAN="\033[1;36m"
YELLOW="\033[1;33m"
RED="\033[1;31m"
MAGENTA="\033[1;35m"
DIM="\033[2m"
RESET="\033[0m"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PUCMAPS_ROOT="${PUCMAPS_ROOT:-$(cd "${REPO_ROOT}/../pmg-es-2026-1-ti5-6904100-pucmaps" && pwd)}"

TARGET_ENV="${TARGET_ENV:-dev}"
SKIP_CI="${SKIP_CI:-false}"
AUTO_MODE=false

if [[ "${1:-}" == "--auto" ]]; then
    AUTO_MODE=true
fi

log_info() { echo -e "${CYAN}ℹ [INFO]${RESET} $*"; }
log_ok()   { echo -e "${GREEN}✔ [OK]${RESET} $*"; }
log_warn() { echo -e "${YELLOW}⚠ [WARN]${RESET} $*"; }
log_err()  { echo -e "${RED}✖ [ERROR]${RESET} $*"; }

reset_screen() {
    if [ "${AUTO_MODE}" = false ] && [ -t 1 ]; then
        clear 2>/dev/null || printf "\033c"
    else
        echo ""
    fi
    echo -e "${MAGENTA}╔══════════════════════════════════════════════════════════════════════╗${RESET}"
    echo -e "${MAGENTA}║        PUCMAPS FULL CI/CD SHOWCASE (Argo Workflows + Argo CD)        ║${RESET}"
    echo -e "${MAGENTA}╚══════════════════════════════════════════════════════════════════════╝${RESET}"
    echo ""
}

pause_step() {
    local next_label="${1:-next step}"
    if [ "${AUTO_MODE}" = false ] && [ -t 0 ]; then
        echo ""
        echo -e "${YELLOW}▶ Press [ENTER] to continue to ${next_label}...${RESET}"
        read -r
    else
        echo ""
    fi
}

wait_for_argocd_app() {
    local app="$1"
    local ns="$2"
    log_info "Waiting for Argo CD Application '${app}' (namespace: ${ns}) to Sync & become Healthy..."
    for _ in $(seq 1 90); do
        SYNC=$(kubectl get application -n argocd "${app}" -o jsonpath='{.status.sync.status}' 2>/dev/null || echo "")
        HEALTH=$(kubectl get application -n argocd "${app}" -o jsonpath='{.status.health.status}' 2>/dev/null || echo "")
        if [ "${SYNC}" = "Synced" ] && [ "${HEALTH}" = "Healthy" ]; then
            log_ok "${app}: Synced & Healthy!"
            return 0
        fi
        sleep 5
    done
    log_warn "${app} did not reach Synced/Healthy within timeout (Sync=${SYNC:-?}, Health=${HEALTH:-?})."
    kubectl get pods -n "${ns}"
    return 1
}

detect_pf_address() {
    if [ -n "${PORT_FORWARD_ADDRESS:-}" ]; then
        echo "${PORT_FORWARD_ADDRESS}"
        return 0
    fi
    if command -v tailscale &>/dev/null; then
        local ts_ip
        ts_ip=$(tailscale ip -4 2>/dev/null | head -n1 || true)
        if [ -n "$ts_ip" ]; then
            echo "127.0.0.1,${ts_ip}"
            return 0
        fi
    fi
    echo "127.0.0.1"
}

display_host() {
    if command -v tailscale &>/dev/null && tailscale ip -4 &>/dev/null; then
        local ts_dns
        ts_dns=$(tailscale status --json 2>/dev/null | jq -r '.Self.DNSName // empty' | sed 's/\.$//' || true)
        if [ -n "$ts_dns" ]; then
            echo "$ts_dns"
            return 0
        fi
        hostname
    else
        echo "localhost"
    fi
}

ensure_platform_port_forwards() {
    local pf_addr
    pf_addr=$(detect_pf_address)
    if ! ss -tln 2>/dev/null | grep -q ':8080 '; then
        nohup kubectl -n argocd port-forward --address "${pf_addr}" svc/argocd-server 8080:443 >/tmp/argocd-pf.log 2>&1 &
    fi
    if ! ss -tln 2>/dev/null | grep -q ':2746 '; then
        nohup kubectl -n argo port-forward --address "${pf_addr}" svc/argo-server 2746:2746 >/tmp/argo-wf-pf.log 2>&1 &
    fi
    if ! ss -tln 2>/dev/null | grep -q ':3030 '; then
        nohup kubectl -n gitea port-forward --address "${pf_addr}" svc/gitea-http 3030:3000 >/tmp/gitea-pf.log 2>&1 &
    fi
    sleep 2
}

# ------------------------------------------------------------------------------
# Step 1: Architecture & Cluster Overview
# ------------------------------------------------------------------------------
step_overview() {
    reset_screen
    ensure_platform_port_forwards
    local host_label
    host_label=$(display_host)
    ARGOCD_PWD=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" 2>/dev/null | base64 -d 2>/dev/null || echo "unknown")
    echo -e "${CYAN}${BOLD}[STEP 1/4] Architecture & Local Cluster Overview${RESET}\n"
    echo -e "This showcase integrates ${BOLD}PUCMaps${RESET} with ${BOLD}Argo Workflows${RESET} (CI) and ${BOLD}Argo CD${RESET} (CD/GitOps):"
    echo -e "  • ${BOLD}Cluster & Registry:${RESET} kind ('argo-showcase') + local OCI registry (k3d-registry.localhost:5000)"
    echo -e "  • ${BOLD}In-Cluster Git (Gitea):${RESET} http://${host_label}:3030  (argo / argoshowcase)"
    echo -e "  • ${BOLD}Argo Workflows UI:${RESET} https://${host_label}:2746"
    echo -e "  • ${BOLD}Argo CD UI:${RESET}        https://${host_label}:8080  (admin / ${ARGOCD_PWD})"
    echo ""
    echo -e "${BLUE}Cluster nodes & platform namespaces:${RESET}"
    kubectl get nodes
    echo ""
    kubectl get pods -n argo -n argocd -n gitea 2>/dev/null || true
    pause_step "Step 2 (Argo Workflows CI Pipeline)"
}

# ------------------------------------------------------------------------------
# Step 2: Continuous Integration (Argo Workflows DAG)
# ------------------------------------------------------------------------------
step_ci() {
    reset_screen
    echo -e "${CYAN}${BOLD}[STEP 2/4] Continuous Integration — Argo Workflows DAG (Commit Stage)${RESET}\n"
    echo -e "Pipeline stages defined in ${BOLD}.argo/workflows/ci-cd-pipeline.yaml${RESET}:"
    echo -e "  1. ${BOLD}clone-source:${RESET} Shallow-clone PUCMaps from Gitea and capture commit SHA"
    echo -e "  2. ${BOLD}Parallel QA:${RESET} Biome lint, API Jest tests, Web Vitest, Tile Rasterizer, Rust cargo tests, Terraform validate"
    echo -e "  3. ${BOLD}Parallel Kaniko Builds (7 images):${RESET} api, web, progress-streamer, and all 4 Lambda containers"
    echo -e "  4. ${BOLD}gitops-sync-trigger:${RESET} Commits updated image tags into argo-showcase overlays/${TARGET_ENV}"
    echo ""

    if [ "${SKIP_CI}" != "true" ]; then
        log_info "Applying Argo WorkflowTemplate 'pucmaps-ci-templates'..."
        kubectl apply -n argo -f "${PUCMAPS_ROOT}/.argo/workflows/pucmaps-ci-templates.yaml"

        log_info "Submitting PUCMaps CI/CD Workflow (target-env=${TARGET_ENV})..."
        WF_NAME=$(argo submit -n argo "${PUCMAPS_ROOT}/.argo/workflows/ci-cd-pipeline.yaml" \
            -p "target-env=${TARGET_ENV}" \
            -o name)
        log_ok "Submitted workflow: ${WF_NAME}"
        log_info "Watch in UI: https://localhost:2746/workflows/argo/${WF_NAME}"

        argo watch -n argo "${WF_NAME}" || true
        kubectl wait -n argo --for=condition=Completed "workflow/${WF_NAME}" --timeout=3600s
        PHASE=$(kubectl get workflow -n argo "${WF_NAME}" -o jsonpath='{.status.phase}')
        if [ "${PHASE}" != "Succeeded" ]; then
            log_err "Workflow ${WF_NAME} ended in phase '${PHASE}'."
            exit 1
        fi
        log_ok "Argo Workflow ${WF_NAME} succeeded!"
    else
        log_warn "SKIP_CI=true: Showing latest workflow status instead of submitting a new run."
        argo list -n argo
    fi
    pause_step "Step 3 (Argo CD GitOps Delivery)"
}

# ------------------------------------------------------------------------------
# Step 3: Continuous Delivery (Argo CD ApplicationSet & Kustomize)
# ------------------------------------------------------------------------------
step_cd() {
    reset_screen
    echo -e "${CYAN}${BOLD}[STEP 3/4] Continuous Delivery — Argo CD GitOps (Release Stage)${RESET}\n"
    echo -e "Argo CD reconciles ${BOLD}argocd/apps/02-pucmaps-applicationset/applicationset-pucmaps.yaml${RESET}:"
    echo -e "  • Generates ${BOLD}pucmaps-dev${RESET} and ${BOLD}pucmaps-prod${RESET} from Kustomize overlays"
    echo -e "  • Deploys PostgreSQL/PostGIS, Redis, Ministack (S3/SQS/SNS), OpenTelemetry + Zipkin,"
    echo -e "    PUCMaps Web/API/Progress-Streamer, and the 4 SQS-bridged Lambda worker pods"
    echo ""

    log_info "Applying Argo CD ApplicationSet 'pucmaps-environments'..."
    kubectl apply -f "${REPO_ROOT}/argocd/apps/02-pucmaps-applicationset/applicationset-pucmaps.yaml"

    sleep 3
    for app in pucmaps-dev pucmaps-prod; do
        kubectl annotate application -n argocd "${app}" argocd.argoproj.io/refresh=hard --overwrite 2>/dev/null || true
    done

    wait_for_argocd_app "pucmaps-dev" "pucmaps-dev"
    wait_for_argocd_app "pucmaps-prod" "pucmaps-prod"

    echo ""
    echo -e "${BLUE}Pods running in pucmaps-dev:${RESET}"
    kubectl get pods -n pucmaps-dev
    pause_step "Step 4 (Acceptance & Runtime Verification)"
}

# ------------------------------------------------------------------------------
# Step 4: Acceptance Tests & Observability Verification
# ------------------------------------------------------------------------------
step_verify() {
    reset_screen
    echo -e "${CYAN}${BOLD}[STEP 4/4] Acceptance & Runtime Verification${RESET}\n"

    local pf_addr host_label
    pf_addr=$(detect_pf_address)
    host_label=$(display_host)
    log_info "Starting port-forwards on ${pf_addr} for pucmaps-dev (Web :4200, Zipkin :9411)..."
    pkill -f "kubectl.*port-forward.*(4200|9411)" 2>/dev/null || true
    sleep 1
    nohup kubectl -n pucmaps-dev port-forward --address "${pf_addr}" svc/pucmaps-web 4200:8080 >/tmp/pucmaps-web-pf.log 2>&1 &
    nohup kubectl -n pucmaps-dev port-forward --address "${pf_addr}" svc/pucmaps-zipkin 9411:9411 >/tmp/pucmaps-zipkin-pf.log 2>&1 &
    sleep 3

    log_info "1. Verifying PUCMaps Web + API health..."
    curl -fsS -o /dev/null -w "Web HTTP %{http_code}\n" http://127.0.0.1:4200/
    HEALTH_OUT=$(curl -fsS http://127.0.0.1:4200/v1/health)
    echo "API /v1/health: ${HEALTH_OUT}"
    log_ok "Web and API verified!"

    echo ""
    log_info "2. Testing SQS-to-Lambda RIE bridge (sending smoke message to pucmaps-tile-download)..."
    kubectl -n pucmaps-dev exec deploy/pucmaps-lambda-asset-downloader -c sqs-bridge -- \
        node -e "
          import('node:crypto').then(async ({ default: crypto }) => {
            const endpoint = 'http://pucmaps-ministack:4566';
            const region = 'us-east-1';
            const body = JSON.stringify({
              QueueUrl: endpoint + '/000000000000/pucmaps-tile-download',
              MessageBody: JSON.stringify({ smoke: true })
            });
            const now = new Date();
            const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, '');
            const d = amzDate.slice(0, 8);
            const h = (s) => crypto.createHash('sha256').update(s).digest('hex');
            const m = (k, s) => crypto.createHmac('sha256', k).update(s).digest();
            const target = 'AmazonSQS.SendMessage';
            const ch = 'content-type:application/x-amz-json-1.0\nhost:pucmaps-ministack:4566\nx-amz-date:' + amzDate + '\nx-amz-target:' + target + '\n';
            const sh = 'content-type;host;x-amz-date;x-amz-target';
            const cr = 'POST\n/\n\n' + ch + '\n' + sh + '\n' + h(body);
            const cs = d + '/' + region + '/sqs/aws4_request';
            const sts = 'AWS4-HMAC-SHA256\n' + amzDate + '\n' + cs + '\n' + h(cr);
            const sig = crypto.createHmac('sha256', m(m(m(m('AWS4test', d), region), 'sqs'), 'aws4_request')).update(sts).digest('hex');
            const res = await fetch(endpoint + '/', {
              method: 'POST',
              headers: { 'Content-Type': 'application/x-amz-json-1.0', 'X-Amz-Date': amzDate, 'X-Amz-Target': target, Authorization: 'AWS4-HMAC-SHA256 Credential=test/' + cs + ', SignedHeaders=' + sh + ', Signature=' + sig },
              body
            });
            console.log('SQS SendMessage status:', res.status);
          });
        "
    sleep 3
    kubectl -n pucmaps-dev logs deploy/pucmaps-lambda-asset-downloader -c sqs-bridge --tail=10

    echo ""
    log_info "3. Checking Zipkin traces from pucmaps-api..."
    curl -fsS http://127.0.0.1:9411/api/v2/services && echo ""

    echo ""
    echo -e "${GREEN}══════════════════════════════════════════════════════════════════════${RESET}"
    echo -e "${GREEN}🎉 PUCMaps Full Showcase Running!${RESET}"
    echo -e "${GREEN}══════════════════════════════════════════════════════════════════════${RESET}"
    echo -e "  PUCMaps Web (dev): ${CYAN}http://${host_label}:4200${RESET}"
    echo -e "  Zipkin Traces:     ${CYAN}http://${host_label}:9411${RESET}"
    echo -e "  Argo Workflows:    ${CYAN}https://${host_label}:2746${RESET}"
    echo -e "  Argo CD:           ${CYAN}https://${host_label}:8080${RESET}"
    echo -e "  Gitea:             ${CYAN}http://${host_label}:3030${RESET}"
}

main() {
    step_overview
    step_ci
    step_cd
    step_verify
}

main "$@"
