# Shortcuts for everyday commands. Run `make help` to list them.
.DEFAULT_GOAL := help
URL ?= http://localhost:8000
CLUSTER := volleyscore
NS := volleyscore
EG_VERSION := v1.10.1
KPS_VERSION := 96.9.4
MONITORING ?= false
METRICS_SERVER_VERSION := 3.14.0
HPA ?= false
K8S_VERSION := 1.37.0
PROM_OPERATOR_VERSION := v0.96.0
PROM_CRDS := https://raw.githubusercontent.com/prometheus-operator/prometheus-operator/$(PROM_OPERATOR_VERSION)/example/prometheus-operator-crd
ALL_FEATURES := --set gateway.enabled=true --set serviceMonitor.enabled=true --set autoscaling.enabled=true

.PHONY: help run lint test up down smoke kind-up kind-gateway kind-deploy kind-forward \
	gateway-forward kind-down helm-lint kind-uninstall \
	kind-metrics prometheus-forward grafana-forward forward-all load-test start \
	kind-metrics-server kubeconform kind-monitoring-crds

help: 
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-13s %s\n", $$1, $$2}'

# ---------- Python ----------
run: ## Run the API locally on SQLite
	uv run uvicorn app.main:app --reload

lint:
	uv run ruff check . && uv run ruff format --check .

test:
	uv run pytest -v

up:
	docker compose up -d --build --wait

down:
	docker compose down -v

smoke:
	bash scripts/smoke_test.sh $(URL)

start: ## Start everything: cluster, monitoring, app, port-forwards
	kind get clusters | grep -qx $(CLUSTER) || $(MAKE) kind-up
	kubectl config use-context kind-$(CLUSTER)
	$(MAKE) kind-metrics
	$(MAKE) kind-metrics-server
	$(MAKE) kind-deploy MONITORING=true HPA=true
	$(MAKE) forward-all

kind-up: 
	kind create cluster --name $(CLUSTER)

kind-gateway: 
	helm upgrade --install eg oci://docker.io/envoyproxy/gateway-helm \
		--version $(EG_VERSION) -n envoy-gateway-system --create-namespace --wait --timeout 5m
	kubectl apply -f k8s/gatewayclass.yaml

kind-metrics:
	helm upgrade --install monitoring oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
		--version $(KPS_VERSION) -n monitoring --create-namespace \
		-f monitoring/values.yaml --wait --timeout 10m
	kubectl -n monitoring create configmap volleyscore-dashboard \
		--from-file=monitoring/dashboards/Volleyscore.json --dry-run=client -o yaml | \
		kubectl label --local -f - grafana_dashboard=1 -o yaml | kubectl apply -f -

kind-monitoring-crds:
	kubectl apply --server-side -f $(PROM_CRDS)/monitoring.coreos.com_servicemonitors.yaml
	kubectl apply --server-side -f $(PROM_CRDS)/monitoring.coreos.com_prometheusrules.yaml

kind-metrics-server:
	helm upgrade --install metrics-server metrics-server \
		--repo https://kubernetes-sigs.github.io/metrics-server/ \
		--version $(METRICS_SERVER_VERSION) -n kube-system \
		--set 'args={--kubelet-insecure-tls}' --wait --timeout 3m

prometheus-forward:
	kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090

grafana-forward:
	kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80

kind-deploy: kind-gateway ## Install the gateway, build the image, deploy the chart
	docker build -t volleyscore:dev .
	kind load docker-image volleyscore:dev --name $(CLUSTER)
	kubectl apply -f k8s/namespace.yaml
	kubectl -n $(NS) get secret volleyscore-db >/dev/null 2>&1 || \
		kubectl -n $(NS) create secret generic volleyscore-db --from-literal=password="$$(openssl rand -hex 16)"
	helm upgrade --install volleyscore charts/volleyscore -n $(NS) \
		--set image.tag=dev --set gateway.enabled=true \
		--set serviceMonitor.enabled=$(MONITORING) \
		--set autoscaling.enabled=$(HPA) --wait --timeout 3m
	kubectl -n $(NS) rollout restart deployment/volleyscore
	kubectl -n $(NS) rollout status deployment/volleyscore --timeout 3m

kind-forward:
	kubectl -n $(NS) port-forward svc/volleyscore 8080:80

gateway-forward:
	kubectl -n envoy-gateway-system port-forward $$(kubectl -n envoy-gateway-system get svc \
		-l gateway.envoyproxy.io/owning-gateway-namespace=$(NS),gateway.envoyproxy.io/owning-gateway-name=volleyscore \
		-o name) 8080:80

forward-all:
	$(MAKE) -j3 gateway-forward prometheus-forward grafana-forward

load-test: ## Run the k6 load test through the Gateway (needs gateway-forward)
	k6 run load/matches.js

kind-down: ## Delete the kind cluster
	kind delete cluster --name $(CLUSTER)

helm-lint:
	helm lint charts/volleyscore
	helm lint charts/volleyscore $(ALL_FEATURES)
	helm template volleyscore charts/volleyscore -n $(NS) > /dev/null
	helm template volleyscore charts/volleyscore -n $(NS) $(ALL_FEATURES) > /dev/null

kubeconform: ## Check the rendered chart against Kubernetes and CRD schemas
	helm template volleyscore charts/volleyscore -n $(NS) $(ALL_FEATURES) | \
		kubeconform -strict -summary -kubernetes-version $(K8S_VERSION) \
		-schema-location default \
		-schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'

kind-uninstall:
	helm uninstall volleyscore -n $(NS)
