//! A new NSH root receives the language selected by the native host.
//! Keeping one complete record per locale makes omissions a compile error.
type Label = &'static str;
pub struct Labels {
    pub brand: Label,
    pub granted: Label,
    pub grant: Label,
    pub settings: Label,
    pub region: Label,
    pub screen: Label,
    pub timer: Label,
    pub open: Label,
    pub paste: Label,
    pub history: Label,
    pub shortcut: Label,
    pub off: Label,
    pub transparency: Label,
    pub smoothing: Label,
    pub smoothing_help: Label,
    pub reset: Label,
    pub tools: [Label; 3],
    pub explanation: Label,
    pub hints: [(Label, Label); 6],
}

impl Labels {
    pub fn get(language: i32) -> &'static Self {
        match language {
            1 => &TRADITIONAL,
            2 => &ENGLISH,
            _ => &SIMPLIFIED,
        }
    }

    pub fn keys(&self) -> [Label; 5] {
        ["⌥ F7", "⌃ ⇧ 4", "⌥ ⇧ A", self.off, "F7"]
    }
}

const SIMPLIFIED: Labels = Labels {
    brand: "截屏pro",
    granted: "已允许录屏",
    grant: "开启录屏权限",
    settings: "更多设置",
    region: "截取区域",
    screen: "全屏截图",
    timer: "延迟 3 秒",
    open: "打开图片",
    paste: "从剪贴板导入",
    history: "截图历史",
    shortcut: "区域截图快捷键",
    off: "关闭",
    transparency: "标注透明度",
    smoothing: "铅笔平滑度",
    smoothing_help: "数值越高，笔迹越平滑",
    reset: "重置四项",
    tools: ["线条", "编号", "荧光笔"],
    explanation: "0% 完全不透明，100% 完全透明",
    hints: [
        ("空格", "标注设置"),
        ("滚轮", "粗细"),
        ("右键", "换色"),
        ("⌘ C", "复制"),
        ("⌘ S", "保存"),
        ("Esc", "取消"),
    ],
};
const TRADITIONAL: Labels = Labels {
    brand: "截圖pro",
    granted: "已允許螢幕錄製",
    grant: "允許螢幕錄製",
    settings: "更多設定",
    region: "擷取範圍",
    screen: "全螢幕截圖",
    timer: "延遲 3 秒",
    open: "開啟圖片",
    paste: "從剪貼簿匯入",
    history: "截圖記錄",
    shortcut: "範圍截圖快速鍵",
    off: "關閉",
    transparency: "標註透明度",
    smoothing: "鉛筆平滑度",
    smoothing_help: "數值越高，筆跡越平滑",
    reset: "重設四項",
    tools: ["線條", "編號", "螢光筆"],
    explanation: "0% 完全不透明，100% 完全透明",
    hints: [
        ("空白鍵", "標註設定"),
        ("滾輪", "粗細"),
        ("右鍵", "換色"),
        ("⌘ C", "拷貝"),
        ("⌘ S", "儲存"),
        ("Esc", "取消"),
    ],
};
const ENGLISH: Labels = Labels {
    brand: "RustScreenshot",
    granted: "Screen capture allowed",
    grant: "Allow screen capture",
    settings: "Settings",
    region: "Capture Area",
    screen: "Full Screen",
    timer: "3-Second Timer",
    open: "Open Image",
    paste: "Paste from Clipboard",
    history: "Capture History",
    shortcut: "Area Capture Shortcut",
    off: "Off",
    transparency: "Annotation Transparency",
    smoothing: "Pencil Smoothing",
    smoothing_help: "Higher values smooth out shaky strokes.",
    reset: "Reset All",
    tools: ["Lines", "Numbers", "Marker"],
    explanation: "0% is fully opaque. 100% is fully transparent.",
    hints: [
        ("Space", "Tools"),
        ("Scroll", "Width"),
        ("Right-click", "Color"),
        ("⌘ C", "Copy"),
        ("⌘ S", "Save"),
        ("Esc", "Cancel"),
    ],
};
