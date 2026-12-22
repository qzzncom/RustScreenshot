# jp2 · Mac

[简体中文](#cn) · [繁體中文](#tw) · [English](#en)

```sh
scripts/jp2 --help
scripts/jp2 --version
scripts/jp2 config
scripts/jp2 gui
scripts/jp2 gui --region 640x360+40+80 --accept-on-select --raw > capture.png
scripts/jp2 gui --last-region -s --clipboard
scripts/jp2 full -d 3000 -p "$HOME/Pictures/"
scripts/jp2 screen -n 0 --pin
scripts/jp2 gui -p "Journal 01.png" -c -g
```

<a id="cn"></a>

## 截屏pro 2.0 的 Mac 命令行

在项目根目录运行上面的示例。脚本直接执行 `/Applications/截屏pro 2.0.app/Contents/MacOS/JiePingPro2`。如需运行刚构建的版本，可为单条命令指定 `JP2_APP="$PWD/target/stage.noindex/截屏pro 2.0.app" scripts/jp2 --version`。终端启动的进程可能需要单独的屏幕录制权限。

在「高级设置」的「界面语言」中选择跟随系统、简体中文、繁體中文或 English。下次运行时，帮助、版本和应用错误提示会使用选择的语言。命令、参数、几何信息和 PNG 字节流保持一致。

- `gui` 框选并标注，`full` 截全屏，`screen` 截取指定显示器。`config` 和 `launcher` 都打开控制台。
- `--region` 使用 `宽x高+横坐标+纵坐标`。宽高须为正整数，按屏幕左上角的逻辑点计算。高分辨率屏幕的 PNG 像素尺寸可能大于逻辑尺寸。`--last-region` 取 2.0 保存的上次选区，两者同时出现时采用最后一项。
- `-n` 或 `--number` 指定从 0 开始的显示器编号。`-d` 或 `--delay` 接受 0 至 86400000 的整数毫秒值。`-s` 或 `--accept-on-select` 让框选完成后直接输出。
- `-p` 或 `--path` 可传已有目录或新文件路径。目录内按日期时间和短随机码命名。指定文件名支持 PNG、JPEG、HEIC、TIFF，无扩展名时写入 PNG。若文件已存在，保存操作会报告重名错误并保留原文件。
- `-c` 或 `--clipboard` 向剪贴板写入 PNG，`--pin` 将截图贴到桌面。多个输出动作可以组合。命令行只在本地处理图片，未接入 `--upload`。
- `-g` 或 `--print-geometry` 在标准输出打印选区位置和大小。`-r` 或 `--raw` 直接向标准输出发送 PNG 字节流，同时指定 `-g` 时仍只输出 PNG。使用管道时请保留标准错误的独立通道。

<a id="tw"></a>

## 截圖pro 2.0 的 Mac 指令列

在專案根目錄執行上方範例。腳本直接啟動 `/Applications/截屏pro 2.0.app/Contents/MacOS/JiePingPro2`。若要執行剛建置的版本，可使用 `JP2_APP="$PWD/target/stage.noindex/截屏pro 2.0.app" scripts/jp2 --version`。從「終端機」啟動可能需要另外允許錄製螢幕。

在「進階設定」的「介面語言」選擇跟隨系統、简体中文、繁體中文或 English。下次執行時，使用說明、版本及應用程式的錯誤訊息會採用所選語言。指令、引數、座標格式和 PNG 資料維持一致。

- `gui` 框選並標註，`full` 擷取全螢幕，`screen` 擷取指定顯示器。`config` 和 `launcher` 都能開啟控制台。
- `--region` 使用 `寬x高+水平座標+垂直座標`。寬高須為正整數，以螢幕左上角為原點，單位為邏輯點。高解析度螢幕的 PNG 像素尺寸可能較大。`--last-region` 使用 2.0 儲存的上次選取範圍，兩者並用時採用最後一項。
- `-n` 或 `--number` 指定從 0 開始的顯示器編號。`-d` 或 `--delay` 接受 0 至 86400000 的整數毫秒值。`-s` 或 `--accept-on-select` 在選取後立即輸出。
- `-p` 或 `--path` 可指定現有資料夾或新的檔案路徑。儲存至資料夾時以時間戳記和隨機碼命名。支援 PNG、JPEG、HEIC、TIFF，省略副檔名時寫入 PNG。檔案已存在時會回報錯誤並保留原檔。
- `-c` 或 `--clipboard` 將 PNG 拷貝到剪貼簿，`--pin` 將截圖釘選到螢幕。可同時指定多種輸出。指令列僅支援本機輸出，未提供 `--upload`。
- `-g` 或 `--print-geometry` 印出範圍大小和位置。`-r` 或 `--raw` 將 PNG 二進位資料寫入標準輸出，同時指定 `-g` 時仍只輸出 PNG。使用管線時請分開處理標準錯誤。

<a id="en"></a>

## RustScreenshot 2.0 for Mac

Run the examples above from the project root. The script launches `/Applications/截屏pro 2.0.app/Contents/MacOS/JiePingPro2` directly. To try a local build, run `JP2_APP="$PWD/target/stage.noindex/截屏pro 2.0.app" scripts/jp2 --version`. macOS may require separate screen recording permission when launching from Terminal.

In **Advanced Settings → Language**, choose the system setting, 简体中文, 繁體中文, or English. Help, version information, and app errors use the selected language on the next invocation. Command names, flags, geometry, and PNG output remain consistent.

- `gui` lets you select and annotate a region. `full` captures the full screen. `screen` captures a specific display. Use `config` or `launcher` to open the console.
- `--region` takes `WIDTHxHEIGHT+X+Y` in logical points measured from the upper left. Width and height must be positive integers. The PNG may contain more pixels on a Retina display. `--last-region` reuses the last selection saved by 2.0. The last region flag wins.
- `-n` or `--number` selects a display starting at 0. `-d` or `--delay` accepts a whole number from 0 to 86400000 milliseconds. `-s` or `--accept-on-select` outputs the image as soon as you finish selecting.
- `-p` or `--path` accepts an existing folder or a new file path. A folder gets a timestamped filename with a random suffix. Supported formats are PNG, JPEG, HEIC, and TIFF. A path without an extension produces PNG data. The command reports an error if a file already exists and leaves it intact.
- `-c` or `--clipboard` copies PNG data. `--pin` pins the screenshot above other windows. You can combine output actions. The command line supports local output only and does not implement `--upload`.
- `-g` or `--print-geometry` prints the selected dimensions and position. `-r` or `--raw` writes PNG bytes to stdout and takes priority over `-g`. Keep stderr separate when piping binary output.

部分命令的兼容性参考 · 部分指令的相容性參考 · Reference for compatible flags — [Flameshot command line options](https://flameshot.org/docs/advanced/commandline-options/).
