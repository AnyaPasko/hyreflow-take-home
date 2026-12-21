# make rebuild  -> rebuilds the whole database from raw/ (safe to run repeatedly)
.PHONY: rebuild up load transform report down psql

rebuild: up load transform report

up:
	docker compose up -d --wait db
	docker compose build app

# Drops and recreates the raw schema, then copies every file in raw/ into it as-is.
load:
	docker compose run --rm app python loader/load_raw.py

# Builds every dbt model and runs every test. Tables are rebuilt from scratch each time.
transform:
	docker compose run --rm app dbt build --project-dir dbt

# Builds the report and the case-study pages from the transformed data.
report:
	docker compose build app && docker compose run --rm app sh -c "python report/build_report.py && python case-study/build_story.py"

down:
	docker compose down -v

psql:
	docker compose exec db psql -U postgres -d analytics