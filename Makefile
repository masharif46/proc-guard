SHELL := /usr/bin/env bash

.PHONY: check test install uninstall

check:
	python3 -I -c 'import pathlib; compile(pathlib.Path("bin/proc-guard").read_bytes(), "bin/proc-guard", "exec")'
	@for script in scripts/*.sh; do bash -n "$$script" || exit; done
	@tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; cp config/proc-guard.conf "$$tmp"; chmod 0600 "$$tmp"; ./bin/proc-guard --config "$$tmp" --check-config
	@if command -v shellcheck >/dev/null 2>&1; then shellcheck scripts/*.sh; else echo "shellcheck not installed; skipping"; fi

test: check
	python3 -B -m unittest discover -s tests -v
	./scripts/smoke-test.sh

install:
	sudo ./scripts/install.sh

uninstall:
	sudo ./scripts/uninstall.sh
