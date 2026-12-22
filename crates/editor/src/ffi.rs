//! ABI matching mac/Editor.h.
//!
//! Safety contract: each editor is owned by exactly one UI thread, created by jp_new,
//! and released once by jp_free. Buffers are contiguous, sized as declared, and live
//! for the call. The jp_render borrow ends at the next call on the same editor.
#![deny(unsafe_op_in_unsafe_fn)]
use crate::{rgba_len, Editor, Label, Opacity, Tool};
use std::{
    ffi::{c_char, CStr},
    path::Path,
    ptr,
};

unsafe fn pixels<'a>(p: *const u8, w: u32, h: u32) -> Option<&'a [u8]> {
    let len = rgba_len(w, h)?;
    if p.is_null() {
        return None;
    }
    // SAFETY: caller provides a readable packed RGBA frame.
    Some(unsafe { std::slice::from_raw_parts(p, len) })
}

#[no_mangle]
pub unsafe extern "C" fn jp_new(ptr: *const u8, w: u32, h: u32, scale: f32) -> *mut Editor {
    let Some(src) = (unsafe { pixels(ptr, w, h) }) else {
        return ptr::null_mut();
    };
    Editor::new(src.to_vec(), w, h, scale).map_or(ptr::null_mut(), |e| Box::into_raw(Box::new(e)))
}

#[no_mangle]
pub unsafe extern "C" fn jp_free(editor: *mut Editor) {
    if !editor.is_null() {
        // SAFETY: exactly one release of a pointer previously returned by jp_new.
        drop(unsafe { Box::from_raw(editor) });
    }
}

// Keep null handling and pointer conversion in one place.
macro_rules! export {
    ($name:ident($e:ident $(,$p:ident:$ty:ty)* $(,)?) -> $ret:ty, $fallback:expr, $val:expr) => {
        #[no_mangle]
        pub unsafe extern "C" fn $name(raw: *mut Editor, $($p:$ty),*) -> $ret {
            // SAFETY: the caller holds the editor exclusively for this call.
            let Some($e) = (unsafe { raw.as_mut() }) else { return $fallback };
            $val
        }
    };
    ($name:ident($e:ident $(,$p:ident:$ty:ty)* $(,)?), $val:expr) => {
        export!($name($e $(, $p:$ty)*) -> (), (), $val);
    }
}

export!(jp_render(e) -> *const u8, ptr::null(), e.render().as_ptr());
export!(
    jp_begin(e, kind: i32, x: f32, y: f32, color: u32, size: f32),
    {
        if let Ok(tool) = Tool::try_from(kind) {
            e.begin(tool, (x, y), color, size)
        }
    }
);
export!(jp_drag(e, x: f32, y: f32), e.drag((x, y)));
export!(jp_end(e), e.end());
export!(jp_cancel(e), e.cancel());
export!(
    jp_text(e, x: f32, y: f32, ptr: *const u8, w: u32, h: u32, color: u32, size: f32),
    {
        if let Some(src) = unsafe { pixels(ptr, w, h) } {
            e.text((x, y), src, w, h, color, size)
        }
    }
);
export!(
    jp_label(
        e,
        x: f32,
        y: f32,
        ptr: *const u8,
        w: u32,
        h: u32,
        color: u32,
        size: f32,
        utf8: *const c_char,
        replace_selected: bool,
    ) -> bool,
    false,
    {
        if utf8.is_null() {
            return false;
        }
        let Some(rgba) = (unsafe { pixels(ptr, w, h) }) else {
            return false;
        };
        // SAFETY: caller provides an immutable NUL-terminated UTF-8 label.
        let Ok(text) = unsafe { CStr::from_ptr(utf8) }.to_str() else {
            return false;
        };
        e.label(
            (x, y),
            Label {
                rgba,
                width: w,
                height: h,
                text: Some(text),
            },
            color,
            size,
            replace_selected,
        )
    }
);
export!(jp_label_text(e) -> *const c_char, ptr::null(), e.label_text().map_or(ptr::null(), CStr::as_ptr));
export!(jp_set_number(e, number: u32), e.set_number(number));
export!(jp_number(e) -> u32, 0, e.number());
export!(jp_next_number(e) -> i32, 1, e.next_number() as i32);
export!(
    jp_start_number(e, number: i32),
    e.start_number(number as u32)
);
export!(
    jp_number_at(e, x: f32, y: f32) -> i32,
    -1,
    e.number_at((x, y)).map_or(-1, |i| i as i32)
);
export!(
    jp_opacity(e, lines: f32, numbers: f32, marker: f32),
    e.set_opacity(Opacity {
        lines,
        numbers,
        marker
    })
);
export!(jp_smoothing(e, percent: i32), e.set_smoothing(percent));
export!(jp_selection(e, bounds: *mut f32) -> i32, 0, {
    let Some((kind, rect, _, _)) = e.selection() else {
        return 0;
    };
    if !bounds.is_null() {
        // SAFETY: caller supplies four writable floats, or a null pointer.
        unsafe {
            ptr::copy_nonoverlapping(rect.as_ptr(), bounds, 4);
        }
    }
    kind as i32
});
export!(jp_count(e) -> i32, 0, e.count() as i32);
export!(
    jp_kind(e, i: i32) -> i32,
    0,
    e.kind(i as usize).map_or(0, |t| t as i32)
);
export!(jp_index(e) -> i32, -1, e.index().map_or(-1, |i| i as i32));
export!(jp_select(e, i: i32), e.select(Some(i as usize)));
export!(jp_reorder(e, i: i32), e.reorder(i as usize));
export!(jp_move(e, dx: f32, dy: f32), e.translate((dx, dy)));
export!(jp_deselect(e), e.select(None));
export!(jp_selected_color(e) -> u32, 0, e.selection().map_or(0, |s| s.2));
export!(jp_selected_size(e) -> f32, 0., e.selection().map_or(0., |s| s.3));
export!(jp_color(e, rgb: u32), e.set_color(rgb));
export!(jp_size(e, size: f32), e.set_size(size));
export!(jp_delete(e), e.delete());
export!(jp_clear(e), e.clear());
export!(jp_undo(e) -> bool, false, e.undo());
export!(jp_redo(e) -> bool, false, e.redo());
export!(jp_can_undo(e) -> bool, false, e.can_undo());
export!(jp_can_redo(e) -> bool, false, e.can_redo());
export!(
    jp_png(e, path: *const c_char, x: f32, y: f32, w: f32, h: f32) -> bool,
    false,
    {
        if path.is_null() {
            return false;
        }
        // SAFETY: caller provides an immutable NUL-terminated UTF-8 path.
        let Ok(path) = unsafe { CStr::from_ptr(path) }.to_str() else {
            return false;
        };
        e.save_png(Path::new(path), [x, y, w, h]).is_ok()
    }
);
