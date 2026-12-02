#lets rung this :)

run:
	uvicorn app.main:app --reload
test: ## Run unit tests
	pytest -v
up:
	docker compose up -d --build --wait
smoke:
	bash scripts/smoke_test.sh $(URL)