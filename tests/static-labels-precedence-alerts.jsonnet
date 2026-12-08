// Copyright kubernetes-mixin Authors
// SPDX-License-Identifier: Apache-2.0
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

local mixin = import '../mixin.libsonnet';

// The alerting rules set a label that the recorded series already carry from the recording rules.
local configured = mixin {
  _config+:: {
    showMultiCluster: true,
    additionalStaticLabels+: {
      alertingRules: { tenant: 'alerts' },
    },
  },
};

std.manifestYamlDoc(configured.prometheusAlerts)
