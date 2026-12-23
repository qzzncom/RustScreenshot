//! Native NSH workspace. Capture backends only produce pixels. The editor is
//! the very same crate that the AppKit host links through its C interface.
#![cfg_attr(target_os = "windows", windows_subsystem = "windows")]
mod capture;
mod document;
mod lettering;
use base64::{Engine, engine::general_purpose::STANDARD};
use document::{Document, Mode};
use jieping_editor::{Pt, Tool};
use nsh_base::button;
use nsh_core::{
    Bounds, Points, ResizeMode, TouchPhase,
    element::{
        ImageSrc, Stored, TouchEvent, blocking, clipboard_image,
        desktop::{current_window, register_global_shortcut, window},
        input, on_key, pick_paths, pick_save_path, set_clipboard_image, set_timeout, spawn, stored,
    },
    file_dialog::{FileFilter, OpenDialog, SaveDialog},
    prelude::*,
};
#[cfg(target_os = "linux")]
use nsh_platform_linux as platform;
#[cfg(target_os = "macos")]
use nsh_platform_macos as platform;
#[cfg(target_os = "windows")]
use nsh_platform_windows as platform;
use std::{sync::OnceLock, time::Duration};

fn tr(zh: &'static str, en: &'static str) -> &'static str {
    static CHINESE: OnceLock<bool> = OnceLock::new();
    if *CHINESE.get_or_init(|| {
        sys_locale::get_locale()
            .unwrap_or_default()
            .starts_with("zh")
    }) {
        zh
    } else {
        en
    }
}
const VERSION: &str = env!("CARGO_PKG_VERSION");
fn main() -> std::process::ExitCode {
    match std::env::args().nth(1).as_deref() {
        Some("--version") => {
            println!("RustScreenshot {VERSION}");
            return std::process::ExitCode::SUCCESS;
        }
        Some("--self-test") => {
            let mut doc = Document::new(::image::RgbaImage::from_pixel(
                200,
                100,
                ::image::Rgba([255; 4]),
            ))
            .unwrap();
            doc.begin((30., 40.), Mode::Ink(Tool::Number), 0xff0000, 4.);
            doc.finish();
            assert!(
                document::decode(&doc.png().unwrap())
                    .unwrap()
                    .pixels()
                    .any(|p| p.0 != [255; 4])
            );
            println!("RustScreenshot {VERSION} OK");
            return std::process::ExitCode::SUCCESS;
        }
        _ => {}
    }
    let exit = platform::run_app(
        platform::AppSource::Rust(platform::Root::of::<Workspace>()),
        platform::AppOptions {
            app_id: "com.qzzn.RustScreenshot".into(),
            title: tr("截屏pro", "RustScreenshot").into(),
            size: (1120, 760),
            ..Default::default()
        },
    );
    #[cfg(target_os = "linux")]
    return std::process::ExitCode::from(exit.get());
    #[cfg(not(target_os = "linux"))]
    exit
}
#[component]
fn Workspace() -> impl IntoElement {
    window()
        .id("editor")
        .title(format!(
            "{}   ·   {VERSION}",
            tr("截屏pro", "RustScreenshot")
        ))
        .default_size(nsh_core::Size {
            width: Points(1120.),
            height: Points(760.),
        })
        .restore_bounds(true)
        .content(editor_window)
}

#[derive(Clone, Copy)]
struct Ui {
    doc: Stored<Option<Document>>,
    view: Stored<Pt>,
    img: Signal<ImageSrc>,
    active: Signal<bool>,
    busy: Signal<bool>,
    mode: Signal<Mode>,
    ink: Signal<u32>,
    width: Signal<i32>,
    smooth: Signal<i32>,
    note: Signal<String>,
    info: Signal<String>,
    entry: Signal<String>,
    hot: Signal<bool>,
    drawing: Stored<bool>,
}
impl Ui {
    fn message(self, s: impl Into<String>) {
        self.note.set(s.into());
    }
    fn refresh(self) {
        self.doc.with(|state| {
            if let Some(d) = state {
                let (w, h, p) = d.preview();
                self.img.set(ImageSrc::rgba(w, h, p));
                self.info.set(format!(
                    "{w} × {h} px   ·   {} {}",
                    d.editor.count(),
                    tr("个标注", "layers")
                ));
            }
        });
    }
    fn edit(self, f: impl FnOnce(&mut Document)) {
        self.doc.with(|s| {
            if let Some(doc) = s {
                f(doc)
            }
        });
        self.refresh();
    }
    fn load(self, result: Result<::image::RgbaImage, String>, crop: bool) {
        match result.and_then(|im| Document::new(im).ok_or("Invalid image".into())) {
            Ok(mut d) => {
                d.editor.set_smoothing(self.smooth.get_untracked());
                self.doc.with(|s| *s = Some(d));
                self.active.set(true);
                self.choose(if crop {
                    Mode::Crop
                } else {
                    Mode::Ink(Tool::Pen)
                });
            }
            Err(e) => self.message(e),
        }
    }
    fn choose(self, mode: Mode) {
        self.drawing.with(|s| *s = false);
        self.edit(|d| d.cancel());
        self.mode.set(mode);
        self.message(match mode {
            Mode::Crop => tr(
                "拖动选取范围，松开裁切。可随时恢复全图。",
                "Drag to crop. Reset to restore the full image.",
            ),
            Mode::Ink(Tool::Text) => tr(
                "输入文字后，在图片上单击放置。",
                "Type a label and click to place it.",
            ),
            _ => tr(
                "拖动标注，Ctrl+Z 撤销。",
                "Drag to annotate. Ctrl+Z to undo.",
            ),
        });
    }
    fn capture(self, delay: u64) {
        self.take(current_window(), delay)
    }
    fn take(self, win: nsh_core::element::desktop::WindowRef, delay: u64) {
        if self.busy.get_untracked() {
            return;
        }
        self.busy.set(true);
        win.hide();
        set_timeout(Duration::from_millis(400 + delay), move || {
            spawn(async move {
                let result = blocking(capture::screen)
                    .await
                    .map_err(|e| e.to_string())
                    .and_then(|r| r);
                win.show();
                win.focus();
                self.busy.set(false);
                self.load(result, true);
            });
        });
    }
    fn open(self) {
        spawn(async move {
            match pick_paths(
                OpenDialog::files().filter(FileFilter::new("Images", ["png", "jpg", "jpeg"])),
            )
            .await
            {
                Ok(Some(paths)) => {
                    if let Some(p) = paths.into_iter().next() {
                        self.load(
                            blocking(move || document::open(&p))
                                .await
                                .map_err(|e| e.to_string())
                                .and_then(|r| r),
                            false,
                        );
                    }
                }
                Err(e) => self.message(e),
                _ => {}
            }
        });
    }
    fn paste(self) {
        spawn(async move {
            let Some(img) = clipboard_image().await else {
                return self.message(tr("剪贴板没有图片", "No image on clipboard"));
            };
            let result = img
                .url
                .split_once(',')
                .ok_or("Clipboard image unavailable".to_owned())
                .and_then(|(_, b)| STANDARD.decode(b).map_err(|e| e.to_string()))
                .and_then(|b| document::decode(&b));
            self.load(result, false);
        });
    }
    fn output(self, save: bool) {
        if !self.active.get_untracked() {
            return;
        }
        let data = self.doc.with(|state| state.as_mut().unwrap().png());
        let png = match data {
            Ok(p) => p,
            Err(e) => return self.message(e),
        };
        if !save {
            set_clipboard_image(format!("data:image/png;base64,{}", STANDARD.encode(png)));
            return self.message(tr("已发送到剪贴板", "Sent to clipboard"));
        }
        spawn(async move {
            let name = format!(
                "Screenshot-{}.png",
                std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_secs()
            );
            match pick_save_path(
                SaveDialog::new()
                    .file_name(name)
                    .filter(FileFilter::new("PNG", ["png"])),
            )
            .await
            {
                Ok(Some(mut p)) => {
                    if p.extension().is_none() {
                        p.set_extension("png");
                        if p.exists() {
                            return self.message(tr(
                                "文件已存在，请重新选择",
                                "File exists. Choose a different name.",
                            ));
                        }
                    }
                    match std::fs::write(&p, png) {
                        Ok(()) => {
                            self.message(format!("{} {}", tr("已保存", "Saved"), p.display()))
                        }
                        Err(e) => self.message(e.to_string()),
                    }
                }
                Err(e) => self.message(e),
                _ => {}
            }
        });
    }
    fn touch(self, t: &TouchEvent) {
        let dragging = self.drawing.with(|s| *s);
        if t.phase != TouchPhase::Start && !dragging {
            return;
        }
        let view = self.view.with(|s| *s);
        self.doc.with(|state| {
            let Some(d) = state else { return };
            if t.phase == TouchPhase::Cancel {
                d.cancel();
                self.drawing.with(|s| *s = false);
                return;
            }
            let pos = t
                .points
                .first()
                .and_then(|p| d.point((p.location.x.0, p.location.y.0), view, dragging));
            match t.phase {
                TouchPhase::Start => {
                    let Some(p) = pos else { return };
                    let mode = self.mode.get_untracked();
                    let ink = self.ink.get_untracked();
                    let size = self.width.get_untracked() as f32;
                    if mode == Mode::Ink(Tool::Text) {
                        match lettering::mask(&self.entry.get_untracked(), size) {
                            Ok((rgba, w, h)) => d.editor.text(p, &rgba, w, h, ink, size),
                            Err(e) => self.message(e),
                        }
                    } else {
                        self.drawing.with(|s| *s = true);
                        d.begin(
                            p,
                            mode,
                            ink,
                            if mode == Mode::Ink(Tool::Marker) {
                                size * 4.
                            } else {
                                size
                            },
                        );
                    }
                }
                TouchPhase::Move => {
                    if let Some(p) = pos {
                        d.drag(p)
                    }
                }
                TouchPhase::End => {
                    if let Some(p) = pos {
                        d.drag(p)
                    }
                    self.drawing.with(|s| *s = false);
                    if d.finish() {
                        self.mode.set(Mode::Ink(Tool::Pen));
                        self.message(tr("已裁切，可直接标注", "Cropped. Ready to annotate."))
                    }
                }
                _ => {}
            }
        });
        self.refresh();
    }
}

fn fg() -> Hsla {
    if dark() { rgb(0xf1f4fd) } else { rgb(0x223047) }.into()
}
fn panel() -> Hsla {
    if dark() { rgb(0x232937) } else { rgb(0xffffff) }.into()
}
fn paper() -> Hsla {
    if dark() { rgb(0x161b25) } else { rgb(0xe9eff6) }.into()
}
fn chip(
    label: &'static str,
    selected: impl Fn() -> bool + Copy + 'static,
    action: impl Fn() + 'static,
) -> impl IntoElement {
    button()
        .h(px(33.))
        .px(px(11.))
        .rounded(px(8.))
        .items_center()
        .justify_center()
        .bg(move || {
            if selected() {
                rgb(0x355f9f).into()
            } else {
                paper()
            }
        })
        .hover(|s| s.opacity(0.80))
        .active(|s| s.opacity(0.56))
        .on_press(action)
        .child(
            text(label)
                .text_size(px(13.))
                .font_weight(FontWeight::MEDIUM)
                .text_color(move || {
                    if selected() {
                        rgb(0xffffff).into()
                    } else {
                        fg()
                    }
                })
                .number_of_lines(1),
        )
}
fn editor_window() -> impl IntoElement {
    let ui = Ui {
        doc: stored(None),
        view: stored((0., 0.)),
        img: signal(ImageSrc::from("")),
        active: signal(false),
        busy: signal(false),
        mode: signal(Mode::Crop),
        ink: signal(0xf15748),
        width: signal(4),
        smooth: signal(50),
        note: signal(
            tr(
                "截屏、打开图片，或从剪贴板粘贴",
                "Capture, open an image or paste from the clipboard",
            )
            .into(),
        ),
        info: signal(String::new()),
        entry: signal(String::new()),
        hot: signal(false),
        drawing: stored(false),
    };
    let undo = move || {
        ui.edit(|d| {
            d.editor.undo();
        })
    };
    let redo = move || {
        ui.edit(|d| {
            d.editor.redo();
        })
    };
    let reset = move || ui.edit(Document::reset_crop);
    let win = current_window();
    spawn(async move {
        ui.hot.set(
            register_global_shortcut("f7", move || {
                // A global shortcut can arrive outside a child window's owner.
                if !ui.busy.get_untracked() {
                    ui.take(win.clone(), 0);
                }
            })
            .await,
        );
    });
    on_key("mod+z", move |_| undo());
    on_key("mod+shift+z", move |_| redo());
    on_key("mod+y", move |_| redo());
    on_key("mod+s", move |_| ui.output(true));
    on_key("mod+c", move |_| ui.output(false));
    on_key("mod+v", move |_| ui.paste());
    on_key("mod+o", move |_| ui.open());
    let top = view()
        .flex_row()
        .flex_wrap()
        .gap(px(8.))
        .items_center()
        .p(px(12.))
        .bg(panel)
        .child(chip(tr("截屏", "Capture"), || true, move || ui.capture(0)))
        .child(chip(
            tr("延时 3 秒", "3s timer"),
            || false,
            move || ui.capture(3000),
        ))
        .child(chip(tr("打开", "Open"), || false, move || ui.open()))
        .child(chip(tr("粘贴", "Paste"), || false, move || ui.paste()))
        .child(view().flex_1())
        .child(chip(tr("撤销", "Undo"), || false, undo))
        .child(chip(tr("重做", "Redo"), || false, redo))
        .child(chip(tr("恢复全图", "Reset crop"), || false, reset))
        .child(chip(tr("复制", "Copy"), || false, move || ui.output(false)))
        .child(chip(
            tr("保存 PNG", "Save PNG"),
            move || ui.active.get(),
            move || ui.output(true),
        ));
    let mut tools = view()
        .flex_row()
        .flex_wrap()
        .gap(px(6.))
        .p(px(10.))
        .bg(panel);
    for (mode, label) in [
        (Mode::Crop, tr("裁切", "Crop")),
        (Mode::Ink(Tool::Move), tr("移动", "Move")),
        (Mode::Ink(Tool::Pen), tr("手账笔", "Pen")),
        (Mode::Ink(Tool::Marker), tr("荧光笔", "Marker")),
        (Mode::Ink(Tool::Number), tr("圈号", "Numbers")),
        (Mode::Ink(Tool::Arrow), tr("箭头", "Arrow")),
        (Mode::Ink(Tool::Line), tr("直线", "Line")),
        (Mode::Ink(Tool::Rectangle), tr("矩形", "Box")),
        (Mode::Ink(Tool::Ellipse), tr("椭圆", "Oval")),
        (Mode::Ink(Tool::Text), tr("文字", "Text")),
        (Mode::Ink(Tool::Mosaic), tr("马赛克", "Mosaic")),
        (Mode::Ink(Tool::Blur), tr("模糊", "Blur")),
        (Mode::Ink(Tool::Fill), tr("遮挡", "Cover")),
        (Mode::Ink(Tool::Erase), tr("橡皮", "Erase")),
    ] {
        tools = tools.child(chip(
            label,
            move || ui.mode.get() == mode,
            move || ui.choose(mode),
        ));
    }
    let mut style = view()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(px(9.))
        .px(px(16.))
        .py(px(10.))
        .bg(panel);
    for color in [
        0xf15748, 0xff9531, 0xf6cd43, 0x19bc94, 0x2177f4, 0xa462cc, 0x182134, 0xffffff,
    ] {
        style = style.child(
            button()
                .size(px(24.))
                .rounded(px(12.))
                .bg(rgb(color))
                .items_center()
                .justify_center()
                .on_press(move || {
                    ui.ink.set(color);
                    if ui.mode.get_untracked() == Mode::Ink(Tool::Move) {
                        ui.edit(|d| d.editor.set_color(color));
                    }
                })
                .child(
                    text(move || if ui.ink.get() == color { "✓" } else { "" }).text_color(
                        if color == 0xffffff {
                            rgb(0)
                        } else {
                            rgb(0xffffff)
                        },
                    ),
                ),
        );
    }
    let style = style
        .child(text(tr("粗细", "Width")).text_color(fg))
        .child(chip(
            "−",
            || false,
            move || ui.width.set((ui.width.get_untracked() - 1).max(1)),
        ))
        .child(text(move || ui.width.get().to_string()).text_color(fg))
        .child(chip(
            "+",
            || false,
            move || ui.width.set((ui.width.get_untracked() + 1).min(30)),
        ))
        .child(
            when(
                move || ui.mode.get() == Mode::Ink(Tool::Text),
                move || {
                    input()
                        .flex_1()
                        .h(px(34.))
                        .bg(paper)
                        .rounded(px(6.))
                        .px(px(10.))
                        .text_color(fg)
                        .placeholder(tr("输入文字，再点击图片", "Type, then click on image"))
                        .value(move || ui.entry.get())
                        .on_change(move |s: &str| ui.entry.set(s.to_owned()))
                },
            )
            .otherwise(move || {
                let mut controls = view()
                    .flex_row()
                    .gap(px(6.))
                    .items_center()
                    .child(text(tr("平滑", "Smooth")).text_color(fg));
                for (value, title) in [(0, "0%"), (50, "50%"), (100, "100%")] {
                    controls = controls.child(chip(
                        title,
                        move || ui.smooth.get() == value,
                        move || {
                            ui.smooth.set(value);
                            ui.edit(|d| d.editor.set_smoothing(value))
                        },
                    ));
                }
                controls
            }),
        );
    let canvas = view()
        .flex_1()
        .overflow_hidden()
        .items_center()
        .justify_center()
        .bg(paper)
        .on_layout(move |b: &Bounds<Points>| {
            ui.view.with(|v| *v = (b.size.width.0, b.size.height.0))
        })
        .on_touch(move |event: &TouchEvent| ui.touch(event))
        .child(
            when(
                move || ui.active.get(),
                move || {
                    image(move || ui.img.get())
                        .size_full()
                        .object_fit(ResizeMode::Contain)
                        .pointer_events(PointerEvents::None)
                },
            )
            .otherwise(move || {
                view()
                    .items_center()
                    .gap(px(14.))
                    .child(
                        image(ImageSrc::rgba(
                            256,
                            256,
                            document::decode(include_bytes!("../../../docs/preview/icon.png"))
                                .unwrap()
                                .into_raw(),
                        ))
                        .size(px(92.)),
                    )
                    .child(
                        text(tr("截屏pro", "RustScreenshot"))
                            .text_color(fg)
                            .text_size(px(25.))
                            .font_weight(FontWeight::BOLD),
                    )
                    .child(
                        text(move || {
                            if ui.hot.get() {
                                tr("按 F7 开始截屏", "Press F7 to capture")
                            } else {
                                tr("点击上方「截屏」开始", "Choose Capture to begin")
                            }
                        })
                        .text_color(fg),
                    )
                    .child(chip(
                        tr("打开图片", "Open image"),
                        || true,
                        move || ui.open(),
                    ))
            }),
        );
    let footer = view()
        .flex_row()
        .items_center()
        .p(px(10.))
        .gap(px(10.))
        .bg(panel)
        .child(
            text(move || ui.note.get())
                .flex_1()
                .number_of_lines(1)
                .text_color(fg)
                .text_size(px(13.)),
        )
        .child(
            text(move || ui.info.get())
                .text_color(fg)
                .text_size(px(12.)),
        );
    view()
        .size_full()
        .flex_col()
        .bg(paper)
        .child(top)
        .child(tools)
        .child(style)
        .child(canvas)
        .child(footer)
}

#[cfg(test)]
mod tests {
    use super::*;
    use nsh_core::{ApproxTextEngine, Core, MountItem};
    #[component]
    fn Preview() -> impl IntoElement {
        editor_window()
    }
    #[test]
    fn controls_and_canvas_mount_on_small_and_wide_displays() {
        for (w, h) in [(850., 620.), (1120., 760.), (1440., 900.)] {
            let mut core = Core::new(ApproxTextEngine, Size::new(px(w), px(h)));
            core.mount_root(&nsh_core::element::Root::of::<Preview>());
            let frame = core.commit().unwrap();
            let mut labels = Vec::new();
            for item in &frame.items {
                if let MountItem::Text { id, text, .. } = item {
                    let at = core.measure(*id).unwrap();
                    assert!(
                        at.page.y + at.frame.size.height <= px(h + 1.),
                        "vertical overflow: {}",
                        text.text
                    );
                    assert!(
                        at.page.x + at.frame.size.width <= px(w + 1.),
                        "horizontal overflow: {}",
                        text.text
                    );
                    labels.push(text.text.as_str());
                }
            }
            for required in [
                tr("截屏", "Capture"),
                tr("保存 PNG", "Save PNG"),
                tr("手账笔", "Pen"),
                tr("圈号", "Numbers"),
                tr("遮挡", "Cover"),
            ] {
                assert!(labels.contains(&required), "missing {required}");
            }
        }
    }
}
