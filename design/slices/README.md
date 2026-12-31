# design/slices/ — 三端开发切图资源（已按工程规格切好并校验像素）

> 所有 PNG 均由 SVG 矢量原稿按目标像素直接重绘导出（非低倍放大），像素尺寸经程序自动校验，图标/徽标透明背景。
> 机器可读总清单见同目录 `slice-manifest.json`（包含每张图对应到 iOS / Android / 鸿蒙的精确路径和像素宽高）。

## 1. iOS 切图：`ios/Assets.xcassets/`
- 直接遵循 Xcode `Assets.xcassets` 目录规范：每个 `.imageset` 内含 `@1x / @2x / @3x` PNG 与写好的 `Contents.json`。
- 图标目录子分组：`Icons/`（27 个线性图标）、`TabBar/`（3 个 Tab × 选中/未选共 6 张）、`Channels/`（渠道徽标及大徽标）、`Illustrations/`（插画与背景）。
- `AppIcon.appiconset/`：已生成 iPhone、iPad 全套尺寸与 App Store 1024 主图，并带完整 `Contents.json`。
- **用法**：把整个 `Assets.xcassets` 拷进 Xcode 工程替换/合并，或在 Xcode 中右键 Assets 文件夹 → `Add Files to...` 选中子目录即可零配置识别。
- 线性图标已设置 `template-rendering-intent: template`（单色模板图），代码里设置 `tintColor = UIColor(...)` 即可换成品牌蓝 `#1677FF` 等任意颜色；彩色徽标为 `original` 原色显示。

## 2. Android 切图：`android/res/`
- `drawable-mdpi / hdpi / xhdpi / xxhdpi / xxxhdpi`：对应 Android 标准 1x / 1.5x / 2x / 3x / 4x 密度（基准 24dp 图标分别为 24/36/48/72/96 px）。
- `mipmap-mdpi ~ mipmap-xxxhdpi`：启动图标 `ic_launcher.png`（48/72/96/144/192 px）。
- `drawable-nodpi/`：插画与金融头部背景图（使用 2x 像素导出，避免系统按密度重复放大导致模糊/失真）。
- **用法**：将 `res/` 下目录合并到 `app/src/main/res/`。代码中引用 `R.drawable.tab_express_active`、`R.mipmap.ic_launcher` 等。线性单色图标可在 XML 中用 `app:tint="@color/brand_primary"` 着色。

## 3. 鸿蒙切图：`harmony/entry/src/main/resources/base/media/`
- 按 HarmonyOS ArkUI 标准图片资源目录组织：图标与徽标使用高清 3x 像素（如 24vp 图标给 72px 高清图），系统在屏幕上按 vp 指定显示大小即可清晰适配各密度屏幕；整图插画与背景采用 2x 像素。
- `app_icon.png`（1024px）与 `startIcon.png`（144px）已生成，可直接在 `module.json5` 的 `icon` / `startWindowIcon` 字段通过 `$media:app_icon` / `$media:startIcon` 引用。
- **用法**：把整个 `media/` 下的文件拷入鸿蒙工程 `entry/src/main/resources/base/media/`，代码中写 `Image($r('app.media.tab_express_active')).width(24).height(24)`（宽高单位 vp）。

## 4. 通用与矢量原稿：`common/` 与 `../src/svg/`
- `common/1x`、`common/2x`、`common/3x`：按倍率组织的通用 PNG，方便其他工具或文档快速取用。
- `common/svg/`（源文件也在 `design/src/svg/`）：全部 SVG 矢量原稿，可无损放大、改色或导入设计软件。
