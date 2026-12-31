import { WorkSchedulerExtensionAbility, workScheduler } from '@kit.BackgroundTasksKit'
import { Vault } from '../common/auth/Vault'
import { sites } from '../common/auth/Sites'
import { Database } from '../common/data/Database'
import { Refresh, wifi } from '../common/data/Refresh'
import { SyncService } from '../common/data/SyncService'

export default class RefreshWorker extends WorkSchedulerExtensionAbility {
  private stopped: boolean = false
  onWorkStart(job: workScheduler.WorkInfo): void {
    if (job.workId !== 2716) { return }
    this.stopped = false
    this.run().catch(() => { /* The next foreground refresh retries pending revisions. */ })
  }
  onWorkStop(job: workScheduler.WorkInfo): void { this.stopped = true }
  private async run(): Promise<void> {
    const vault = new Vault()
    const c = vault.config()
    const opening: Promise<Database> = Database.open(this.context)
    const db = await opening
    try {
      const h = db.snapshot(c.scope)
      if (!h.on('bg_refresh_enabled', false) || (h.on('wifi_only', false) && !wifi())) { return }
      const job = new Refresh(this.context, vault, db, c)
      const channels = sites(this.context)
      const refresh: Promise<number> = job.batch(h.active, channels, 'bg', undefined, undefined, () => this.stopped)
      await refresh
      if (!this.stopped && vault.api(c)) {
        const exchange: Promise<number> = new SyncService(this.context, db, vault).run(c)
        await exchange
      }
    } finally {
      const closing: Promise<void> = db.close()
      await closing
    }
  }
}
