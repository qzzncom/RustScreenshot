//! The application keeps a single NSH engine for as long as it needs its
//! console. AppKit owns the window. No view or callback captures Swift state.

use super::{
    console::{EVENT, REQUEST, request, root},
    strings::Labels,
};
use nsh_core::JsonValue;
use nsh_platform_macos::{
    App, AppOptions, AppView,
    objc2::{MainThreadMarker, rc::Retained},
};
use std::{cell::RefCell, ffi::c_void, ptr::null_mut, rc::Rc};

const APP_ID: &str = "local.JiePingPro.Next";
type Action = extern "C" fn(i32, i32);

thread_local! {
    static CONSOLE: RefCell<Option<Rc<AppView>>> = const { RefCell::new(None) };
}

fn start(main: MainThreadMarker, action: Action, language: i32) -> Rc<AppView> {
    let view = AppView::new(
        main,
        AppOptions {
            app_id: APP_ID.into(),
            title: Labels::get(language).brand.into(),
            size: (680, 628),
            ..Default::default()
        },
    );
    view.host().handle(REQUEST, move |call| {
        if let Some((key, value)) = request(call.data()) {
            action(key, value);
        }
    });
    view.load(App::Rust(root(language).app_id(APP_ID)));
    view
}

#[unsafe(no_mangle)]
extern "C" fn jp_shell_open(
    action: Option<Action>,
    hotkey: i32,
    lines: i32,
    numbers: i32,
    marker: i32,
    smoothing: i32,
    authorized: i32,
    language: i32,
) -> *mut c_void {
    let (Some(main), Some(action)) = (MainThreadMarker::new(), action) else {
        return null_mut();
    };
    let ptr = CONSOLE.with_borrow_mut(|slot| {
        let engine = slot.get_or_insert_with(|| start(main, action, language));
        Retained::as_ptr(&engine.view()).cast_mut().cast()
    });
    jp_shell_update(hotkey, lines, numbers, marker, smoothing, authorized);
    ptr
}

#[unsafe(no_mangle)]
extern "C" fn jp_shell_update(
    hotkey: i32,
    lines: i32,
    numbers: i32,
    marker: i32,
    smoothing: i32,
    authorized: i32,
) {
    CONSOLE.with_borrow(|slot| {
        if let Some(view) = slot {
            // The host inbox buffers events sent before the first layout.
            let _ = view.host().send(
                EVENT,
                JsonValue::from([hotkey, lines, numbers, marker, smoothing, authorized]),
            );
        }
    });
}

#[unsafe(no_mangle)]
extern "C" fn jp_shell_close() {
    if let Some(view) = CONSOLE.take() {
        view.stop();
    }
}
