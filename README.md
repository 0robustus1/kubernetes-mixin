<!-- Copyright kubernetes-mixin Authors
SPDX-License-Identifier: Apache-2.0

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License. -->

# Prometheus Monitoring Mixin for Kubernetes

[![ci](https://github.com/kubernetes-sigs/kubernetes-mixin/actions/workflows/ci.yaml/badge.svg)](https://github.com/kubernetes-sigs/kubernetes-mixin/actions/workflows/ci.yaml)

A set of Grafana dashboards and Prometheus alerts for Kubernetes.

This repository was transferred from [`kubernetes-monitoring/kubernetes-mixin`](https://github.com/kubernetes-monitoring/kubernetes-mixin) to [`kubernetes-sigs/kubernetes-mixin`](https://github.com/kubernetes-sigs/kubernetes-mixin). Please reference `github.com/kubernetes-sigs/kubernetes-mixin` in your mixins going forward. Existing references to `github.com/kubernetes-monitoring/kubernetes-mixin` continue to work via GitHub's transfer redirects.

## Local development

Run the following command to setup a local [kind](https://kind.sigs.k8s.io) cluster:

```shell
make dev
```

You should see the following output if successful:

```shell
╔═══════════════════════════════════════════════════════════════╗
║             🚀 Development Environment Ready! 🚀              ║
║                                                               ║
║   Run `make dev-port-forward`                                 ║
║   Grafana will be available at http://localhost:3000          ║
║                                                               ║
║   Data will be available in a few minutes.                    ║
║                                                               ║
║   Dashboards will refresh every 10s, run `make generate`      ║
║   and refresh your browser to see the changes.                ║
║                                                               ║
║   Alert and recording rules require `make dev-reload`.        ║
║                                                               ║
╚═══════════════════════════════════════════════════════════════╝
```

To delete the cluster, run the following:

```shell
make dev-down
```

## Releases

Releases use `version-MAJOR.MINOR.PATCH` tags. See the [releases](https://github.com/kubernetes-sigs/kubernetes-mixin/releases) for changelogs and generated dashboards, alerts, and recording rules. Changelogs start with `version-0.13.0`. The `version-0.12.0` and `version-0.13.0` tags mark snapshots of the legacy `release-0.12` and `release-0.13` branches. The `master` branch contains development changes between releases.

### Kubernetes compatibility

Mixin versions do not map one-to-one to Kubernetes versions. Compatibility depends on the metrics and labels exposed by Kubernetes and exporters such as kube-state-metrics, node-exporter, and windows-exporter, as well as which metrics your monitoring stack collects.

The tables below document known metric requirements and historical compatibility guidance. They do not guarantee that every dashboard and rule works with every later Kubernetes version. The [CI workflow](.github/workflows/ci.yaml) checks generation, formatting, linting, and rule tests; it does not test a matrix of Kubernetes versions.

#### Tagged releases and master

| Mixin reference                          | API-server SLI metrics | Scheduler metrics                           |
|------------------------------------------|------------------------|---------------------------------------------|
| `version-0.13.0` through `version-1.2.0` | Kubernetes v1.26+      | Removed e2e and binding metrics (see below) |
| `version-1.3.0` and `version-1.3.1`      | Kubernetes v1.26+      | Removed binding metric (see below)          |
| `version-1.4.0` through `version-1.5.6`  | Kubernetes v1.26+      | Kubernetes v1.29+                           |
| `master`                                 | Kubernetes v1.26+      | Kubernetes v1.29+                           |

- The API-server rules use `apiserver_request_sli_duration_seconds`, which [Kubernetes introduced in v1.26](https://github.com/kubernetes/kubernetes/pull/112679). The mixin adopted it in [#874](https://github.com/kubernetes-sigs/kubernetes-mixin/pull/874), before `version-0.13.0`.
- Older scheduler rules and dashboards use `scheduler_e2e_scheduling_duration_seconds` and `scheduler_binding_duration_seconds`, which Kubernetes removed. In `version-1.3.0`, [#1111](https://github.com/kubernetes-sigs/kubernetes-mixin/pull/1111) replaced the e2e metric with `scheduler_scheduling_attempt_duration_seconds`. Releases before `version-1.4.0` still use the removed binding metric and can have missing scheduler data even when the API-server metric requirement is met.
- In `version-1.4.0`, [#1140](https://github.com/kubernetes-sigs/kubernetes-mixin/pull/1140) replaced the binding metric with `scheduler_pod_scheduling_sli_duration_seconds`, which [Kubernetes introduced in v1.29](https://github.com/kubernetes/kubernetes/pull/119049).
- Setting `nativeHistograms: true` in `_config` generates native histogram queries and requires Prometheus v3.8.0+.

Pin a release tag and review its changelog when upgrading. Check that your monitoring stack collects the metrics and labels used by the dashboards and rules you deploy. Kubernetes version alone does not establish compatibility with your exporter versions or scrape configuration. Automated metric compatibility checks are tracked in [#1249](https://github.com/kubernetes-sigs/kubernetes-mixin/issues/1249).

#### Legacy release branches

The following guidance applies to the older release branches, including the `version-0.12.0` tag. For the `release-0.13` snapshot tagged as `version-0.13.0`, use the metric requirements above.

| Release branch | Kubernetes Compatibility | Prometheus Compatibility | Kube-state-metrics Compatibility |
|----------------|--------------------------|--------------------------|----------------------------------|
| release-0.1    | v1.13 and before         |                          |                                  |
| release-0.2    | v1.14.1 and before       | v2.11.0+                 |                                  |
| release-0.3    | v1.17 and before         | v2.11.0+                 |                                  |
| release-0.4    | v1.18                    | v2.11.0+                 |                                  |
| release-0.5    | v1.19                    | v2.11.0+                 |                                  |
| release-0.6    | v1.19+                   | v2.11.0+                 |                                  |
| release-0.7    | v1.19+                   | v2.11.0+                 | v1.x                             |
| release-0.8    | v1.20+                   | v2.11.0+                 | v2.0+                            |
| release-0.9    | v1.20+                   | v2.11.0+                 | v2.0+                            |
| release-0.10   | v1.20+                   | v2.11.0+                 | v2.0+                            |
| release-0.11   | v1.23+                   | v2.11.0+                 | v2.0+                            |
| release-0.12   | v1.23+                   | v2.11.0+                 | v2.0+                            |

In Kubernetes 1.14 there was a major [metrics overhaul](https://github.com/kubernetes/enhancements/issues/1206) implemented. Therefore v0.1.x of this repository is the last release to support Kubernetes 1.13 and previous version on a best effort basis.

Some alerts now use Prometheus filters made available in Prometheus 2.11.0, which makes this version of Prometheus a dependency.

This historical matrix is based on experience and may change as compatibility issues are reported.

Warning: By default the expressions will generate *grafana 7.2+* compatible rules using the *$\_\_rate_interval* variable for rate functions. If you need backward compatible rules please set *grafana72: false* in your *\_config*

### Release steps

Maintainers can trigger the [release workflow](.github/workflows/release.yaml) by pushing a git tag that matches the pattern: `version-*`.

1. Checkout `master` branch and pull for latest.

   ```bash
   git checkout master
   ```

2. Review the Kubernetes compatibility guidance above for metric changes in the new release. Update the release ranges and document any new requirements or removed metrics.

3. Create a tag following sem-ver versioning for the version and trigger release.

   ```bash
   # replace MAJOR.MINOR.PATCH with e.g. 1.2.3
   tag=version-MAJOR.MINOR.PATCH; git tag $tag && git push origin $tag
   ```

#### Decisions on backfilling releases

We wanted to backfill `release-0.1` to `release-0.12` to have a changelog, but we were not able to use a GitHub action in a newer commit to trigger a release that generates a changelog on older commits. See #489 for full discussion.

## Metrics Deprecation

The following recording rule is marked deprecated. It will be removed in v2.0.0.

```bash
node_namespace_pod_container:container_cpu_usage_seconds_total:sum_irate
```

It will be replaced by the following recording rule to preserve data points using `rate` and add `5m` to indicate the range of the rate query in the recording rule name.

```bash
node_namespace_pod_container:container_cpu_usage_seconds_total:sum_rate5m
```

## How to use

This mixin is designed to be vendored into the repo with your infrastructure config. To do this, use [jsonnet-bundler](https://github.com/jsonnet-bundler/jsonnet-bundler):

You then have three options for deploying your dashboards

1. Generate the config files and deploy them yourself
2. Use ksonnet to deploy this mixin along with Prometheus and Grafana
3. Use prometheus-operator to deploy this mixin (TODO)

## Generate config files

You can manually generate the alerts, dashboards and rules files, but first you must install some tools:

```
$ go install github.com/jsonnet-bundler/jsonnet-bundler/cmd/jb@latest
$ brew install jsonnet
```

Then, grab the mixin, its dependencies, and build:

```
$ git clone https://github.com/kubernetes-sigs/kubernetes-mixin
$ cd kubernetes-mixin
$ make generate
```

The `prometheus_alerts.yaml` and `prometheus_rules.yaml` files then need to passed to your Prometheus server, and the files in `dashboards_out` need to be imported into you Grafana server. The exact details will depending on how you deploy your monitoring stack to Kubernetes.

`metrics.txt` lists the source metrics used by the rendered alerts, rules, and dashboards. Run `make metrics` to regenerate it.

### Dashboards for Windows Nodes

There exist separate dashboards for windows resources.

1. Compute Resources / Cluster(Windows)
2. Compute Resources / Namespace(Windows)
3. Compute Resources / Pod(Windows)
4. USE Method / Cluster(Windows)
5. USE Method / Node(Windows)

These dashboards are based on metrics populated by [windows-exporter](https://github.com/prometheus-community/windows_exporter) from each Windows node.

## Running the tests

```sh
make test
```

## Using with prometheus-ksonnet

Alternatively you can also use the mixin with [prometheus-ksonnet](https://github.com/kausalco/public/tree/master/prometheus-ksonnet), a [ksonnet](https://github.com/ksonnet/ksonnet) module to deploy a fully-fledged Prometheus-based monitoring system for Kubernetes:

Make sure you have the ksonnet v0.8.0:

```
$ brew install https://raw.githubusercontent.com/ksonnet/homebrew-tap/82ef24cb7b454d1857db40e38671426c18cd8820/ks.rb
$ brew pin ks
$ ks version
ksonnet version: v0.8.0
jsonnet version: v0.9.5
client-go version: v1.6.8-beta.0+$Format:%h$
```

In your config repo, if you don't have a ksonnet application, make a new one (will copy credentials from current context):

```
$ ks init <application name>
$ cd <application name>
$ ks env add default
```

Grab the kubernetes-jsonnet module using and its dependencies, which include the kubernetes-mixin:

```
$ go get github.com/jsonnet-bundler/jsonnet-bundler/cmd/jb
$ jb init
$ jb install github.com/kausalco/public/prometheus-ksonnet
```

Assuming you want to run in the default namespace ('environment' in ksonnet parlance), add the follow to the file `environments/default/main.jsonnet`:

```jsonnet
local prometheus = import "prometheus-ksonnet/prometheus-ksonnet.libsonnet";

prometheus {
  _config+:: {
    namespace: "default",
  },
}
```

Apply your config:

```
$ ks apply default
```

## Using prometheus-operator

TODO

## Node label requirements

Some dashboards and recording rules require node-exporter metrics to expose a `node` label containing the Kubernetes node name. This must match the `node` label exposed by kube-state-metrics (KSM) to support joins between metrics from both exporters.

Node-exporter does not provide this Kubernetes-specific label by default. It must be added through the scrape configuration.

For example, when discovering node-exporter pods using Kubernetes service discovery, add the following relabeling rule to the scrape job:

```yaml
relabel_configs:
- source_labels: [__meta_kubernetes_pod_node_name]
  target_label: node
```

When using a Prometheus Operator CRD like `ServiceMonitor`, the equivalent configuration can be added to the relevant endpoint:

```yaml
relabelings:
- sourceLabels: [__meta_kubernetes_pod_node_name]
  targetLabel: node
```

These examples assume that Kubernetes pod metadata is available during target discovery. Other discovery mechanisms may require different source labels.

The `instance` label should not be assumed to contain the Kubernetes node name, as it typically identifies the scrape target.

## Multi-cluster support

Kubernetes-mixin can support dashboards across multiple clusters. You need either a multi-cluster [Thanos](https://github.com/improbable-eng/thanos) installation with `external_labels` configured or a [Cortex](https://github.com/cortexproject/cortex) system where a cluster label exists. To enable this feature you need to configure the following:

```jsonnet
    // Opt in to multi-cluster dashboards and cluster-aware resource overcommit alerts.
    showMultiCluster: true,
    clusterLabel: '<your cluster label>',
```

`showMultiCluster` also selects the cluster-aware resource overcommit alert expressions. These expressions group by the cluster label and retain the supported [additional grouping](#additional-grouping) dimensions. When `showMultiCluster` is `false`, they intentionally use global single-cluster aggregations.

## Additional grouping

`additionalGrouping` retains extra dimensions, such as a tenant, in the recording and alerting rules. It works with or without `showMultiCluster`. Configure the labels separately for the two kinds of rules:

```jsonnet
    additionalGrouping+: {
      recordingRules: ['tenant'],
      alertingRules: ['tenant'],
    },
```

A query-visible label such as `tenant`, when applied consistently to every input series, is a typical use case. The label may come from the metrics themselves or from a query layer such as Thanos; Prometheus external labels alone are not available during local rule evaluation.

The mixin only adds the configured labels to the `by(...)` and `on(...)` clauses of the rules. Without additional grouping, the rendered rules are unchanged.

### Label requirements

`additionalGrouping.recordingRules` and `additionalGrouping.alertingRules` preserve labels that are already present on the metrics used by a rule. A configured label must be present, with the same meaning, on every metric and intermediate recording rule involved in the relevant aggregations and binary operations. The mixin does not copy a label that exists on only one operand by adding `group_left(...)` or `group_right(...)`.

A few rules already join metrics where the mixin knows that a label exists on only one side. For these joins the label stays out of the matching labels, so the join still matches and the result carries the label from the side that has it. Examples are `container` on the cAdvisor metrics that are joined with `kube_pod_info`, `node` and `owner_name`, which a rule copies with `group_left(...)`, and `eviction_signal` and `operation_type`, which `kubelet_node_name` does not carry. The labels are still added to the aggregations that carry them through. Configuring one of these labels in `recordingRules` therefore works even though it is not present on every operand. Alerting rules are stricter: the CPU and memory overcommit alerts reject `container` and `owner_name`, and the `without()` aggregations of the kubernetes-resources alerts reject `node`, so of these examples only `eviction_signal` and `operation_type` work in `alertingRules`.

A label that only some exporters or metrics carry, and that is not one of the handled one-sided labels, is not supported when another operand in the same query does not carry it. Configuring such a one-sided label can produce no result or change the cardinality and meaning of the resulting recording or alerting rule.

### Which expressions are extended

These settings extend only expressions that already surface labels through grouping or matching. They do not introduce grouping into expressions that have no existing `by(...)` or `on(...)` clause, including direct expressions, `absent()` alerts, and the global single-cluster resource overcommit expressions. Those expressions remain unchanged unless an eligible resource-typed application alert is wrapped in a label-enrichment join with a non-empty applicable join-label list. In such a wrapper, additional grouping labels are appended to `on(...)` unless they are also enrichment payload labels. An additional grouping label such as `label_team` that is copied by `group_left(label_team)` is not appended as an additional match key, while the intrinsic resource, namespace, and cluster identity labels remain match keys. The same label is also left out of the `by(...)` and `on(...)` clauses of the wrapped alert's own expression, because only the `kube_<kind>_labels` metric carries it and the join adds it to the result. This applies per kind: with `pods_join_labels: ['label_team']` only, the pod alerts leave `label_team` out, and the StatefulSet, Job, and HorizontalPodAutoscaler alerts continue to group and match by it.

### Validation

When a grouping-aware rule is known to consume, overwrite, or otherwise be unable to preserve a configured label, rendering fails instead of silently omitting that label. Rendering also fails when a configured label would be removed by a `without` aggregation, and labels used by recording-backed alerts must be configured in both lists.

Each rule module validates the labels for its own rules, so the full mixin accepts only labels that every included module can preserve, while a module that is imported on its own checks only its own rules. These checks apply regardless of `showMultiCluster`, `nativeHistograms` and the API server SLO windows, so switching any of these settings never makes a rendering configuration fail.

### Limitations

- Only the multi-cluster resource overcommit expressions retain the additional dimensions. The single-cluster expressions aggregate globally.
- The kube-apiserver availability and burn-rate rules keep their existing `or vector(0)` fallbacks for missing bucket and 5xx series. That fallback only applies when the whole operand is empty, so a group that lacks those series gets no availability or burn-rate value, in the same way a cluster does without additional grouping.
- The Windows node memory utilisation ratio keeps its global `scalar(sum(...))` denominator, because the expression has no `by(...)` or `on(...)` clause to extend.
- The bundled dashboards do not support `additionalGrouping.recordingRules`. Dashboard generation is not blocked, but arbitrary dimensions require corresponding Grafana variables and selectors. Without those customizations, two tenants exposing the same cluster, namespace, and pod identity can produce multiple right-hand series for dashboard joins that match only those standard labels. Deployments that need grouped dashboards must provide customized dashboards that select and match every additional dimension.

## Additional static labels

`additionalStaticLabels` adds constant labels to the rules the mixin renders. Configure the labels separately for the recording and the alerting rules:

```jsonnet
    additionalStaticLabels+: {
      recordingRules: { tenant: 'a' },
      alertingRules: { team: 'platform' },
    },
```

Every recording rule then records its series with `tenant="a"`, and every alert carries `team="platform"`. The expressions do not change, only the `labels` of the rules. Without configured labels the rendered rules are unchanged.

A typical use is to render the mixin once per tenant and load all renderings into one ruler. Each rendering then writes distinct series instead of overwriting the series of the others. Keep each rendering in its own rule file or namespace, because the group names are identical.

### Semantics

- A static label overwrites a label of the same name that the expression produces, which is how Prometheus treats the `labels` of a rule. The mixin cannot know all labels an expression produces, so it does not detect this.
- Alerts that read recording rules carry the labels of the recorded series only when their expression keeps them. `KubeletPlegDurationHigh` keeps `tenant`, for example, while `KubeAPIErrorBudgetBurn` aggregates by cluster and does not. When both kinds set the same label, the value of `alertingRules` wins.
- The labels of the `recordingRules` also apply to the Windows rules in `rules/windows.libsonnet`.
- Alert label values go through Prometheus label templating, so `'{{ $labels.node }}'` is evaluated for alerts. Recording rule labels are not templated. Values are not trimmed, so a whitespace-only value is accepted.
- The labels are added by `rules/rules.libsonnet`, `alerts/alerts.libsonnet` and `rules/windows.libsonnet`, as the last step of each. A module file that is composed on its own, such as `rules/kubelet.libsonnet`, is not labeled. Groups that are composed before the mixin are labeled as well, because the step covers every group that exists at that point, and rendering fails if such a rule already sets a label to another value. Rules composed after the mixin are left alone.

### Validation

Rendering fails when:

- `additionalStaticLabels` or one of its kinds is not an object, it has a key other than `recordingRules` and `alertingRules`, or a value is not a non-empty string. An empty label value would remove the label in Prometheus.
- A label name is not a valid Prometheus label name or is a reserved name that starts with `__` and has more characters after it. The alerting rules also reserve `alertname` and `severity`.
- A label is also configured in `additionalGrouping` for the same kind. Grouping preserves the label of the source series, and a constant would overwrite it.
- A label of the alerting rules is also copied onto alerts by a `*_join_labels` setting, such as `label_team`.
- A rule already sets the label to another value itself, such as `verb` on the API server recording rules or `long` and `short` on `KubeAPIErrorBudgetBurn`.

### Filtering references to recorded series

Several rules read the series that other rules of the mixin record, for example `node_namespace_pod:kube_pod_info:` and `apiserver_request:burnrate1h`. In a ruler that holds the renderings of several tenants, such a rule reads the series of every tenant, and computes the wrong value. `filterRecordedReferences` limits these references to the series that carry the labels of `additionalStaticLabels.recordingRules`. Configure it separately for the recording and the alerting rules:

```jsonnet
    additionalStaticLabels+: {
      recordingRules: { tenant: 'a' },
    },
    filterRecordedReferences+: {
      recordingRules: true,
      alertingRules: true,
    },
```

Every reference to a recorded series in the expression then gets the static labels as `=` matchers, so `topk by (cluster, namespace, pod) (1, node_namespace_pod:kube_pod_info:)` reads `node_namespace_pod:kube_pod_info:{tenant="a"}`. Other metrics are not changed. `recordingRules` filters the recording rules, including the Windows rules, and `alertingRules` filters the alerts that read recording rules: `KubeAPIErrorBudgetBurn`, `KubeletPlegDurationHigh`, `KubeCPUOvercommit` and `KubeMemoryOvercommit`. Both use the labels of `additionalStaticLabels.recordingRules`, because those are the labels of the recorded series. Both are off by default.

- Every recorded series that a rule reads must carry the labels, which means it is written by this rendering of the mixin. A series with the same name from another source, without the labels, is not read any more.
- Switching it on also moves the reads to the new series, so results stay empty until the recording rules have recorded with the labels.
- Rendering fails when a kind is enabled and `additionalStaticLabels.recordingRules` is empty, because there is nothing to filter by, and when `alertingRules` is enabled but the recording rules are not part of the same mixin, because the names of the recorded series are not known.
- Only the references to recorded series change. Names inside strings and comments are not references, and the dashboards are not changed.
- The filter parses every expression in Jsonnet, which slows the rendering down when it is enabled: by about 0.6 seconds with go-jsonnet, and by about 5 seconds with the C++ implementation of jsonnet, on top of its slower baseline.

### Limitations

- The labels are only added to the rules. Unless you enable `filterRecordedReferences`, the rules still read the recorded series of every rendering in the ruler, so a rendering that shares a ruler with others can read the recorded series of the others.
- The bundled dashboards do not use `additionalStaticLabels`. They read the recorded series without the extra labels, and queries that match recorded and raw series without `on(...)` can lose their matches.

## Rule group name suffixes

`ruleGroupNameSuffixes` appends a suffix to the name of every rule group. Configure the suffixes separately for the recording and the alerting rules:

```jsonnet
    ruleGroupNameSuffixes+: {
      recordingRules: '-tenant-a',
      alertingRules: '-tenant-a',
    },
```

The group `kube-apiserver-burnrate.rules` is then named `kube-apiserver-burnrate.rules-tenant-a`, and the alert group `kubernetes-apps` is named `kubernetes-apps-tenant-a`. The suffix is appended as it is, so include any separator. Only the group names change. Without configured suffixes the rendered rules are unchanged.

Rulers identify a group by its name within a rule file or namespace, so a suffix lets the renderings of several tenants share one rule file or namespace. Loading the renderings into separate files or namespaces works without suffixes.

- Each kind needs a string. Rendering fails when a suffix or the configuration is not, or when the configuration has a key other than `recordingRules` and `alertingRules`.
- The suffix of the recording rules also applies to the groups in `rules/windows.libsonnet`. A group is suffixed once, whichever order the mixin and the Windows rules are composed in.
- Like `additionalStaticLabels`, the suffixes are applied by `rules/rules.libsonnet`, `alerts/alerts.libsonnet` and `rules/windows.libsonnet`. A module file that is composed on its own is not suffixed. Groups that are composed before the mixin are suffixed as well.
- Group names must stay unique within a rule file. Choose suffixes that keep the groups of all renderings in one file apart.

## Additional selectors

`additionalSelectors` adds label matchers, such as a tenant, to the raw metrics that the recording and alerting rules query. Configure the matchers separately for the two kinds of rules. Each entry is an object with a `label`, a `matcher` and a `value`:

```jsonnet
    additionalSelectors+: {
      recordingRules: [
        { label: 'tenant', matcher: '=', value: 'team-a' },
      ],
      alertingRules: [
        { label: 'tenant', matcher: '=', value: 'team-a' },
      ],
    },
```

The `matcher` is one of `=`, `!=`, `=~` and `!~`. The `value` is a string. With the example above, a selector such as `kube_pod_status_phase{job="kube-state-metrics"}` becomes `kube_pod_status_phase{job="kube-state-metrics",tenant="team-a"}`. Without additional selectors, the rendered rules are unchanged.

### Which selectors are extended

The mixin appends the matchers to every selector of a raw metric in the rules. This includes the exporter selectors, such as `cadvisorSelector` and `kubeStateMetricsSelector`, the metrics that have no exporter selector, the `absent()` alerts, and the `kube_pod_labels` join of a label-enrichment wrapper.

References to the mixin's own recording rules do not receive the matchers, because the rules that produce those series already filter the raw metrics. The bundled dashboards do not apply `additionalSelectors` either.

### Validation

Rendering fails when `additionalSelectors` is not an object or one of its lists is not a list, when an entry is not an object with exactly the fields `label`, `matcher` and `value`, when the label is not a valid Prometheus label name or is a reserved label name starting with `__`, such as `__name__`, when the matcher is not supported, or when the value is not a string.

The `alertingRules` selectors must not be on a label that the `*_join_labels` configuration adds to alerts, such as `label_team` in `pods_join_labels: ['label_team']`. Only the `kube_<kind>_labels` metric carries such a label. A selector that needs the label, such as `=` or `=~`, would filter out every raw series and the alerts could never fire, while one that also matches series without the label, such as `!=` or `!~`, would only filter the `kube_<kind>_labels` join of the enriched kinds. Rendering fails instead, for the join labels of every kind, because the selectors apply to all alerts. The `recordingRules` selectors are not restricted, because the recording rules do not join these labels.

The alerts that read recording rules, such as `KubeAPIErrorBudgetBurn`, `KubeletPlegDurationHigh` and the CPU and memory overcommit alerts, cannot filter the raw metrics behind those rules. Rendering fails when `alertingRules` contains an entry that `recordingRules` does not contain.

## Native histograms

Set `nativeHistograms: true` in `_config` to switch `histogram_quantile` rules, alerts, and dashboard queries (along with companion rate queries) to Prometheus native histograms instead of classic `_bucket` and `_count` series. This option requires Prometheus v3.8.0+ with `scrape_native_histograms: true`.

Set these Prometheus scrape options to keep full rule, alert, and dashboard coverage:

- `always_scrape_classic_histograms: true` on `kube-apiserver` so the fixed-bucket SLO availability and burnrate rules still receive `apiserver_request_sli_duration_seconds_bucket` and `apiserver_request_sli_duration_seconds_count`.
- `convert_classic_histograms_to_nhcb: true` on `kube-apiserver`, `kube-controller-manager`, and `kube-scheduler` when scraping Kubernetes releases where `apiserver_client_certificate_expiration_seconds`, `workqueue_queue_duration_seconds`, and `rest_client_request_duration_seconds` expose only classic buckets.

```jsonnet
    // Opt-in to Prometheus native histogram queries (requires Prometheus v3.8.0+).
    nativeHistograms: true,
```

## Customising the mixin

Kubernetes-mixin allows you to override the selectors used for various jobs, to match those used in your Prometheus set. You can also customize the dashboard names and add grafana tags.

In a new directory, add a file `mixin.libsonnet`:

```jsonnet
local kubernetes = import "kubernetes-mixin/mixin.libsonnet";

kubernetes {
  _config+:: {
    kubeStateMetricsSelector: 'job="kube-state-metrics"',
    cadvisorSelector: 'job="kubernetes-cadvisor"',
    nodeExporterSelector: 'job="kubernetes-node-exporter"',
    kubeletSelector: 'job="kubernetes-kubelet"',
    grafanaK8s+:: {
      dashboardNamePrefix: 'Mixin / ',
      dashboardTags: ['kubernetes', 'infrastucture'],
    },
  },
}
```

Then, install the kubernetes-mixin:

```
$ jb init
$ jb install github.com/kubernetes-sigs/kubernetes-mixin
```

Generate the alerts, rules and dashboards:

```
$ jsonnet -J vendor -S -e 'std.manifestYamlDoc((import "mixin.libsonnet").prometheusAlerts)' > alerts.yml
$ jsonnet -J vendor -S -e 'std.manifestYamlDoc((import "mixin.libsonnet").prometheusRules)' >files/rules.yml
$ jsonnet -J vendor -m files/dashboards -e '(import "mixin.libsonnet").grafanaDashboards'
```

### Customising alert annotations

The steps described below extend on the existing mixin library without modifying the original git repository. This is to make consuming updates to your extended alert definitions easier. These definitions can reside outside of this repository and added to your own custom location, where you can define your alert dependencies in your `jsonnetfile.json` and add customisations to the existing definitions.

In your working directory, create a new file `kubernetes_mixin_override.libsonnet` with the following:

```jsonnet
local utils = import 'lib/utils.libsonnet';
(import 'mixin.libsonnet') +
(
  {
    prometheusAlerts+::
      // The specialAlerts can be in any other config file
      local slack = 'observability';
      local specialAlerts = {
        KubePodCrashLooping: { slack_channel: slack },
        KubePodNotReady: { slack_channel: slack },
      };

      local addExtraAnnotations(rule) = rule {
        [if 'alert' in rule then 'annotations']+: {
          dashboard: 'https://foo.bar.co',
          [if rule.alert in specialAlerts then 'slack_channel']: specialAlerts[rule.alert].slack_channel,
        },
      };
      utils.mapRuleGroups(addExtraAnnotations),
  }
)
```

Create new file: `lib/kubernetes_customised_alerts.jsonnet` with the following:

```jsonnet
std.manifestYamlDoc((import '../kubernetes_mixin_override.libsonnet').prometheusAlerts)
```

Running `jsonnet -S lib/kubernetes_customised_alerts.jsonnet` will build the alerts with your customisations.

Same result can be achieved by modyfying the existing `config.libsonnet` with the content of `kubernetes_mixin_override.libsonnet`.

## Background

### Alert Severities

While the community has not yet fully agreed on alert severities and their to be used, this repository assumes the following paradigms when setting the severities:

- Critical: An issue, that needs to page a person to take instant action
- Warning: An issue, that needs to be worked on but in the regular work queue or for during office hours rather than paging the oncall
- Info: Is meant to support a trouble shooting process by informing about a non-normal situation for one or more systems but not worth a page or ticket on its own.

### Architecture and Technical Decisions

- For more motivation, see "[The RED Method: How to instrument your services](https://kccncna17.sched.com/event/CU8K/the-red-method-how-to-instrument-your-services-b-tom-wilkie-kausal?iframe=no&w=100%&sidebar=yes&bg=no)" talk from CloudNativeCon Austin.
- For more information about monitoring mixins, see this [design doc](DESIGN.md).

## Note

You can use the external tool call [prom-metrics-check](https://github.com/ContainerSolutions/prom-metrics-check) to validate the created dashboards. This tool allows you to check if the metrics installed and used in Grafana dashboards exist in the Prometheus instance. Please have a look at https://github.com/ContainerSolutions/prom-metrics-check.
