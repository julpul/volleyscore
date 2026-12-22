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

kind-up: 
	kind create cluster --name $(CLUSTER)

kind-deploy:
	docker build -t volleyscore:dev .
	kind load docker-image volleyscore:dev --name $(CLUSTER)
	kubectl apply -f k8s/namespace.yaml
	kubectl -n $(NS) get secret volleyscore-db >/dev/null 2>&1 || \
		kubectl -n $(NS) create secret generic volleyscore-db --from-literal=password="$$(openssl rand -hex 16)"
	helm upgrade --install volleyscore charts/volleyscore -n $(NS) --set image.tag=dev --wait --timeout 3m

kind-forward:
	kubectl -n $(NS) port-forward svc/volleyscore 8080:80

kind-down: ## Delete the kind cluster
	kind delete cluster --name $(CLUSTER)

helm-lint:
	helm lint charts/volleyscore
	helm template volleyscore charts/volleyscore -n $(NS) > /dev/null

kind-uninstall:
	helm uninstall volleyscore -n $(NS)