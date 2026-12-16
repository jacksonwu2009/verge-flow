// SPDX-License-Identifier: GPL-3.0-only
import { hilog } from '@kit.PerformanceAnalysisKit'
import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void {
    this.load(stage)
  }
  private async load(stage: window.WindowStage): Promise<void> {
    try { await stage.loadContent('pages/Index') }
    catch (_) { hilog.error(0x0000,'VergeFlow','Cannot load the main page') }
  }
}
