"""Transactions and conflict rules shared by all write endpoints.

A real InnoDB row per owner serializes writers, even when there are no accounts yet.
Each changed row gets a different server clock tick. An identical retry consumes no tick.
"""

from contextlib import contextmanager
from datetime import datetime, timedelta
from hashlib import sha256

from sqlalchemy import and_, delete, select, update
from sqlalchemy.dialects.mysql import insert

from .db import ENGINE, iso, local_time, now, public, tables
from .deps import Problem
from .schemas import Changes

KEYS = {
    "channel_accounts": "client_account_id",
    "packages": "client_pkg_id",
    "pickup_records": "client_pkg_id",
    "phone_profiles": "phone_tail",
    "user_settings": "setting_key",
}
EPOCH = datetime(1970, 1, 1)
TICK = timedelta(microseconds=1)
CLOCK = "_clock"
CLEARED = "picked_cleared_at"


class Store:
    def __init__(self, conn, user):
        self.conn, self.user, self.t = conn, user, tables(conn)
        self.owner = user.owner
        self.aliases = {}
        self.reconciled = {}
        self.returned = set()
        self.undo = set()
        self.reopened = set()
        self.saved = {name: [] for name in KEYS}
        self.stamp = EPOCH

    def lock(self):
        s = self.t.user_settings
        self.clock_row = and_(s.c.owner_id == self.owner, s.c.setting_key == CLOCK)
        stmt = insert(s).values(owner_id=self.owner, setting_key=CLOCK, updated_at=EPOCH)
        self.conn.execute(stmt.on_duplicate_key_update(setting_key=s.c.setting_key))
        self.stamp = self.conn.scalar(select(s.c.updated_at).where(self.clock_row).with_for_update())
        self.original = self.stamp

    def tick(self):
        self.stamp = max(now(), self.stamp + TICK)
        return self.stamp

    def finish(self):
        if self.original != self.stamp:
            self.conn.execute(
                update(self.t.user_settings).where(self.clock_row).values(updated_at=self.stamp)
            )

    def current(self, name, ids):
        if not ids:
            return {}
        table, key = getattr(self.t, name), KEYS[name]
        rows = self.conn.execute(
            select(table).where(table.c.owner_id == self.owner, table.c[key].in_(ids))
        ).mappings()
        return {row[key]: dict(row) for row in rows}

    def persist(self, name, rows):
        if not rows:
            return
        table = getattr(self.t, name)
        statement = insert(table)
        values = {k: statement.inserted[k] for k in rows[0] if k not in (KEYS[name], "owner_id")}
        self.conn.execute(statement.on_duplicate_key_update(**values), rows)

    def prepare(self, name, item, old, values):
        """Use device revision for conflict resolution, never for the pull cursor."""
        key = values[KEYS[name]]
        self.saved[name].append(key)
        revision = item.updated_at or now()
        if revision > now() + timedelta(minutes=5) or revision < EPOCH:
            raise Problem(400, 1001, "修改时间超出范围，请检查设备时间")
        if old:
            if all(old[k] == v for k, v in values.items()):
                return None
            if (
                name != "pickup_records"
                and item.updated_at
                and old["client_updated_at"]
                and revision < old["client_updated_at"]
            ):
                self.reconcile(name, old)
                return None
            # A late refresh on a disconnected device must not rebind or undelete a row.
            if name in ("channel_accounts", "packages") and old["deleted"] and not values["deleted"]:
                self.reconcile(name, old)
                return None
        if name == "packages":
            values["version"] = old["version"] + 1 if old else 1
        return {**values, "owner_id": self.owner, "client_updated_at": revision, "updated_at": self.tick()}

    def reconcile(self, name, old):
        key = (name, old[KEYS[name]])
        if key not in self.returned:
            self.reconciled.setdefault(name, []).append(public(old))
            self.returned.add(key)

    def accounts(self, items):
        if not items:
            return
        table = self.t.channel_accounts
        # Delete before insert so replacing the third account is atomic in either request order.
        active = {
            r["client_account_id"]: dict(r)
            for r in self.conn.execute(
                select(table).where(table.c.owner_id == self.owner, table.c.deleted == 0).with_for_update()
            ).mappings()
        }
        existing = self.current("channel_accounts", [item.client_account_id for item in items])
        rows = []
        for item in sorted(items, key=lambda x: -x.deleted):
            key = item.client_account_id
            old = existing.get(key)
            # Retired integrations remain readable for history and deletions.
            # They cannot create a new login through either account write path.
            if old is None and not item.deleted and item.channel not in {"taobao", "jd", "pdd"}:
                raise Problem(400, 1001, "该渠道不再开放账号绑定，请改用手动添加快递")
            if old and (
                old["channel"] != item.channel
                or (old["platform_uid"] and item.platform_uid and old["platform_uid"] != item.platform_uid)
            ):
                raise Problem(400, 1001, "账号标识与已绑定的平台身份不匹配")
            values = item.model_dump(exclude={"updated_at"})
            if old:
                for k in ("platform_uid", "phone_tail", "masked_nick", "last_sync_at"):
                    values[k] = values[k] or old[k]
            if old and old["deleted"] and not item.deleted:
                # Honor a remote unbind even when the slot has been reassigned.
                # Do not transfer an obsolete local session to the replacement ID.
                self.reconcile("channel_accounts", old)
                self.saved["channel_accounts"].append(key)
                continue
            if not item.deleted:
                peers = [r for k, r in active.items() if k != key and r["channel"] == item.channel]
                match = next(
                    (
                        r
                        for r in peers
                        if values["platform_uid"] and r["platform_uid"] == values["platform_uid"]
                    ),
                    None,
                )
                if match:
                    self.aliases[key] = match["client_account_id"]
                    self.reconcile("channel_accounts", match)
                    continue
                if len(peers) >= 3:
                    raise Problem(
                        403,
                        1003,
                        f"{item.channel} 已达 3 个账号上限",
                        {"channel": item.channel, "client_account_id": key},
                    )
            row = self.prepare("channel_accounts", item, old, values)
            if row:
                rows.append(row)
                active.pop(key, None)
                if not item.deleted:
                    active[key] = row
        self.persist("channel_accounts", rows)

    def merge(self, name, items):
        if not items:
            return
        key = KEYS[name]
        existing = self.current(name, [getattr(item, key) for item in items])
        rows = []
        cleared = None
        if name == "pickup_records":
            marker = self.current("user_settings", [CLEARED]).get(CLEARED)
            if marker:
                cleared = local_time(datetime.fromisoformat(marker["setting_value"]))
        for item in items:
            old = existing.get(getattr(item, key))
            values = item.model_dump(exclude={"updated_at", "version"})
            if name == "packages":
                values["account_client_id"] = self.aliases.get(item.account_client_id, item.account_client_id)
                if (
                    not item.deleted
                    and item.source_type == "manual"
                    and item.status_category == "pending"
                    and not item.pickup_code
                    and (item.client_pkg_id, item.tracking_no) not in self.undo
                    and not (
                        old
                        and old["status_category"] == "pending"
                        and not old["pickup_code"]
                        and old["tracking_no"] == item.tracking_no
                    )
                ):
                    raise Problem(400, 1001, "手动待取件需要取件码")
                if old and not item.deleted:
                    if (
                        old["status_category"] == "picked"
                        and item.status_category != "picked"
                        and item.client_pkg_id not in self.reopened
                    ):
                        # A disconnected phone can refresh stale in-transit data
                        # after pickup. Only the matching undo may reopen it.
                        self.reconcile(name, old)
                        self.saved[name].append(item.client_pkg_id)
                        continue
                    if (
                        old["code_source"] == "manual"
                        and item.code_source != "manual"
                        and item.source_type == "channel"
                    ):
                        values.update(pickup_code=old["pickup_code"], code_source="manual")
                        if values["status_category"] == "transit":
                            values.update(status_category="pending", status_label="待取件")
                    if old["source_type"] != item.source_type or old["channel"] != item.channel:
                        raise Problem(400, 1001, "同一包裹不能更换来源")
            elif name == "pickup_records":
                if cleared and item.picked_at <= cleared:
                    if old:
                        self.reconcile(name, old)
                    self.reconcile("user_settings", marker)
                    self.saved[name].append(item.client_pkg_id)
                    continue
                if old:
                    if item.deleted != old["deleted"]:
                        # An offline resend cannot replay a pickup over a newer undo.
                        revision = item.updated_at or (now() if item.deleted else item.picked_at)
                        if old["client_updated_at"] and revision < old["client_updated_at"]:
                            self.reconcile(name, old)
                            self.saved[name].append(item.client_pkg_id)
                            continue
                    elif not item.deleted:
                        if item.picked_at >= old["picked_at"]:
                            for k in ("picked_at", "picked_source", "time_source"):
                                values[k] = old[k]
                        for k, v in values.items():
                            if v == "":
                                values[k] = old[k]
            elif name == "phone_profiles" and old:
                # Automatic rediscovery on another phone carries empty defaults.
                # Return the owner's saved display preferences to that phone.
                if (
                    item.source == "auto"
                    and not item.remark
                    and (old["source"] == "manual" or old["remark"] or old["hidden"])
                ):
                    if any(old[k] != v for k, v in values.items()):
                        self.reconcile(name, old)
                    self.saved[name].append(item.phone_tail)
                    continue
                values["remark"] = item.remark or old["remark"]
                if "hidden" not in item.model_fields_set:
                    values["hidden"] = old["hidden"]
                values["phone_mask"] = values["phone_mask"] or old["phone_mask"]
            row = self.prepare(name, item, old, values)
            if row:
                if old and name == "pickup_records" and old["client_updated_at"]:
                    row["client_updated_at"] = max(row["client_updated_at"], old["client_updated_at"])
                rows.append(row)
        self.persist(name, rows)

    def logs(self, items, batch_id=None):
        if not items:
            return 0
        table = self.t.sync_logs
        rows = []
        for index, item in enumerate(items):
            key = item.client_log_id
            if not key and batch_id:
                key = sha256(f"{batch_id}/{index}".encode()).hexdigest()
            rows.append(
                {
                    **item.model_dump(),
                    "account_client_id": self.aliases.get(item.account_client_id, item.account_client_id),
                    "device_uuid": self.user.device,
                    "owner_id": self.owner,
                    "client_log_id": key,
                }
            )
        statement = insert(table).on_duplicate_key_update(id=table.c.id)
        self.conn.execute(statement, rows)
        return len(rows)

    def stale_transitions(self, changes):
        """Decide conflicts for the *pair* before writing either half of a pickup or undo.

        A phone may edit a package while its older pickup revision is queued. Neither
        a rejected undo nor a rejected pickup may change just the package category.
        """
        if not changes.pickup_records or not changes.packages:
            return set()
        incoming = {r.client_pkg_id: r for r in changes.pickup_records}
        pairs = {
            p.client_pkg_id: p for p in changes.packages if not p.deleted and p.client_pkg_id in incoming
        }
        if not pairs:
            return set()
        packages = self.current("packages", list(pairs))
        records = self.current("pickup_records", list(pairs))
        marker = self.current("user_settings", [CLEARED]).get(CLEARED)
        cutoff = local_time(datetime.fromisoformat(marker["setting_value"])) if marker else None
        stale = set()
        for key, package in pairs.items():
            item, previous, record = incoming[key], packages.get(key), records.get(key)
            if previous is None:
                continue
            if item.tracking_no and item.tracking_no != package.tracking_no:
                raise Problem(400, 1001, "取件记录与包裹单号不匹配")
            cleared = cutoff and item.picked_at <= cutoff
            revision = item.updated_at or (now() if item.deleted else item.picked_at)
            older_record = (
                record
                and record["deleted"] != item.deleted
                and record["client_updated_at"]
                and revision < record["client_updated_at"]
            )
            older_package = (
                previous["status_category"] != package.status_category
                and package.updated_at
                and previous["client_updated_at"]
                and package.updated_at < previous["client_updated_at"]
            )
            if cleared or older_record or older_package or previous["deleted"]:
                stale.add(key)
                self.reconcile("packages", previous)
                if record:
                    self.reconcile("pickup_records", record)
                if cleared:
                    self.reconcile("user_settings", marker)
        return stale

    def push(self, changes: Changes, batch_id=None):
        stale = self.stale_transitions(changes)
        self.reopened = {r.client_pkg_id for r in changes.pickup_records if r.deleted}
        self.undo = {
            (r.client_pkg_id, r.tracking_no)
            for r in changes.pickup_records
            if r.deleted and r.channel == "manual" and r.picked_source == "manual"
        }
        for name, key in KEYS.items():
            group = getattr(changes, name)
            if len({getattr(item, key) for item in group}) != len(group):
                raise Problem(400, 1001, f"{name} 同批次业务键重复")
            if stale and name in ("packages", "pickup_records"):
                self.saved[name].extend(item.client_pkg_id for item in group if item.client_pkg_id in stale)
                group = [item for item in group if item.client_pkg_id not in stale]
            if name == "channel_accounts":
                self.accounts(group)
            else:
                self.merge(name, group)
        counts = {k: len(v) for k, v in self.saved.items()}
        if changes.sync_logs:
            counts["sync_logs"] = self.logs(changes.sync_logs, batch_id)
        return {
            "saved_counts": counts,
            "saved_ids": self.saved,
            "account_aliases": self.aliases,
            "reconciled": self.reconciled,
            "next_cursor": iso(self.stamp),
        }

    def clear(self, through=None):
        cutoff = min(through, now()) if through else now()
        if cutoff < EPOCH:
            raise Problem(400, 1001, "清理时间无效")
        marker = self.current("user_settings", [CLEARED]).get(CLEARED)
        if marker and local_time(datetime.fromisoformat(marker["setting_value"])) >= cutoff:
            return 0
        table = self.t.pickup_records
        count = self.conn.execute(
            delete(table).where(table.c.owner_id == self.owner, table.c.picked_at <= cutoff)
        ).rowcount
        self.persist(
            "user_settings",
            [
                dict(
                    owner_id=self.owner,
                    setting_key=CLEARED,
                    setting_value=iso(cutoff),
                    updated_at=self.tick(),
                )
            ],
        )
        return count

    def pull(self, cursor, limit):
        try:
            after = local_time(datetime.fromisoformat(cursor)) if cursor else EPOCH
        except (ValueError, OverflowError):
            raise Problem(409, 2002, "游标无效，请全量恢复") from None
        if after < EPOCH - timedelta(days=1) or after > max(self.stamp, now()):
            raise Problem(409, 2002, "游标越界，请全量恢复")
        out = {name: [] for name in KEYS}
        changes = []
        # Each branch is an index range read. Merge across tables before applying the global limit.
        for name in KEYS:
            table = getattr(self.t, name)
            query = select(table).where(table.c.owner_id == self.owner, table.c.updated_at > after)
            if name == "user_settings":
                query = query.where(table.c.setting_key != CLOCK)
            rows = self.conn.execute(query.order_by(table.c.updated_at).limit(limit + 1)).mappings()
            changes.extend((r["updated_at"], name, r) for r in rows)
        changes.sort(key=lambda x: x[0])
        for _, name, row in changes[:limit]:
            out[name].append(public(row))
        next_time = changes[min(limit, len(changes)) - 1][0] if changes else max(after, self.stamp)
        return {**out, "has_more": len(changes) > limit, "next_cursor": iso(next_time)}


@contextmanager
def transaction(user):
    with ENGINE.begin() as conn:
        store = Store(conn, user)
        store.lock()
        yield store
        store.finish()
