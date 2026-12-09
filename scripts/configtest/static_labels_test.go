// Copyright kubernetes-mixin Authors
// SPDX-License-Identifier: Apache-2.0

package configtest

import (
	"encoding/json"
	"fmt"
	"path/filepath"
	"strings"
	"testing"

	"github.com/google/go-jsonnet"
)

const (
	staticRecording = "additionalStaticLabels.recordingRules"
	staticAlerting  = "additionalStaticLabels.alertingRules"
)

const (
	windowsAfterMixin  = `(import 'mixin.libsonnet') + (import 'rules/windows.libsonnet')`
	windowsBeforeMixin = `(import 'rules/windows.libsonnet') + (import 'mixin.libsonnet')`
)

// renderStatic evaluates an expression over the full mixin, composed with the Windows rules, with the
// extra `_config` source applied, and returns its JSON.
func renderStatic(t *testing.T, config, expr string) (string, error) {
	t.Helper()
	return renderStaticWith(t, windowsAfterMixin, config, expr)
}

// renderStaticWith is renderStatic with the given Jsonnet composition of the mixin.
func renderStaticWith(t *testing.T, imports, config, expr string) (string, error) {
	t.Helper()
	root, err := filepath.Abs(filepath.Join("..", ".."))
	if err != nil {
		t.Fatal(err)
	}
	snippet := fmt.Sprintf(`local mixin = (%s) {
  _config+:: { %s },
};
%s
`, imports, config, expr)
	vm := jsonnet.MakeVM()
	// The repository root serves the snippet's imports; vendor serves the mixin's dependencies.
	vm.Importer(&jsonnet.FileImporter{JPaths: []string{root, filepath.Join(root, "vendor")}})
	return vm.EvaluateAnonymousSnippet("static-labels.jsonnet", snippet)
}

func TestStaticLabelsFailures(t *testing.T) {
	tests := []struct {
		name   string
		config string
		want   string
	}{
		{"configuration is not an object", `additionalStaticLabels: 'tenant'`, "additionalStaticLabels must be an object, got string"},
		{"recording kind is an array", `additionalStaticLabels+: { recordingRules: ['tenant'] }`, staticRecording + " must be an object of label names to string values, got array"},
		{"alerting kind is a string", `additionalStaticLabels+: { alertingRules: 'team' }`, staticAlerting + " must be an object of label names to string values, got string"},
		{"invalid recording name", `additionalStaticLabels+: { recordingRules: { '1tenant': 'a' } }`, staticRecording + " contains an invalid Prometheus label name: 1tenant"},
		{"invalid alerting name", `additionalStaticLabels+: { alertingRules: { 'my-team': 'a' } }`, staticAlerting + " contains an invalid Prometheus label name: my-team"},
		{"reserved recording name", `additionalStaticLabels+: { recordingRules: { __name__: 'a' } }`, staticRecording + " contains a reserved Prometheus label name that should not be used for static labels: __name__"},
		{"number value", `additionalStaticLabels+: { recordingRules: { tenant: 1 } }`, staticRecording + ".tenant must be a string label value, got number"},
		{"empty value", `additionalStaticLabels+: { alertingRules: { team: '' } }`, staticAlerting + ".team must not be empty"},
		{"alertname is reserved", `additionalStaticLabels+: { alertingRules: { alertname: 'a' } }`, staticAlerting + " contains a label that the rules of this kind set themselves: alertname"},
		{"severity is reserved", `additionalStaticLabels+: { alertingRules: { severity: 'a' } }`, staticAlerting + " contains a label that the rules of this kind set themselves: severity"},
		{
			"recording label is also grouped",
			`additionalGrouping+: { recordingRules: ['tenant'] }, additionalStaticLabels+: { recordingRules: { tenant: 'a' } }`,
			staticRecording + " contains labels that are also configured in additionalGrouping.recordingRules, where a constant would overwrite the preserved label: tenant",
		},
		{
			"alerting label is also grouped",
			`additionalGrouping+: { recordingRules: ['tenant'], alertingRules: ['tenant'] }, additionalStaticLabels+: { alertingRules: { tenant: 'a' } }`,
			staticAlerting + " contains labels that are also configured in additionalGrouping.alertingRules, where a constant would overwrite the preserved label: tenant",
		},
		{
			"alerting label is a join label",
			`common_join_labels: ['label_team'], additionalStaticLabels+: { alertingRules: { label_team: 'a' } }`,
			staticAlerting + " contains labels that the *_join_labels configuration copies onto alerts from kube_<kind>_labels: label_team",
		},
		{
			"pod join label",
			`pods_join_labels: ['label_team'], additionalStaticLabels+: { alertingRules: { label_team: 'a' } }`,
			staticAlerting + " contains labels that the *_join_labels configuration copies onto alerts from kube_<kind>_labels: label_team",
		},
		{
			"job join label",
			`jobs_join_labels: ['label_team'], additionalStaticLabels+: { alertingRules: { label_team: 'a' } }`,
			staticAlerting + " contains labels that the *_join_labels configuration copies onto alerts from kube_<kind>_labels: label_team",
		},
		{"unknown kind", `additionalStaticLabels+: { recordingrules: { tenant: 'a' } }`, "additionalStaticLabels contains unknown kinds of rules, expected recordingRules or alertingRules: recordingrules"},
		{
			"recording label is set by a recording rule",
			`additionalStaticLabels+: { recordingRules: { verb: 'read' } }`,
			staticRecording + " contains labels that the recording rule ",
		},
		{
			"alerting label is set by an alert",
			`additionalStaticLabels+: { alertingRules: { long: '1h' } }`,
			staticAlerting + " contains labels that the alert KubeAPIErrorBudgetBurn sets to another value itself: long",
		},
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

type renderedRule struct {
	Record string            `json:"record"`
	Alert  string            `json:"alert"`
	Expr   string            `json:"expr"`
	Labels map[string]string `json:"labels"`
}

func (r renderedRule) name() string {
	if r.Record != "" {
		return r.Record
	}
	return r.Alert
}

type renderedRules struct {
	Groups []struct {
		Rules []renderedRule `json:"rules"`
	} `json:"groups"`
}

func (r renderedRules) all() []renderedRule {
	var rules []renderedRule
	for _, group := range r.Groups {
		rules = append(rules, group.Rules...)
	}
	return rules
}

func renderRules(t *testing.T, config, field string) []renderedRule {
	t.Helper()
	out, err := renderStatic(t, config, "mixin."+field)
	if err != nil {
		t.Fatal(err)
	}
	var rules renderedRules
	if err := json.Unmarshal([]byte(out), &rules); err != nil {
		t.Fatal(err)
	}
	all := rules.all()
	if len(all) == 0 {
		t.Fatalf("%s rendered no rules", field)
	}
	return all
}

func TestStaticLabelsAreAppliedPerKind(t *testing.T) {
	config := `additionalStaticLabels+: {
    recordingRules: { tenant: 'a', region: 'eu' },
    alertingRules: { team: 'platform' },
  }`

	recording := renderRules(t, config, "prometheusRules")
	alerting := renderRules(t, config, "prometheusAlerts")

	windows := 0
	for _, rule := range recording {
		if rule.Labels["tenant"] != "a" || rule.Labels["region"] != "eu" {
			t.Errorf("recording rule %s lacks the static labels: %v", rule.name(), rule.Labels)
		}
		if _, ok := rule.Labels["team"]; ok {
			t.Errorf("recording rule %s has an alerting label: %v", rule.name(), rule.Labels)
		}
		if strings.Contains(rule.Record, "windows") {
			windows++
		}
	}
	if windows == 0 {
		t.Error("the Windows rules were not rendered, so their labels are not covered")
	}

	for _, rule := range alerting {
		if rule.Labels["team"] != "platform" {
			t.Errorf("alert %s lacks the static label: %v", rule.name(), rule.Labels)
		}
		if _, ok := rule.Labels["tenant"]; ok {
			t.Errorf("alert %s has a recording label: %v", rule.name(), rule.Labels)
		}
		if rule.Labels["severity"] == "" {
			t.Errorf("alert %s lost its severity: %v", rule.name(), rule.Labels)
		}
	}
}

func TestStaticLabelsKeepRuleLabels(t *testing.T) {
	config := `additionalStaticLabels+: { recordingRules: { tenant: 'a' }, alertingRules: { team: 'platform' } }`

	for _, rule := range renderRules(t, config, "prometheusRules") {
		if rule.Record == "code:apiserver_request_total:increase30d" && (rule.Labels["verb"] == "" || rule.Labels["tenant"] != "a") {
			t.Errorf("expected verb and tenant on %s, got %v", rule.Record, rule.Labels)
		}
	}
	for _, rule := range renderRules(t, config, "prometheusAlerts") {
		if rule.Alert == "KubeAPIErrorBudgetBurn" && (rule.Labels["long"] == "" || rule.Labels["team"] != "platform") {
			t.Errorf("expected long and team on %s, got %v", rule.Alert, rule.Labels)
		}
	}
}

// Without configuration, or with an empty configuration, no label is added and nothing fails.
func TestStaticLabelsDefaultsAddNothing(t *testing.T) {
	for _, config := range []string{
		``,
		`additionalStaticLabels+: { recordingRules: {}, alertingRules: {} }`,
		`additionalStaticLabels: {}`,
		`additionalStaticLabels: { recordingRules: {} }`,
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

// The Windows rules are composed with the mixin in either order, and the rules are labeled once.
func TestStaticLabelsWithWindowsInEitherOrder(t *testing.T) {
	for _, imports := range []string{windowsAfterMixin, windowsBeforeMixin} {
		out, err := renderStaticWith(t, imports, `additionalStaticLabels+: { recordingRules: { tenant: 'a' } }`, "mixin.prometheusRules")
		if err != nil {
			t.Fatalf("%s failed: %s", imports, err)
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

// Invalid configurations fail as soon as a rule is used, even by consumers that read only its name or
// expression and never its labels.
func TestStaticLabelsFailWhenOnlyRuleNamesAreRead(t *testing.T) {
	tests := []struct {
		name   string
		config string
		want   string
	}{
		{"number value", `additionalStaticLabels+: { recordingRules: { tenant: 1 } }`, staticRecording + ".tenant must be a string label value"},
		{"empty value", `additionalStaticLabels+: { recordingRules: { tenant: '' } }`, staticRecording + ".tenant must not be empty"},
		{
			"grouped label",
			`additionalGrouping+: { recordingRules: ['tenant'] }, additionalStaticLabels+: { recordingRules: { tenant: 'a' } }`,
			staticRecording + " contains labels that are also configured in additionalGrouping.recordingRules",
		},
		{"rule label", `additionalStaticLabels+: { recordingRules: { verb: 'read' } }`, staticRecording + " contains labels that the recording rule "},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			for _, expr := range []string{
				`[rule.record for group in mixin.prometheusRules.groups for rule in group.rules]`,
				`[rule.expr for group in mixin.prometheusRules.groups for rule in group.rules]`,
			} {
				_, err := renderStatic(t, tc.config, expr)
				if err == nil {
					t.Fatalf("expected %q to fail with %q", expr, tc.want)
				}
				if !strings.Contains(err.Error(), tc.want) {
					t.Fatalf("expected error containing %q, got:\n%s", tc.want, err)
				}
			}
		})
	}
}
