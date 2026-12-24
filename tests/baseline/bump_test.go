package baseline_test

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// TestBumpRecipe runs bump outside the checkout with stubbed Git and svu.
// MAKE=true bypasses the recursive check without editing the recipe under test.
func TestBumpRecipe(t *testing.T) {
	if testing.Short() {
		t.Skip("skipping the make subprocess test in -short mode")
	}
	makePath, err := exec.LookPath("make")
	if err != nil {
		t.Skip("make is not on PATH")
	}
	r := loadRepo(t)
	const (
		preflight = "git|status|--porcelain\nsvu|next\n"
		tag       = "git|tag|-a|v0.2.3|-m|Version v0.2.3\n"
		push      = "git|push|--no-follow-tags|origin|refs/tags/v0.2.3\n"
	)
	for _, tt := range []struct {
		name, version, svuStatus, tagStatus, wantCalls string
		wantSuccess                                    bool
	}{
		{name: "svu fails", version: "v0.2.3", svuStatus: "1", wantCalls: preflight},
		{name: "svu returns empty", wantCalls: preflight},
		{name: "tag fails", version: "v0.2.3", tagStatus: "1", wantCalls: preflight + tag},
		{name: "pushes only the computed tag", version: "v0.2.3", wantCalls: preflight + tag + push, wantSuccess: true},
	} {
		t.Run(tt.name, func(t *testing.T) {
			dir := t.TempDir()
			for _, name := range []string{"Makefile", "go.mod", "mise.toml"} {
				if err := os.WriteFile(filepath.Join(dir, name), []byte(r.read(t, name)), 0o644); err != nil {
					t.Fatal(err)
				}
			}
			const stub = `#!/bin/sh
printf '%s' "${0##*/}" >> calls
printf '|%s' "$@" >> calls
printf '\n' >> calls
`
			for name, script := range map[string]string{
				"git": stub + `case "$1" in
  status|push) exit 0 ;;
  tag) exit "${TAG_STATUS:-0}" ;;
  *) exit 1 ;;
esac
`,
				"svu": stub + `printf '%s\n' "$VERSION"
exit "${SVU_STATUS:-0}"
`,
			} {
				if err := os.WriteFile(filepath.Join(dir, name), []byte(script), 0o755); err != nil {
					t.Fatal(err)
				}
			}
			cmd := exec.CommandContext(t.Context(), makePath, "-s", "MAKE=true", "bump")
			cmd.Dir = dir
			cmd.Env = []string{
				"PATH=" + dir + string(os.PathListSeparator) + os.Getenv("PATH"),
				"VERSION=" + tt.version, "SVU_STATUS=" + tt.svuStatus, "TAG_STATUS=" + tt.tagStatus,
			}
			out, err := cmd.CombinedOutput()
			if (err == nil) != tt.wantSuccess {
				t.Errorf("make bump: %v, want success=%t; output:\n%s", err, tt.wantSuccess, out)
			}
			if strings.Contains(string(out), "Tagged") != tt.wantSuccess {
				t.Errorf("want Tagged output=%t, got:\n%s", tt.wantSuccess, out)
			}
			calls, err := os.ReadFile(filepath.Join(dir, "calls"))
			if err != nil {
				t.Fatal(err)
			}
			if string(calls) != tt.wantCalls {
				t.Errorf("calls:\n%s\nwant:\n%s", calls, tt.wantCalls)
			}
		})
	}
}
