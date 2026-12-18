# make rebuild  -> rebuilds the whole database from raw/ (safe to run repeatedly)
.PHONY: rebuild up load transform down psql

rebuild: up load transform

up:
	docker compose up -d --wait db
	docker compose build app

# Drops and recreates the raw schema, then copies every file in raw/ into it as-is.
load:
	docker compose run --rm app python loader/load_raw.py

# Builds every dbt model and runs every test. Tables are rebuilt from scratch each time.
transform:
	docker compose run --rm app dbt build --project-dir dbt

down:
	docker compose down -v

psql:
	docker compose exec db psql -U postgres -d analytics