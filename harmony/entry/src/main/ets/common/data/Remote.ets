import { http } from '@kit.NetworkKit'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { Connection } from '../auth/Vault'
import { check, Problem, safe } from './Rules'
import { Account, Parcel, Pickup, PhoneProfile, Preference, RunLog } from './Records'

export class Changes {
  channel_accounts: Account[] = []
  packages: Parcel[] = []
  pickup_records: Pickup[] = []
  phone_profiles: PhoneProfile[] = []
  user_settings: Preference[] = []
  sync_logs: RunLog[] = []
}
export interface Receipt {
  saved_counts: Record<string, number>
  saved_ids: Record<string, string[]>
  account_aliases: Record<string, string>
  reconciled: Changes
}
export class PullReply extends Changes {
  has_more: boolean = false
  next_cursor: string = ''
}
interface Envelope {
  code: number
  msg: string
  data: Object
}
interface QuotaDetail {
  client_account_id?: string
}
interface Health {
  db: string
}
export function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => { setTimeout(resolve, ms) })
}
export class Remote {
  private config: Connection
  private device: string
  private key: string
  constructor(_ctx: common.Context, config: Connection, device: string, key: string) {
    this.config = Connection.parse(config.base, config.owner)
    this.device = device
    this.key = key
  }
  async test(): Promise<void> {
    const health = await this.request('health', '', false) as Health
    check(health.db === 'ok', '记录数据库未就绪')
    await this.request('stats/summary', '', false)
  }
  private async send(path: string, body: string): Promise<http.HttpResponse> {
    const headers: Record<string, string> = { 'Accept': 'application/json' }
    if (path !== 'health') {
      check(/^[!-~]{1,512}$/.test(this.key), '请在数据同步中填写有效 API 密钥')
      headers['X-Api-Key'] = this.key
      headers['X-Owner-Key'] = this.config.owner
      headers['X-Device-Id'] = this.device
    }
    const options: http.HttpRequestOptions = {
      method: body ? http.RequestMethod.POST : http.RequestMethod.GET,
      usingCache: false, readTimeout: 10000, connectTimeout: 10000, header: headers,
      maxRedirects: 0, maxLimit: 8 * 1024 * 1024, expectDataType: http.HttpDataType.STRING
    }
    if (body) {
      headers['Content-Type'] = 'application/json'
      options.extraData = body
    }
    const client = http.createHttp()
    try {
      return await client.request(this.config.base + '/' + path, options)
    } catch (e) {
      const n = (e as BusinessError).code
      if ([2300060, 2300090, 2300077, 2300035].includes(n)) {
        throw new Problem('记录服务证书校验失败，请检查服务器和设备时间', 'tls', n)
      }
      if (n === 2300047) { throw new Problem('服务地址返回重定向，已拒绝转发身份信息') }
      throw new Problem(n === 2300028 ? '记录服务连接超时' : '无法连接记录服务，请检查网络', 'network', n)
    } finally { client.destroy() }
  }
  async request(path: string, body: string = '', retry: boolean = true): Promise<Object> {
    const waits: number[] = retry ? [2, 5, 15, 15] : []
    for (let attempt = 0; attempt <= waits.length; attempt++) {
      let response: http.HttpResponse
      try { response = await this.send(path, body) }
      catch (e) {
        if (!(e instanceof Problem) || e.reason !== 'network' || attempt >= waits.length) { throw e as Error }
        await delay(waits[attempt] * 1000)
        continue
      }
      const status = response.responseCode
      if ((status === 429 || status >= 500) && attempt < waits.length) {
        const headers = response.header as Record<string, string>
        const wait = Number(headers['retry-after'] || '0') || 0
        await delay(Math.min(60, Math.max(wait, waits[attempt])) * 1000)
        continue
      }
      let data: Envelope
      try { data = JSON.parse(response.result as string) as Envelope }
      catch (_) { throw new Problem('记录服务响应异常（HTTP ' + status.toString() + '）') }
      if (status !== 200 || data.code !== 0) {
        const rejected = status === 403 && data.code === 1003 ? (data.data as QuotaDetail)?.client_account_id : ''
        throw new Problem(safe(data.msg || '请求失败', 128), 'api', data.code, rejected ?? '')
      }
      return data.data
    }
    throw new Problem('记录服务重试次数已用尽，本机变更仍然保留')
  }
}
