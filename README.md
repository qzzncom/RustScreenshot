<div align="center">
  <img src="docs/preview/icon.png" width="100" alt="截屏pro · RustScreenshot">
  <h1>截屏pro · RustScreenshot</h1>
  <p><strong>把截图变成一页手账。</strong><br>Turn a screenshot into a journal page.</p>
  <p>macOS 14+　·　Apple Silicon　·　Rust + Swift　·　<a href="LICENSE">MIT</a></p>
  <p><a href="#start">快速上手 · Quick start</a>　/　<a href="#build">构建 · Build</a>　/　<a href="docs/CLI.md">CLI</a>　/　<a href="https://qzzn.com/tools">qzzn ↗</a></p>
</div>

![读书笔记示例，浅色和深色背景上的手写圈号、荧光笔、箭头和圈线 · Reading notes on light and dark backgrounds](docs/preview/笔记标注.png)

圈出关键词，用箭头串起思路，再写下自己的理解。截屏pro 会根据底色调整笔触亮度，白天的讲义和深夜的代码都能标得清楚。

Circle a keyword, connect ideas with arrows, then add a note in your own words. Strokes adapt to the background so they stay legible on a white handout or in a dark code editor.

## 手账工具箱 · Journal tools

![手写数字 1 到 999、手绘形状与半透明色带 · Hand-drawn numbers, shapes and translucent highlights](docs/preview/手账笔触.png)

| 工具 · Tool | 简体中文 | English |
| --- | --- | --- |
| <kbd>N</kbd> 圈号 · Numbers | 输入 12，按回车，连点三下写出 12、13、14。拖动可带出指向线。 | Type 12, press Return and click three times for 12, 13, 14. Drag to add a leader line. |
| <kbd>P</kbd> 手账笔 · Pencil | 保留手写起伏，或调高平滑度，画出流畅的长线。 | Keep the natural wobble of your handwriting or smooth out long curves. |
| <kbd>M</kbd> 荧光笔 · Marker | 右键打开色盘，左边是马卡龙，右边是莫兰迪。16 个色位都能自定义。 | Right-click for macaron pastels on the left and muted Morandi tones on the right. Customize all 16 swatches. |
| <kbd>S</kbd> 选择 · Select | 双击圈号或文字就能修改。编号可选 1–999，改前面的编号不会打乱后面的顺序。 | Double-click a number or text to edit it. Pick any number from 1 to 999 without renumbering later steps. |

### 同一笔，三种手感 · One stroke, three settings

![相同输入轨迹，从上到下依次为 0%、50%、100% 平滑 · Identical input at 0%, 50% and 100% smoothing](docs/preview/铅笔平滑度.png)

框选后按 <kbd>Space</kbd>，拖动「铅笔平滑度」。从上到下分别是原始轨迹、默认值和最强平滑。画过的铅笔线也会实时变化，下次打开沿用上次设置。

Press <kbd>Space</kbd> after selecting an area and adjust **Pencil Smoothing**. The rows show raw input, the default and maximum smoothing. Existing pencil strokes update live, and the app remembers your setting.

<a id="start"></a>

## 从截图到分享 · Quick start

<p align="center">
  <img src="docs/preview/深色控制台.png" width="48%" alt="深色模式下的中文控制台">
  <img src="docs/preview/英文控制台.png" width="48%" alt="English control panel in light mode">
</p>

| | 简体中文 | English |
| --- | --- | --- |
| **01** | 启动应用或按 <kbd>F7</kbd>。拖动框选，单击选窗口。 | Launch the app or press <kbd>F7</kbd>. Drag for a region or click a window. |
| **02** | 滚轮调粗细，空格打开设置。线条、编号、荧光笔的透明度可分别调节，0% 为完全不透明。 | Scroll to change width. Press Space to adjust transparency separately for lines, numbers and markers. At 0% the ink is opaque. |
| **03** | <kbd>⌘ C</kbd> 复制，<kbd>⌘ S</kbd> 保存，<kbd>⌘ P</kbd> 贴在桌面。导出前记得检查编号，保存后图层会合并。 | <kbd>⌘ C</kbd> copies, <kbd>⌘ S</kbd> saves and <kbd>⌘ P</kbd> pins the image above other windows. Check your numbers before exporting a flattened image. |

**更多用法 · More ways to work**

- **取图 · Capture**　延时截图、指定显示器、复用上次选区，也可打开图片或从剪贴板导入。<br>
  Set a timer, choose a display, reuse the last region, open a file or paste from the clipboard.
- **提取文字 · OCR**　在「…」菜单中使用 Apple Vision 识别文字。分享前按 <kbd>F</kbd> 实心遮挡敏感内容。<br>
  Open the **…** menu to recognize text with Apple Vision. Press <kbd>F</kbd> to cover sensitive details with an opaque block before sharing.
- **语言 · Language**　默认跟随系统，可切换简体中文、繁體中文或英文。<br>
  Follow the system language or choose Simplified Chinese, Traditional Chinese or English in Settings.

> **权限与隐私 · Permissions & privacy**<br>
> 首次截屏按 macOS 提示授权。应用只截取静态画面，不采集音频。无需授权也可以先导入图片试画。本地历史默认关闭，只有手动选择并确认上传才会发送图片到 Imgur。<br>
> Allow screen capture when macOS prompts you, or open an image to try the tools without permission. The app captures still images only, with no audio. Local history is off by default. Imgur uploads require an explicit action and confirmation.

<a id="build"></a>

## 从源码构建 · Build from source

当前支持 Apple Silicon Mac，最低运行系统为 macOS 14。构建需要 Xcode 命令行工具、macOS 26 或更新的 SDK、稳定版 Rust 和 Python 3。

The app runs on Apple Silicon Macs with macOS 14 or later. Building requires Xcode Command Line Tools, the macOS 26 SDK or newer, stable Rust and Python 3.

```sh
git clone https://github.com/qzzncom/RustScreenshot.git
cd RustScreenshot
source scripts/env.sh
bash scripts/build.sh
open "target/stage.noindex/截屏pro.app"
```

默认使用临时签名。退出应用后可运行 `bash scripts/install.sh` 安装到「应用程序」。<br>
A fresh checkout uses ad hoc signing. Quit the app before running `bash scripts/install.sh` to install it in Applications.

Rust 负责笔触与图层，NSH 构建控制台，Swift 通过 AppKit 和 ScreenCaptureKit 接入 macOS。<br>
Rust handles ink and layers. NSH powers the control panel. Swift integrates AppKit and ScreenCaptureKit.

[完整中文指南](docs/Guide.md) · [命令行示例 · CLI examples](docs/CLI.md) · [验证记录 · Test notes](docs/验证记录.md)

---

[MIT](LICENSE)　·　Copyright © 2026 [qzzn](https://qzzn.com/tools)
