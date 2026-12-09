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

(import 'kube_apiserver.libsonnet') +
(import 'apps.libsonnet') +
(import 'kube_scheduler.libsonnet') +
(import 'node.libsonnet') +
(import 'kubelet.libsonnet') +
{
  // Adds the additionalStaticLabels, the filtering of the references to recorded series and the
  // ruleGroupNameSuffixes of the recording rules to the modules above.
  prometheusRules+::
    local static = utils.staticLabels($._config, 'recordingRules');
    local references = utils.referenceFilter(
      $._config,
      'recordingRules',
      [rule.record for group in super.prometheusRules.groups for rule in group.rules if std.objectHas(rule, 'record')]
    );
    utils.mapRuleGroups(function(rule) static.apply(references.apply(rule))) {
      groups: utils.groupNameSuffix($._config, 'recordingRules').applyToGroups(super.groups),
    },
}
