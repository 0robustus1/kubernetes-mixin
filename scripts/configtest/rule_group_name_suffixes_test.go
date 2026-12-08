// Copyright kubernetes-mixin Authors
// SPDX-License-Identifier: Apache-2.0

package configtest

import (
	"encoding/json"
	"strings"
	"testing"
)

type renderedGroups struct {
	Groups []struct {
		Name  string         `json:"name"`
		Rules []renderedRule `json:"rules"`
	} `json:"groups"`
}

func renderGroupNames(t *testing.T, config, imports, field string) []string {
	t.Helper()
	out, err := renderStaticWith(t, imports, config, "mixin."+field)
	if err != nil {
		t.Fatal(err)
	}
	var groups renderedGroups
	if err := json.Unmarshal([]byte(out), &groups); err != nil {
		t.Fatal(err)
	}
	var names []string
	for _, group := range groups.Groups {
		names = append(names, group.Name)
	}
	if len(names) == 0 {
		t.Fatalf("%s rendered no groups", field)
	}
	return names
}

func TestRuleGroupNameSuffixesFailures(t *testing.T) {
	tests := []struct {
		name   string
		config string
		want   string
	}{
		{"configuration is not an object", `ruleGroupNameSuffixes: '-a'`, "ruleGroupNameSuffixes must be an object, got string"},
		{"unknown kind", `ruleGroupNameSuffixes+: { alertRules: '-a' }`, "ruleGroupNameSuffixes contains unknown kinds of rules, expected recordingRules or alertingRules: alertRules"},
		{"recording suffix is a number", `ruleGroupNameSuffixes+: { recordingRules: 1 }`, "ruleGroupNameSuffixes.recordingRules must be a string, got number"},
		{"alerting suffix is an array", `ruleGroupNameSuffixes+: { alertingRules: ['-a'] }`, "ruleGroupNameSuffixes.alertingRules must be a string, got array"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			_, err := renderStatic(t, tc.config, `[mixin.prometheusRules, mixin.prometheusAlerts]`)
			if err == nil {
				t.Fatalf("expected rendering to fail with %q", tc.want)
			}
			if !strings.Contains(err.Error(), tc.want) {
				t.Fatalf("expected error containing %q, got:\n%s", tc.want, err)
			}
		})
	}
}

func TestRuleGroupNameSuffixesAreAppliedPerKind(t *testing.T) {
	config := `ruleGroupNameSuffixes+: { recordingRules: '-tenant-a', alertingRules: '-team-x' }`

	base := map[string][]string{}
	for _, field := range []string{"prometheusRules", "prometheusAlerts"} {
		base[field] = renderGroupNames(t, "", windowsAfterMixin, field)
	}

	for field, suffix := range map[string]string{"prometheusRules": "-tenant-a", "prometheusAlerts": "-team-x"} {
		got := renderGroupNames(t, config, windowsAfterMixin, field)
		if len(got) != len(base[field]) {
			t.Fatalf("%s: %d groups, want %d", field, len(got), len(base[field]))
		}
		for i, name := range got {
			if want := base[field][i] + suffix; name != want {
				t.Errorf("%s: group %d is %q, want %q", field, i, name, want)
			}
		}
	}

	windows := 0
	for _, name := range renderGroupNames(t, config, windowsAfterMixin, "prometheusRules") {
		if strings.HasPrefix(name, "windows.") {
			windows++
		}
	}
	if windows == 0 {
		t.Error("the Windows groups were not rendered, so their suffix is not covered")
	}
}

// A single kind leaves the other kind's group names alone.
func TestRuleGroupNameSuffixesAreIndependent(t *testing.T) {
	for field, config := range map[string]string{
		"prometheusAlerts": `ruleGroupNameSuffixes+: { recordingRules: '-a' }`,
		"prometheusRules":  `ruleGroupNameSuffixes+: { alertingRules: '-a' }`,
	} {
		base := renderGroupNames(t, "", windowsAfterMixin, field)
		got := renderGroupNames(t, config, windowsAfterMixin, field)
		if strings.Join(got, ",") != strings.Join(base, ",") {
			t.Errorf("%s changed: %v", field, got)
		}
	}
}

// Empty configurations add nothing, and the rendered rules, not only the names, stay identical.
func TestRuleGroupNameSuffixesDefaultsAddNothing(t *testing.T) {
	for _, config := range []string{
		`ruleGroupNameSuffixes+: { recordingRules: '', alertingRules: '' }`,
		`ruleGroupNameSuffixes: {}`,
		`ruleGroupNameSuffixes: { recordingRules: '' }`,
	} {
		for _, field := range []string{"prometheusRules", "prometheusAlerts"} {
			base, err := renderStatic(t, "", "mixin."+field)
			if err != nil {
				t.Fatal(err)
			}
			got, err := renderStatic(t, config, "mixin."+field)
			if err != nil {
				t.Fatalf("config %q failed: %s", config, err)
			}
			if got != base {
				t.Errorf("config %q changed %s", config, field)
			}
		}
	}
}

// The suffix is applied once, whichever order the Windows rules are composed in, and it composes with
// the static labels of the same kind.
func TestRuleGroupNameSuffixesWithWindowsInEitherOrder(t *testing.T) {
	config := `ruleGroupNameSuffixes+: { recordingRules: '-a' },
  additionalStaticLabels+: { recordingRules: { tenant: 'a' } }`
	base := renderGroupNames(t, "", windowsAfterMixin, "prometheusRules")

	for _, imports := range []string{windowsAfterMixin, windowsBeforeMixin} {
		got := renderGroupNames(t, config, imports, "prometheusRules")
		if len(got) != len(base) {
			t.Fatalf("%s: %d groups, want %d", imports, len(got), len(base))
		}
		for _, name := range got {
			if !strings.HasSuffix(name, "-a") || strings.HasSuffix(name, "-a-a") {
				t.Errorf("%s: group %q does not have the suffix exactly once", imports, name)
			}
		}
		out, err := renderStaticWith(t, imports, config, "mixin.prometheusRules")
		if err != nil {
			t.Fatal(err)
		}
		var rules renderedRules
		if err := json.Unmarshal([]byte(out), &rules); err != nil {
			t.Fatal(err)
		}
		for _, rule := range rules.all() {
			if rule.Labels["tenant"] != "a" {
				t.Errorf("%s: rule %s lacks the static label: %v", imports, rule.name(), rule.Labels)
			}
		}
	}
}
