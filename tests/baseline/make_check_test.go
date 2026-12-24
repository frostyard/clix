package baseline_test

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestParallelCheckGradesFreshCoverage(t *testing.T) {
	if testing.Short() {
		t.Skip("skipping the make subprocess test in -short mode")
	}
	if _, err := exec.LookPath("make"); err != nil {
		t.Skip("make is not on PATH")
	}
	r := loadRepo(t)
	// Hold the producer until the last check prerequisite is scheduled. If
	// make dispatches grading first, only the grader may release the producer,
	// and only after reading the profile. Neither case depends on a sleep
	// being long enough to win a race.
	const fixture = `include clix.mk
.PHONY: mark-grader release-producer
coverage-check: mark-grader
mark-grader:
	$(shell touch grader-dispatched)
check: release-producer
release-producer:
	@test -f grader-dispatched || touch producer-release
`
	const producer = `#!/bin/sh
set -eu
waits=0
while [ ! -f producer-release ] && [ "$waits" -lt 100 ]; do
    sleep 0.1
    waits=$((waits + 1))
done
if [ ! -f producer-release ]; then echo 'producer timed out'; exit 99; fi
if [ "${FAIL_PRODUCER:-0}" = 1 ]; then echo 'producer failed'; exit 42; fi
printf '%s\n' "$NEW_PROFILE" > coverage.out
`
	const grader = `#!/bin/sh
set -eu
trap 'touch producer-release' EXIT
[ "$1" = coverage.out ] && [ "$2" = 95.0 ] || exit 99
if [ ! -f "$1" ]; then echo 'profile not found'; exit 2; fi
profile=$(cat "$1")
echo "graded $profile"
[ "$profile" = passing ]
`
	for _, tc := range []struct {
		name, oldProfile, newProfile, failProducer, wantOutput string
		wantPass                                               bool
	}{
		{name: "clean", newProfile: "passing", wantOutput: "graded passing", wantPass: true},
		{name: "stale failing profile", oldProfile: "failing", newProfile: "passing", wantOutput: "graded passing", wantPass: true},
		{name: "stale passing profile", oldProfile: "passing", newProfile: "failing", wantOutput: "graded failing"},
		{name: "producer failure", oldProfile: "passing", failProducer: "1", wantOutput: "producer failed"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			write := func(name, content string) {
				t.Helper()
				if err := os.WriteFile(filepath.Join(dir, name), []byte(content), 0o700); err != nil {
					t.Fatal(err)
				}
			}
			if err := os.Mkdir(filepath.Join(dir, "scripts"), 0o700); err != nil {
				t.Fatal(err)
			}
			write("Makefile", fixture)
			write("clix.mk", r.read(t, "Makefile"))
			write("mise.toml", r.read(t, "mise.toml"))
			write("go.mod", r.read(t, "go.mod"))
			write("golangci-lint", "#!/bin/sh\nexit 0\n")
			write("producer", producer)
			write("scripts/check-coverage.sh", grader)
			write("scripts/test-coverage-check.sh", "#!/bin/sh\nexit 0\n")
			if tc.oldProfile != "" {
				write("coverage.out", tc.oldProfile+"\n")
			}

			cmd := exec.CommandContext(t.Context(), "make", "-j8", "check", "GO=./producer", "GOFMT=true")
			cmd.Dir = dir
			cmd.Env = append(os.Environ(), "PATH="+dir+string(os.PathListSeparator)+os.Getenv("PATH"),
				"MAKEFLAGS=", "GNUMAKEFLAGS=", "MFLAGS=", "MAKELEVEL=", "MAKEFILES=",
				"NEW_PROFILE="+tc.newProfile, "FAIL_PRODUCER="+tc.failProducer)
			out, err := cmd.CombinedOutput()
			wantGrades := 1
			if tc.failProducer == "1" {
				wantGrades = 0
			}
			if (err == nil) != tc.wantPass || !strings.Contains(string(out), tc.wantOutput) ||
				strings.Count(string(out), "graded ") != wantGrades {
				t.Fatalf("make -j8 check: %v; want pass=%v, %q, and %d grades; output:\n%s", err, tc.wantPass, tc.wantOutput, wantGrades, out)
			}
		})
	}
}
