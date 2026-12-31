import { abilityDelegatorRegistry, TestRunner } from '@kit.TestKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { application } from '@kit.AbilityKit'
import { Hypium } from '@ohos/hypium'
import testSuite from '../test/List.test'

export default class OpenHarmonyTestRunner implements TestRunner {
  onPrepare(): void {}
  async onRun(): Promise<void> {
    const delegator = abilityDelegatorRegistry.getAbilityDelegator()
    let stage = 'entry'
    try {
      const context = delegator.getAppContext().getApplicationContext()
      const main = await application.createModuleContext(context, 'entry')
      stage = 'tests'
      const tests = await application.createModuleContext(context, 'entry_test')
      stage = 'suite'
      Hypium.hypiumTest(delegator, abilityDelegatorRegistry.getArguments(), () => testSuite(main, tests))
    } catch (e) {
      try { await delegator.finishTest('无法初始化测试模块 ' + stage + ' ' + String((e as BusinessError).code), -1) }
      catch (_) { throw new Error('测试初始化失败且设备无法汇报状态') }
    }
  }
}
