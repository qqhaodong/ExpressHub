#!/usr/bin/env python3
"""Black-box journey. Use only on a dedicated, empty, offline HarmonyOS emulator."""

import json
import secrets
import subprocess
import sys
import time

from build import BUNDLE, check_emulator, hdc, setup


class Journey:
    def __init__(self, device):
        check_emulator(device)
        self.device = device
        self.tracking = "JD" + str(1000000 + secrets.randbelow(8999999))
        self.phone = "0002"
        self.code = "13-07"

    def ui(self, *args):
        result = subprocess.run(
            ["devecocli", "ui", *args, "--device", self.device],
            text=True,
            capture_output=True,
            timeout=30,
            check=False,
        )
        if result.returncode:
            raise RuntimeError("无法执行 UI 操作 " + " ".join(args))
        return result.stdout

    def check(self, *, ids=(), absent=(), texts=(), exact=None):
        def walk(nodes):
            for node in nodes:
                yield node
                yield from walk(node.get("children", []))

        for _ in range(4):
            try:
                layout = list(walk(json.loads(self.ui("layout", "--format", "json"))))
            except (RuntimeError, json.JSONDecodeError):
                # A cold launch can start the UI test service before the window is ready.
                time.sleep(0.4)
                continue
            labels = [n.get("text", "") for n in layout]
            indexed = {n.get("id"): n.get("text") or "" for n in layout if n.get("id")}
            if (
                all(i in indexed for i in ids)
                and all(i not in indexed for i in absent)
                and all(t in labels for t in texts)
                and all(indexed.get(i) == t for i, t in (exact or {}).items())
            ):
                return
            time.sleep(0.3)
        raise RuntimeError(f"页面检查不通过 {ids} {absent} {texts} {exact}")

    def click(self, *ids):
        for key in ids:
            self.ui("click", "--id", key)

    def enter(self, key, text):
        self.ui("text", text, "--id", key)
        hdc(self.device, "shell", "uitest uiInput keyEvent Back")

    def launch(self):
        hdc(self.device, "shell", "aa force-stop " + BUNDLE)
        hdc(self.device, "shell", "aa start -a EntryAbility -b " + BUNDLE)

    def run(self):
        self.launch()
        self.check(ids=["menu", "empty"], texts=["0/0", "暂无待取件包裹"])
        self.click("tab-mine")
        self.check(ids=["sync"], texts=["配置连接"])
        self.click("sync")
        self.check(ids=["base-url", "api-key", "owner-key"],exact={"base-url": "", "owner-key": "default"})
        self.click("back", "tab-channel")
        self.check(ids=["add-taobao", "add-jd", "add-pdd", "mall-from-image"], absent=["add-1688", "add-douyin"])
        self.click("mall-from-image")
        self.check(ids=["mall-select-image"], absent=["manual-save","manual-tracking"])
        self.click("close-sheet","tab-express", "menu", "menu-manual")
        self.click("source-picker")
        self.check(ids=["source-1688","source-douyin","source-xiaohongshu","source-pdd"])
        self.click("source-xiaohongshu","mode-screenshot","mode-manual")
        self.check(ids=["manual-tracking","source-picker"])
        print("PASS 地址为空、三渠道绑定、未授权不读相册、手动单平台切换", flush=True)
        self.enter("manual-tracking", self.tracking)
        self.click("transit")
        self.enter("manual-phone", self.phone)
        self.click("manual-save")
        self.check(ids=["change-code"], exact={"detail-headline": "等待物流更新"})
        self.click("change-code")
        self.enter("edit-field", self.code)
        self.click("edit-save")
        self.check(ids=["copy-code"], exact={"detail-headline": self.code})
        print("PASS 在途补码后详情即时刷新", flush=True)
        self.click("pick")
        self.check(ids=["undo"])
        self.launch()
        self.click("category-picked")
        row = "parcel-" + self.tracking
        self.check(ids=[row])
        self.click(row, "undo")
        self.check(ids=["pick"], exact={"detail-headline": self.code})
        print("PASS 已取件落盘、重启、撤回", flush=True)
        self.click(
            "back", "tab-mine", "phones", "hide-" + self.phone, "back", "tab-express"
        )
        self.check(ids=[row])
        self.click("menu", "menu-filter")
        self.check(ids=["apply-filter"], absent=["filter-tail-" + self.phone])
        self.click(
            "close-sheet",
            "tab-mine",
            "phones",
            "hidden-tails",
            "hide-" + self.phone,
            "back",
            "tab-express",
            "menu",
            "menu-filter",
        )
        self.check(ids=["apply-filter", "filter-xiaohongshu", "filter-tail-" + self.phone])
        self.click("filter-xiaohongshu")
        self.click("filter-tail-" + self.phone, "apply-filter")
        self.check(ids=[row])
        print("PASS 隐藏尾号保留包裹、恢复与筛选", flush=True)
        self.click(row)
        height = json.loads(self.ui("layout", "--format", "json"))[0]["bounds"][-1]
        x = str(int(height * 0.22))
        self.ui(
            "swipe",
            x,
            str(int(height * 0.78)),
            x,
            str(int(height * 0.23)),
            "--speed",
            "1850",
        )
        self.click("delete-manual", "delete-manual")
        self.check(ids=["empty"], absent=[row])
        self.launch()
        self.check(ids=["empty"], texts=["暂无待取件包裹"])
        print("PASS 两次确认删除、重启后为空", flush=True)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("请指定专用、无账号、未配置远程连接的 API 26 模拟器")
    setup()
    Journey(sys.argv[1]).run()
