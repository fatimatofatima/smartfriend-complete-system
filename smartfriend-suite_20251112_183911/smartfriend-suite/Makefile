.PHONY: info setup test run fmt

info:
	echo "ROOT=$(PWD)"; echo "python=$(command -v python3)"; echo "venv=.venv"

setup:
	python3 -m venv .venv && . .venv/bin/activate && pip -q install -U pip wheel
	. .venv/bin/activate && pip -q install -e .
	echo "OK"

fmt:
	command -v ruff >/dev/null 2>&1 && ruff format || echo "ruff not installed"

test:
	echo "no tests yet"

run:
	. .venv/bin/activate && python - <<'PY'
print("Suite ready. Implement main entrypoint under apps/smartfriend-api")
PY
