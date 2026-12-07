<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/header/graph.svg?title=Argo+Showcase&subtitle=PUCMaps+Cloud+Native+CI%2FCD+%26+GitOps+with+Argo+Workflows+%2B+Argo+CD&align=left&font=geist-mono&mode=dark" />
    <img alt="Argo Showcase" src="https://shieldcn.dev/header/graph.svg?title=Argo+Showcase&subtitle=PUCMaps+Cloud+Native+CI%2FCD+%26+GitOps+with+Argo+Workflows+%2B+Argo+CD&align=left&font=geist-mono&mode=light" />
  </picture>
</p>

<p align="center">
  <b>English</b> · <a href="README.pt-BR.md">Português (BR)</a>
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

# 📖 About

**Argo Showcase** is a self-contained, production-style Kubernetes CI/CD and GitOps demonstration built for the **PUCMaps** microservices platform (`pmg-es-2026-1-ti5-6904100-pucmaps`). It bridges the full cloud-native software delivery lifecycle on a local `kind` (or `k3d`) cluster with an in-cluster **Gitea** Git server and local OCI registry:

1. **Argo Workflows (CI):** Runs a container-native DAG pipeline (`pucmaps/.argo/workflows/`) covering source checkout, parallel QA checks (Biome, Jest, Vitest, Cargo Test, Terraform), rootless multi-stage Kaniko OCI builds for all 7 services, MinIO artifact passing, and automated GitOps tag commits.
2. **Argo CD (CD / GitOps):** Declaratively deploys PUCMaps across `pucmaps-dev` and `pucmaps-prod` using Kustomize overlays, **App of Apps** (`01-pucmaps-app-of-apps`), and **ApplicationSet** (`02-pucmaps-applicationset`), including PostgreSQL/PostGIS/pgRouting, Redis, Ministack (S3/SQS/SNS), an SQS-to-Lambda RIE sidecar bridge for all 4 Lambda workers, and OpenTelemetry Collector + Zipkin observability.

---

# 🏗️ Architecture & GitOps Flow

```text
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                            CONTINUOUS INTEGRATION (Argo Workflows)                     │
│                                                                                        │
│   Gitea (pucmaps) ──➔ [ clone-source ] ──➔ Parallel QA DAG                             │
│                                            • lint-biome / lint-terraform               │
│                                            • test-api / test-web / test-tile-rasterizer│
│                                            • test-vector-tile-gen / xml-to-pbf         │
│                                                   │                                    │
│                                                   ▼                                    │
│                         Parallel Kaniko Builds (7 OCI images -> local registry :5000)  │
│                         • pucmaps-api, pucmaps-web, pucmaps-progress-streamer          │
│                         • 4 Lambda images (asset-downloader, tile-rasterizer,          │
│                           vector-tile-generator, xml-to-pbf-converter)                 │
│                                                   │                                    │
│                                                   ▼                                    │
│                                   [ gitops-sync-trigger ]                              │
│                            Commits image tags to Gitea (argo-showcase)                 │
└───────────────────────────────────────────────────┬────────────────────────────────────┘
                                                    │
                                              Git Commit Tag
                                                    │
┌───────────────────────────────────────────────────▼────────────────────────────────────┐
│                              CONTINUOUS DELIVERY (Argo CD)                             │
│                                                                                        │
│        GitOps Manifests (argocd/pucmaps/overlays/{dev,prod})                           │
│                           │                                                            │
│             ┌─────────────┴─────────────┐                                              │
│             ▼                           ▼                                              │
│   01-pucmaps-app-of-apps      02-pucmaps-applicationset                                │
│   (Sync-wave layered apps:    (Multi-env generator:                                    │
│    infra -> observability      pucmaps-dev & pucmaps-prod)                             │
│    -> core -> lambdas)                  │                                              │
│                                         ▼                                              │
│     • Web (Nginx SPA + Reverse Proxy) & API (NestJS + gRPC)                            │
│     • Progress Streamer (SSE) & 4 SQS-to-Lambda RIE Worker Pods                        │
│     • PostgreSQL/PostGIS, Redis, Ministack (S3/SQS/SNS), OTEL Collector & Zipkin       │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

---

# 💻 Getting Started

### Prerequisites

- [Docker](https://docs.docker.com/engine/install/)
- [Nix](https://nixos.org/download/) with Flakes enabled + [direnv](https://direnv.net/) (provides `kubectl`, `kind`, `k3d`, `kustomize`, `argo`, `argocd`, `helm`, `awscli2`, `jq`)
- The sibling `pmg-es-2026-1-ti5-6904100-pucmaps` repository cloned next to `argo-showcase` (or pass `PUCMAPS_ROOT=/path/to/pucmaps`)

### 1. Enter the Reproducible Toolchain

```bash
direnv allow .
# or without direnv:
nix --extra-experimental-features "nix-command flakes" develop
```

### 2. Bootstrap the Local Cluster, Argo Ecosystem & Gitea

```bash
bash scripts/setup-pucmaps.sh
```

This creates the `argo-showcase` `kind` cluster with a local OCI registry (`k3d-registry.localhost:5000`), installs Argo CD and Argo Workflows (with MinIO), deploys in-cluster Gitea, seeds both `pucmaps` and `argo-showcase` repositories, and starts dashboard port-forwards.

### 3. Run the Interactive Guided Showcase

```bash
# Interactive mode (clears screen and pauses for [ENTER] between each step)
bash scripts/demo-pucmaps.sh

# Non-interactive automated run
bash scripts/demo-pucmaps.sh --auto

# Skip the full CI build when images are already built (ideal for live demos)
SKIP_CI=true bash scripts/demo-pucmaps.sh
```

### Local Dashboards

| Service | Local URL | Credentials / Notes |
| :--- | :--- | :--- |
| **Argo CD UI** | [https://localhost:8080](https://localhost:8080) | Username: `admin`<br>Password: printed by `setup-pucmaps.sh` |
| **Argo Workflows UI** | [https://localhost:2746](https://localhost:2746) | Server auth mode (no token required) |
| **Gitea Git UI** | [http://localhost:3030](http://localhost:3030) | Username: `argo` / Password: `argoshowcase` |
| **PUCMaps Web (`dev`)** | [http://localhost:4200](http://localhost:4200) | Proxies `/v1/`, `/stream`, and `/pucmaps-bucket-maps/` |
| **Zipkin Traces (`dev`)** | [http://localhost:9411](http://localhost:9411) | Receives traces from `pucmaps-api` via `pucmaps-otel-collector` |

---

# 🎯 Argo CD & Kustomize Structure

All PUCMaps Kubernetes manifests live under [`argocd/pucmaps/`](argocd/pucmaps/) and [`argocd/apps/`](argocd/apps/):

- [`argocd/pucmaps/base/infra/`](argocd/pucmaps/base/infra/): PostgreSQL (`pgrouting/pgrouting:16-3.5-4.0`), Redis (`redis:7.2-alpine`), Ministack (`S3/SQS/SNS`), and `pucmaps-ministack-init` PostSync Job.
- [`argocd/pucmaps/base/observability/`](argocd/pucmaps/base/observability/): OpenTelemetry Collector and Zipkin.
- [`argocd/pucmaps/base/core/`](argocd/pucmaps/base/core/): `pucmaps-api`, `pucmaps-web`, `pucmaps-progress-streamer`, ConfigMap, and Secret.
- [`argocd/pucmaps/base/lambdas/`](argocd/pucmaps/base/lambdas/): Generic `pucmaps-sqs-rie-bridge` sidecar ConfigMap + the 4 Lambda worker Deployments (`asset-downloader`, `tile-rasterizer`, `vector-tile-generator`, `xml-to-pbf-converter`).
- [`argocd/pucmaps/overlays/dev/`](argocd/pucmaps/overlays/dev/) & [`argocd/pucmaps/overlays/prod/`](argocd/pucmaps/overlays/prod/): Environment namespaces (`pucmaps-dev`, `pucmaps-prod`), replica scaling, and GitOps-managed image tags.
- [`argocd/apps/01-pucmaps-app-of-apps/`](argocd/apps/01-pucmaps-app-of-apps/root-application.yaml): Root Application managing layered child Applications with sync waves.
- [`argocd/apps/02-pucmaps-applicationset/`](argocd/apps/02-pucmaps-applicationset/applicationset-pucmaps.yaml): `ApplicationSet` generating `pucmaps-dev` and `pucmaps-prod` with automated sync, prune, and self-heal.

Validate Kustomize output locally:
```bash
kustomize build argocd/pucmaps/overlays/dev
kustomize build argocd/pucmaps/overlays/prod
```

---

# 🧹 Teardown & Cleanup

To stop port-forwards, delete the cluster, and remove the local registry container:

```bash
bash scripts/teardown.sh
```

---

# 🤝 Contributors

<a href="https://github.com/BGLuis/argo-showcase/graphs/contributors">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/contributors/BGLuis/argo-showcase.svg?title=false&preset=transparent&border=false&mode=dark" />
    <img alt="Contributors" src="https://shieldcn.dev/contributors/BGLuis/argo-showcase.svg?title=false&preset=transparent&border=false&mode=light" />
  </picture>
</a>

---

# 📄 License

Distributed under the [MIT](LICENSE) license.
