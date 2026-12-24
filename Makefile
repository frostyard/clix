.PHONY: all clean fmt lint lint-version-check verify test test-race test-cover coverage-check test-coverage-check release-check tidy check ci bump help

# Go commands
GO := go
GOFMT := gofmt
# Pinned golangci-lint release, read from mise.toml — the single source of
# every tool pin (core ADR-0043): `mise install` provisions it locally, in CI
# (jdx/mise-action), and on Snowcat workers, verified against mise.lock.
# Bump it there in a dedicated commit; never edit this line.
GOLANGCI_LINT_VERSION := $(strip $(shell sed -n 's/^golangci-lint = "\(.*\)"/\1/p' mise.toml))
# The Go release this module is built with, from go.mod's `go` line — the
# only Go pin (baseline B11, core ADR-0043; actions/setup-go and mise read the
# same line, and go.mod has no toolchain line). golangci-lint must be built
# with a Go of at least this language version (MAJOR.MINOR), or its embedded
# gofmt and typechecker disagree with the toolchain; a patch release changes
# neither, so the patch is not compared. An empty GO_LANGUAGE (no readable
# `go` line) fails lint-version-check.
GO_VERSION := $(strip $(shell sed -n 's/^go \([0-9][0-9.]*\)[[:space:]]*$$/\1/p' go.mod))
GO_LANGUAGE := $(strip $(shell printf '%s\n' "$(GO_VERSION)" | grep -Ex '[0-9]+\.[0-9]+(\.[0-9]+)?' | cut -d. -f1,2))
GOFILES := $(shell find . -type f -name '*.go' -not -path "./vendor/*")

all: fmt lint test

## fmt: Format Go source files
fmt:
	$(GOFMT) -w $(GOFILES)

## lint: Run linter (fails if mise.toml pins no golangci-lint, if not installed, or warns if the installed version differs from the pin)
lint:
	@test -n "$(GOLANGCI_LINT_VERSION)" || { echo "mise.toml pins no golangci-lint"; exit 1; }
	@if command -v golangci-lint >/dev/null 2>&1; then \
		installed="$$(golangci-lint version --short 2>/dev/null)"; \
		if [ -n "$$installed" ] && [ "$$installed" != "$(GOLANGCI_LINT_VERSION)" ]; then \
			echo "warning: golangci-lint $$installed installed, mise.toml pins $(GOLANGCI_LINT_VERSION); results may differ"; \
		fi; \
		echo "golangci-lint run"; \
		golangci-lint run; \
	else \
		echo "golangci-lint $(GOLANGCI_LINT_VERSION) not installed; provision every pinned tool with:"; \
		echo "mise install"; \
		exit 1; \
	fi

## lint-version-check: Fail unless the installed golangci-lint is the mise.toml pin and was built with a Go minor no older than go.mod's go line
lint-version-check:
	@test -n "$(GOLANGCI_LINT_VERSION)" || { echo "mise.toml pins no golangci-lint"; exit 1; }
	@test -n "$(GO_LANGUAGE)" || { echo "go.mod has no readable go line (go 1.MINOR.PATCH, the only Go pin; core ADR-0043)"; exit 1; }
	@installed="$$(golangci-lint version --short 2>/dev/null)" || { echo "golangci-lint $(GOLANGCI_LINT_VERSION) is required (not installed; run: mise install)"; exit 1; }; \
	if [ "$$installed" != "$(GOLANGCI_LINT_VERSION)" ]; then echo "expected golangci-lint $(GOLANGCI_LINT_VERSION), found $$installed (run: mise install)"; exit 1; fi; \
	built="$$(golangci-lint version 2>/dev/null | sed -n 's/.*built with go\([0-9.]*\).*/\1/p')"; \
	builtlang="$$(printf '%s\n' "$$built" | cut -d. -f1,2)"; \
	if [ -n "$$built" ] && [ "$$(printf '%s\n%s\n' "$(GO_LANGUAGE)" "$$builtlang" | sort -V | head -1)" != "$(GO_LANGUAGE)" ]; then \
		echo "golangci-lint $(GOLANGCI_LINT_VERSION) was built with go$$built, older than go.mod's go$(GO_LANGUAGE): bump golangci-lint first (core ADR-0043)"; exit 1; fi

## test: Run tests (writes coverage.out for the clix package across every test package)
test:
	$(GO) test -v -coverprofile=coverage.out -covermode=atomic -coverpkg=github.com/frostyard/clix ./...

## test-race: Run tests under the race detector (mirrors the CI Race Detection job)
test-race:
	$(GO) test -race ./...

## coverage-check: Enforce the 95.0% total statement-coverage floor on coverage.out (scripts/check-coverage.sh)
coverage-check:
	./scripts/check-coverage.sh coverage.out 95.0

## test-coverage-check: Self-test scripts/check-coverage.sh against fixture profiles
test-coverage-check:
	./scripts/test-coverage-check.sh

## test-cover: Run tests with coverage
test-cover:
	$(GO) test -coverprofile=coverage.out ./...
	$(GO) tool cover -html=coverage.out -o coverage.html

## release-check: Validate .goreleaser.yaml (skips if goreleaser is not installed)
release-check:
	@if command -v goreleaser >/dev/null 2>&1; then \
		echo "goreleaser check -f .goreleaser.yaml"; \
		goreleaser check -f .goreleaser.yaml; \
	else \
		echo "goreleaser not installed, skipping"; \
	fi

## tidy: Tidy go modules
tidy:
	$(GO) mod tidy

## clean: Remove generated artifacts
clean:
	rm -f coverage.out coverage.html
	$(GO) clean

## verify: Credential-free, non-mutating gate (what a read-only reviewer runs): tidy diff, gofmt -l, vet, lint at the exact pin, tests
verify:
	@echo "==> verify: go.mod is tidy"
	$(GO) mod tidy -diff
	@echo "==> verify: gofmt"
	@unformatted="$$($(GOFMT) -l $(GOFILES))"; \
	if [ -n "$$unformatted" ]; then echo "$$unformatted"; echo "gofmt: files need formatting (run make fmt)"; exit 1; fi
	@echo "==> verify: go vet"
	$(GO) vet ./...
	@echo "==> verify: golangci-lint $(GOLANGCI_LINT_VERSION) (built with go >= $(GO_LANGUAGE))"
	@$(MAKE) --no-print-directory lint-version-check
	golangci-lint run
	@echo "==> verify: tests"
	$(GO) test ./...

## check: Run fmt, lint, test, and the coverage floor
# Grade only after test has successfully written this run's profile.
check: fmt lint test test-coverage-check
	@$(MAKE) --no-print-directory coverage-check

# `ci` is this repository's canonical local gate (core ADR-0022, ADR-0044), not
# a reproduction of the GitHub Actions workflow. It runs `make verify` first
# (tidy diff, gofmt, vet, lint at the pin, tests) as a prerequisite, then its
# own steps sequentially, and stops at the first failure: docs integrity
# (`node scripts/check-docs.mjs`, the Docs integrity job's command) ahead of
# the costly race and coverage checks, then the race detector, the
# coverage-instrumented tests, the coverage-floor script self-test and the
# 95.0% floor. The CI `Unit Tests` job runs `make ci` (core ADR-0073 form 1),
# so the gate a developer runs and the one GitHub runs are the same command.
# Two workflow jobs have no counterpart here — Security Scan (govulncheck) and
# Release config (goreleaser) — and the workflow's jobs declare no `needs:`,
# so there is no CI ordering for this target to mirror. Keep this comment, the
# `## ci` help line, AGENTS.md's Commands block, and docs/org-adrs.md's
# ADR-0022, ADR-0044 and ADR-0073 entries saying the same thing.
## ci: Canonical local gate, sequential and fail-fast — `make verify` first as a prerequisite (tidy diff, gofmt, vet, lint at the pin, tests), then docs integrity (`node scripts/check-docs.mjs`), the race detector, the coverage-instrumented tests, the coverage-floor script self-test and the 95.0% floor; the CI Unit Tests job runs this target (core ADR-0022, ADR-0044, ADR-0073 form 1)
ci: verify
	@echo "==> ci: docs integrity"
	@node scripts/check-docs.mjs
	@echo "==> ci: race detector"
	@$(MAKE) --no-print-directory test-race
	@echo "==> ci: tests with coverage"
	@$(MAKE) --no-print-directory test
	@echo "==> ci: self-test the coverage floor script"
	@$(MAKE) --no-print-directory test-coverage-check
	@echo "==> ci: coverage floor"
	@$(MAKE) --no-print-directory coverage-check

## bump: Tag and push next version (requires clean tree and svu)
bump:
	@$(MAKE) check
	@if [ -n "$$(git status --porcelain)" ]; then \
		echo "Working directory not clean. Commit changes, or stash them with 'git stash --include-untracked' (a plain stash leaves untracked files), then rerun."; \
		exit 1; \
	fi
	@version=$$(svu next) || exit $$?; \
		[ -n "$$version" ] || { echo "svu next returned an empty version" >&2; exit 1; }; \
		git tag -a "$$version" -m "Version $$version" || exit $$?; \
		echo "Tagged $$version"; \
		git push --no-follow-tags origin "refs/tags/$$version"

## help: Show this help message
help:
	@echo "Usage: make [target]"
	@echo ""
	@echo "Targets:"
	@sed -n 's/^## //p' $(MAKEFILE_LIST) | column -t -s ':'
