#!/usr/bin/env bash
# ==============================================================================
# scripts/teardown.sh
# Limpeza completa do cluster local Argo Showcase e port-forwards em segundo plano
# ==============================================================================

set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

BOLD="\033[1m"
GREEN="\033[1;32m"
CYAN="\033[1;36m"
YELLOW="\033[1;33m"
MAGENTA="\033[1;35m"
RESET="\033[0m"

CLUSTER_NAME="${CLUSTER_NAME:-argo-showcase}"

echo -e "${MAGENTA}╔══════════════════════════════════════════════════════════════════════╗${RESET}"
echo -e "${MAGENTA}║              ARGO SHOWCASE: LIMPEZA E ENCERRAMENTO                   ║${RESET}"
echo -e "${MAGENTA}╚══════════════════════════════════════════════════════════════════════╝${RESET}"
echo ""

# 1. Encerrar processos de port-forward em segundo plano
echo -e "${CYAN}ℹ [INFO]${RESET} Verificando processos kubectl port-forward ativos..."
pkill -f "kubectl.*port-forward.*(8080|2746|3030|4200|4201|9411)" 2>/dev/null && echo -e "${GREEN}✔ [OK]${RESET} Port-forwards encerrados." || true
rm -f /tmp/argocd-pf.log /tmp/argo-wf-pf.log /tmp/gitea-pf.log /tmp/pucmaps-web-pf.log /tmp/pucmaps-zipkin-pf.log

DELETED_LOCAL=false

# 2. Verificar cluster k3d
if command -v k3d &>/dev/null; then
    if k3d cluster list 2>/dev/null | grep -q "^${CLUSTER_NAME}\b"; then
        echo -e "${CYAN}ℹ [INFO]${RESET} Removendo cluster k3d '${CLUSTER_NAME}'..."
        k3d cluster delete "${CLUSTER_NAME}"
        DELETED_LOCAL=true
        echo -e "${GREEN}✔ [OK]${RESET} Cluster k3d '${CLUSTER_NAME}' removido."
    fi
    if k3d registry list 2>/dev/null | grep -q "^k3d-registry.localhost\b"; then
        echo -e "${CYAN}ℹ [INFO]${RESET} Removendo registry k3d 'k3d-registry.localhost'..."
        k3d registry delete k3d-registry.localhost || true
        echo -e "${GREEN}✔ [OK]${RESET} Registry k3d removido."
    fi
fi

# 3. Verificar cluster kind
if command -v kind &>/dev/null; then
    if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}\$"; then
        echo -e "${CYAN}ℹ [INFO]${RESET} Removendo cluster kind '${CLUSTER_NAME}'..."
        kind delete cluster --name "${CLUSTER_NAME}"
        DELETED_LOCAL=true
        echo -e "${GREEN}✔ [OK]${RESET} Cluster kind '${CLUSTER_NAME}' removido."
    fi
fi

# 3b. Remover contêiner de registry local se ainda estiver presente
if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx "k3d-registry.localhost"; then
    docker rm -f k3d-registry.localhost >/dev/null 2>&1 || true
    echo -e "${GREEN}✔ [OK]${RESET} Contêiner do registry 'k3d-registry.localhost' removido."
fi

# 4. Se nenhum cluster local foi removido e houver contexto externo ativo, oferecer remoção dos namespaces
if [ "$DELETED_LOCAL" = false ]; then
    CURRENT_CONTEXT=$(kubectl config current-context 2>/dev/null || echo "none")
    if [[ "$CURRENT_CONTEXT" != "none" && "$CURRENT_CONTEXT" != *"k3d-"* && "$CURRENT_CONTEXT" != *"kind-"* ]]; then
        echo -e "${YELLOW}⚠ [AVISO]${RESET} O contexto atual do kubectl é '${CURRENT_CONTEXT}' (cluster externo)."
        read -p "Deseja remover os namespaces do showcase (pucmaps-dev, pucmaps-prod, pucmaps-appofapps, gitea, argo, argocd)? (s/N): " -r CONFIRM
        if [[ "$CONFIRM" =~ ^[SsYy]$ ]]; then
            kubectl delete namespace pucmaps-dev pucmaps-prod pucmaps-appofapps gitea argo argocd --ignore-not-found=true
            echo -e "${GREEN}✔ [OK]${RESET} Namespaces removidos de '${CURRENT_CONTEXT}'."
        fi
    fi
fi

echo ""
echo -e "${GREEN}══════════════════════════════════════════════════════════════════════${RESET}"
echo -e "${GREEN}✔ Limpeza concluída com sucesso! Todos os recursos foram liberados.${RESET}"
echo -e "${GREEN}══════════════════════════════════════════════════════════════════════${RESET}"
