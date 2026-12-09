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

local utils = import '../lib/utils.libsonnet';

(import 'apps_alerts.libsonnet') +
(import 'resource_alerts.libsonnet') +
(import 'storage_alerts.libsonnet') +
(import 'system_alerts.libsonnet') +
(import 'kube_apiserver.libsonnet') +
(import 'kubelet.libsonnet') +
(import 'kube_scheduler.libsonnet') +
(import 'kube_controller_manager.libsonnet') +
(import 'kube_proxy.libsonnet') +
(import '../lib/add-runbook-links.libsonnet') +
{
  // Adds the additionalStaticLabels, the filtering of the references to recorded series and the
  // ruleGroupNameSuffixes of the alerting rules to the modules above.
  prometheusAlerts+::
    local static = utils.staticLabels($._config, 'alertingRules');
    // The names are only needed, and the recording rules only required, when the filter is enabled.
    local recorded =
      if std.objectHasAll($, 'prometheusRules')
      then [rule.record for group in $.prometheusRules.groups for rule in group.rules if std.objectHas(rule, 'record')]
      else error 'filterRecordedReferences.alertingRules requires the recording rules to know which series they record, compose rules/rules.libsonnet with the alerts';
    local references = utils.referenceFilter($._config, 'alertingRules', recorded);
    utils.mapRuleGroups(function(rule) static.apply(references.apply(rule))) {
      groups: utils.groupNameSuffix($._config, 'alertingRules').applyToGroups(super.groups),
    },
}
