# Contributing to clix

clix is a Go library that gives command-line tools built on
[Cobra](https://github.com/spf13/cobra) the same flags, JSON output and error
display.

## Build and test

You need Git, Make, a C compiler (for the race detector), Node.js 20 or newer,
and [mise](https://mise.jdx.dev/),
[activated in your shell](https://mise.jdx.dev/getting-started.html). From your
clone:

```sh
mise install   # Go and the linter, at the versions this project uses
make ci        # the full local gate: lint, docs checks, tests and test coverage
```

While you work, `make test` runs just the tests and `make fmt` formats the code.
There is no program to build: clix is used from other Go programs.

## Propose a change

Open a pull request and tell us:

- what changed and why;
- how you tested it;
- anything you are unsure about.

Start the title with the kind of change, and the part it touches if that helps,
for example `fix(flags): ...` or `docs: ...`. Maintainers take care of review
levels, labels and internal records.

[How we work at Frostyard](https://github.com/frostyard/core/blob/main/CONTRIBUTING.md)
explains who decides, what review a change needs, and what to expect.

## Security problems

Do not open a public issue. Report them privately, as described in
[SECURITY.md](SECURITY.md).
