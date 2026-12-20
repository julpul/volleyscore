# Shortcuts for everyday commands. Run `make help` to list them.
.DEFAULT_GOAL := help
URL ?= http://localhost:8000
CLUSTER := volleyscore
NS := volleyscore

.PHONY: help run lint test up down smoke kind-up kind-deploy kind-forward kind-down

help: ## Show available commands
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-13s %s\n", $$1, $$2}'

# ---------- Python ----------
run: ## Run the API locally on SQLite
	uv run uvicorn app.main:app --reload

lint: ## Ruff lint and format check
	uv run ruff check . && uv run ruff format --check .

test: ## Unit tests
	uv run pytest -v

# ---------- Docker Compose ----------
up: ## Start app + Postgres in Docker
	docker compose up -d --build --wait

down: ## Stop the stack and remove volumes
	docker compose down -v

smoke: ## End-to-end check: make smoke URL=http://...
	bash scripts/smoke_test.sh $(URL)

# ---------- Kubernetes (kind) ----------
kind-up: ## Create a local kind cluster
	kind create cluster --name $(CLUSTER)

kind-deploy: ## Build image, load it into kind, create Secret, apply manifests
	docker build -t volleyscore:dev .
	kind load docker-image volleyscore:dev --name $(CLUSTER)
	kubectl apply -f k8s/namespace.yaml
	kubectl -n $(NS) get secret volleyscore-db >/dev/null 2>&1 || \
		kubectl -n $(NS) create secret generic volleyscore-db --from-literal=password="$$(openssl rand -hex 16)"
	kubectl apply -f k8s/
	kubectl -n $(NS) rollout status statefulset/postgres --timeout=180s
	kubectl -n $(NS) rollout status deploy/volleyscore --timeout=180s

kind-forward: ## Expose the app on http://localhost:8080
	kubectl -n $(NS) port-forward svc/volleyscore 8080:80

kind-down: ## Delete the kind cluster
	kind delete cluster --name $(CLUSTER)
