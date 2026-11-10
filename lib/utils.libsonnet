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

local isLetter(char) =
  (char >= 'a' && char <= 'z') ||
  (char >= 'A' && char <= 'Z');

local isDigit(char) = char >= '0' && char <= '9';

local validLabelName(label) =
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

// The resource kinds whose alerts are enriched with the labels of kube_<kind>_labels. Keep it in sync
// with ruleKind().
local enrichedKinds = ['pod', 'statefulset', 'deployment', 'daemonset', 'horizontalpodautoscaler', 'job'];

// The labels that wrap_rule_for_labels copies onto the rules of the kind, such as 'pod', from the
// kube_<kind>_labels metric. Only that metric carries them, so a rule must not group or match its
// own metrics by them. Configurations without a list for the kind do not enrich it.
local enrichmentLabels(config, kind) = std.get(config, '%ss_join_labels' % kind, []);

// The kinds of rules that the configurations keyed by kind accept.
local ruleKinds = ['recordingRules', 'alertingRules'];

// Returns the configuration of a kind-keyed setting, or fails when it has other keys than the kinds,
// which would otherwise be a silent no-op, for example after misspelling a kind.
local failOnUnknownKinds(configName, byKind) =
  failOnConflicts(
    byKind,
    [kind for kind in std.objectFields(byKind) if !std.member(ruleKinds, kind)],
    '%s contains unknown kinds of rules, expected %s' % [configName, std.join(' or ', ruleKinds)]
  );

// The configured static labels of one kind, an object of label names to values, which are empty when
// the configuration does not define them, for example after overriding additionalStaticLabels without
// `+`. Fails when the configuration is not an object of objects.
local configuredStaticLabels(config, kind) =
  local additionalStaticLabels = std.get(config, 'additionalStaticLabels', {});
  local labels =
    if std.type(additionalStaticLabels) != 'object'
    then error 'additionalStaticLabels must be an object, got %s' % std.type(additionalStaticLabels)
    else std.get(failOnUnknownKinds('additionalStaticLabels', additionalStaticLabels), kind, {});
  if std.type(labels) != 'object'
  then error 'additionalStaticLabels.%s must be an object of label names to string values, got %s' % [kind, std.type(labels)]
  else labels;

// The configured group name suffix of one kind, which is empty when the configuration does not define
// it, for example after overriding ruleGroupNameSuffixes without `+`. Fails when the configuration is
// not an object of strings.
local configuredGroupNameSuffix(config, kind) =
  local ruleGroupNameSuffixes = std.get(config, 'ruleGroupNameSuffixes', {});
  local suffix =
    if std.type(ruleGroupNameSuffixes) != 'object'
    then error 'ruleGroupNameSuffixes must be an object, got %s' % std.type(ruleGroupNameSuffixes)
    else std.get(failOnUnknownKinds('ruleGroupNameSuffixes', ruleGroupNameSuffixes), kind, '');
  if std.type(suffix) != 'string'
  then error 'ruleGroupNameSuffixes.%s must be a string, got %s' % [kind, std.type(suffix)]
  else suffix;

// The configured switch of reference filtering for one kind, which is off when the configuration does
// not define it, for example after overriding filterRecordedReferences without `+`. Fails when the
// configuration is not an object of booleans.
local configuredReferenceFilter(config, kind) =
  local filterRecordedReferences = std.get(config, 'filterRecordedReferences', {});
  local enabled =
    if std.type(filterRecordedReferences) != 'object'
    then error 'filterRecordedReferences must be an object, got %s' % std.type(filterRecordedReferences)
    else std.get(failOnUnknownKinds('filterRecordedReferences', filterRecordedReferences), kind, false);
  if std.type(enabled) != 'boolean'
  then error 'filterRecordedReferences.%s must be a boolean, got %s' % [kind, std.type(enabled)]
  else enabled;

// Splits a PromQL expression into tokens, in order, so that joining their texts gives the expression
// back. A token is a run of metric name characters ('name'), a string or a comment ('literal'), or any
// other run of characters ('other').
// The literals are found first, from the few characters that can start, escape or end one, and the
// code between them is split into runs without any state, because evaluating a state for every
// character of every rule expression is too slow.
local promqlTokens(expr) =
  local chars = std.stringChars(expr);
  local count = std.length(chars);
  local nameChars = { [c]: true for c in std.stringChars('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_:') };
  // The positions of the characters that matter for literals.
  local special = { [c]: true for c in ['"', "'", '`', '#', '\\', '\n'] };
  local events = [i for i in std.range(0, count - 1) if std.objectHas(special, chars[i])];
  local scan = std.foldl(
    function(state, i)
      local c = chars[i];
      if i == state.skip then state
      else if state.mode == 'string' then
        if c == '\\' && state.quote != '`' then state { skip: i + 1 }
        else if c == state.quote then state { mode: 'code', literals: state.literals + [[state.start, i + 1]] }
        else state
      else if state.mode == 'comment' then
        if c == '\n' then state { mode: 'code', literals: state.literals + [[state.start, i]] } else state
      else if c == '"' || c == "'" || c == '`' then state { mode: 'string', start: i, quote: c }
      else if c == '#' then state { mode: 'comment', start: i }
      else state,
    events,
    { mode: 'code', start: 0, quote: '', skip: -1, literals: [] }
  );
  local literals = scan.literals + (if scan.mode == 'code' then [] else [[scan.start, count]]);
  // The tokens of a piece of code, without any literal in it.
  local codeTokens(from, to) =
    local text = std.substr(expr, from, to - from);
    local isName = [std.objectHas(nameChars, c) for c in std.stringChars(text)];
    local starts = [i for i in std.range(0, to - from - 1) if i == 0 || isName[i] != isName[i - 1]];
    [
      {
        text: std.substr(text, starts[k], (if k + 1 < std.length(starts) then starts[k + 1] else to - from) - starts[k]),
        kind: if isName[starts[k]] then 'name' else 'other',
      }
      for k in std.range(0, std.length(starts) - 1)
    ];
  std.flattenArrays([
    codeTokens(if k == 0 then 0 else literals[k - 1][1], if k < std.length(literals) then literals[k][0] else count)
    + (if k < std.length(literals) then [{ text: std.substr(expr, literals[k][0], literals[k][1] - literals[k][0]), kind: 'literal' }] else [])
    for k in std.range(0, std.length(literals))
  ]);

// Adds the matchers, such as `tenant="a"`, to every selector in the expression whose metric name is
// one of the names. Names inside strings and comments are not references. `foo` becomes
// `foo{tenant="a"}` and `foo{verb="read"}` becomes `foo{tenant="a",verb="read"}`.
local addMatchersToReferences(expr, names, matchers) =
  local join = std.join(',', matchers);
  local tokens = promqlTokens(expr);
  local blank = ' \t\r\n';
  local isReference(token) = token.kind == 'name' && std.objectHas(names, token.text);
  // Whether the token continues the selector of the reference before it with its label matchers.
  local opensMatchers(token) = token.kind == 'other' && std.startsWith(std.lstripChars(token.text, blank), '{');
  std.join('', [
    local token = tokens[i];
    if isReference(token)
    then token.text + (if i + 1 < std.length(tokens) && opensMatchers(tokens[i + 1]) then '' else '{' + join + '}')
    else if i > 0 && isReference(tokens[i - 1]) && opensMatchers(token)
    then
      local rest = std.lstripChars(token.text, blank);
      local space = std.substr(token.text, 0, std.length(token.text) - std.length(rest));
      space + '{' + join + (if std.startsWith(rest, '{}') then '' else ',') + std.substr(rest, 1, std.length(rest) - 1)
    else token.text
    for i in std.range(0, std.length(tokens) - 1)
  ]);

local validateStaticLabels(labels, staticConfig, reservedLabels) = {
  [
  if !validLabelName(name)
  then error '%s contains an invalid Prometheus label name: %s' % [staticConfig, name]
  else if reservedLabelName(name)
  then error '%s contains a reserved Prometheus label name that should not be used for static labels: %s' % [staticConfig, name]
  else if std.member(reservedLabels, name)
  then error '%s contains a label that the rules of this kind set themselves: %s' % [staticConfig, name]
  else name
  ]: (
    if std.type(labels[name]) != 'string'
    then error '%s.%s must be a string label value, got %s' % [staticConfig, name, std.type(labels[name])]
    else if labels[name] == ''
    then error '%s.%s must not be empty, because an empty label value removes the label' % [staticConfig, name]
    else labels[name]
  )
  for name in std.objectFields(labels)
};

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

  // Validates the configured additional static labels of one kind ('recordingRules' or
  // 'alertingRules'). Labels are rejected when they are not valid label names, when they are also
  // configured in additionalGrouping for the kind, which would overwrite the preserved label with a
  // constant, and, for alerts, when a *_join_labels list copies them from kube_<kind>_labels.
  // Returns the validated labels, apply() which adds them to a rule and fails when the rule sets
  // one of them itself to another value, and applyToGroups() which does so for every rule of a list
  // of groups. Without configured labels both leave the rules unchanged.
  staticLabels(config, kind)::
    local name = 'additionalStaticLabels.' + kind;
    local reserved = if kind == 'alertingRules' then ['alertname', 'severity'] else [];
    local validated = validateStaticLabels(configuredStaticLabels(config, kind), name, reserved);
    local names = std.objectFields(validated);
    local enrichment = if kind == 'alertingRules' then std.flattenArrays([enrichmentLabels(config, k) for k in enrichedKinds]) else [];
    local labels = failOnConflicts(
      failOnConflicts(
        validated,
        [label for label in names if std.member(configuredGroupingLabels(config, kind), label)],
        '%s contains labels that are also configured in additionalGrouping.%s, where a constant would overwrite the preserved label' % [name, kind]
      ),
      [label for label in names if std.member(enrichment, label)],
      '%s contains labels that the *_join_labels configuration copies onto alerts from kube_<kind>_labels' % name
    );
    // Rendering the labels checks every value, so using any rule fails for an invalid configuration
    // instead of only a full rendering of the labels.
    local checked = std.manifestJsonMinified(labels);
    local apply(rule) =
      if checked == '{}' then rule
      else
        local own = if std.objectHas(rule, 'labels') then rule.labels else {};
        // A rule that already has the same value, for example because a mixin was composed in an
        // order that labeled it twice, is accepted. Another value is a conflict.
        failOnConflicts(
          rule { labels+: labels },
          [label for label in names if std.objectHas(own, label) && own[label] != labels[label]],
          '%s contains labels that %s sets to another value itself' % [name, if std.objectHas(rule, 'record') then 'the recording rule ' + rule.record else 'the alert ' + std.get(rule, 'alert', '<unnamed>')]
        );
    {
      labels: labels,
      apply:: apply,
      applyToGroups(groups):: [group { rules: [apply(rule) for rule in group.rules] } for group in groups],
    },

  // The configured name suffix of the rule groups of one kind ('recordingRules' or 'alertingRules').
  // Returns the validated suffix, apply() which appends it to the name of a group, and
  // applyToGroups() which does so for a list of groups. A group that was suffixed once is not
  // suffixed again, so composing the mixin with the Windows rules in either order is safe.
  // Without a configured suffix both leave the groups unchanged.
  groupNameSuffix(config, kind)::
    local suffix = configuredGroupNameSuffix(config, kind);
    local apply(group) =
      if suffix == '' || std.objectHasAll(group, 'groupNameSuffixApplied') then group
      else group { name: group.name + suffix, groupNameSuffixApplied:: true };
    {
      suffix: suffix,
      apply:: apply,
      applyToGroups(groups):: [apply(group) for group in groups],
    },

  // Filters the references to recorded series. The recorded series of the mixin carry the labels of
  // additionalStaticLabels.recordingRules, so every reference to one of the recordedNames in a rule
  // expression is limited to the series with those labels, and a rule only reads what its own
  // rendering recorded. It is enabled per kind ('recordingRules' or 'alertingRules') by
  // filterRecordedReferences and fails when there are no static labels to filter by.
  // Returns apply(), which rewrites the expression of a rule once, and applyToGroups(), which does so
  // for every rule of a list of groups. recordedNames is only evaluated when the filter is enabled.
  // Disabled, both leave the rules unchanged.
  referenceFilter(config, kind, recordedNames)::
    local enabled = configuredReferenceFilter(config, kind);
    local matchers =
      local labels = self.staticLabels(config, 'recordingRules').labels;
      if !enabled then []
      else if std.length(std.objectFields(labels)) == 0
      then error 'filterRecordedReferences.%s requires additionalStaticLabels.recordingRules, which are empty' % kind
      else ['%s=%s' % [name, std.manifestJsonMinified(labels[name])] for name in std.objectFields(labels)];
    local names = { [name]: true for name in unique(recordedNames) };
    // A rule is rewritten once, so composing the mixin with the Windows rules in either order is safe.
    local apply(rule) =
      if !enabled || std.length(matchers) == 0 || std.objectHasAll(rule, 'referencesFiltered') || !std.objectHas(rule, 'expr') then rule
      else rule { expr: addMatchersToReferences(rule.expr, names, matchers), referencesFiltered:: true };
    {
      apply:: apply,
      applyToGroups(groups):: [group { rules: [apply(rule) for rule in group.rules] } for group in groups],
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
    local enrichment =
      if kind == 'alertingRules'
      then unique(std.flattenArrays([enrichmentLabels(config, enrichedKind) for enrichedKind in enrichedKinds]))
      else [];
    // Identical entries, such as one configured through two overrides, render only once.
    local entries = unique(rejectEnrichmentSelectors(
      validateSelectors(configuredSelectors(config, kind), name),
      enrichment,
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

  enrichmentLabels:: enrichmentLabels,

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
