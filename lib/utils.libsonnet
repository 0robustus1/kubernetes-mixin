// Copyright kubernetes-mixin Authors
// SPDX-License-Identifier: Apache-2.0
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// Removes duplicates while keeping the first occurrence of each element in place.
local unique(items) = std.foldl(
  function(acc, item) if std.member(acc, item) then acc else acc + [item],
  items,
  []
);

// The configured labels of one kind, which are empty when the configuration does not define them,
// for example after overriding additionalGrouping without `+`. Fails when the configuration is not
// an object of lists.
local configuredGroupingLabels(config, kind) =
  local additionalGrouping = std.get(config, 'additionalGrouping', {});
  local labels =
    if std.type(additionalGrouping) != 'object'
    then error 'additionalGrouping must be an object, got %s' % std.type(additionalGrouping)
    else std.get(additionalGrouping, kind, []);
  if std.type(labels) != 'array'
  then error 'additionalGrouping.%s must be an array of Prometheus label name strings, got %s' % [kind, std.type(labels)]
  else labels;

local groupingLabels(queryLabels, additionalLabels) =
  std.join(', ', unique(queryLabels + additionalLabels));

local withoutLabels(labels, excludedLabels) =
  [label for label in labels if !std.member(excludedLabels, label)];

// Returns the labels, or fails with the message and the conflicting labels when there are any.
local failOnConflicts(labels, conflicts, message) =
  if std.length(conflicts) > 0
  then error '%s: %s' % [message, std.join(', ', unique(conflicts))]
  else labels;

local validLabelName(label) =
  local isLetter(char) =
    (char >= 'a' && char <= 'z') ||
    (char >= 'A' && char <= 'Z');
  local isDigit(char) = char >= '0' && char <= '9';
  local chars = std.stringChars(label);
  std.length(chars) > 0 &&
  (isLetter(chars[0]) || chars[0] == '_') &&
  std.all([isLetter(char) || isDigit(char) || char == '_' for char in chars]);

local reservedLabelName(label) =
  local chars = std.stringChars(label);
  std.length(chars) > 2 &&
  (chars[0] == '_') && (chars[1] == '_');

local validateGroupingLabels(labels, groupingConfig) =
  [
    if std.type(label) != 'string'
    then error '%s must contain only Prometheus label name strings, got %s' % [groupingConfig, std.type(label)]
    else if !validLabelName(label)
    then error '%s contains an invalid Prometheus label name: %s' % [groupingConfig, label]
    else if reservedLabelName(label)
    then error '%s contains a reserved Prometheus label name that should not be used for grouping: %s' % [groupingConfig, label]
    else label
    for label in labels
  ];

// The configured selectors of one kind, which are empty when the configuration does not define
// them, for example after overriding additionalSelectors without `+`. Fails when the configuration
// is not an object of lists.
local configuredSelectors(config, kind) =
  local additionalSelectors = std.get(config, 'additionalSelectors', {});
  local selectors =
    if std.type(additionalSelectors) != 'object'
    then error 'additionalSelectors must be an object, got %s' % std.type(additionalSelectors)
    else std.get(additionalSelectors, kind, []);
  if std.type(selectors) != 'array'
  then error 'additionalSelectors.%s must be an array of selector objects, got %s' % [kind, std.type(selectors)]
  else selectors;

local selectorMatchers = ['=', '!=', '=~', '!~'];

// The configuration fields that hold the selector of one exporter or component.
local exporterSelectorKeys = [
  'cadvisorSelector',
  'kubeletSelector',
  'kubeStateMetricsSelector',
  'nodeExporterSelector',
  'kubeSchedulerSelector',
  'kubeControllerManagerSelector',
  'kubeApiserverSelector',
  'kubeProxySelector',
  'windowsExporterSelector',
];

local validateSelectors(selectors, selectorConfig) =
  [
    if std.type(selector) != 'object' || std.objectFields(selector) != ['label', 'matcher', 'value']
    then error '%s must contain only objects with the fields label, matcher and value, got %s' % [selectorConfig, std.manifestJsonMinified(selector)]
    else if std.type(selector.label) != 'string' || !validLabelName(selector.label)
    then error '%s contains an invalid Prometheus label name: %s' % [selectorConfig, std.manifestJsonMinified(selector.label)]
    else if reservedLabelName(selector.label)
    then error '%s contains a reserved Prometheus label name that should not be used for selecting: %s' % [selectorConfig, selector.label]
    else if !std.member(selectorMatchers, selector.matcher)
    then error '%s contains an unsupported matcher for label %s, expected one of =, !=, =~ or !~: %s' % [selectorConfig, selector.label, std.manifestJsonMinified(selector.matcher)]
    else if std.type(selector.value) != 'string'
    then error '%s must contain string values, got %s for label %s' % [selectorConfig, std.type(selector.value), selector.label]
    else selector
    for selector in selectors
  ];

// The kinds of resource that wrap_rule_for_labels enriches with the labels of kube_<kind>_labels,
// as detected by ruleKind.
local enrichedKinds = ['pod', 'statefulset', 'deployment', 'daemonset', 'horizontalpodautoscaler', 'job'];

// Fails when a selector is on a label that label enrichment adds to alerts. Only kube_<kind>_labels
// carries such a label, so selecting the raw metrics on it would filter out every series.
local rejectEnrichmentSelectors(selectors, enrichmentLabels, selectorConfig) =
  failOnConflicts(
    selectors,
    [selector.label for selector in selectors if std.member(enrichmentLabels, selector.label)],
    '%s contains labels that the *_join_labels configuration adds to alerts from kube_<kind>_labels, which the raw metrics do not carry' % selectorConfig
  );

local renderSelector(selector) =
  '%s%s%s' % [selector.label, selector.matcher, std.escapeStringJson(selector.value)];

local rejectGroupingLabels(labels, rejectedLabels, context, groupingConfig) =
  failOnConflicts(
    labels,
    [label for label in labels if std.member(rejectedLabels, label)],
    '%s contains labels that cannot be preserved in %s' % [groupingConfig, context]
  );

local rejectLabelsExcludedByWithout(labels, excludedLabels, context, groupingConfig) =
  failOnConflicts(
    labels,
    [label for label in labels if std.member(excludedLabels, label)],
    '%s contains labels removed by without() aggregations in %s' % [groupingConfig, context]
  );

// The kind of resource a rule is enriched for: the hidden `kind` field of the rule when present,
// otherwise detected from the alert name. The kinds it returns are listed in enrichedKinds, which
// has to be kept in sync.
local ruleKind(rule) =
  if 'kind' in rule then rule.kind
  // Handle Alerts
  else if std.objectHas(rule, 'alert') then
    if std.startsWith(rule.alert, 'KubePod') then 'pod'
    else if std.startsWith(rule.alert, 'KubeContainer') then 'pod'
    else if std.startsWith(rule.alert, 'KubeStateful') then 'statefulset'
    else if std.startsWith(rule.alert, 'KubeDeploy') then 'deployment'
    else if std.startsWith(rule.alert, 'KubeDaemon') then 'daemonset'
    else if std.startsWith(rule.alert, 'KubeHpa') then 'horizontalpodautoscaler'
    else if std.startsWith(rule.alert, 'KubeJob') then 'job'
    else 'none'
  else 'none';

local requireAlertGroupingInRecordingRules(labels, recordingLabels, context) =
  failOnConflicts(
    labels,
    [label for label in labels if !std.member(recordingLabels, label)],
    'additionalGrouping.alertingRules labels used by recording-backed alerts must also be configured in additionalGrouping.recordingRules for %s' % context
  );

{
  mapRuleGroups(f): {
    groups: [
      group {
        rules: [
          f(rule)
          for rule in super.rules
        ],
      }
      for group in super.groups
    ],
  },

  // Validates the configured additional grouping labels of one kind ('recordingRules' or
  // 'alertingRules') for a module. Labels are rejected when they are not valid label names,
  // when the module's without() aggregations drop them (removedByWithout), or when the
  // module's queries consume, overwrite or otherwise cannot preserve them (rejected). The
  // labels every rule of the kind reserves are rejected implicitly. Returns the validated
  // labels, a by() helper that appends them, minus any per-rule exclusions, to a list of
  // query labels, and requireRecorded() for alerts that read recording rules.
  grouping(config, kind, context, rejected=[], removedByWithout=[])::
    local name = 'additionalGrouping.' + kind;
    local reserved = if kind == 'alertingRules' then ['__name__', 'alertname', 'severity'] else ['__name__'];
    local labels = rejectGroupingLabels(
      rejectLabelsExcludedByWithout(
        validateGroupingLabels(configuredGroupingLabels(config, kind), name),
        removedByWithout,
        context,
        name
      ),
      reserved + rejected,
      context,
      name
    );
    {
      labels: labels,
      by(queryLabels, excluded=[]):: groupingLabels(queryLabels, withoutLabels(labels, excluded)),
      // Checks that the labels, minus the inherentlyRecordedLabels, which the alert does not read from
      // recording rules, are also configured for the recording rules that back the alert.
      requireRecorded(inherentlyRecordedLabels, alertContext)::
        requireAlertGroupingInRecordingRules(
          withoutLabels(labels, inherentlyRecordedLabels),
          configuredGroupingLabels(config, 'recordingRules'),
          alertContext
        ),
    },

  // Validates the configured additional selectors of one kind ('recordingRules' or
  // 'alertingRules'). Selectors of alertingRules must not be on labels that the *_join_labels
  // configuration adds to alerts. Returns the validated entries, the rendered matchers as one string,
  // apply(), which adds the matchers to the exporter selectors of a configuration and provides
  // prefixedAdditionalSelector and additionalSelectorBraces for metrics that have no exporter
  // selector, and requireRecorded() for alerts that read recording rules.
  selectors(config, kind)::
    local name = 'additionalSelectors.' + kind;
    // Recording rules do not join the enrichment labels, so only alerts are restricted.
    local enrichmentLabels =
      if kind == 'alertingRules'
      then unique(std.flattenArrays([self.enrichmentLabels(config, enrichedKind) for enrichedKind in enrichedKinds]))
      else [];
    // Identical entries, such as one configured through two overrides, render only once.
    local entries = unique(rejectEnrichmentSelectors(
      validateSelectors(configuredSelectors(config, kind), name),
      enrichmentLabels,
      name
    ));
    local rendered = [renderSelector(selector) for selector in entries];
    local matchers = std.join(',', rendered);
    local extend(base) =
      if matchers == '' then base
      else if base == '' then matchers
      else base + ',' + matchers;
    {
      entries: entries,
      matchers: matchers,
      apply(c)::
        c {
          prefixedAdditionalSelector: if matchers == '' then '' else matchers + ',',
          additionalSelectorBraces: if matchers == '' then '' else '{' + matchers + '}',
        } + {
          [key]: extend(c[key])
          for key in exporterSelectorKeys
          if std.objectHasAll(c, key)
        },
      // Alerts that read recording rules cannot filter the raw metrics behind them, so the
      // selectors have to be applied by the recording rules as well.
      requireRecorded(alertContext)::
        local recorded = [
          renderSelector(selector)
          for selector in validateSelectors(configuredSelectors(config, 'recordingRules'), 'additionalSelectors.recordingRules')
        ];
        failOnConflicts(
          rendered,
          [selector for selector in rendered if !std.member(recorded, selector)],
          'additionalSelectors.alertingRules selectors used by recording-backed alerts must also be configured in additionalSelectors.recordingRules for %s' % alertContext
        ),
    },

  humanizeSeconds(s)::
    if s > 60 * 60 * 24
    then '%.1f days' % (s / 60 / 60 / 24)
    else '%.1f hours' % (s / 60 / 60),

  // The labels that wrap_rule_for_labels copies onto the rules of the kind, such as 'pod', from the
  // kube_<kind>_labels metric. Only that metric carries them, so a rule must not group or match its
  // own metrics by them. Configurations without a list for the kind do not enrich it.
  enrichmentLabels(config, kind):: std.get(config, '%ss_join_labels' % kind, []),

  // Handle adding `group left` to join labels into rule by wrapping the rule in () * on(xxx) group_left(xxx) kube_xxx_labels
  // If kind of rule is not defined try to detect rule type by alert name
  // additionalLabels are extra matching labels, such as the validated grouping.labels of the
  // calling module. They default to none, so callers outside the mixin keep their existing
  // matching labels regardless of additionalGrouping.
  // Rules that group by additional labels render their expression with enrichmentLabels() of the
  // same kind excluded, which the hidden `kind` field of the rule keeps consistent with this wrapper.
  wrap_rule_for_labels(rule, config, additionalLabels=[]):
    // Detect Kind of rule from name unless hidden `kind field is passed in the rule`
    local kind = ruleKind(rule);

    local labels = {
      join_labels: config['%ss_join_labels' % kind],
      // since the label 'job' is reserved, the resource with kind Job uses the label 'job_name' instead
      on_labels: ['%s' % (if kind == 'job' then 'job_name' else kind), '%s' % config.namespaceLabel, '%s' % config.clusterLabel],
      metric: 'kube_%s_labels%s' % [kind, std.get(config, 'additionalSelectorBraces', '')],
    };
    local additionalMatchingLabels = withoutLabels(
      additionalLabels,
      labels.join_labels + ['alertname'] + (if std.objectHas(rule, 'labels') then std.objectFields(rule.labels) else [])
    );
    local matchingLabels =
      if std.length(additionalMatchingLabels) == 0
      then std.join(',', labels.on_labels)
      else groupingLabels(labels.on_labels, additionalMatchingLabels);

    // Failed to identify kind - return raw rule
    if kind == 'none' then rule
    // No join labels passed in the config - return raw rule
    else if std.length(labels.join_labels) == 0 then rule
    // Wrap expr with join group left
    else
      rule {
        local expr = super.expr,
        expr: '(%(expr)s) * on (%(on)s) group_left(%(join)s) %(metric)s' % {
          expr: expr,
          on: matchingLabels,
          join: std.join(',', labels.join_labels),
          metric: labels.metric,
        },
      },

  // if showMultiCluster is true in config, return the string, otherwise return an empty string
  ifShowMultiCluster(config, string)::
    if config.showMultiCluster then string else '',
}
