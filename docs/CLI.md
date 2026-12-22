# 截屏pro 2.0 的 Mac 命令行

在项目根目录运行 `scripts/jp2`。脚本直接执行 `/Applications/截屏pro 2.0.app/Contents/MacOS/JiePingPro2`，每次调用独立运行。权限由 macOS 核验，终端启动的进程可能需要单独授权。旧版进程和快捷键无需变更。

```sh
scripts/jp2 --help
scripts/jp2 --version
scripts/jp2 config
```

如需运行刚构建的版本，可为单条命令指定应用路径。

```sh
JP2_APP="$PWD/target/stage.noindex/截屏pro 2.0.app" scripts/jp2 --version
```

## 常用操作

| 目的 | 命令 |
| --- | --- |
| 框选并标注 | `scripts/jp2 gui` |
| 预设选区后立即输出 PNG | `scripts/jp2 gui --region 640x360+40+80 --accept-on-select --raw > capture.png` |
| 再次截取上次的选区 | `scripts/jp2 gui --last-region -s --clipboard` |
| 延迟 3 秒截全屏并存入已有目录 | `scripts/jp2 full -d 3000 -p "$HOME/Pictures/"` |
| 截取第一个显示器并将画面贴在桌面上 | `scripts/jp2 screen -n 0 --pin` |
| 保存新图片、复制并打印选区大小和位置 | `scripts/jp2 gui -p "手账 01.png" -c -g` |

## 坐标、参数和输出

- `--region` 接受 `宽x高+横坐标+纵坐标`，按显示器左上角的逻辑点计算。宽高须为正整数。高分辨率屏幕的 PNG 像素尺寸可能大于逻辑尺寸。`--last-region` 取 2.0 自己保存的上次选区。两者同时出现时采用最后一项。
- `-n` 或 `--number` 指定从 0 开始的显示器编号。`-d` 或 `--delay` 接受 0 至 86400000 的整数毫秒值。`-s` 或 `--accept-on-select` 让框选完成后直接输出。
- `-p` 或 `--path` 可传已有目录或新文件路径。目录内按日期时间和短随机码命名。指定文件名支持 PNG、JPEG、HEIC、TIFF，无扩展名时写入 PNG。若文件已存在，保存操作会报告重名错误并保留原文件。
- `-c` 或 `--clipboard` 向剪贴板写入 PNG，`--pin` 将截图贴到桌面。多个输出动作可以组合。
- `-g` 或 `--print-geometry` 在标准输出打印选区位置和大小。`-r` 或 `--raw` 直接向标准输出发送 PNG 字节流，同时指定 `-g` 时仍只输出 PNG。脚本使用管道时请保留标准错误的独立通道。
- `config` 和 `launcher` 都打开控制台。常用参数名可对照 [Flameshot 命令行说明](https://flameshot.org/docs/advanced/commandline-options/)。2.0 只在本地处理图片，未接入 `--upload`。设置由应用自己的控制台管理。
