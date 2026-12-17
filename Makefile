.PHONY: env up test down logs

# Genera .env con credenciales aleatorias (no sobrescribe uno existente)
env:
	./scripts/generate-env.sh

up: env
	docker compose up -d --build --wait

test:
	docker compose run --rm tester /tests/integration.sh

down:
	docker compose down -v

logs:
	docker compose logs -f --tail=200
