//! Only the acquisition step depends on the OS. Return top-down straight RGBA.
use image::RgbaImage;

#[cfg(target_os = "windows")]
pub fn screen() -> Result<RgbaImage, String> {
    use std::ptr::null_mut;
    use windows_sys::Win32::{Graphics::Gdi::*, UI::WindowsAndMessaging::*};
    // The NSH host sets per-monitor DPI awareness. Negative origins are normal
    // when a second display sits to the left of the primary screen.
    unsafe {
        let x = GetSystemMetrics(SM_XVIRTUALSCREEN);
        let y = GetSystemMetrics(SM_YVIRTUALSCREEN);
        let w = GetSystemMetrics(SM_CXVIRTUALSCREEN);
        let h = GetSystemMetrics(SM_CYVIRTUALSCREEN);
        if w <= 0 || h <= 0 || i64::from(w) * i64::from(h) > 64_000_000 {
            return Err(format!("Invalid desktop size {w} × {h}"));
        }
        let mut buf = RgbaImage::new(w as u32, h as u32);
        let src = GetDC(null_mut());
        if src.is_null() {
            return Err("GetDC failed".into());
        }
        let dst = CreateCompatibleDC(src);
        let bitmap = CreateCompatibleBitmap(src, w, h);
        let success = if !dst.is_null() && !bitmap.is_null() {
            let previous = SelectObject(dst, bitmap);
            let copied = !previous.is_null()
                && BitBlt(dst, 0, 0, w, h, src, x, y, SRCCOPY | CAPTUREBLT) != 0;
            // GetDIBits requires a deselected bitmap.
            if !previous.is_null() {
                SelectObject(dst, previous);
            }
            let mut info = BITMAPINFO::default();
            info.bmiHeader.biSize = std::mem::size_of::<BITMAPINFOHEADER>() as u32;
            info.bmiHeader.biWidth = w;
            info.bmiHeader.biHeight = -h;
            info.bmiHeader.biPlanes = 1;
            info.bmiHeader.biBitCount = 32;
            info.bmiHeader.biCompression = BI_RGB;
            copied
                && GetDIBits(
                    dst,
                    bitmap,
                    0,
                    h as u32,
                    buf.as_mut_ptr().cast(),
                    &mut info,
                    DIB_RGB_COLORS,
                ) == h
        } else {
            false
        };
        if !bitmap.is_null() {
            DeleteObject(bitmap);
        }
        if !dst.is_null() {
            DeleteDC(dst);
        }
        ReleaseDC(null_mut(), src);
        if !success {
            return Err("Windows could not capture this desktop".into());
        }
        for pixel in buf.pixels_mut() {
            pixel.0.swap(0, 2);
            pixel.0[3] = 255;
        }
        Ok(buf)
    }
}

#[cfg(target_os = "linux")]
pub fn screen() -> Result<RgbaImage, String> {
    if std::env::var_os("WAYLAND_DISPLAY").is_some()
        || std::env::var("XDG_SESSION_TYPE").as_deref() == Ok("wayland")
    {
        // Never read the XWayland root as a fallback after a portal denial.
        let shot = futures_lite::future::block_on(
            ashpd::desktop::screenshot::Screenshot::request()
                .interactive(true)
                .modal(true)
                .send(),
        )
        .and_then(|req| req.response())
        .map_err(|e| format!("Wayland portal: {e}"))?;
        let path = shot
            .uri()
            .to_file_path()
            .map_err(|_| "Expected a local screenshot")?;
        return super::document::open(&path);
    }
    x11().map_err(|e| format!("X11: {e}"))
}

#[cfg(target_os = "linux")]
fn x11() -> Result<RgbaImage, Box<dyn std::error::Error>> {
    use x11rb::{
        connection::Connection,
        image::{Image, PixelLayout},
    };
    let (conn, n) = x11rb::connect(None)?;
    let screen = &conn.setup().roots[n];
    let (w, h) = (screen.width_in_pixels, screen.height_in_pixels);
    if w == 0 || h == 0 || u64::from(w) * u64::from(h) > 64_000_000 {
        return Err("Invalid X11 desktop size".into());
    }
    let (image, visual) = Image::get(&conn, screen.root, 0, 0, w, h)?;
    let layout = PixelLayout::from_visual_type(
        screen
            .allowed_depths
            .iter()
            .flat_map(|d| d.visuals.iter())
            .find(|v| v.visual_id == visual)
            .ok_or("Unsupported root visual")?
            .to_owned(),
    )?;
    Ok(RgbaImage::from_fn(w.into(), h.into(), |x, y| {
        let (r, g, b) = layout.decode(image.get_pixel(x as u16, y as u16));
        image::Rgba([(r >> 8) as u8, (g >> 8) as u8, (b >> 8) as u8, 255])
    }))
}

// The shipped Mac app uses the AppKit host with its native capture picker.
// This path permits running the shared NSH workspace on a developer Mac.
#[cfg(target_os = "macos")]
pub fn screen() -> Result<RgbaImage, String> {
    let bytes = std::process::Command::new("/usr/sbin/screencapture")
        .args(["-x", "-t", "png", "-"])
        .output()
        .map_err(|e| e.to_string())?;
    super::document::decode(&bytes.stdout)
}

#[cfg(all(target_os = "linux", test))]
#[test]
#[ignore = "requires isolated Xvfb"]
fn virtual_screen() {
    let shot = x11().unwrap();
    assert!(shot.width() > 0 && shot.height() > 0 && shot.pixels().all(|p| p.0[3] == 255));
}
