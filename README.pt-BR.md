<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/header/graph.svg?title=Argo+Showcase&subtitle=CI%2FCD+e+GitOps+Cloud+Native+do+PUCMaps+com+Argo+Workflows+%2B+Argo+CD&align=left&font=geist-mono&mode=dark" />
    <img alt="Argo Showcase" src="https://shieldcn.dev/header/graph.svg?title=Argo+Showcase&subtitle=CI%2FCD+e+GitOps+Cloud+Native+do+PUCMaps+com+Argo+Workflows+%2B+Argo+CD&align=left&font=geist-mono&mode=light" />
  </picture>
</p>

<p align="center">
  <a href="README.md">English</a> · <b>Português (BR)</b>
</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/stars/BGLuis/argo-showcase.svg?variant=secondary&size=sm&mode=dark" /><img alt="GitHub Stars" src="https://shieldcn.dev/github/stars/BGLuis/argo-showcase.svg?variant=secondary&size=sm&mode=light" /></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/forks/BGLuis/argo-showcase.svg?variant=secondary&size=sm&mode=dark" /><img alt="GitHub Forks" src="https://shieldcn.dev/github/forks/BGLuis/argo-showcase.svg?variant=secondary&size=sm&mode=light" /></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/watchers/BGLuis/argo-showcase.svg?variant=secondary&size=sm&mode=dark" /><img alt="Watchers" src="https://shieldcn.dev/github/watchers/BGLuis/argo-showcase.svg?variant=secondary&size=sm&mode=light" /></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/contributors/BGLuis/argo-showcase.svg?theme=emerald&size=sm&mode=dark" /><img alt="Contributors" src="https://shieldcn.dev/github/contributors/BGLuis/argo-showcase.svg?theme=emerald&size=sm&mode=light" /></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/license/BGLuis/argo-showcase.svg?variant=ghost&size=sm&mode=dark" /><img alt="License" src="https://shieldcn.dev/github/license/BGLuis/argo-showcase.svg?variant=ghost&size=sm&mode=light" /></picture>
</p>

<p align="center">
  <img alt="Kubernetes" src="https://img.shields.io/badge/Kubernetes-326CE5?style=flat&logo=kubernetes&logoColor=white" />
  <img alt="Argo Workflows" src="https://img.shields.io/badge/Argo_Workflows-EF7B42?style=flat&logo=argo&logoColor=white" />
  <img alt="Argo CD" src="https://img.shields.io/badge/Argo_CD-EF7B42?style=flat&logo=argo&logoColor=white" />
  <img alt="Kustomize" src="https://img.shields.io/badge/Kustomize-326CE5?style=flat&logo=kubernetes&logoColor=white" />
  <img alt="Nix" src="https://img.shields.io/badge/Nix_Flakes-5277C3?style=flat&logo=nixos&logoColor=white" />
  <img alt="Bash" src="https://img.shields.io/badge/Bash-4EAA25?style=flat&logo=gnubash&logoColor=white" />
</p>

---

# 📖 Sobre

O **Argo Showcase** é uma demonstração auto-contida de CI/CD e GitOps em Kubernetes construída para a plataforma de microsserviços **PUCMaps** (`pmg-es-2026-1-ti5-6904100-pucmaps`). Ele integra todo o ciclo de entrega cloud-native em um cluster `kind` (ou `k3d`) local com servidor Git **Gitea** embarcado e registry OCI local:

1. **Argo Workflows (CI):** Executa um pipeline DAG nativo em contêineres (`pucmaps/.argo/workflows/`) com checkout do código, validações paralelas de qualidade (Biome, Jest, Vitest, Cargo Test, Terraform), builds multi-estágio sem privilégios root via Kaniko para todos os 7 serviços, passagem de artefatos no MinIO e commit automático de tags GitOps.
2. **Argo CD (CD / GitOps):** Implanta o PUCMaps de forma declarativa nos ambientes `pucmaps-dev` e `pucmaps-prod` usando overlays Kustomize, **App of Apps** (`01-pucmaps-app-of-apps`) e **ApplicationSet** (`02-pucmaps-applicationset`), incluindo PostgreSQL/PostGIS/pgRouting, Redis, Ministack (S3/SQS/SNS), uma ponte sidecar SQS-to-Lambda RIE para os 4 workers Lambda e observabilidade com OpenTelemetry Collector + Zipkin.

---

# 🏗️ Arquitetura e Fluxo GitOps

```text
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                            INTEGRAÇÃO CONTÍNUA (Argo Workflows)                        │
│                                                                                        │
│   Gitea (pucmaps) ──➔ [ clone-source ] ──➔ DAG Paralelo de QA                          │
│                                            • lint-biome / lint-terraform               │
│                                            • test-api / test-web / test-tile-rasterizer│
│                                            • test-vector-tile-gen / xml-to-pbf         │
│                                                   │                                    │
│                                                   ▼                                    │
│                         Builds Kaniko Paralelos (7 imagens OCI -> registry :5000)      │
│                         • pucmaps-api, pucmaps-web, pucmaps-progress-streamer          │
│                         • 4 imagens Lambda (asset-downloader, tile-rasterizer,         │
│                           vector-tile-generator, xml-to-pbf-converter)                 │
│                                                   │                                    │
│                                                   ▼                                    │
│                                   [ gitops-sync-trigger ]                              │
│                            Comita tags de imagem no Gitea (argo-showcase)              │
└───────────────────────────────────────────────────┬────────────────────────────────────┘
                                                    │
                                              Commit Tag Git
                                                    │
┌───────────────────────────────────────────────────▼────────────────────────────────────┐
│                              ENTREGA CONTÍNUA (Argo CD)                                │
│                                                                                        │
│        Manifests GitOps (argocd/pucmaps/overlays/{dev,prod})                           │
│                           │                                                            │
│             ┌─────────────┴─────────────┐                                              │
│             ▼                           ▼                                              │
│   01-pucmaps-app-of-apps      02-pucmaps-applicationset                                │
│   (Camadas com sync-wave:     (Gerador multi-ambiente:                                 │
│    infra -> observability      pucmaps-dev & pucmaps-prod)                             │
│    -> core -> lambdas)                  │                                              │
│                                         ▼                                              │
│     • Web (Nginx SPA + Proxy Reverso) & API (NestJS + gRPC)                            │
│     • Progress Streamer (SSE) & 4 Pods Lambda com Sidecar SQS-to-RIE                   │
│     • PostgreSQL/PostGIS, Redis, Ministack (S3/SQS/SNS), OTEL Collector & Zipkin       │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

---

# 💻 Primeiros Passos

### Pré-requisitos

- [Docker](https://docs.docker.com/engine/install/)
- [Nix](https://nixos.org/download/) com Flakes habilitado + [direnv](https://direnv.net/) (fornece `kubectl`, `kind`, `k3d`, `kustomize`, `argo`, `argocd`, `helm`, `awscli2`, `jq`)
- Repositório `pmg-es-2026-1-ti5-6904100-pucmaps` no diretório irmão de `argo-showcase` (ou defina `PUCMAPS_ROOT=/caminho/para/pucmaps`)

### 1. Carregar o Ambiente Reprodutível

```bash
direnv allow .
# ou sem direnv:
nix --extra-experimental-features "nix-command flakes" develop
```

### 2. Provisionar Cluster Local, Ecossistema Argo e Gitea

```bash
bash scripts/setup-pucmaps.sh
```

O script cria o cluster `kind` `argo-showcase` com registry OCI local (`k3d-registry.localhost:5000`), instala Argo CD e Argo Workflows (com MinIO), sobe o Gitea no cluster, envia os repositórios `pucmaps` e `argo-showcase` e inicia os port-forwards dos painéis.

### 3. Executar a Demonstração Guiada

```bash
# Modo interativo (limpa a tela e aguarda [ENTER] entre cada etapa)
bash scripts/demo-pucmaps.sh

# Modo automático sem pausas
bash scripts/demo-pucmaps.sh --auto

# Pular o build de CI quando as imagens já estiverem no registry (ideal para apresentações)
SKIP_CI=true bash scripts/demo-pucmaps.sh
```

### Painéis Locais

| Serviço | URL Local | Credenciais / Observações |
| :--- | :--- | :--- |
| **Argo CD UI** | [https://localhost:8080](https://localhost:8080) | Usuário: `admin`<br>Senha: exibida pelo `setup-pucmaps.sh` |
| **Argo Workflows UI** | [https://localhost:2746](https://localhost:2746) | Autenticação do servidor (sem token no ambiente local) |
| **Gitea Git UI** | [http://localhost:3030](http://localhost:3030) | Usuário: `argo` / Senha: `argoshowcase` |
| **PUCMaps Web (`dev`)** | [http://localhost:4200](http://localhost:4200) | Faz proxy de `/v1/`, `/stream` e `/pucmaps-bucket-maps/` |
| **Zipkin Traces (`dev`)** | [http://localhost:9411](http://localhost:9411) | Recebe traces da `pucmaps-api` via `pucmaps-otel-collector` |

---

# 🎯 Estrutura Argo CD e Kustomize

Todos os manifests Kubernetes do PUCMaps estão em [`argocd/pucmaps/`](argocd/pucmaps/) e [`argocd/apps/`](argocd/apps/):

- [`argocd/pucmaps/base/infra/`](argocd/pucmaps/base/infra/): PostgreSQL (`pgrouting/pgrouting:16-3.5-4.0`), Redis (`redis:7.2-alpine`), Ministack (`S3/SQS/SNS`) e Job PostSync `pucmaps-ministack-init`.
- [`argocd/pucmaps/base/observability/`](argocd/pucmaps/base/observability/): OpenTelemetry Collector e Zipkin.
- [`argocd/pucmaps/base/core/`](argocd/pucmaps/base/core/): `pucmaps-api`, `pucmaps-web`, `pucmaps-progress-streamer`, ConfigMap e Secret.
- [`argocd/pucmaps/base/lambdas/`](argocd/pucmaps/base/lambdas/): ConfigMap do sidecar genérico `pucmaps-sqs-rie-bridge` + os 4 Deployments Lambda (`asset-downloader`, `tile-rasterizer`, `vector-tile-generator`, `xml-to-pbf-converter`).
- [`argocd/pucmaps/overlays/dev/`](argocd/pucmaps/overlays/dev/) e [`argocd/pucmaps/overlays/prod/`](argocd/pucmaps/overlays/prod/): Namespaces (`pucmaps-dev`, `pucmaps-prod`), escalonamento de réplicas e tags de imagem gerenciadas via GitOps.
- [`argocd/apps/01-pucmaps-app-of-apps/`](argocd/apps/01-pucmaps-app-of-apps/root-application.yaml): Root Application gerenciando as aplicações filhas por camadas com *sync waves*.
- [`argocd/apps/02-pucmaps-applicationset/`](argocd/apps/02-pucmaps-applicationset/applicationset-pucmaps.yaml): `ApplicationSet` que gera `pucmaps-dev` e `pucmaps-prod` com sincronização automática, *prune* e *self-heal*.

Validar a saída do Kustomize localmente:
```bash
kustomize build argocd/pucmaps/overlays/dev
kustomize build argocd/pucmaps/overlays/prod
```

---

# 🧹 Limpeza do Ambiente

Para encerrar os port-forwards, remover o cluster local e excluir o registry:

```bash
bash scripts/teardown.sh
```

---

# 🤝 Contribuidores

<a href="https://github.com/BGLuis/argo-showcase/graphs/contributors">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/contributors/BGLuis/argo-showcase.svg?title=false&preset=transparent&border=false&mode=dark" />
    <img alt="Contributors" src="https://shieldcn.dev/contributors/BGLuis/argo-showcase.svg?title=false&preset=transparent&border=false&mode=light" />
  </picture>
</a>

---

# 📄 Licença

Distribuído sob a licença [MIT](LICENSE).
