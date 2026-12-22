//! NSH renders the same controller on desktop backends. The shell emits
//! actions and listens for committed preferences from the platform.
use super::strings::Labels;
use nsh_base::{SliderValue, button, slider};
use nsh_core::{
    JsonValue,
    canvas::{LineCap, LineJoin},
    prelude::*,
};

pub const EVENT: &str = "settings";
pub const REQUEST: &str = "perform";

const BG: AdaptiveColor = AdaptiveColor::rgb(0xf1f4f9, 0x1c2028);
const PAPER: AdaptiveColor = AdaptiveColor::rgb(0xffffff, 0x282e39);
const TEXT: AdaptiveColor = AdaptiveColor::rgb(0x202d45, 0xf2f5fa);
const MUTED: AdaptiveColor = AdaptiveColor::rgb(0x586b85, 0xa9b9ce);
const BLUE: AdaptiveColor = AdaptiveColor::rgb(0x38609d, 0xabcaff);
const HOVER: AdaptiveColor = AdaptiveColor::rgb(0xe5ecf7, 0x363f50);
const RULE: AdaptiveColor = AdaptiveColor::rgb(0xdde5ef, 0x404a5a);
const PRIMARY: AdaptiveColor = AdaptiveColor::rgb(0x4469a7, 0x40679f);
const WHITE: AdaptiveColor = AdaptiveColor::rgb(0xffffff, 0xffffff);

// The NSH component needs no file, clipboard or network grants. All
// outward calls go through one explicitly granted, validated host method.
pub fn capabilities() -> nsh_core::access::Capabilities {
    let mut grants = nsh_core::access::Capabilities::default();
    grants.host.push(REQUEST.to_owned());
    grants
}

fn post(code: i32, value: i32) {
    host_post(REQUEST, JsonValue::from([code, value]));
}
pub fn request(data: &JsonValue) -> Option<(i32, i32)> {
    let [key, value] = data.as_array()?.as_slice() else {
        return None;
    };
    match (key.as_i64()?, value.as_i64()?) {
        (k @ (1..=8 | 14), 0) => Some((k as i32, 0)),
        (10, v @ 0..=4) => Some((10, v as i32)),
        (k @ (11..=13 | 15), v @ 0..=100) => Some((k as i32, v as i32)),
        _ => None,
    }
}

#[derive(Clone, Copy)]
struct Settings {
    hotkey: Signal<usize>,
    transparency: [Signal<i32>; 3],
    smoothing: Signal<i32>,
    access: Signal<bool>,
}

impl Settings {
    fn connect() -> Self {
        let prefs = Self {
            hotkey: signal(4),
            transparency: [signal(0), signal(0), signal(46)],
            smoothing: signal(50),
            access: signal(false),
        };
        on_host_event(EVENT, move |data| {
            if let Some([key, l, n, m, smoothing, ok]) = data.as_array().map(Vec::as_slice) {
                batch(|| {
                    prefs
                        .hotkey
                        .set(key.as_i64().unwrap_or(3).clamp(0, 4) as usize);
                    for (state, src) in prefs.transparency.into_iter().zip([l, n, m]) {
                        if let Some(v) = src.as_i64() {
                            state.set(v.clamp(0, 100) as i32);
                        }
                    }
                    if let Some(v) = smoothing.as_i64() {
                        prefs.smoothing.set(v.clamp(0, 100) as i32);
                    }
                    prefs.access.set(ok.as_i64() == Some(1));
                })
            }
        });
        prefs
    }
}

const SELECT: &str = "M8 3 H5 Q3 3 3 5 V8 M16 3 H19 Q21 3 21 5 V8 M3 16 V19 Q3 21 5 21 H8 M16 21 H19 Q21 21 21 19 V16 M8 12 H16 M12 8 V16";
const DISPLAY: &str = "M4.5 4 H19.5 Q22 4 22 6.5 V15 Q22 17.5 19.5 17.5 H4.5 Q2 17.5 2 15 V6.5 Q2 4 4.5 4 Z M12 18 V21 M8.5 21 H15.5";
const TIMER: &str =
    "M12 5.5 A8.1 8.1 0 1 1 11.99 5.5 M9.5 2 H14.5 M12 2 V5 M18 7 L20 5 M12 9.2 V13.7 L15 15.2";
const PHOTO: &str = "M5 3 H19 Q22 3 22 6 V18 Q22 21 19 21 H5 Q2 21 2 18 V6 Q2 3 5 3 Z M3 17 L8 12 L12 16 L17 10 L22 15 M8 6.5 A1.45 1.45 0 1 1 7.99 6.5";
const CLIPBOARD: &str = "M8 4 H6 Q4 4 4 6 V20 Q4 22 6 22 H18 Q20 22 20 20 V6 Q20 4 18 4 H16 M8 3 Q8 2 9 2 H15 Q16 2 16 3 V6 H8 Z M8 11 H16 M8 15.5 H14";
const CLOCK: &str = "M2.5 4 V9 H7.5 M3 9 A9.3 9.3 0 1 1 3 15 M12 6.4 V12 L15.6 14.5";
const OPTIONS: &str = "M2.5 7 H6 M12 7 H21.5 M2.5 17 H12 M18 17 H21.5 M9 4 A3 3 0 1 1 8.99 4 M15 14 A3 3 0 1 1 14.99 14";
const RESET: &str = "M3 4 V9 H8 M3 9 A9.1 9.1 0 1 1 3.4 15.5";

fn drawing(color: AdaptiveColor, width: f32) -> Painter {
    Painter::new()
        .stroke_color(if dark() { color.dark } else { color.light })
        .line_cap(LineCap::Round)
        .line_join(LineJoin::Round)
        .line_width(width)
}
fn glyph(path: &'static str, side: f32, color: AdaptiveColor) -> impl IntoElement {
    canvas(move || {
        drawing(color, if side < 22.0 { 2.0 } else { 1.7 })
            .scale(side / 24.0, side / 24.0)
            .stroke_svg(path)
    })
    .size(px(side))
}

fn title_bar(labels: &'static Labels, access: Signal<bool>) -> impl IntoElement {
    view()
        .h(px(38.))
        .flex_row()
        .items_center()
        .gap(px(9.))
        .child(
            text(labels.brand)
                .text_size(px(25.))
                .font_weight(FontWeight::BOLD)
                .text_color(TEXT),
        )
        .child(view().flex_1())
        .child(
            button()
                .test_id("access")
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(px(7.))
                .h(px(32.))
                .px(px(11.))
                .rounded_full()
                .hover(|s| s.bg(HOVER))
                .on_press(|| post(7, 0))
                .child(view().rounded_full().size(px(7.)).bg(move || {
                    if access.get() {
                        AdaptiveColor::rgb(0x339b78, 0x69cda6)
                    } else {
                        AdaptiveColor::rgb(0xc2772f, 0xf0b879)
                    }
                }))
                .child(
                    text(move || {
                        if access.get() {
                            labels.granted
                        } else {
                            labels.grant
                        }
                    })
                    .text_color(MUTED)
                    .text_size(px(13.)),
                ),
        )
        .child(
            button()
                .test_id("preferences")
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(px(6.))
                .h(px(32.))
                .px(px(11.))
                .rounded_full()
                .bg(PAPER)
                .hover(|s| s.bg(HOVER))
                .on_press(|| post(8, 0))
                .child(glyph(OPTIONS, 16., BLUE))
                .child(text(labels.settings).text_size(px(13.)).text_color(TEXT)),
        )
}

fn capture(code: i32, title: &'static str, path: &'static str) -> impl IntoElement {
    let primary = code == 1;
    button()
        .test_id(title)
        .flex_1()
        .h(px(84.))
        .rounded(px(16.))
        .cursor_pointer()
        .items_center()
        .justify_center()
        .gap(px(7.))
        .bg(if primary { PRIMARY } else { PAPER })
        .hover(move |s| {
            s.bg(if primary {
                AdaptiveColor::rgb(0x34578f, 0x527bb8)
            } else {
                HOVER
            })
        })
        .active(|s| s.opacity(0.82))
        .focus_visible(|s| s.outline(px(2.)).outline_color(BLUE))
        .on_press(move || post(code, 0))
        .child(glyph(path, 26., if primary { WHITE } else { BLUE }))
        .child(
            text(title)
                .text_color(if primary { WHITE } else { TEXT })
                .text_size(px(15.))
                .font_weight(FontWeight::SEMIBOLD),
        )
}
fn secondary(code: i32, title: &'static str, path: &'static str) -> impl IntoElement {
    button()
        .test_id(title)
        .flex_1()
        .h(px(38.))
        .rounded(px(11.))
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(px(7.))
        .hover(|s| s.bg(HOVER))
        .focus_visible(|s| s.outline(px(2.)).outline_color(BLUE))
        .on_press(move || post(code, 0))
        .child(glyph(path, 18., MUTED))
        .child(text(title).text_size(px(14.)).text_color(TEXT))
}
fn shortcuts(labels: &'static Labels, hotkey: Signal<usize>) -> impl IntoElement {
    let mut options = view()
        .p(px(3.))
        .bg(BG)
        .rounded(px(11.))
        .flex_row()
        .gap(px(3.));
    for idx in [0usize, 1, 2, 4, 3] {
        let name = labels.keys()[idx];
        let selected = move || hotkey.get() == idx;
        options = options.child(
            button()
                .test_id(name)
                .w(px(69.))
                .h(px(29.))
                .rounded(px(8.))
                .selected(selected)
                .cursor_pointer()
                .justify_center()
                .items_center()
                .hover(|s| s.bg(HOVER))
                .focus_visible(|s| s.outline(px(2.)).outline_color(BLUE))
                .bg(move || {
                    if selected() {
                        PRIMARY
                    } else {
                        AdaptiveColor::TRANSPARENT
                    }
                })
                .on_press(move || {
                    hotkey.set(idx);
                    post(10, idx as i32);
                })
                .child(
                    text(name)
                        .text_color(move || if selected() { WHITE } else { TEXT })
                        .font_weight(FontWeight::MEDIUM)
                        .text_size(px(14.)),
                ),
        );
    }
    view()
        .h(px(65.))
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            text(labels.shortcut)
                .font_weight(FontWeight::SEMIBOLD)
                .text_size(px(15.))
                .text_color(TEXT),
        )
        .child(options)
}
fn sample(index: usize, value: Signal<i32>) -> impl IntoElement {
    canvas(move || {
        let ink = [
            BLUE,
            AdaptiveColor::rgb(0xbb6578, 0xf493a6),
            AdaptiveColor::rgb(0x359e84, 0x79dcc4),
        ][index];
        let painter =
            drawing(ink, [2.1, 1.8, 9.0][index]).global_alpha((100 - value.get()) as f32 / 100.0);
        match index {
            0 => painter.stroke_svg("M2 15 Q10 5 14 13 Q17 19 24 9 C28 5 28 13 35 10"),
            1 => painter.stroke_svg("M23 4 C11 0 4 13 13 20 C24 27 34 9 21 4 M15 10 L19 7 L18 17"),
            _ => painter.line_cap(LineCap::Butt).stroke_svg("M3 14 L33 10"),
        }
    })
    .w(px(38.))
    .h(px(24.))
}
fn percent_slider(name: &'static str, value: Signal<i32>, action: i32) -> impl IntoElement {
    let range = if action == 15 {
        "rounded-full bg-[#348d81] dark:bg-[#74dac2]"
    } else {
        "rounded-full bg-[#527ab5] dark:bg-[#92b4f0]"
    };
    slider().test_id(name).flex_1()
        .accessibility_label(name)
        .value(move || SliderValue::Single(value.get() as f64))
        .track_class("h-7 justify-center cursor-pointer")
        .indicator_class("h-1.5 rounded-full bg-[#e2e8f0] dark:bg-[#465369]")
        .range_class(range)
        .thumb_class("size-4 rounded-full border border-[#a9bada] bg-white shadow-sm hover:border-[#486caa] focus-visible:ring-2")
        .on_change(move |v: &SliderValue| {
            let n = v.start().round().clamp(0.,100.) as i32;
            value.set(n);
            post(action, n);
        })
}

fn percent_label(value: Signal<i32>) -> impl IntoElement {
    text(move || format!("{}%", value.get()))
        .w(px(50.))
        .text_right()
        .text_size(px(14.))
        .font_weight(FontWeight::MEDIUM)
        .text_color(MUTED)
}

fn opacity(index: usize, name: &'static str, value: Signal<i32>) -> impl IntoElement {
    view()
        .flex_row()
        .h(px(38.))
        .items_center()
        .gap(px(14.))
        .child(sample(index, value))
        .child(text(name).w(px(58.)).text_size(px(13.)).text_color(TEXT))
        .child(percent_slider(name, value, 11 + index as i32))
        .child(percent_label(value))
}

// Replay a fixed sample through the actual pencil filter so the preview
// tracks the exact smoothing strength, independently of ink transparency.
fn smoothing_sample(value: Signal<i32>) -> impl IntoElement {
    let samples: Vec<_> = (0..=50)
        .map(|i| {
            let x = i as f32 * 2.;
            let wobble = (x * 0.81).sin() * 2.8 + (x * 0.47).cos() * 1.3;
            (2. + x, 13. - (x * 0.108).sin() * 6.2 + wobble)
        })
        .collect();
    canvas(move || {
        let path = jieping_ink::smooth_path_with_smoothing(&samples, value.get() as u8);
        let mut stroke = drawing(AdaptiveColor::rgb(0x278277, 0x74dac2), 1.9)
            .begin_path()
            .move_to(path[0].0, path[0].1);
        for &(x, y) in path.iter().skip(1) {
            stroke = stroke.line_to(x, y);
        }
        stroke.stroke()
    })
    .w(px(110.))
    .h(px(26.))
}

fn smoothing(labels: &'static Labels, value: Signal<i32>) -> impl IntoElement {
    view()
        .h(px(68.))
        .pt(px(10.))
        .child(
            view()
                .flex_row()
                .items_center()
                .gap(px(12.))
                .child(
                    text(labels.smoothing)
                        .text_color(TEXT)
                        .text_size(px(15.))
                        .font_weight(FontWeight::SEMIBOLD),
                )
                .child(
                    text(labels.smoothing_help)
                        .text_color(MUTED)
                        .text_size(px(12.)),
                ),
        )
        .child(
            view()
                .flex_row()
                .h(px(34.))
                .items_center()
                .gap(px(14.))
                .child(smoothing_sample(value))
                .child(percent_slider(labels.smoothing, value, 15))
                .child(percent_label(value)),
        )
}

fn settings(labels: &'static Labels, prefs: Settings) -> impl IntoElement {
    view()
        .h(px(328.))
        .bg(PAPER)
        .rounded(px(17.))
        .px(px(22.))
        .child(shortcuts(labels, prefs.hotkey))
        .child(view().h(px(1.)).bg(RULE))
        .child(
            view()
                .h(px(46.))
                .flex_row()
                .items_center()
                .gap(px(12.))
                .child(
                    text(labels.transparency)
                        .text_color(TEXT)
                        .text_size(px(15.))
                        .font_weight(FontWeight::SEMIBOLD),
                )
                .child(view().flex_1())
                .child(
                    button()
                        .flex_row()
                        .h(px(28.))
                        .px(px(8.))
                        .rounded(px(8.))
                        .gap(px(5.))
                        .cursor_pointer()
                        .items_center()
                        .hover(|s| s.bg(HOVER))
                        .test_id("reset")
                        .on_press(|| post(14, 0))
                        .child(glyph(RESET, 14., BLUE))
                        .child(text(labels.reset).text_size(px(13.)).text_color(BLUE)),
                ),
        )
        .child(opacity(0, labels.tools[0], prefs.transparency[0]))
        .child(opacity(1, labels.tools[1], prefs.transparency[1]))
        .child(opacity(2, labels.tools[2], prefs.transparency[2]))
        .child(
            text(labels.explanation)
                .mt(px(4.))
                .text_color(MUTED)
                .text_size(px(12.)),
        )
        .child(view().mt(px(12.)).h(px(1.)).bg(RULE))
        .child(smoothing(labels, prefs.smoothing))
}
fn hints(labels: &'static Labels) -> impl IntoElement {
    let mut row = view()
        .flex_row()
        .h(px(36.))
        .items_center()
        .justify_between();
    for (key, description) in labels.hints {
        row = row.child(
            view()
                .flex_row()
                .items_center()
                .gap(px(5.))
                .child(
                    view()
                        .px(px(5.))
                        .h(px(22.))
                        .rounded(px(5.))
                        .bg(PAPER)
                        .justify_center()
                        .border_1()
                        .border_color(RULE)
                        .child(
                            text(key)
                                .text_size(px(12.))
                                .font_weight(FontWeight::MEDIUM)
                                .text_color(TEXT),
                        ),
                )
                .child(text(description).text_size(px(12.)).text_color(MUTED)),
        );
    }
    row
}

#[derive(Clone, PartialEq, Props)]
pub struct ConsoleProps {
    pub language: i32,
}

pub fn root(language: i32) -> nsh_core::element::Root {
    nsh_core::element::Root::new::<Console>(move || ConsoleProps { language })
        .capabilities(capabilities())
}

#[component]
pub fn Console(props: ConsoleProps) -> impl IntoElement {
    let labels = Labels::get(props.language);
    let prefs = Settings::connect();
    view()
        .flex_1()
        .bg(BG)
        .px(px(24.))
        .py(px(19.))
        .justify_between()
        .child(title_bar(labels, prefs.access))
        .child(
            view()
                .flex_row()
                .gap(px(11.))
                .child(capture(1, labels.region, SELECT))
                .child(capture(2, labels.screen, DISPLAY))
                .child(capture(3, labels.timer, TIMER)),
        )
        .child(
            view()
                .flex_row()
                .gap(px(11.))
                .child(secondary(4, labels.open, PHOTO))
                .child(secondary(5, labels.paste, CLIPBOARD))
                .child(secondary(6, labels.history, CLOCK)),
        )
        .child(settings(labels, prefs))
        .child(hints(labels))
}

#[cfg(test)]
mod tests {
    use super::*;
    use nsh_core::{Core, MountItem, host_channel::HostRequest};

    #[cfg(target_os = "macos")]
    type TextEngine = nsh_platform_macos::CoreTextEngine;
    #[cfg(not(target_os = "macos"))]
    type TextEngine = nsh_core::ApproxTextEngine;

    #[test]
    fn simplified() {
        verify(0, "截屏pro");
    }
    #[test]
    fn traditional() {
        verify(1, "截圖pro");
    }
    #[test]
    fn english() {
        verify(2, "RustScreenshot");
    }
    fn verify(language: i32, brand: &'static str) {
        let labels = Labels::get(language);
        let mut core = Core::new(TextEngine::default(), Size::new(px(680.), px(628.)));
        let access = nsh_core::access::Access {
            declared: capabilities(),
            ..Default::default()
        };
        core.set_access(access.into());
        core.mount_root(&root(language));
        let first = core.commit().expect("console must paint");
        let mut map = std::collections::BTreeMap::new();
        let mut visible = std::collections::BTreeSet::new();
        for item in &first.items {
            if let MountItem::ViewProps { id, props } = item
                && let Some(name) = props.test_id.as_deref()
            {
                map.insert(name, *id);
            }
            if let MountItem::Text { id, text, .. } = item {
                visible.insert(text.text.as_str());
                let m = core.measure(*id).expect("text must be visible");
                assert!(m.frame.size.height <= px(32.), "text wrapped {}", text.text);
                assert!(m.page.x >= px(0.) && m.page.y >= px(0.));
                assert!(
                    m.page.x + m.frame.size.width <= px(680.)
                        && m.page.y + m.frame.size.height <= px(628.)
                );
            }
        }
        assert_eq!(map.len(), 18);
        assert!(!visible.iter().any(|s| s.contains("2.0")));
        for title in [
            brand,
            labels.grant,
            labels.shortcut,
            labels.transparency,
            labels.smoothing,
            labels.smoothing_help,
            "50%",
            labels.reset,
            labels.explanation,
        ]
        .into_iter()
        .chain(labels.tools)
        .chain(labels.hints.into_iter().flat_map(|(a, b)| [a, b]))
        {
            assert!(visible.contains(title), "missing {title}");
        }
        for (name, expected) in [
            (labels.region, (1, 0)),
            (labels.screen, (2, 0)),
            (labels.timer, (3, 0)),
            (labels.open, (4, 0)),
            (labels.paste, (5, 0)),
            (labels.history, (6, 0)),
            ("access", (7, 0)),
            ("preferences", (8, 0)),
            ("reset", (14, 0)),
            (labels.keys()[1], (10, 1)),
            (labels.keys()[2], (10, 2)),
            (labels.keys()[3], (10, 3)),
            (labels.keys()[4], (10, 4)),
            (labels.keys()[0], (10, 0)),
        ] {
            let id = map[name];
            assert!(core.component_event(id, EventKind::Press, &EventPayload::None));
            core.run_component_tasks();
            let _ = core.commit();
            let mut queue = Vec::new();
            core.take_host_requests(&mut queue);
            assert!(
                matches!(queue.as_slice(),[HostRequest::Post { name, args }] if name == REQUEST && request(args) == Some(expected)),
                "{queue:?}"
            );
        }
        core.host_event(EVENT, &JsonValue::from([1, 7, 23, 89, 75, 1]));
        let updated = core.commit().unwrap();
        for title in [labels.granted, "7%", "23%", "89%", "75%"] {
            assert!(
                updated
                    .items
                    .iter()
                    .any(|item| matches!(item, MountItem::Text {text,..} if text.text == title)),
                "{title}"
            );
        }
    }
}
