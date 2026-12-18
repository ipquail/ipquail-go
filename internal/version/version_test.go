package version

import (
	"runtime/debug"
	"strings"
	"testing"
)

func buildInfo(mainVersion string, settings map[string]string) *debug.BuildInfo {
	bi := &debug.BuildInfo{Main: debug.Module{Version: mainVersion}}
	for k, v := range settings {
		bi.Settings = append(bi.Settings, debug.BuildSetting{Key: k, Value: v})
	}
	return bi
}

func TestResolve(t *testing.T) {
	const full = "0123456789abcdef0123456789abcdef01234567"
	vcs := map[string]string{"vcs.revision": full, "vcs.time": "2026-12-01T00:00:00Z", "vcs.modified": "true"}

	tests := []struct {
		name                string
		ver, commit, date   string
		bi                  *debug.BuildInfo
		wantVer, wantCommit string
		wantDate            string
	}{
		{"link-time values", "1.2.3", full, "2026-12-02T00:00:00Z", buildInfo("(devel)", vcs), "v1.2.3", "0123456", "2026-12-02T00:00:00Z"},
		{"tag keeps its v", "v1.2.3", "abcdef0", "d", nil, "v1.2.3", "abcdef0", "d"},
		{"VCS fallback marks dirty trees", "dev", "unknown", "unknown", buildInfo("(devel)", vcs), "dev", "0123456-dirty", "2026-12-01T00:00:00Z"},
		{"module version fallback", "dev", "unknown", "unknown", buildInfo("v1.6.0", nil), "v1.6.0", "unknown", "unknown"},
		{"no build info", "", "", "", nil, "dev", "unknown", "unknown"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := resolve(tt.ver, tt.commit, tt.date, "go1.27.5", tt.bi)
			if got.Version != tt.wantVer || got.Commit != tt.wantCommit || got.Date != tt.wantDate {
				t.Fatalf("resolve() = %+v, want version=%q commit=%q date=%q", got, tt.wantVer, tt.wantCommit, tt.wantDate)
			}
		})
	}
}

func TestString(t *testing.T) {
	got := Info{Version: "v1.2.3", Commit: "abcdef0", Date: "now", GoVersion: "go1.27.5"}.String()
	for _, want := range []string{"ipquail-go v1.2.3\n", "commit: abcdef0\n", "built: now\n", "go: go1.27.5\n"} {
		if !strings.Contains(got, want) {
			t.Fatalf("String() = %q, missing %q", got, want)
		}
	}
}
