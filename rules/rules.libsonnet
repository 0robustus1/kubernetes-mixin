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
  // Adds the additionalStaticLabels and the ruleGroupNameSuffixes of the recording rules to the modules above.
  prometheusRules+:: utils.mapRuleGroups(utils.staticLabels($._config, 'recordingRules').apply) {
    groups: utils.groupNameSuffix($._config, 'recordingRules').applyToGroups(super.groups),
  },
}
