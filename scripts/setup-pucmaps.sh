#!/usr/bin/env bash
# ==============================================================================
# scripts/setup-pucmaps.sh
# Bootstraps k3d + local OCI registry + Argo CD + Argo Workflows + in-cluster Gitea
# and seeds both PUCMaps and Argo Showcase repositories for live CI/CD.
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
RESET="\033[0m"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PUCMAPS_ROOT="${PUCMAPS_ROOT:-$(cd "${REPO_ROOT}/../pmg-es-2026-1-ti5-6904100-pucmaps" && pwd)}"

CLUSTER_NAME="${CLUSTER_NAME:-argo-showcase}"
REGISTRY_NAME="${REGISTRY_NAME:-k3d-registry.localhost}"
REGISTRY_PORT="${REGISTRY_PORT:-5000}"
ARGO_WORKFLOWS_VERSION="${ARGO_WORKFLOWS_VERSION:-v3.5.5}"

GITEA_USER="argo"
GITEA_PASS="argoshowcase"
GITEA_EMAIL="argo@argo-showcase.local"

log_info() { echo -e "${CYAN}ℹ [INFO]${RESET} $*"; }
log_ok()   { echo -e "${GREEN}✔ [OK]${RESET} $*"; }
log_warn() { echo -e "${YELLOW}⚠ [WARN]${RESET} $*"; }
log_err()  { echo -e "${RED}✖ [ERROR]${RESET} $*"; }

check_prerequisites() {
    for bin in docker kubectl k3d git curl jq; do
        if ! command -v "$bin" &>/dev/null; then
            log_err "Required command '$bin' not found in PATH. Run inside 'nix develop' or 'direnv exec .'."
            exit 1
        fi
    done
    if ! docker info &>/dev/null; then
        log_err "Docker daemon is not running or inaccessible."
        exit 1
    fi
    if [ ! -d "${PUCMAPS_ROOT}/code" ]; then
        log_err "PUCMaps repository not found at '${PUCMAPS_ROOT}'."
        exit 1
    fi
    log_ok "Prerequisites verified (docker, kubectl, k3d, git, PUCMaps repo)."
}

create_cluster_and_registry() {
    if ! docker ps -a --format '{{.Names}}' | grep -qx "${REGISTRY_NAME}"; then
        log_info "Creating local OCI registry '${REGISTRY_NAME}:${REGISTRY_PORT}'..."
        docker run -d --restart=always -p "127.0.0.1:${REGISTRY_PORT}:5000" --name "${REGISTRY_NAME}" registry:2 >/dev/null
        log_ok "Registry '${REGISTRY_NAME}:${REGISTRY_PORT}' created."
    else
        docker start "${REGISTRY_NAME}" >/dev/null 2>&1 || true
        log_warn "Registry container '${REGISTRY_NAME}' already exists."
    fi

    local provider="${CLUSTER_PROVIDER:-auto}"
    if [ "$provider" = "auto" ]; then
        if kubectl cluster-info &>/dev/null && kubectl config current-context 2>/dev/null | grep -Eq "(k3d|kind)-${CLUSTER_NAME}"; then
            provider="existing"
        elif command -v kind &>/dev/null; then
            # kind works reliably on both rootful and rootless Docker (incl. Btrfs overlayfs)
            provider="kind"
        elif command -v k3d &>/dev/null; then
            provider="k3d"
        else
            log_err "Neither 'kind' nor 'k3d' found in PATH."
            exit 1
        fi
    fi

    if [ "$provider" = "existing" ]; then
        log_warn "Active cluster '$(kubectl config current-context)' already running."
    elif [ "$provider" = "kind" ]; then
        if kind get clusters 2>/dev/null | grep -qx "${CLUSTER_NAME}"; then
            log_warn "kind cluster '${CLUSTER_NAME}' already exists."
        else
            log_info "Creating kind cluster '${CLUSTER_NAME}'..."
            local kind_cfg
            kind_cfg=$(mktemp /tmp/kind-config-XXXXXX.yaml)
            cat <<'EOF' > "$kind_cfg"
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
networking:
  kubeProxyMode: "nftables"
containerdConfigPatches:
- |-
  [plugins."io.containerd.cri.v1.images".registry]
    config_path = "/etc/containerd/certs.d"
EOF
            kind create cluster --name "${CLUSTER_NAME}" --config "$kind_cfg" --wait 120s
            rm -f "$kind_cfg"
            log_ok "kind cluster '${CLUSTER_NAME}' created."
        fi
        kind export kubeconfig --name "${CLUSTER_NAME}" >/dev/null 2>&1 || true
        kubectl config use-context "kind-${CLUSTER_NAME}" >/dev/null 2>&1 || true

        # Connect local OCI registry to kind network and configure containerd + CoreDNS
        docker network connect kind "${REGISTRY_NAME}" 2>/dev/null || true
        local reg_ip
        reg_ip=$(docker inspect -f '{{.NetworkSettings.Networks.kind.IPAddress}}' "${REGISTRY_NAME}")
        for node in $(kind get nodes --name "${CLUSTER_NAME}"); do
            docker exec "$node" sh -c "mkdir -p '/etc/containerd/certs.d/${REGISTRY_NAME}:${REGISTRY_PORT}' && cat <<EOF > '/etc/containerd/certs.d/${REGISTRY_NAME}:${REGISTRY_PORT}/hosts.toml'
[host.\"http://${REGISTRY_NAME}:${REGISTRY_PORT}\"]
EOF"
        done

        # Add registry host entry to CoreDNS so in-cluster pods (Kaniko) resolve k3d-registry.localhost
        kubectl apply -f - <<EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: local-registry-hosting
  namespace: kube-public
data:
  localRegistryHosting.v1: |
    host: "localhost:${REGISTRY_PORT}"
    help: "https://kind.sigs.k8s.io/docs/user/local-registry/"
EOF
        local coredns_cm
        coredns_cm=$(kubectl -n kube-system get cm coredns -o json)
        if ! echo "$coredns_cm" | jq -e '.data.Corefile | contains("k3d-registry.localhost")' >/dev/null; then
            echo "$coredns_cm" | jq --arg ip "$reg_ip" --arg host "$REGISTRY_NAME" '
                .data.Corefile |= sub("kubernetes cluster\\.local"; "hosts {\n           " + $ip + " " + $host + "\n           fallthrough\n        }\n        kubernetes cluster.local")
            ' | kubectl apply -f -
            kubectl -n kube-system rollout restart deployment/coredns
            kubectl -n kube-system rollout status deployment/coredns --timeout=60s
        fi
        log_ok "Configured kind containerd + CoreDNS for '${REGISTRY_NAME}:${REGISTRY_PORT}' (${reg_ip})."
    elif [ "$provider" = "k3d" ]; then
        if k3d cluster list 2>/dev/null | grep -q "^${CLUSTER_NAME}\b"; then
            log_warn "k3d cluster '${CLUSTER_NAME}' already exists."
        else
            log_info "Creating k3d cluster '${CLUSTER_NAME}' with registry '${REGISTRY_NAME}:${REGISTRY_PORT}'..."
            k3d cluster create "${CLUSTER_NAME}" --registry-use "${REGISTRY_NAME}:${REGISTRY_PORT}" --wait
            log_ok "k3d cluster '${CLUSTER_NAME}' created."
        fi
        k3d kubeconfig merge "${CLUSTER_NAME}" -d -s >/dev/null 2>&1 || true
        kubectl config use-context "k3d-${CLUSTER_NAME}" >/dev/null 2>&1 || true
    fi
}

install_argo_cd() {
    log_info "Installing Argo CD in 'argocd' namespace..."
    kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
    kubectl apply --server-side --force-conflicts -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
    kubectl -n argocd wait --for=condition=available deployment/argocd-server --timeout=300s
    kubectl -n argocd wait --for=condition=available deployment/argocd-repo-server --timeout=300s
    log_ok "Argo CD is ready."
}

install_argo_workflows() {
    log_info "Installing Argo Workflows (${ARGO_WORKFLOWS_VERSION}) in 'argo' namespace..."
    kubectl create namespace argo --dry-run=client -o yaml | kubectl apply -f -
    kubectl apply -n argo -f "https://github.com/argoproj/argo-workflows/releases/download/${ARGO_WORKFLOWS_VERSION}/quick-start-minimal.yaml"
    kubectl -n argo set image deployment/minio main=cgr.dev/chainguard/minio:latest 2>/dev/null || true

    # Ensure default serviceaccount has executor permissions for workflowtaskresults & pods
    cat <<'EOF' | kubectl apply -f -
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: argo-workflow-executor
  namespace: argo
rules:
  - apiGroups: [""]
    resources: ["pods"]
    verbs: ["get", "watch", "patch"]
  - apiGroups: [""]
    resources: ["pods/log"]
    verbs: ["get", "watch"]
  - apiGroups: ["argoproj.io"]
    resources: ["workflowtaskresults"]
    verbs: ["create", "patch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: argo-workflow-executor-default
  namespace: argo
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: argo-workflow-executor
subjects:
  - kind: ServiceAccount
    name: default
    namespace: argo
EOF

    kubectl -n argo wait --for=condition=available deployment/argo-server --timeout=300s
    kubectl -n argo wait --for=condition=available deployment/workflow-controller --timeout=300s
    kubectl -n argo wait --for=condition=available deployment/minio --timeout=300s
    log_ok "Argo Workflows & MinIO are ready."
}

install_gitea() {
    log_info "Deploying in-cluster Gitea in 'gitea' namespace..."
    kubectl create namespace gitea --dry-run=client -o yaml | kubectl apply -f -

    cat <<'EOF' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: gitea
  namespace: gitea
spec:
  replicas: 1
  selector:
    matchLabels:
      app: gitea
  template:
    metadata:
      labels:
        app: gitea
    spec:
      containers:
        - name: gitea
          image: gitea/gitea:1.22-rootless
          ports:
            - containerPort: 3000
              name: http
          env:
            - name: GITEA__database__DB_TYPE
              value: "sqlite3"
            - name: GITEA__database__PATH
              value: "/var/lib/gitea/data/gitea.db"
            - name: GITEA__security__INSTALL_LOCK
              value: "true"
            - name: GITEA__server__HTTP_PORT
              value: "3000"
            - name: GITEA__server__DOMAIN
              value: "gitea-http.gitea.svc.cluster.local"
            - name: GITEA__server__ROOT_URL
              value: "http://gitea-http.gitea.svc.cluster.local:3000/"
            - name: GITEA__service__DISABLE_REGISTRATION
              value: "false"
          volumeMounts:
            - name: data
              mountPath: /var/lib/gitea
          readinessProbe:
            httpGet:
              path: /api/v1/version
              port: 3000
            initialDelaySeconds: 5
            periodSeconds: 5
          resources:
            requests:
              cpu: 50m
              memory: 128Mi
            limits:
              memory: 512Mi
      volumes:
        - name: data
          emptyDir: {}
---
apiVersion: v1
kind: Service
metadata:
  name: gitea-http
  namespace: gitea
spec:
  selector:
    app: gitea
  ports:
    - name: http
      port: 3000
      targetPort: 3000
EOF

    kubectl -n gitea wait --for=condition=available deployment/gitea --timeout=300s
    log_ok "Gitea pod is ready."

    log_info "Configuring Gitea user '${GITEA_USER}'..."
    kubectl -n gitea exec deploy/gitea -- gitea admin user create \
        --username "${GITEA_USER}" \
        --password "${GITEA_PASS}" \
        --email "${GITEA_EMAIL}" \
        --admin 2>/dev/null || log_warn "Gitea user '${GITEA_USER}' already exists."

    kubectl -n argo create secret generic gitea-credentials \
        --from-literal=username="${GITEA_USER}" \
        --from-literal=password="${GITEA_PASS}" \
        --dry-run=client -o yaml | kubectl apply -f -

    # Register GitOps repo secret in Argo CD
    cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Secret
metadata:
  name: repo-argo-showcase
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: repository
stringData:
  type: git
  url: http://gitea-http.gitea.svc.cluster.local:3000/${GITEA_USER}/argo-showcase.git
  username: ${GITEA_USER}
  password: ${GITEA_PASS}
EOF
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

start_port_forwards() {
    local pf_addr
    pf_addr=$(detect_pf_address)
    log_info "Starting background port-forwards on ${pf_addr} (Argo CD :8080, Argo Workflows :2746, Gitea :3030)..."
    pkill -f "kubectl.*port-forward.*(8080|2746|3030)" 2>/dev/null || true
    sleep 1

    nohup kubectl -n argocd port-forward --address "${pf_addr}" svc/argocd-server 8080:443 >/tmp/argocd-pf.log 2>&1 &
    nohup kubectl -n argo port-forward --address "${pf_addr}" svc/argo-server 2746:2746 >/tmp/argo-wf-pf.log 2>&1 &
    nohup kubectl -n gitea port-forward --address "${pf_addr}" svc/gitea-http 3030:3000 >/tmp/gitea-pf.log 2>&1 &
    sleep 3

    until curl -fsS http://127.0.0.1:3030/api/v1/version >/dev/null 2>&1; do
        sleep 1
    done
    log_ok "Port-forwards active on ${pf_addr}."
}

seed_gitea_repos() {
    log_info "Creating Gitea repositories ('pucmaps' and 'argo-showcase')..."
    for repo in pucmaps argo-showcase; do
        curl -sS -o /dev/null -w "%{http_code}" \
            -u "${GITEA_USER}:${GITEA_PASS}" \
            -H "Content-Type: application/json" \
            -d "{\"name\":\"${repo}\",\"private\":false,\"auto_init\":false}" \
            "http://127.0.0.1:3030/api/v1/user/repos" | grep -Eq "^(201|409)$" || true
    done

    local tmp_pucmaps
    tmp_pucmaps=$(mktemp -d /tmp/seed-pucmaps-XXXXXX)
    local tmp_argo
    tmp_argo=$(mktemp -d /tmp/seed-argo-XXXXXX)

    log_info "Seeding 'pucmaps' repository to Gitea (excluding node_modules/dist/target)..."
    tar -C "${PUCMAPS_ROOT}" \
        --exclude='./.git' \
        --exclude='*/node_modules' \
        --exclude='*/dist' \
        --exclude='*/target' \
        --exclude='*/.angular' \
        -cf - .argo code .gitattributes README.md | tar -C "$tmp_pucmaps" -xf -

    (
        cd "$tmp_pucmaps"
        rm -f .gitattributes
        git init -b main >/dev/null
        git config user.name "seed"
        git config user.email "seed@argo-showcase.local"
        git add -A
        git commit -m "Seed PUCMaps for Argo Workflows CI" >/dev/null
        git push --no-verify -f "http://${GITEA_USER}:${GITEA_PASS}@127.0.0.1:3030/${GITEA_USER}/pucmaps.git" main >/dev/null
    )
    log_ok "Seeded 'pucmaps' -> http://127.0.0.1:3030/${GITEA_USER}/pucmaps"

    log_info "Seeding 'argo-showcase' repository to Gitea..."
    tar -C "${REPO_ROOT}" \
        --exclude='./.git' \
        --exclude='./.direnv' \
        -cf - argocd scripts flake.nix README.md | tar -C "$tmp_argo" -xf -

    (
        cd "$tmp_argo"
        git init -b main >/dev/null
        git config user.name "seed"
        git config user.email "seed@argo-showcase.local"
        git add -A
        git commit -m "Seed Argo Showcase GitOps manifests" >/dev/null
        git push -f "http://${GITEA_USER}:${GITEA_PASS}@127.0.0.1:3030/${GITEA_USER}/argo-showcase.git" main >/dev/null
    )
    log_ok "Seeded 'argo-showcase' -> http://127.0.0.1:3030/${GITEA_USER}/argo-showcase"
    rm -rf "$tmp_pucmaps" "$tmp_argo"
}

print_summary() {
    local host_label
    host_label=$(display_host)
    ARGOCD_PWD=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d 2>/dev/null || echo "unknown")
    echo ""
    echo -e "${GREEN}══════════════════════════════════════════════════════════════════════${RESET}"
    echo -e "${GREEN}🎉 PUCMaps + Argo Ecosystem Bootstrap Complete!${RESET}"
    echo -e "${GREEN}══════════════════════════════════════════════════════════════════════${RESET}"
    echo -e "  Argo CD UI:        ${CYAN}https://${host_label}:8080${RESET}  (admin / ${ARGOCD_PWD})"
    echo -e "  Argo Workflows UI: ${CYAN}https://${host_label}:2746${RESET}"
    echo -e "  Gitea Git UI:      ${CYAN}http://${host_label}:3030${RESET}   (${GITEA_USER} / ${GITEA_PASS})"
    echo -e "  Local Registry:    ${CYAN}${REGISTRY_NAME}:${REGISTRY_PORT}${RESET}"
    echo ""
    echo -e "  Next step: ${GREEN}bash scripts/demo-pucmaps.sh${RESET}"
    echo ""
}

main() {
    check_prerequisites
    create_cluster_and_registry
    install_argo_cd
    install_argo_workflows
    install_gitea
    start_port_forwards
    seed_gitea_repos
    print_summary
}

main "$@"
