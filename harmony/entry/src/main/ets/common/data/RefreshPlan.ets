import { Account } from './Records'

/** Each channel enters the queue once before its next account gets a slot.
 * Reads share a deadline. Storage changes do not hold a network permit. */
export class RefreshPlan {
  order: number[] = []
  deadline: number
  private next: Map<string, number> = new Map()
  constructor(list: Account[], now: number = Date.now()) {
    this.deadline = now + 18000
    const lanes = new Map<string, number[]>()
    list.forEach((a: Account, i: number) => {
      const lane = lanes.get(a.channel) ?? new Array<number>()
      lane.push(i)
      lanes.set(a.channel, lane)
    })
    let rank = 0
    while (this.order.length < list.length) {
      lanes.forEach((lane: number[]) => {
        if (rank < lane.length) { this.order.push(lane[rank]) }
      })
      rank++
    }
  }
  slot(channel: string, now: number = Date.now()): number {
    const start = Math.min(this.deadline, Math.max(this.next.get(channel) ?? now, now))
    this.next.set(channel, start + 450)
    return start
  }
  budget(now: number = Date.now()): number {
    return Math.max(0, Math.min(15000, this.deadline - now))
  }
}
