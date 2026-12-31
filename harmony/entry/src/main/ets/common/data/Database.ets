import { relationalStore } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { Ledger, Row } from './Ledger'
import { Problem } from './Rules'

/** One encrypted device DB. Scope is a digest of the server and owner. Never persists session data. */
export class Database {
  private driver: relationalStore.RdbStore
  private constructor(driver: relationalStore.RdbStore) { this.driver = driver }

  static async open(context: common.Context, name: string = 'express_hub.db'): Promise<Database> {
    const config: relationalStore.StoreConfig = {
      name: name, securityLevel: relationalStore.SecurityLevel.S3, encrypt: true
    }
    try {
      const driver = await relationalStore.getRdbStore(context, config)
      await driver.executeSql('CREATE TABLE IF NOT EXISTS records (' +
        'scope TEXT NOT NULL, kind TEXT NOT NULL, item TEXT NOT NULL, body TEXT NOT NULL, rev TEXT NOT NULL,' +
        ' PRIMARY KEY (scope, kind, item))')
      return new Database(driver)
    } catch (e) { throw new Problem('无法打开本机加密数据库，请检查设备锁和存储空间', 'storage') }
  }
  snapshot(scope: string): Ledger {
    const hub = new Ledger()
    try {
      const result = this.driver.querySqlSync('SELECT kind,item,body,rev FROM records WHERE scope=?', [scope])
      try {
        while (result.goToNextRow()) {
          hub.load(new Row(result.getString(0), result.getString(1), result.getString(2), result.getString(3)))
        }
      } finally { result.close() }
    } catch (e) { throw new Problem('无法读取本机数据库，请重试', 'storage') }
    return hub
  }
  /** No suspension between snapshot and commit. A failed mutation leaves the UI and RDB unchanged. */
  edit(scope: string, mutate: (hub: Ledger) => void): Ledger {
    try { this.driver.beginTransaction() }
    catch (_) { throw new Problem('本机存储忙，请稍后重试', 'storage') }
    try {
      const hub = this.snapshot(scope)
      mutate(hub)
      hub.touched.forEach((key: string) => {
        const row = hub.rows.get(key)
        if (row) {
          this.driver.executeSync('INSERT OR REPLACE INTO records(scope,kind,item,body,rev) VALUES(?,?,?,?,?)',
            [scope, row.table, row.id, row.body, row.rev])
        } else {
          const split = key.indexOf('/')
          this.driver.executeSync('DELETE FROM records WHERE scope=? AND kind=? AND item=?',
            [scope, key.slice(0, split), key.slice(split + 1)])
        }
      })
      this.driver.commit()
      hub.touched.clear()
      return hub
    } catch (err) {
      try { this.driver.rollBack() }
      catch (_) { throw new Problem('本机数据库事务状态异常，请重启后检查记录', 'storage') }
      if (err instanceof Problem) { throw err }
      throw new Problem('本机事务失败，变更已回滚')
    }
  }
  async close(): Promise<void> {
    try { await this.driver.close() }
    catch (_) { throw new Problem('本机数据库关闭失败', 'storage') }
  }
}
