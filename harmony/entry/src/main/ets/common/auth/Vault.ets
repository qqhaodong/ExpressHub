import { asset } from '@kit.AssetStoreKit'
import { url } from '@kit.ArkTS'
import { BusinessError } from '@kit.BasicServicesKit'
import { check, encode, decode, digest, Problem, uuid } from '../data/Rules'

export class Connection {
  base: string
  owner: string
  scope: string
  constructor(base: string = '', owner: string = 'default') {
    this.base = base
    this.owner = owner
    this.scope = digest(base + '|' + owner)
  }
  static parse(raw: string, owner: string): Connection {
    const key = owner.trim() || 'default'
    check(/^[A-Za-z0-9_.:@-]{1,64}$/.test(key), '同步键限 1 至 64 位英文、数字或 _ . : @ -')
    const msg = '请填写有效的 HTTPS 地址'
    try {
      const u = url.URL.parseURL(raw.trim())
      check(!u.username && !u.password && !u.search && !u.hash && !!u.hostname &&
        u.protocol === 'https:' && /^https:\/\//i.test(raw.trim()) && !raw.includes('\\') &&
        (!u.port || (Number(u.port) >= 1 && Number(u.port) <= 65535)), msg)
      let value = u.href.replace(/\/+$/, '')
      if (!value.endsWith('/api/v1')) { value += '/api/v1' }
      check(value.length <= 512, msg)
      return new Connection(value, key)
    } catch (_) { throw new Problem(msg) }
  }
}

class Manifest {
  version: string = uuid()
  count: number = 0
  length: number = 0
}

/** Only encrypted, never-synchronised Asset Store entries. Publish long values by switching a manifest last. */
export class Vault {
  private space: string
  constructor(space: string = 'expresshub.v1') { this.space = space }
  private query(name: string): asset.AssetMap {
    const attrs: asset.AssetMap = new Map()
    attrs.set(asset.Tag.ALIAS, encode(digest(this.space + '/' + name)))
    return attrs
  }
  private read(name: string): Uint8Array | undefined {
    const args = this.query(name)
    args.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
    try {
      const list = asset.querySync(args)
      if (!list.length) { return undefined }
      return list[0].get(asset.Tag.SECRET) as Uint8Array
    } catch (e) {
      if ((e as BusinessError).code === asset.ErrorCode.NOT_FOUND) { return undefined }
      throw new Problem('关键资产存储暂不可读，请解锁设备后重试')
    }
  }
  private write(name: string, bytes?: Uint8Array): void {
    const attrs = this.query(name)
    if (!bytes || bytes.length === 0) {
      try { asset.removeSync(attrs) }
      catch (e) {
        if ((e as BusinessError).code !== asset.ErrorCode.NOT_FOUND) { throw new Problem('删除本机凭证失败') }
      }
      return
    }
    attrs.set(asset.Tag.SECRET, bytes)
    attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED)
    attrs.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER)
    attrs.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE)
    try { asset.addSync(attrs) }
    catch (_) { throw new Problem('关键资产写入失败，请检查设备解锁状态与可用空间') }
  }
  private string(name: string): string {
    const raw = this.read(name)
    return raw ? decode(raw) : ''
  }
  device(): string {
    const old = this.string('device')
    if (old) { return old }
    const id = uuid()
    this.write('device', encode(id))
    return id
  }
  config(): Connection {
    const raw = this.string('connection')
    if (!raw) { return new Connection() }
    const c = JSON.parse(raw) as Connection
    return c.base && c.base.startsWith('https://') ? Connection.parse(c.base, c.owner) : new Connection()
  }
  api(c: Connection): string { return this.string('api/' + c.base) }
  configure(c: Connection, key?: string): void {
    if (key !== undefined) {
      check(/^[!-~]{0,512}$/.test(key), 'API 密钥不能包含空格或控制字符')
      this.write('api/' + c.base, key ? encode(key) : undefined)
    }
    this.write('connection', encode(JSON.stringify(c)))
  }
  hasSession(scope: string, id: string): boolean {
    return !!this.read('session/' + scope + '/' + id)
  }
  session(scope: string, id: string): string {
    const name = 'session/' + scope + '/' + id
    const raw = this.string(name)
    if (!raw) { return '' }
    const manifest = JSON.parse(raw) as Manifest
    const bytes = new Uint8Array(manifest.length)
    let offset = 0
    for (let i = 0; i < manifest.count; i++) {
      const block = this.read(name + '/' + manifest.version + '/' + i.toString())
      if (!block) { throw new Problem('登录凭证不完整，请重新登录', 'cookie_expired') }
      bytes.set(block, offset)
      offset += block.length
    }
    check(offset === bytes.length, '登录凭证不完整，请重新登录')
    return decode(bytes)
  }
  private erase(name: string, manifest: Manifest): void {
    for (let i = 0; i < manifest.count; i++) {
      this.write(name + '/' + manifest.version + '/' + i.toString())
    }
  }
  setSession(scope: string, id: string, content: string = ''): void {
    const name = 'session/' + scope + '/' + id
    const old = this.string(name)
    if (!content) {
      if (old) {
        this.erase(name, JSON.parse(old) as Manifest)
        this.write(name)
      }
      return
    }
    const bytes = encode(content)
    check(bytes.length <= 65536, '本机登录凭证过长，请重新登录')
    const manifest = new Manifest()
    manifest.length = bytes.length
    try {
      for (let offset = 0; offset < bytes.length; offset += 960) {
        this.write(name + '/' + manifest.version + '/' + manifest.count.toString(), bytes.slice(offset, offset + 960))
        manifest.count++
      }
      this.write(name, encode(JSON.stringify(manifest)))
    } catch (e) {
      this.erase(name, manifest)
      throw new Problem('登录凭证未能保存至本机关键资产存储')
    }
    if (old) { this.erase(name, JSON.parse(old) as Manifest) }
  }
}
