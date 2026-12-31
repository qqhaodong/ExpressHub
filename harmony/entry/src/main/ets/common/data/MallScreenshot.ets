import { Manual, Rules, check } from './Rules'
import { StatusPatterns } from './StatusPatterns'

const courierNames: string[] = ['中国邮政EMS', '邮政快递包裹', '顺丰速运', '顺丰快递', '中通快递', '圆通速递',
  '圆通快递', '韵达快递', '申通快递', '极兔速递', '京东物流', '京东快递', '德邦快递', '菜鸟速递', '菜鸟直送',
  '中通速递', '中国邮政', '邮政快递', 'EMS']
const label: RegExp = /快递单号|快递编号|物流单号|物流编号|运单号(?:码)?|包裹单号|配送单号|货运单号/
const ignore: RegExp = /订单号|订单编号|交易号|商户单号|支付单号|售后|退款|退货|快递员|客服电话|验证码|身份证|联系电话/
const secret: RegExp = /手机号|收件人|收货人|电话|地址|验证码|快递员|订单号|[0-9]{7}|[*]{2}|https?:\/\/|账号|密码|token|cookie/i
const codeLabel: RegExp = /取件码|取货码|提货码/
const siteLabel: RegExp = /^(?:取件地点|自提点|取件地址|驿站名称|取件点)/
const titleLabel: RegExp = /^(?:商品名称|商品名|商品标题)[:：]/

function field(lines: string[], i: number, pattern: RegExp): string {
  const match = pattern.exec(lines[i])
  if (!match) { return '' }
  return lines[i].slice(match.index + match[0].length).replace(/^[:：|]/, '') || lines[i+1] || ''
}

function numberFrom(value: string): string {
  const n = value.toUpperCase().replace(/(复制单号|复制|查看物流|查物流)$/, '')
  return /^[A-Z0-9][A-Z0-9_-]{5,39}$/.test(n) && /[0-9]{5}/.test(n) && !/^1[3-9][0-9]{9}$/.test(n) ? n : ''
}

/** The parser cannot write to storage or bind a site. A manual save is always required. */
export class MallScreenshot {
  draft: Manual = new Manual()
  statusKnown: boolean = false

  static parse(observations: string[]): MallScreenshot {
    const lines = observations.slice(0, 500).join('\n').split(/[\r\n]+/).slice(0, 500)
      .map((v: string) => v.slice(0, 340).normalize('NFKC').replace(/\s/g, '')).filter((v: string) => v.length > 0)
    check(lines.length > 0, '没有识别到文字，请选择清晰的物流截图')
    const result = new MallScreenshot()
    const draft = result.draft
    draft.source = 'douyin'
    draft.fromImage = true
    const numbers = new Set<string>()
    const companies = new Set<string>()
    const statuses: string[] = []
    for (let i = 0; i < lines.length; i++) {
      const row = lines[i]
      if (!ignore.test(row)) {
        const courier = courierNames.find((n: string) => row.includes(n))
        if (courier) { companies.add(courier) }
        if (label.test(row)) {
          const id = numberFrom(field(lines, i, label))
          if (id) { numbers.add(id) }
        } else if (courier && row.startsWith(courier)) {
          const value = field(lines, i, new RegExp('^' + courier + '[·-]?'))
          const next = lines[i + (row === courier ? 2 : 1)] || ''
          if (/复制(?:单号)?$/.test(value) || /^复制(?:单号)?$/.test(next)) {
            const id = numberFrom(value)
            if (id) { numbers.add(id) }
          }
        }
        if (/收货人|收件人|收件手机|手机号尾号|收件尾号/.test(row)) { draft.phone = Rules.infer(row) || draft.phone }
      }
      if (codeLabel.test(row) && !/验证码|密码|订单号/.test(row)) {
        const v = field(lines, i, codeLabel).replace(/复制$/, '')
        if (/^[0-9A-Za-z_-]{1,20}$/.test(v) && /[0-9]/.test(v) && !/[0-9]{8}/.test(v)) { draft.code = v }
      }
      if (siteLabel.test(row)) {
        const v = field(lines, i, siteLabel)
        if (v.length >= 2 && v.length <= 72 && !secret.test(v) && /站|点|柜|丰巢|菜鸟|中心|便利店/.test(v)) { draft.location = v }
      }
      if (titleLabel.test(row)) {
        const v = field(lines, i, titleLabel)
        if (v.length >= 2 && v.length <= 100 && !secret.test(v)) { draft.title = v }
      } else if (!/订单号|商品名称|商品标题|商品名|售后规则/.test(row)) { statuses.push(row) }
    }
    check(numbers.size <= 1, '截图中有多个运单，请裁剪到一个包裹')
    check(numbers.size === 1, '未读到明确的快递单号。订单号不能代替运单号，请截取「查看物流」页面。')
    const text = statuses.join('\n')
    const delivered = StatusPatterns.proof.test(text) ||
      statuses.some((s: string) => StatusPatterns.collected.test(s) && !StatusPatterns.courierPick.test(s))
    const station = StatusPatterns.station.test(text)
    const signed = StatusPatterns.signed.test(text) || /交易成功|已完成取件/.test(text)
    check(!delivered && !(signed && !station), '截图显示已签收或已取走，未导入。请核对最新物流。')
    check(!/交易关闭|订单已取消|已退回寄件人/.test(text), '订单已关闭、取消或退回，无法导入')
    draft.tracking = Array.from(numbers)[0]
    draft.company = companies.size === 1 ? Array.from(companies)[0] : ''
    draft.atStation = station || !!draft.code
    result.statusKnown = draft.atStation || StatusPatterns.moving.test(text) || text.includes('正在配送')
    return result
  }
}
