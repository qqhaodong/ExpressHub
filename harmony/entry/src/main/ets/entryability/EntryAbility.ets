import { UIAbility, ConfigurationConstant } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { webview } from '@kit.ArkWeb'
import { hilog } from '@kit.PerformanceAnalysisKit'

export default class EntryAbility extends UIAbility {
  onCreate(): void {
    try { this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) }
    catch (_) { hilog.warn(0x0001, 'ExpressHub', 'System color mode could not be changed') }
    try { webview.WebviewController.initializeWebEngine() }
    catch (_) { hilog.warn(0x0001, 'ExpressHub', 'Web engine warm-up unavailable') }
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Index', (err) => {
      if (err.code) { hilog.error(0x0001, 'ExpressHub', 'Unable to load home page %{public}d', err.code) }
    })
  }
}
