# Local platform lab

[![Lab](https://github.com/DevOpsDerek/kind-argocd-platform-lab/actions/workflows/lab.yml/badge.svg)](https://github.com/DevOpsDerek/kind-argocd-platform-lab/actions/workflows/lab.yml)

A small Kubernetes platform that runs on your laptop for free. One command creates the cluster, and Argo CD installs everything else from Git: policies, monitoring, and a service that uses the [golden path](https://github.com/DevOpsDerek/platform-golden-paths).

Every change to this repository tests the policies, builds the whole lab from nothing, then breaks it on purpose and times the recovery.

## Start it

You need Docker with 8 GB of memory, plus [kind](https://kind.sigs.k8s.io/) 0.24 or newer, kubectl, Helm and jq.

```bash
git clone https://github.com/DevOpsDerek/kind-argocd-platform-lab.git
cd kind-argocd-platform-lab
./scripts/lab.sh create      # about four minutes, and safe to run again
./scripts/lab.sh teardown    # delete everything
```

## What it builds

```mermaid
flowchart LR
    git[(Git)] --> argo[Argo CD]
    argo --> kyverno[Kyverno policies]
    argo --> mon[Prometheus, Grafana<br/>and OpenTelemetry]
    argo --> tenants[Two team namespaces]
    argo --> svc[Golden path service]
    kyverno -.->|checks| svc
    kyverno -.->|checks| tenants
    svc -->|metrics| mon
    mon --> alert[Alerts]
```

| Part | What to notice |
| --- | --- |
| **Argo CD** | Installs everything from `gitops/`, in order, and undoes manual changes |
| **Golden path service** | Comes from its own repository, as a real team's would |
| **Kyverno** | Refuses unsafe pods |
| **Team namespaces** | Each has its own admin, quota, default limits and network rules |
| **Monitoring** | Collects from every namespace, with a [guide to following a signal](docs/observability-runbook.md) |

## Try breaking it

```bash
kyverno test tests/kyverno       # test the policies without a cluster
./scripts/validate-policies.sh   # unsafe pods are refused by the real one
./scripts/game-day.sh            # rehearse an outage and time the recovery
```

From the [first rehearsal](docs/incidents/2026-12-23-scaled-to-zero.md):

| What was measured | Result |
| --- | --- |
| Argo CD undid a manual change | 1 second |
| An outage it could **not** see was caught by an alert | 117 seconds |
| Service healthy after following the runbook | 7 seconds |

The write-up explains why Argo CD reported everything as fine during a full outage.

## Look around

| To open | Run | Then go to |
| --- | --- | --- |
| Argo CD | `kubectl -n argocd port-forward svc/argocd-server 8081:443` | <https://localhost:8081> |
| Grafana | `kubectl -n observability port-forward svc/lab-observability-grafana 3000:80` | <http://localhost:3000> |
| The service | `kubectl -n golden-path-demo port-forward svc/secure-service 9898` | <http://localhost:9898> |

The username for both dashboards is `admin`. To get the passwords:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl -n observability get secret lab-observability-grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

## Use your own fork

```bash
BOOTSTRAP_REPO_URL="https://github.com/<you>/<fork>.git" \
BOOTSTRAP_REPO_REVISION="<branch>" \
./scripts/lab.sh create
```

## How this differs from production

- One node, so it cannot show a node or zone failing.
- Namespaces separate teams but share a kernel and a control plane. That is not enough for teams that do not trust each other.
- Passwords are generated for local use. Use something like Key Vault with External Secrets for real ones, and never commit them.
- The policies use Kyverno's `ClusterPolicy`, which Kyverno has marked for replacement by newer policy types. Moving them is the next upgrade to plan.

For the Azure version of this platform, see [azure-platform-terraform](https://github.com/DevOpsDerek/azure-platform-terraform).

## Licence

[MIT](LICENSE)
