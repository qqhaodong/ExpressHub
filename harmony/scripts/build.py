#!/usr/bin/env python3
"""Build in an ASCII-only working directory. Never write signing data to the source tree."""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path
from zipfile import ZipFile

from ocr import stage_reader

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "entry/build/default/outputs"
CONFIG = Path.home() / ".config/expresshub/harmony"
BUNDLE = "com.expresshub.app"


def setup():
    os.umask(0o077)
    home = Path(
        os.environ.setdefault("DEVECO_HOME", "/Applications/DevEco-Studio.app/Contents")
    )
    sdk = Path(os.environ.setdefault("DEVECO_SDK_HOME", str(home / "sdk")))
    if (home / "jbr/Contents/Home").exists():
        os.environ["JAVA_HOME"] = str(home / "jbr/Contents/Home")
    paths = [
        sdk / "default/openharmony/toolchains",
        home / "tools/ohpm/bin",
        home / "tools/hvigor/bin",
        home / "tools/node/bin",
        Path.home() / ".npm-global/bin",
    ]
    os.environ["PATH"] = os.pathsep.join([*map(str, paths), os.environ["PATH"]])
    for tool in ("ohpm", "devecocli", "hvigorw"):
        if not shutil.which(tool):
            raise SystemExit("缺少构建命令 " + tool)


def stage(directory):
    if not str(directory).isascii() or " " in str(directory):
        raise SystemExit("Hvigor 工作目录须使用无空格英文路径")
    for subdir in ("AppScope", "entry", "hvigor"):
        shutil.copytree(
            ROOT / subdir,
            directory / subdir,
            ignore=shutil.ignore_patterns(
                ".*",
                "build",
                "oh_modules",
                "local.properties",
                "*.p12",
                "*.p7b",
                "*.cer",
                "*.jks",
                "*.key",
            ),
        )
    for name in (
        "oh-package.json5",
        "oh-package-lock.json5",
        "hvigorfile.ts",
        "code-linter.json5",
        "build-profile.json5",
    ):
        shutil.copy2(ROOT / name, directory / name)
    stage_reader(directory)
    os.chdir(directory)
    subprocess.run(["ohpm", "install"], check=True)


def hdc(device, *args):
    result = subprocess.run(
        ["hdc", "-t", device, *args], text=True, capture_output=True, check=True
    )
    return result.stdout.strip()


def check_emulator(device):
    if not re.fullmatch(r"127[.]0[.]0[.]1:\d+", device):
        raise SystemExit("只在明确指定的本机专用模拟器上执行自动化测试")
    if "emulator 7." not in hdc(
        device, "shell", "param get const.product.software.version"
    ):
        raise SystemExit("请先使用 hdc tconn 连接 HarmonyOS 7 模拟器")
    if hdc(device, "shell", "param get const.ohos.apiversion") != "26":
        raise SystemExit("需要 API 26")


def test(device, app, tests):
    check_emulator(device)
    for package in (app, tests):
        if "install bundle successfully" not in hdc(
            device, "install", "-r", str(package)
        ):
            raise SystemExit("模拟器安装失败 " + package.name)
    result = hdc(
        device,
        "shell",
        "aa test -b "
        + BUNDLE
        + " -m entry_test -s unittest OpenHarmonyTestRunner -s class ExpressContract -w 120000",
    )
    passed = re.search(
        r"Tests run: ([1-9]\d*), Failure: 0, Error: 0, Pass: \1, Ignore: 0", result
    )
    if not passed or "TestFinished-ResultCode: 0" not in result:
        print(result[-1800:])
        raise SystemExit("Hypium 自动化测试未通过")
    print(passed.group(), flush=True)


def capture(source, variant):
    with ZipFile(source) as bundle:
        names = bundle.namelist()
        if (
            bundle.testzip()
            or "module.json" not in names
            or "ets/modules.abc" not in names
        ):
            raise SystemExit("HAP 内容校验失败")
        if variant == "release":
            app = json.loads(bundle.read("module.json"))["app"]
            if app.get("debug", False) or "release" != app.get("buildMode", "release"):
                raise SystemExit("Release 构建不能开启调试选项")
        if variant in ("default", "release") and any(
            Path(name).name in ("logistics.json", "rules.json", "shipments.json", "order-ocr-unit.png") for name in names
        ):
            raise SystemExit("正式应用不应包含测试数据")
    dest = OUTPUT / variant / source.name
    dest.parent.mkdir(parents=True, exist_ok=True)
    with (
        source.open("rb") as stream,
        tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as tmp,
    ):
        shutil.copyfileobj(stream, tmp)
    os.replace(tmp.name, dest)
    print(hashlib.sha256(dest.read_bytes()).hexdigest(), dest)


def check_arkts():
    """Use the full DevEco project analyzer, including its cross-module rules."""
    home = Path(os.environ["DEVECO_HOME"])
    cli = home / "plugins/codelinter/run/index.js"
    if not cli.is_file():
        print(
            "未找到独立 Code Linter，改用当前 DevEco CLI 的检查器。请核对检查文件数。"
        )
        subprocess.run(["devecocli", "check", "lint", "entry/src/main/ets"], check=True)
        return
    files = list(Path("entry/src/main/ets").rglob("*.ets"))
    if not files:
        raise SystemExit("未找到应用 ArkTS 源文件")
    report = Path.cwd() / "lint-results.json"
    result = subprocess.run(
        [
            home / "tools/node/bin/node",
            cli,
            "-c",
            Path.cwd() / "code-linter.json5",
            "-p",
            "default",
            "-o",
            report,
            "-f",
            "json",
            "--exit-on",
            "error",
            Path.cwd(),
        ],
        check=False,
    )
    if not report.is_file():
        raise SystemExit("Code Linter 未生成报告")
    findings = json.loads(report.read_text())
    issues = 0
    for row in findings:
        for message in row["messages"]:
            issues += 1
            print(
                Path(row["filePath"]).name,
                message["line"],
                message["rule"],
                message["message"],
            )
    print(f"Code Linter · 应用源文件 {len(files)} 个，报告问题 {issues} 项")
    result.check_returncode()


def build(opts):
    if opts.auto_sign:
        # DevEco controls the signing certificate and the registered devices.
        # Only an explicit invocation after developer login can create a profile.
        CONFIG.mkdir(mode=0o700, parents=True, exist_ok=True)
        subprocess.run(
            ["devecocli", "signature", "generate", "--product", "default"], check=True
        )
        shutil.copyfile("build-profile.json5", CONFIG / "build-profile.json5")
        (CONFIG / "build-profile.json5").chmod(0o600)
    if opts.profile:
        shutil.copyfile(opts.profile, "build-profile.json5")
    check_arkts()
    subprocess.run(
        ["devecocli", "build", "--modules", "entry", "--build-mode", "release" if opts.release else "debug"],
        check=True,
    )
    base = Path("entry/build/default/outputs")
    signed = bool(opts.auto_sign or opts.profile)
    package = "entry-default-signed.hap" if signed else "entry-default-unsigned.hap"
    app = base / "default" / package
    if not app.is_file():
        raise SystemExit("构建没有生成预期的 " + package)
    if opts.test_device:
        subprocess.run(
            [
                "hvigorw",
                "assembleHap",
                "--mode",
                "module",
                "-p",
                "module=entry@ohosTest",
                "-p",
                "product=default",
                "-p",
                "buildMode=debug",
                "--parallel",
                "--incremental",
            ],
            check=True,
        )
        tests = base / "ohosTest/entry-ohosTest-unsigned.hap"
        test(opts.test_device, app, tests)
        capture(tests, "ohosTest")
    capture(app, "release" if opts.release else "default")


def main():
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--auto-sign",
        action="store_true",
        help="开发者已登录并已注册调试真机时生成签名",
    )
    mode.add_argument(
        "--profile",
        type=Path,
        help="本项目由 DevEco 写入签名配置的私有 build-profile.json5",
    )
    mode.add_argument(
        "--test-device", help="安装到专用本机模拟器并运行 Hypium 后输出 HAP"
    )
    mode.add_argument(
        "--prepare-ide",
        action="store_true",
        help="在项目外准备独立英文路径副本，供 DevEco 自动签名",
    )
    parser.add_argument("--release", action="store_true", help="构建发布版 HAP，单独保存在 outputs/release")
    opts = parser.parse_args()
    if opts.release and (opts.test_device or opts.prepare_ide):
        parser.error("请单独运行模拟器测试或准备 IDE 工程，再以 --release 构建发布版本")
    setup()
    if opts.profile:
        opts.profile = opts.profile.expanduser().resolve(strict=True)
        if ROOT in opts.profile.parents:
            raise SystemExit("请将签名配置保存在项目以外的私有目录")
    if opts.prepare_ide:
        CONFIG.mkdir(mode=0o700, parents=True, exist_ok=True)
        directory = Path(tempfile.mkdtemp(prefix="ExpressHub-", dir=CONFIG))
        stage(directory)
        print("请用 DevEco 打开", directory)
        return
    start = Path.cwd()
    with tempfile.TemporaryDirectory(
        prefix="express-harmony-", dir="/tmp"
    ) as directory:
        try:
            stage(Path(directory))
            build(opts)
        finally:
            os.chdir(start)


if __name__ == "__main__":
    main()
