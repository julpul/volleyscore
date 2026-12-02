#lets rung this :)

run:
	uvicorn app.main:app --reload
test: ## Run unit tests
	pytest -v