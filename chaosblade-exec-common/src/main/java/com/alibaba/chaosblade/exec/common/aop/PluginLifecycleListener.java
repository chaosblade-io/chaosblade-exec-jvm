/*
 * Copyright 2025 The ChaosBlade Authors
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.alibaba.chaosblade.exec.common.aop;

import com.alibaba.chaosblade.exec.common.exception.ExperimentException;
import com.alibaba.chaosblade.exec.common.model.Model;

/** @author Changjun Xiao */
public interface PluginLifecycleListener {

  /**
   * Add plugin bean
   *
   * @param plugin
   */
  void add(PluginBean plugin);

  default void addMethodWatch(PluginBean plugin, Model model) throws ExperimentException {
    add(plugin);
    model.markEnhancementPending();
  }

  /**
   * Delete plugin bean
   *
   * @param plugin
   */
  void delete(PluginBean plugin);
}
