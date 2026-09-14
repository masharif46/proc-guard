SHELL := /usr/bin/env bash

.PHONY: check test install uninstall

check:
	bash -n bin/proc-guard
	bash -n scripts/install.sh
	bash -n scripts/uninstall.sh
	bash -n scripts/smoke-test.sh
	PROC_GUARD_CONFIG="$(CURDIR)/config/proc-guard.conf" ./bin/proc-guard --check-config
	@if command -v shellcheck >/dev/null 2>&1; then shellcheck bin/proc-guard scripts/*.sh; else echo "shellcheck not installed; skipping"; fi

test: check
	./scripts/smoke-test.sh

install:
	sudo ./scripts/install.sh

uninstall:
	sudo ./scripts/uninstall.sh
