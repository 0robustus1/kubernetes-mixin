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
	"github.com/prometheus/prometheus/model/labels"
	"github.com/prometheus/prometheus/promql/parser"
)

const (
	filterRecording = "filterRecordedReferences.recordingRules"
	filterAlerting  = "filterRecordedReferences.alertingRules"

	// filterConfig configures the static labels of the recorded series and enables both filters.
	filterConfig = `additionalStaticLabels+: { recordingRules: { tenant: 'a', region: 'eu' } },
  filterRecordedReferences+: { recordingRules: true, alertingRules: true }`
)

// evalJsonnet evaluates a snippet in the repository, which serves the snippet's imports.
func evalJsonnet(t *testing.T, snippet string) (string, error) {
	t.Helper()
	root, err := filepath.Abs(filepath.Join("..", ".."))
	if err != nil {
		t.Fatal(err)
	}
	vm := jsonnet.MakeVM()
	vm.Importer(&jsonnet.FileImporter{JPaths: []string{root, filepath.Join(root, "vendor")}})
	return vm.EvaluateAnonymousSnippet("recorded-references.jsonnet", snippet)
}

// filterExpressions runs expressions through the reference filter of the recording rules, with the
// given recorded names, and returns the rewritten expressions.
func filterExpressions(t *testing.T, labelsSource string, names, exprs []string) []string {
	t.Helper()
	encodedNames, err := json.Marshal(names)
	if err != nil {
		t.Fatal(err)
	}
	encodedExprs, err := json.Marshal(exprs)
	if err != nil {
		t.Fatal(err)
	}
	out, err := evalJsonnet(t, fmt.Sprintf(`local utils = import 'lib/utils.libsonnet';
local config = {
  additionalStaticLabels: { recordingRules: %s },
  filterRecordedReferences: { recordingRules: true },
};
local filter = utils.referenceFilter(config, 'recordingRules', %s);
[filter.apply({ expr: expr }).expr for expr in %s]
`, labelsSource, encodedNames, encodedExprs))
	if err != nil {
		t.Fatal(err)
	}
	var rewritten []string
	if err := json.Unmarshal([]byte(out), &rewritten); err != nil {
		t.Fatal(err)
	}
	return rewritten
}

func TestReferenceFilterRewritesExpressions(t *testing.T) {
	names := []string{"foo:bar:sum", "foo:bar", "plain_record"}
	tests := []struct {
		name string
		expr string
		want string
	}{
		{"bare name", `foo:bar:sum`, `foo:bar:sum{tenant="a"}`},
		{"name with matchers", `sum by (cluster) (foo:bar:sum{verb="read"})`, `sum by (cluster) (foo:bar:sum{tenant="a",verb="read"})`},
		{"name with empty matchers", `foo:bar:sum{}`, `foo:bar:sum{tenant="a"}`},
		{"name with range", `rate(foo:bar[5m])`, `rate(foo:bar{tenant="a"}[5m])`},
		{"name with subquery", `max_over_time(plain_record[5m:1m])`, `max_over_time(plain_record{tenant="a"}[5m:1m])`},
		{"name after whitespace before matchers", `foo:bar:sum {verb="read"}`, `foo:bar:sum {tenant="a",verb="read"}`},
		{"name with offset", `foo:bar offset 5m`, `foo:bar{tenant="a"} offset 5m`},
		{"name at the end", `1 - foo:bar`, `1 - foo:bar{tenant="a"}`},
		{"longer name sharing a prefix", `foo:bar:sum + foo:bar`, `foo:bar:sum{tenant="a"} + foo:bar{tenant="a"}`},
		{"name that is only a prefix of a longer one", `foo:bar:sum_total`, `foo:bar:sum_total`},
		{"raw metric", `raw_metric{job="x"} * on (a) foo:bar`, `raw_metric{job="x"} * on (a) foo:bar{tenant="a"}`},
		{"name in a string", `label_replace(x, "d", "foo:bar", "s", "(.*)")`, `label_replace(x, "d", "foo:bar", "s", "(.*)")`},
		{"name in a single quoted string", `x{a='foo:bar'}`, `x{a='foo:bar'}`},
		{"name in a comment", "# foo:bar\nplain_record", "# foo:bar\nplain_record{tenant=\"a\"}"},
		{"escaped quote in a string", `x{a="\" foo:bar"} + foo:bar`, `x{a="\" foo:bar"} + foo:bar{tenant="a"}`},
		{"no reference", `up{job="x"}`, `up{job="x"}`},
	}
	exprs := make([]string, 0, len(tests))
	for _, tc := range tests {
		exprs = append(exprs, tc.expr)
	}
	got := filterExpressions(t, `{ tenant: 'a' }`, names, exprs)
	if len(got) != len(tests) {
		t.Fatalf("got %d expressions, want %d", len(got), len(tests))
	}
	for i, tc := range tests {
		if got[i] != tc.want {
			t.Errorf("%s: got %q, want %q", tc.name, got[i], tc.want)
		}
	}
}

func TestReferenceFilterMatchersAreSortedAndEscaped(t *testing.T) {
	got := filterExpressions(t, `{ tenant: 'a"b\\c', region: 'eu' }`, []string{"foo:bar"}, []string{"foo:bar"})[0]
	want := `foo:bar{region="eu",tenant="a\"b\\c"}`
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
	// The parser must read the value back exactly.
	expr, err := refParse(got)
	if err != nil {
		t.Fatal(err)
	}
	selectors := refSelectors(expr)
	if len(selectors) != 1 || !refHasMatcher(selectors[0], "tenant", `a"b\c`) || !refHasMatcher(selectors[0], "region", "eu") {
		t.Fatalf("matchers were not read back: %v", selectors)
	}
}

func TestReferenceFilterIsApplied(t *testing.T) {
	out, err := evalJsonnet(t, `local utils = import 'lib/utils.libsonnet';
local config = {
  additionalStaticLabels: { recordingRules: { tenant: 'a' } },
  filterRecordedReferences: { recordingRules: true },
};
local filter = utils.referenceFilter(config, 'recordingRules', ['foo:bar']);
local rule = { record: 'x', expr: 'foo:bar' };
{ once: filter.apply(rule).expr, twice: filter.apply(filter.apply(rule)).expr, hidden: std.objectFields(filter.apply(rule)) }
`)
	if err != nil {
		t.Fatal(err)
	}
	var got struct {
		Once   string   `json:"once"`
		Twice  string   `json:"twice"`
		Hidden []string `json:"hidden"`
	}
	if err := json.Unmarshal([]byte(out), &got); err != nil {
		t.Fatal(err)
	}
	if got.Once != `foo:bar{tenant="a"}` || got.Twice != got.Once {
		t.Errorf("expected one filter, got once %q and twice %q", got.Once, got.Twice)
	}
	for _, field := range got.Hidden {
		if field == "referencesFiltered" {
			t.Error("the marker of a filtered rule must stay hidden")
		}
	}
}

func TestReferenceFilterFailures(t *testing.T) {
	const alertsOnly = `(import 'alerts/alerts.libsonnet') + (import 'config.libsonnet')`
	const alertsOnlyConfig = `kubeStateMetricsSelector: 'job="kube-state-metrics"', kubeletSelector: 'job="kubelet"',
  additionalStaticLabels+: { recordingRules: { tenant: 'a' } }, filterRecordedReferences+: { alertingRules: true }`
	tests := []struct {
		name    string
		imports string
		config  string
		expr    string
		want    string
	}{
		{"configuration is not an object", windowsAfterMixin, `filterRecordedReferences: true`, "mixin.prometheusRules", "filterRecordedReferences must be an object, got boolean"},
		{"recording flag is not a boolean", windowsAfterMixin, `filterRecordedReferences+: { recordingRules: 'yes' }`, "mixin.prometheusRules", filterRecording + " must be a boolean, got string"},
		{"alerting flag is not a boolean", windowsAfterMixin, `filterRecordedReferences+: { alertingRules: 1 }`, "mixin.prometheusAlerts", filterAlerting + " must be a boolean, got number"},
		{"unknown kind", windowsAfterMixin, `filterRecordedReferences+: { recordingrules: true }`, "mixin.prometheusRules", "filterRecordedReferences contains unknown kinds of rules, expected recordingRules or alertingRules: recordingrules"},
		{"recording filter without static labels", windowsAfterMixin, `filterRecordedReferences+: { recordingRules: true }`, "mixin.prometheusRules", filterRecording + " requires additionalStaticLabels.recordingRules, which are empty"},
		{"alerting filter without static labels", windowsAfterMixin, `filterRecordedReferences+: { alertingRules: true }`, "mixin.prometheusAlerts", filterAlerting + " requires additionalStaticLabels.recordingRules, which are empty"},
		{"only the alerting static labels are set", windowsAfterMixin, `additionalStaticLabels+: { alertingRules: { team: 'x' } }, filterRecordedReferences+: { alertingRules: true }`, "mixin.prometheusAlerts", filterAlerting + " requires additionalStaticLabels.recordingRules, which are empty"},
		{"alerts without the recording rules", alertsOnly, alertsOnlyConfig, "mixin.prometheusAlerts.groups[0].rules[0].expr", filterAlerting + " requires the recording rules"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			_, err := renderStaticWith(t, tc.imports, tc.config, tc.expr)
			if err == nil {
				t.Fatalf("expected rendering to fail with %q", tc.want)
			}
			if !strings.Contains(err.Error(), tc.want) {
				t.Fatalf("expected error containing %q, got:\n%s", tc.want, err)
			}
		})
	}
}

// Alerts can be composed without the recording rules as long as nothing is filtered.
func TestReferenceFilterOffNeedsNoRecordingRules(t *testing.T) {
	_, err := renderStaticWith(t, `(import 'alerts/alerts.libsonnet') + (import 'config.libsonnet')`,
		`kubeStateMetricsSelector: 'job="kube-state-metrics"', kubeletSelector: 'job="kubelet"'`,
		"mixin.prometheusAlerts.groups[0].rules[0].expr")
	if err != nil {
		t.Fatal(err)
	}
}

type filteredMixin struct {
	Rules  renderedGroups `json:"rules"`
	Alerts renderedGroups `json:"alerts"`
}

func renderFiltered(t *testing.T, imports, config string) filteredMixin {
	t.Helper()
	out, err := renderStaticWith(t, imports, config, `{ rules: mixin.prometheusRules, alerts: mixin.prometheusAlerts }`)
	if err != nil {
		t.Fatal(err)
	}
	var rendered filteredMixin
	if err := json.Unmarshal([]byte(out), &rendered); err != nil {
		t.Fatal(err)
	}
	return rendered
}

// refParse parses a PromQL expression.
func refParse(expr string) (parser.Expr, error) {
	return parser.NewParser(parser.Options{}).ParseExpr(expr)
}

func refSelectors(expr parser.Expr) []*parser.VectorSelector {
	var selectors []*parser.VectorSelector
	parser.Inspect(expr, func(node parser.Node, _ []parser.Node) error {
		if vs, ok := node.(*parser.VectorSelector); ok {
			selectors = append(selectors, vs)
		}
		return nil
	})
	return selectors
}

func refHasMatcher(vs *parser.VectorSelector, name, value string) bool {
	for _, m := range vs.LabelMatchers {
		if m.Name == name && m.Type == labels.MatchEqual && m.Value == value {
			return true
		}
	}
	return false
}

func refMetricName(vs *parser.VectorSelector) string {
	if vs.Name != "" {
		return vs.Name
	}
	for _, m := range vs.LabelMatchers {
		if m.Name == labels.MetricName {
			return m.Value
		}
	}
	return ""
}

// TestReferenceFilterCoverage renders the whole mixin with the Windows rules, once with only the
// static labels and once with the filter, and compares every expression with the PromQL parser:
// every reference to a recorded series carries each static label exactly once, nothing else gets one,
// and without the added matchers the filtered expression is the original one.
func TestReferenceFilterCoverage(t *testing.T) {
	static := `additionalStaticLabels+: { recordingRules: { tenant: 'a', region: 'eu' } }`
	added := map[string]string{"tenant": "a", "region": "eu"}

	for _, tc := range []struct{ name, imports, extra string }{
		{"windowsAfterMixin", windowsAfterMixin, ""},
		{"windowsBeforeMixin", windowsBeforeMixin, ""},
		{"multiCluster", windowsAfterMixin, "showMultiCluster: true,"},
		{"nativeHistograms", windowsAfterMixin, "nativeHistograms: true,"},
		{"joinLabels", windowsAfterMixin, "common_join_labels: ['label_team'],"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			base := renderFiltered(t, tc.imports, tc.extra+static)
			filtered := renderFiltered(t, tc.imports, tc.extra+filterConfig)

			recorded := map[string]bool{}
			for _, group := range base.Rules.Groups {
				for _, rule := range group.Rules {
					recorded[rule.Record] = true
				}
			}

			references := map[string]int{}
			compare := func(kind string, baseGroups, filteredGroups renderedGroups) {
				if len(baseGroups.Groups) != len(filteredGroups.Groups) {
					t.Fatalf("%s: %d groups, want %d", kind, len(filteredGroups.Groups), len(baseGroups.Groups))
				}
				for g, group := range baseGroups.Groups {
					for r, rule := range group.Rules {
						name := rule.name()
						original, err := refParse(rule.Expr)
						if err != nil {
							t.Errorf("%s %s: cannot parse the original: %v", kind, name, err)
							continue
						}
						rewritten, err := refParse(filteredGroups.Groups[g].Rules[r].Expr)
						if err != nil {
							t.Errorf("%s %s: cannot parse the filtered expression: %v", kind, name, err)
							continue
						}
						for _, vs := range refSelectors(rewritten) {
							count := func(label string) int {
								n := 0
								for _, m := range vs.LabelMatchers {
									if m.Name == label {
										n++
									}
								}
								return n
							}
							if recorded[refMetricName(vs)] {
								references[name]++
								for label, value := range added {
									if !refHasMatcher(vs, label, value) || count(label) != 1 {
										t.Errorf("%s %s: reference to %s lacks exactly one %s=%q: %s", kind, name, refMetricName(vs), label, value, vs)
									}
								}
								kept := vs.LabelMatchers[:0:0]
								for _, m := range vs.LabelMatchers {
									if _, isAdded := added[m.Name]; !isAdded {
										kept = append(kept, m)
									}
								}
								vs.LabelMatchers = kept
							} else {
								for label := range added {
									if count(label) != 0 {
										t.Errorf("%s %s: %s is not a recorded series but has a %s matcher", kind, name, refMetricName(vs), label)
									}
								}
							}
						}
						if rewritten.String() != original.String() {
							t.Errorf("%s %s: other than the added matchers, the expression changed:\n got  %s\n want %s", kind, name, rewritten, original)
						}
					}
				}
			}
			compare("recording rule", base.Rules, filtered.Rules)
			compare("alert", base.Alerts, filtered.Alerts)

			// The filter must have something to do, or the test proves nothing.
			for _, name := range []string{
				"node:node_num_cpu:sum",
				"cluster:node_cpu:ratio_rate5m",
				"apiserver_request:burnrate5m",
				"node:windows_node_memory_utilisation:ratio",
				"KubeAPIErrorBudgetBurn",
				"KubeletPlegDurationHigh",
				"KubeCPUOvercommit",
				"KubeMemoryOvercommit",
			} {
				if references[name] == 0 {
					t.Errorf("%s reads no recorded series, so its filtering is not covered", name)
				}
			}
		})
	}
}

// The two kinds are independent: filtering one leaves the expressions of the other alone.
func TestReferenceFilterKindsAreIndependent(t *testing.T) {
	static := `additionalStaticLabels+: { recordingRules: { tenant: 'a' } }`
	base := renderFiltered(t, windowsAfterMixin, static)

	recordingOnly := renderFiltered(t, windowsAfterMixin, static+`, filterRecordedReferences+: { recordingRules: true }`)
	alertingOnly := renderFiltered(t, windowsAfterMixin, static+`, filterRecordedReferences+: { alertingRules: true }`)

	exprs := func(groups renderedGroups) []string {
		var out []string
		for _, group := range groups.Groups {
			for _, rule := range group.Rules {
				out = append(out, rule.Expr)
			}
		}
		return out
	}
	differs := func(a, b renderedGroups) bool { return strings.Join(exprs(a), "\n") != strings.Join(exprs(b), "\n") }

	if !differs(base.Rules, recordingOnly.Rules) || differs(base.Alerts, recordingOnly.Alerts) {
		t.Error("recordingRules must filter the recording rules and only them")
	}
	if differs(base.Rules, alertingOnly.Rules) || !differs(base.Alerts, alertingOnly.Alerts) {
		t.Error("alertingRules must filter the alerts and only them")
	}
}

// The default configuration changes no expression.
func TestReferenceFilterDefaultAddsNothing(t *testing.T) {
	for _, config := range []string{
		`filterRecordedReferences+: { recordingRules: false }`,
		`filterRecordedReferences+: { recordingRules: false, alertingRules: false }`,
		`filterRecordedReferences: {}`,
	} {
		for _, field := range []string{"prometheusRules", "prometheusAlerts"} {
			noFilter := `additionalStaticLabels+: { recordingRules: { tenant: 'a' } }`
			base, err := renderStatic(t, noFilter, "mixin."+field)
			if err != nil {
				t.Fatal(err)
			}
			got, err := renderStatic(t, config+`, `+noFilter, "mixin."+field)
			if err != nil {
				t.Fatalf("config %q failed: %s", config, err)
			}
			if got != base {
				t.Errorf("config %q changed %s", config, field)
			}
		}
	}
}
