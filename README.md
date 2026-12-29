# VolleyScore Platform

[![CI](https://github.com/julpul/volleyscore/workflows/CI/badge.svg)](https://github.com/julpul/volleyscore/actions/workflows/ci.yml)

A small API for volleyball match results (FastAPI + PostgreSQL).

The app is simple on purpose. I use this repo to learn everything around it:
containers, CI, infrastructure on AWS, Kubernetes and Helm.

## Run it

With Docker (app + Postgres):

```bash
docker compose up -d --build --wait
bash scripts/smoke_test.sh        # end-to-end check against the running stack
```

Without Docker (SQLite, needs [uv](https://docs.astral.sh/uv/)):

```bash
uv sync
uv run uvicorn app.main:app --reload    # http://localhost:8000/docs
uv run pytest -v
```

## API

| Endpoint | What it does |
|---|---|
| `GET /health` | Is the process alive? Does not touch the database. |
| `GET /ready` | Can it take traffic? Checks the database. |
| `GET /metrics` | Prometheus metrics. |
| `GET /matches` | Latest matches, newest first. |
| `POST /matches` | Add a result. Best of five: one team must win exactly 3 sets. |
| `GET /matches/{id}` | One match. |
| `DELETE /matches/{id}` | Remove a match. |
| `GET /stats` | Number of matches, home wins and away wins. |

## Kubernetes (Helm)

The app and Postgres are packaged as a Helm chart in `charts/volleyscore`.
The first iteration (plain `kubectl apply` manifests) is kept under the git tag `k8s-plain`.

```
charts/volleyscore/
  Chart.yaml               # chart metadata
  values.yaml              # image, replicas, resources, db, postgres, gateway, monitoring, autoscaling
  templates/app.yaml       # ConfigMap + Deployment (2 replicas, probes, limits) + Service
  templates/postgres.yaml  # headless Service + StatefulSet with a PVC
  templates/gateway.yaml   # Gateway + HTTPRoute, behind gateway.enabled
  templates/servicemonitor.yaml, prometheusrule.yaml   # scraping and alert, behind serviceMonitor.enabled
  templates/hpa.yaml       # HorizontalPodAutoscaler, behind autoscaling.enabled
k8s/                       # cluster-level resources, applied outside the chart
  namespace.yaml
  gatewayclass.yaml
monitoring/                # kube-prometheus-stack values and the Grafana dashboard
load/                      # k6 load test
```

### Run locally on kind

```bash
make start                              # cluster, monitoring, app and port-forwards, keep it running
make smoke URL=http://localhost:8080    # in a second terminal
make load-test                          # k6 traffic through the Gateway
make kind-down                          # delete the cluster
```

| Address | What is there |
|---|---|
| `http://localhost:8080/docs` | the API, through the Gateway |
| `http://localhost:9090` | Prometheus |
| `http://localhost:3000` | Grafana (user `admin`, password in the `monitoring-grafana` Secret) |

`make start` can be run again after a code change. For the app without monitoring and autoscaling,
use `make kind-up`, `make kind-deploy` and `make gateway-forward`.

`make kind-forward` skips the gateway and connects straight to the app Service.

### Traffic through the Gateway

```
localhost:8080 -> port-forward -> Envoy proxy (Gateway) -> HTTPRoute -> Service volleyscore -> pods
```

- `make kind-gateway` installs [Envoy Gateway](https://gateway.envoyproxy.io/) (Gateway API CRDs and the
  controller) and the `GatewayClass`. These are shared by the whole cluster, so they live outside the chart.
- The `Gateway` and `HTTPRoute` belong to the app and are part of the chart. They are off by default
  (`gateway.enabled=false`), because they need the CRDs. `make kind-deploy` turns them on.
- kind has no load balancer, so the `Gateway` shows `PROGRAMMED: False` and a port-forward is needed.

The database password lives in a Secret that `make kind-deploy` generates once per cluster,
outside the chart, so it never lands in git. In production this would come from HashiCorp Vault via External Secrets.

### Everyday operations

| Task | Command |
|---|---|
| Check the chart | `helm lint charts/volleyscore` |
| See the rendered YAML | `helm template volleyscore charts/volleyscore -n volleyscore` |
| Deploy a specific image | `helm upgrade volleyscore charts/volleyscore -n volleyscore --reuse-values --set image.tag=sha-abc123` |
| Scale | `... --set replicaCount=3` |
| Use an external database | `... --set postgres.enabled=false --set db.host=<host>` |
| History | `helm history volleyscore -n volleyscore` |
| Roll back | `helm rollback volleyscore <revision> -n volleyscore` |

### How a bad release is handled

The Deployment uses a rolling update with `maxUnavailable: 0` and a readiness probe on `/ready`.
A broken image (for example a tag that does not exist) never becomes Ready, so the old pods keep
serving traffic. `helm rollback` restores the previous revision as a new revision.

Postgres runs as a StatefulSet with a `volumeClaimTemplate`, so its data (`data-postgres-0`)
survives pod restarts and even reinstalling the release.

## Observability and autoscaling

```
k6 -> Envoy -> app pods (/metrics) <- Prometheus (ServiceMonitor) <- Grafana
kubelet -> metrics-server -> HPA -> Deployment replicas (2 to 5)
```

- Prometheus scrapes the app every 15 s. The dashboard in `monitoring/dashboards` shows traffic, errors, p95 and CPU,
  and is loaded into Grafana by `make kind-metrics`.
- `VolleyScoreHighErrorRate` fires when more than 5% of requests to `/matches` and `/stats` return 5xx for a minute.
  Alertmanager is off, so alerts are visible only in Prometheus.
- Known gap: when the database is down, pods become unready and Envoy answers with errors the app never sees,
  so this alert can miss a full outage.
- The HPA keeps average CPU at 70% of the request. It reads CPU from metrics-server, not from Prometheus.

### Load test

100 virtual users, k6, local kind cluster:

| | 2 pods | HPA, 5 pods (peak) | HPA, 5 pods (end of test) |
|---|---|---|---|
| Traffic | ~630/s | ~1600/s | ~890/s |
| p95 (measured in the app) | ~240 ms | ~40 ms | ~200 ms |

With 2 pods the bottleneck was the CPU limit (500m per pod). With 5 pods throughput dropped later in the run while the
pods stayed at their limit, most likely because the app, the database and k6 share one laptop. These numbers compare
the two setups. They are not the capacity of a real deployment.

Before, 2 pods at their CPU limit:

![Grafana dashboard with 2 pods](docs/img/dashboard-2-pods.png)

After, the HPA scales to 5 pods:

![Grafana dashboard with the HPA scaling to 5 pods](docs/img/dashboard-hpa.png)

The alert firing during a simulated database outage:

![VolleyScoreHighErrorRate firing in Prometheus](docs/img/alert-firing.png)

## CI

Every pull request and every push to `main` runs five jobs in GitHub Actions:

1. **test**: ruff and unit tests.
2. **iac**: `terraform fmt`, `terraform validate` and a Trivy config scan.
3. **integration**: starts the Compose stack and runs the smoke test against it.
4. **k8s**: lints the Helm chart, checks it with kubeconform, then installs it on a temporary kind cluster and runs the
   smoke test through the Gateway.
5. **image**: builds the image and scans it with Trivy. On `main` it is pushed to
   `ghcr.io/julpul/volleyscore` (linux/amd64).

## Roadmap

- [x] API with health, readiness and metrics endpoints
- [x] Multi-stage Docker image, Compose stack with Postgres
- [x] CI: lint, tests, smoke test, image scan, push to GHCR
- [x] Terraform: run it on AWS (EC2)
- [x] Kubernetes manifests, tested on kind (tag `k8s-plain`)
- [x] Helm chart: install, upgrade, rollback on kind
- [x] Gateway API with Envoy Gateway on kind
- [x] Autoscaling (HPA) under k6 load
- [x] Helm lint, kubeconform and a test deploy to kind in CI
- [x] Observability: Prometheus + Grafana (ServiceMonitor, RED dashboard, alert)
- [ ] Ansible: k3s and Envoy Gateway on EC2
- [ ] CD: GitHub Actions to AWS through OIDC, `helm upgrade` with rollback
