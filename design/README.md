# design/ — UI 视觉设计稿与切图资产目录（导航说明）

本目录只放 **UI 设计成品与设计源文件**，所有说明文档放在 `../docs/ui/`，互不混杂。

| 子目录 / 文件 | 内容 | 怎么看 / 怎么用 |
| --- | --- | --- |
| **`boards/index.html`** | ★ **UI 设计总画板**：色板、字体阶梯、组件规范 + 13 屏高保真视觉稿（可点击放大） | 用浏览器打开即可评审 UI |
| `boards/screens.html` | 单屏干净渲染模板（供 iframe 与导出脚本使用） | 一般不用手动打开 |
| `boards/tokens.css` | 设计画板专用 CSS 变量与样式 | 给画板网页用 |
| **`exports/`** | ★ **13 屏完整 UI 设计稿 PNG**（每张精确 `780×1688 px`，2 倍图）+ `export-manifest.json` | 可直接贴进 PPT/标书/说明书评审 |
| **`tokens/design-tokens.json`** | ★ 设计 Token（颜色、字号、圆角、阴影、动效参数） | 三端开发直接读取转为代码常量 |
| **`slices/`** | ★ **切好的开发用图**（共 603 个像素校验 PNG + Contents.json + SVG）：`ios/`、`android/`、`harmony/`、`common/` | 三端开发直接拷入各自工程，详见 `slices/README.md` |
| `src/svg/` | 所有图标/徽标/插画/背景/App 图标的 SVG 矢量原稿（43 个） | 需要改图时改这里，再跑脚本重新切图 |

## 修改 UI 后如何一键重新出图与切图
在仓库根目录执行：
```bash
python3 scripts/build_ui_design.py   # 重新生成 SVG 原稿、设计画板 index.html、13 屏 780×1688 PNG
python3 scripts/export_slices.py     # 重新切图并自动校验全部 PNG 像素尺寸
```

设计规范说明文档：`../docs/ui/05-UI视觉设计规范.md`。
