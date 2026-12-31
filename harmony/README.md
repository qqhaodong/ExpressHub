# HarmonyOS 7 · 快递聚合助手

[获取未签名 HAP](https://github.com/qqhaodong/ExpressHub/releases/latest) · [使用说明](../README.md) · [自建记录服务](https://github.com/qqhaodong/ExpressHub/blob/backend/backend/README.md)

ArkTS、ArkUI、ArkWeb、ArkData、NetworkKit 与 Asset Store，目标 HarmonyOS 7 API 26，ARM64。公开版不带 API 地址、密钥和设备签名。可以只在本机使用，或在「我的 → 数据同步与换机恢复」中配置系统信任的 HTTPS 接口。

## 构建与验证

在 macOS 安装 DevEco Studio、对应 SDK 和 Native 工具链、DevEco CLI、Python 3.12 及以上版本和 curl。默认使用 `/Applications/DevEco-Studio.app/Contents`，其他位置可设置 `DEVECO_HOME` 和 `DEVECO_SDK_HOME`。从本目录执行。

```bash
export PATH="/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH"
hdc list targets
# 示例端口请替换为专用空白模拟器的实际端口
hdc tconn 127.0.0.1:5555
python3 -B scripts/build.py --test-device 127.0.0.1:5555
python3 -B scripts/ui_test.py 127.0.0.1:5555
python3 -B scripts/build.py --release
```

请使用 `scripts/build.py` 作为构建入口。它会在单独的英文临时路径准备工程，校验离线识别依赖、编译 ARM64 原生模块、安装 ohpm 依赖并执行检查。初次构建需要从上游获取三个固定版本文件，SHA-256 见 `scripts/ocr.py`。后续复用 `entry/build/ocr` 缓存。安装命令只作用于指定的本机回环模拟器。UI 测试需要零绑定、未配置同步和空的待取列表。

- 默认调试产物在 `entry/build/default/outputs/default/`，专用测试模块在 `outputs/ohosTest/`。
- 发布产物为 `entry/build/default/outputs/release/entry-default-unsigned.hap`。设备证书与授权文件不随包分发。

## 真机侧载

1. 连接已允许开发者调试的设备，以 `hdc list targets` 核对连接。
2. 运行 `python3 -B scripts/build.py --prepare-ide`，在 DevEco Studio 打开命令输出的独立工程。该目录包含已编译的识别库与模型。
3. 在 File → Project Structure → Project → Signing Configs 启用 Automatically generate signature，登录本人的开发者账号，完成调试设备注册和签名后运行。已配置开发者环境时也可执行 `python3 -B scripts/build.py --auto-sign`。
4. 已持有匹配的签名证书和包含设备 UDID 的调试授权文件时，按开发工具的 HAP 签名流程处理下载的未签名包，再用 `hdc -t "$DEVICE_ID" install -r "$SIGNED_HAP"` 安装。

## 本机处理与开放组件

ArkWeb 在账号间隔离网页登录状态，凭证存入 Asset Store，NetworkKit 仅向指定官方来源发送该账号凭证。通知使用本地通知。

图片由系统相册选择器提供，先尝试 Core Vision Kit。系统服务不能启动、运行失败或没有识别到文本时，使用本机 CPU 备用识别。两条路径使用相同的解析与确认流程，含多张运单或已取件的内容不会自动录入。应用不会把图片传给第三方服务。

备用识别基于 [Tesseract 5.5.1](https://github.com/tesseract-ocr/tesseract/tree/5.5.1)、[tessdata_fast 简体中文模型](https://github.com/tesseract-ocr/tessdata_fast/tree/4.1.0) 与 [Leptonica 1.85.0](https://github.com/DanBloomberg/leptonica/tree/1.85.0)。许可和归属见[随包声明](entry/src/main/resources/rawfile/ocr-notices.txt)。
