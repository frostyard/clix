# frostyard/clix

`github.com/frostyard/clix` is a CLI convenience module for Frostyard tools.
It wraps charm.land/fang/v2 and spf13/cobra with standardized version
injection, common flags, JSON output helpers, and a reporter factory, so
individual CLIs only define their own commands and business logic. Start at
[docs/README.md](docs/README.md); read
[docs/design/overview.md](docs/design/overview.md) for codebase context before
performing tasks.

This file (`AGENTS.md`) is the CANONICAL agent instructions — `CLAUDE.md`,
`GEMINI.md`, `.cursorrules`, and `.github/copilot-instructions.md` are
symlinks to it, and `.claude/skills` symlinks to `.agents/skills/`
([ADR-0001](docs/adr/0001-acmm-conformance-via-canonical-aliases.md); pattern
from
[frostyard/core ADR-0002](https://github.com/frostyard/core/blob/main/docs/adr/0002-agent-portable-instruction-surface.md),
[ADR-0018](https://github.com/frostyard/core/blob/main/docs/adr/0018-org-wide-agent-instruction-and-knowledge-surfaces.md),
and
[ADR-0029](https://github.com/frostyard/core/blob/main/docs/adr/0029-acmm-conformance-via-canonical-aliases.md)).
Edit only the canonical paths; keep content tool-agnostic. Conformance alias
symlinks are listed in ADR-0001, as amended by
[ADR-0002](docs/adr/0002-give-contributors-their-own-guide.md) — edit their
canonical targets, never the aliases. [CONTRIBUTING.md](CONTRIBUTING.md) stays
a regular file here, whatever an older synced skill says.

## Skills (follow these for common tasks)

Step-by-step procedures live in [.agents/skills/](.agents/skills/) (synced
from frostyard/core — edit them there, not here); follow them rather than
improvising, whichever agent you are:

- **Structuring, building, testing, or releasing this repo the frostyard Go
  way** → [.agents/skills/frostyard-go-repo/SKILL.md](.agents/skills/frostyard-go-repo/SKILL.md)
- **Maintaining the `docs/` tree (four-category shape, index, migrations)**
  → [.agents/skills/frostyard-repo-docs/SKILL.md](.agents/skills/frostyard-repo-docs/SKILL.md)
- **Hive ACMM conformance / agentic-fleet prerequisites** →
  [.agents/skills/frostyard-acmm-conformance/SKILL.md](.agents/skills/frostyard-acmm-conformance/SKILL.md)
  — canonical aliases per ADR-0001, never duplicated content

## Getting started

### Prerequisites

- **Go 1.27.5** (`go.mod`'s `go 1.27.5` line is the only Go pin; CI's
  `actions/setup-go`, `mise`, and Snowcat workers all read it, and `go.mod`
  has no `toolchain` line — baseline row B11, core ADR-0043). It is also the
  minimum Go for a module that imports clix.
- `make`
- [`mise`](https://mise.jdx.dev/) to provision every other pinned tool:
  `mise install` reads [`mise.toml`](mise.toml) and verifies each download
  against [`mise.lock`](mise.lock) (core ADR-0043). Today that is
  [`golangci-lint`](https://golangci-lint.run/) v2 for `make lint`
  (configured by [`.golangci.yml`](.golangci.yml)); the Makefile reads the
  pin from `mise.toml`, fails with `mise install` when the binary is absent,
  warns when the installed version differs, and fails on findings; CI
  installs the same lock through `jdx/mise-action`
- Install [`svu`](https://github.com/caarlos0/svu) on `PATH` for `make bump`.
  See [Releases and dependencies](#releases-and-dependencies).
- **Node ≥ 20** for `make ci`, whose docs-integrity step runs
  `node scripts/check-docs.mjs`

clix is a library: there is no binary to build or install. Building and
testing needs nothing beyond the Go toolchain (the e2e suite builds its own
throwaway consumer program with `go build`).

## Commands

```bash
make test            # run all tests (unit tests + tests/e2e/); writes coverage.out for the clix package
make test-race       # run all tests under the race detector (mirrors the CI Race Detection job)
make lint            # run golangci-lint (.golangci.yml; fails if not installed,
                     # warns if not the golangci-lint pin in mise.toml)
make check           # fmt + lint + test + coverage floor (developer gate: may format)
make verify          # tidy diff, gofmt -l, vet, lint at the mise.toml pin, tests
                     # (credential-free, non-mutating: what a read-only reviewer runs)
make ci              # the canonical gate: `verify` first, then docs integrity, race, coverage tests and the 95.0% floor (what CI runs)
make coverage-check  # enforce the 95.0% statement-coverage floor and reject any 0.0%-covered
                     # function on coverage.out (scripts/check-coverage.sh)
make test-coverage-check   # self-test scripts/check-coverage.sh with fixture profiles
make test-cover      # tests with coverage report (coverage.html)
make fmt             # format Go source files
make tidy            # go mod tidy
make clean           # remove generated artifacts
make bump            # tag next semver with svu and push (the tag push publishes the release)
make help            # list all targets
go test -v -run TestName ./...  # run a single test
go test -v ./tests/e2e/...      # end-to-end suite alone
node scripts/check-docs.mjs     # docs-integrity gate (index, links, aliases, CI inventory; make ci step)
```

`make verify` / `make check` / `make ci` is core ADR-0044's gate triad:
`make verify` is the credential-free, non-mutating gate a read-only reviewer
runs, `make check` the developer gate that may format, and `make ci` the
canonical gate (it runs `verify` as its prerequisite, then docs integrity,
the race detector, the coverage tests and the 95.0% floor) that CI's Unit
Tests job runs (core ADR-0022, ADR-0073 form 1). Run `make ci` before
pushing or opening a pull request; `make check` is the optional formatting
and developer loop. CI additionally runs the security scan and release
config validation, which have no `make` counterpart.

## Architecture

Single flat package `clix` with five source files:

- **clix.go** — `App` struct with `Run()` and `VersionString()`. Wires up fang.Execute with version string and signal handling; `Run()` returns an error (never panics) if the root command or any subcommand (any depth) already defines one of clix's reserved flags (`--json`, `--verbose`/`-v`, `--dry-run`/`-n`, `--silent`/`-s`).
- **errors.go** — `errorHandler`, the fang error handler `RunContext` installs
  with `fang.WithErrorHandler`: on a terminal it keeps one line per line of a
  multi-line error (the width wrap applies per line), leaves a leading flag
  uncapitalized, and adds a closing period only when the text needs one; a
  writer that is not a terminal (a pipe, a journal) gets the plain
  `err.Error()` and one newline, with no header, style or hint, the
  non-terminal path fang documents but cannot reach through its
  `*colorprofile.Writer`
- **flags.go** — Package-level flag variables (`JSONOutput`, `Verbose`, `DryRun`, `Silent`), registration on cobra commands, and optional `BindViper()`.
- **output.go** — `OutputJSON()` and `OutputJSONError()` helpers for standardized JSON output to stdout, plus the `Stdout`/`Stderr` writer seams (nil = current `os.Stdout`/`os.Stderr`) that every output path resolves through.
- **reporter.go** — `NewReporter()` factory that returns NoopReporter (`--silent`), TextReporter, or JSONReporter (`--json`) based on flags. Silent takes priority over JSON.

Plus two test packages:

- **tests/baseline/** — `baseline_test.go` and `toolchain_test.go` hold the
  repository to rows B1 to B17 of frostyard/core's repository baseline (core
  ADR-0071), B9 exempt: the
  instruction-alias set, the corrections inbox, the docs shape, `ci: verify`,
  SHA-pinned actions with `persist-credentials: false` and a top-level
  `permissions` key, the risk-path list, the PR template's risk tier,
  `.svu.yml`, the Go toolchain (`go.mod`'s `go` line as the only Go pin,
  `mise.lock` at the same release, golangci-lint only from `mise.toml`, and
  `make lint-version-check` reading the `go` line), the MIT license, `make ci`
  as the CI entry, the Dependabot
  ecosystems, `SECURITY.md`, no CODEOWNERS file, no agent-framework trees, and
  the README standard. It reads the git index, so it checks tracked files.
- **tests/e2e/** — `e2e_test.go` builds `tests/e2e/exampletool` (a consumer
  program wired the way `README.md`'s `Use` program and
  [docs/specs/consumer-api.md](docs/specs/consumer-api.md) prescribe) and runs
  it as a subprocess, asserting `--version`, the stdout/stderr split,
  Silent > JSON > Text, the JSON error envelope, and exit codes
  ([tests/e2e/README.md](tests/e2e/README.md)).

## Conventions

- Go 1.27; use modern Go syntax (range-over-int, omitzero, etc.)
- One test file per source file, standard `testing` package only; the one
  cross-cutting exception is `concurrency_test.go`, which drives the output
  paths from several goroutines so the `race` CI job has a real workload
- Tests use fresh `cobra.Command` per test to avoid flag state leakage
- Tests capture output via `bytes.Buffer` assigned to `clix.Stdout` / `clix.Stderr` (with `defer` reset to nil), never by swapping `os.Stdout`; JSON tests unmarshal and validate fields. The `os.Pipe` tests in `output_test.go` stay as the compatibility proof that the nil default still honors a swapped `os.Stdout`.
- clix is a library every Frostyard CLI depends on: exported identifiers
  keep doc comments; a breaking change to `App`, the flag variables,
  `OutputJSON`/`OutputJSONError`, `NewReporter`, or `BindViper` is
  deliberate, called out in the PR, marked `feat!`/`fix!`, and reflected in
  `README.md` and `docs/design/overview.md`
- Silent > JSON > Text: `--silent` suppresses reporter/progress output
  (`NewReporter` returns `NoopReporter`) but application data stays on stdout —
  `--json --silent` omits the JSON reporter record yet `OutputJSON` still emits
  the result document; `--json` switches the reporter to structured stdout,
  default is text on stderr — keep this on any new output path

## Commits & Pull Requests

Commit messages **and pull request titles** use
[Conventional Commits](https://www.conventionalcommits.org/):
`type(scope): summary`, e.g. `feat(flags): add --quiet`,
`fix(output): keep envelope on encode error`, `docs(agents): …`. Allowed
types: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `ci`, `build`,
`perf`, `style`, `revert` (optional `(scope)`) — `svu` derives the next
version from them. The repository squash-merges, so the PR title — or, for a
single-commit PR, that commit's subject — becomes the `main` commit that svu
versions and the release changelog groups by. See
[Pull requests](#pull-requests) below for the full process.

## Releases and dependencies

This section is the canonical release procedure; the design docs link here
rather than restating it.

- **How a release starts:** a maintainer runs [`make bump`](Makefile). It
  first runs `make check`, then refuses to tag if `git status --porcelain`
  reports any changes. That includes untracked files that Git does not
  ignore. A plain `git stash` leaves untracked files in place, so the
  check still fails: commit them, or set untracked work aside deliberately
  with `git stash --include-untracked`, then rerun. On a clean tree it
  creates an annotated `vX.Y.Z` tag and pushes it. The tag push runs
  [`.github/workflows/release.yml`](.github/workflows/release.yml).
- **Who tags:** maintainers only. Agents never run `make bump`, `gh release`,
  or push a tag. `.claude/settings.json` denies `gh release`, and
  `policies/agent-governance.json` marks [`.goreleaser.yaml`](.goreleaser.yaml),
  [`.svu.yml`](.svu.yml), and the release workflow review-required at high
  risk.
- **Tag and version:** `vMAJOR.MINOR.PATCH`, derived by `svu next` from the
  Conventional Commits, per [`.svu.yml`](.svu.yml): `v` prefix and no
  tag-pattern restriction ([tags](https://github.com/frostyard/clix/tags)).
  The `.svu.yml` YAML keys `v0` and `always`, both set to `true`, are the
  config-file form of the `svu next` flags `--v0` and `--always` that
  `svu next --help` documents: `--v0` prevents major version increments
  while the current version is still v0, and `--always` increments the patch
  when no commits trigger a version change. `svu` must be installed on
  `PATH` for `make bump`; it is a PATH prerequisite, not a version pinned
  in this repository.
- **Release artifacts:** clix is a library. `.goreleaser.yaml` sets
  `builds: - skip: true`, so no binaries, archives, or packages are produced.
  GoReleaser Pro publishes the GitHub release and a changelog grouped by
  conventional-commit type. The release workflow runs the GoReleaser Pro
  binary at the `~> v2` range — a range, unlike the workflow's SHA-pinned
  actions or the exact tool pins in `mise.toml`. See
  [the quality loop](docs/design/quality-loop.md#design) for the
  `Release config` job and the local `make release-check`. Consumers
  upgrade with `go get github.com/frostyard/clix@<tag>`.
- **Internal dependencies:** [`go.mod`](go.mod) has a direct dependency on
  `github.com/frostyard/std`; `go.mod` names its current version.
- **External pins:** Dependabot proposes monthly grouped updates for Go modules
  and GitHub Actions ([`dependabot.yml`](.github/dependabot.yml)). The Go
  toolchain comes from `go.mod`'s `go` line; golangci-lint is pinned in
  [`mise.toml`](mise.toml) and `mise.lock`. Workflow actions are pinned to
  commit SHAs.
- **Who uses this repository:** Frostyard CLIs consume clix, including
  [frostyard/updex](https://github.com/frostyard/updex/blob/main/go.mod) on its
  default branch. A consumer's own clix and std pins move independently and are
  not clix release facts.

## Documentation

**update documentation** After any change to source code, update relevant documentation in AGENTS.md, README.md and the `docs/` tree. A task is not complete without reviewing and updating relevant documentation.

**docs/ tree** All repository documentation lives in the single `docs/` tree, in frostyard/core's four-category shape per [frostyard/core ADR-0025](https://github.com/frostyard/core/blob/main/docs/adr/0025-consolidate-repository-docs-into-docs.md) (formerly the separate `yeti/` AI-docs directory): `docs/adr/` (why — repo-local decisions), `docs/design/` (how it fits together), `docs/specs/` (exact contracts), `docs/plans/` (order of work), indexed in [docs/README.md](docs/README.md). [docs/design/overview.md](docs/design/overview.md) is the entry point — read it for codebase context before performing tasks. New repo-local decisions get an ADR in `docs/adr/` (start from its `TEMPLATE.md`); org-wide decisions belong in frostyard/core — see [docs/org-adrs.md](docs/org-adrs.md). Write these docs to be maximally useful to an AI agent understanding the codebase — detailed architecture, patterns, and decision rationale rather than user-facing guides.

**docs-integrity gate** `node scripts/check-docs.mjs` (the `Docs integrity` CI job and the `make ci` step) fails on any unindexed doc in the four categories, any dead relative
link in `AGENTS.md`/`README.md`/`docs/`/`.github/prompts/`/`.memory/`/
`tests/e2e/`, any broken/repo-escaping symlink, or drift between the CI job
inventory in `.github/workflows/ci.yml` and `docs/design/overview.md`; thresholds in
`.coverage-thresholds.json` are all 1.0 with `never_relax: true`.

**conformance aliases** Conformance alias symlinks are listed in
[ADR-0001](docs/adr/0001-acmm-conformance-via-canonical-aliases.md) — edit
their canonical targets, never the aliases. `docs/review-rubric.md`,
`docs/metrics.md`, and `docs/quality.md` resolve to
[docs/specs/pr-review-rubric.md](docs/specs/pr-review-rubric.md),
[docs/specs/pr-acceptance-metric.md](docs/specs/pr-acceptance-metric.md), and
[docs/design/quality-loop.md](docs/design/quality-loop.md).

**README standard** The root [README.md](README.md) is kind `library` under
frostyard/core's [spec: README](https://github.com/frostyard/core/blob/main/docs/specs/readme.md)
(core ADR-0072): the marker line `<!-- readme-kind: library -->`, a title, the
CI and Go Reference badges, a lead, the status line, the documentation line,
then `What it does`, `Install`, `Use`, `Develop` and `Where to go next` only —
no other `##` heading, no `###` heading, at most 1000 words, no emoji. The
flag, reporter, error-rendering and Viper rules live in
[docs/specs/consumer-api.md](docs/specs/consumer-api.md), not in the README;
`readme_example_test.go` compiles the README's program and resolves every
`clix.<Ident>` in the README and in that spec against the exported API.
Core's checker runs rules R1 to R12: from a core checkout at `origin/main`,
`node .agents/skills/frostyard-readme/scripts/check-readme.mjs <clix-checkout>`
(add `--ref <commit>` to check a commit). `tests/baseline/` checks only the
kind marker and the pkg.go.dev link.

**security policy** [SECURITY.md](SECURITY.md) is the repository settings
contract's public face (core ADR-0040): it names the latest release tag as the
only supported version, the GitHub private vulnerability reporting route, and
the sensitive areas of the library. Update its tag when a release lands.

**risk paths** [`.github/risk-paths.json`](.github/risk-paths.json) lists the
globs whose change makes a pull request high risk (core ADR-0068, ADR-0078),
and `.github/workflows/risk-paths.yml` calls core's reusable PR triage
workflow, which adds 1 level label (`level:L1` to `level:L4`) and, at L1 or
L2, the label `risk:high` to such a pull request. The organization floors
can raise the computed level, and an existing stricter level label stays (the
workflow never lowers 1). A missing `risk:high` label fails the job; the 4
level labels only give a warning when absent. It also removes
`ready-for-human` when the head moves after the label (core ADR-0077). The
list is a protected boundary:
change it only alongside the matching design or ADR change.

**session handoffs** Use `.claude/session-summary.md` for concise context
needed to continue unfinished work in a later session. Fold durable
architecture decisions and non-obvious lessons into the right `docs/` page,
or drop them in the `.memory/` inbox (the single learnings inbox, 1 record
file each under `.memory/corrections/`, drained into `docs/`).

## Pull requests

1. Branch off `main`; the org squash-merges, so never stack on another PR's
   branch.
2. Keep changes focused; unrelated fixes belong in a separate PR.
3. Use Conventional Commits for commit messages **and the pull request
   title** (see [Commits & Pull Requests](#commits--pull-requests)).
4. Run `make ci` (verify, docs integrity, race, coverage and floor) and make
   sure it passes; `go mod tidy` must leave `go.mod`/`go.sum` unchanged.
5. Update the documentation and add tests for your change (a `_test.go`
   next to the source file; `tests/e2e/` for behavior only a built binary
   shows). When a command in [CONTRIBUTING.md](CONTRIBUTING.md) needs a
   new tool, add it to that guide's prerequisites. Never rewrite an accepted
   ADR: amend it with a new one.
6. Open the PR with a description of what changed and why, and link any
   related issue ([`.github/pull_request_template.md`](.github/pull_request_template.md)
   walks through it).

Before requesting review, check the change against the
[pull request review rubric](docs/specs/pr-review-rubric.md). Reviewers apply
its rows to every pull request and label findings blocking / non-blocking /
question / nit, explaining the impact of each finding and suggesting a
concrete resolution; the task-shaped form is
[`.github/prompts/review.prompt.md`](.github/prompts/review.prompt.md).
Automated feedback is advisory: never approve changes, weaken required
checks, or claim verification passed without evidence from the pull request,
and never merge, approve, or release your own work (`.claude/settings.json`
denies these at the tool layer).

CI runs on every pull request, on pushes to `main`, and on merge-queue
(`merge_group`) branches (`.github/workflows/ci.yml`) and must pass:
lint (the golangci-lint release pinned in
[`mise.toml`](mise.toml) with its checksums in [`mise.lock`](mise.lock),
installed by `jdx/mise-action`, with `.golangci.yml`), security scan (`govulncheck ./...`,
pinned at `golang.org/x/vuln/cmd/govulncheck@v1.11.0`, failing on any
reachable vulnerability in the module graph), unit tests (the `Unit Tests` job runs the
repository gate `make ci`, which covers `tests/e2e/` too), race-detector tests, verification (`go mod tidy`
cleanliness, `go vet`, `gofmt`), docs integrity
(`scripts/check-docs.mjs`), and release config (`goreleaser check` over
`.goreleaser.yaml`, so a broken release configuration fails before merge
rather than on a tag push; `make release-check` runs the same check locally
and skips when goreleaser is not installed). A separate workflow,
`.github/workflows/risk-paths.yml`, runs on `pull_request_target` and is not a
required check: it adds the level label `level:L1` to `level:L4` and, at L1 or
L2, the label `risk:high` to a pull request that touches a
glob in [`.github/risk-paths.json`](.github/risk-paths.json) (core ADR-0068,
ADR-0077, ADR-0078). The whole loop — declare, review, gate, learn,
observe — is described in [docs/design/quality-loop.md](docs/design/quality-loop.md).

## Repository boundary

[`policies/agent-governance.json`](policies/agent-governance.json) is this
repository's canonical agent-governance surface under the frostyard/core
repository-surfaces contract v1; Fluent reads it (from GitHub, at the
observed default-branch head) when enrolling this repository in its fleet,
alongside `AGENTS.md`, `.agents/skills/`, and `docs/README.md` — all four
are real content, never aliases. Deny by default; read, write, and run-tests
allowed; issues, pull requests, and follow-ups review-required; workflows
(`.github/workflows/**`) and the release configuration (`.goreleaser.yaml`,
`.svu.yml`, `.github/workflows/release.yml`) are review-required at high
risk. Change it only alongside the matching ADR or design change.

## Org-wide decisions

Org-level conventions this repo follows are recorded as ADRs in
frostyard/core — see [docs/org-adrs.md](docs/org-adrs.md) for the list that
binds this repo. Change the ADR (in core) before changing behavior it covers.

## License

By contributing, you agree that your contributions are licensed under the
[MIT License](LICENSE) that covers this project.
