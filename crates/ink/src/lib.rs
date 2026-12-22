//! Portable journal ink. All geometry lives in logical points and is rasterized
//! at the destination scale. The screenshot can be used as the destination
//! directly. No temporary image or font installation is required.
#![forbid(unsafe_code)]

mod digits;
mod pencil;
mod strokes;

pub use pencil::{smooth_path, smooth_path_with_smoothing};
pub use strokes::arrow_body;
use strokes::{arrow, ellipse, freehand, highlight, line, rectangle};
use tiny_skia::{BlendMode, FillRule, Paint, PathBuilder, PixmapMut, Point, Rect, Transform};

/// Width of a highlighter swath, in logical points.
pub fn marker_width(size: f32) -> f32 {
    4.0 + 2.0 * size.clamp(0.5, 128.0)
}

/// Radius to the center of the numbered ring, in logical points.
pub fn number_radius(size: f32) -> f32 {
    12.5 + 2.5 * size.clamp(0.5, 128.0)
}

/// Raise the lightness of muted inks on dark surfaces without washing out
/// pastels. Preserve the channel ratios of the distance to white.
pub fn ink_color(rgb: u32, dark: bool) -> [u8; 3] {
    let [_, r, g, b] = rgb.to_be_bytes();
    let lum = (54.0 * r as f32 + 183.0 * g as f32 + 19.0 * b as f32) / 256.0;
    if !dark || lum >= 200.0 {
        return [r, g, b];
    }
    let amount = (0.2 + (164.0 - lum) * 0.005).clamp(0.0, 0.72);
    [r, g, b].map(|v| (v as f32 + (255 - v) as f32 * amount).round() as u8)
}

/// Paint one mark into packed, premultiplied RGBA, top-left origin.
/// The color is 0xRRGGBB. Opacity ranges from 0 (invisible) to 1 (opaque).
///
/// 1 pen, 2 line, 3 arrow, 4 rectangle, 5 oval, 6 highlighter, 7 handwritten
/// step, 8 solid cover. The first point is the number center, an optional last
/// point the end of its leader. Shapes use the two end points. A solid cover
/// ignores opacity and rounds outward to full device pixels for privacy.
#[allow(clippy::too_many_arguments)]
pub fn draw(
    pixels: &mut [u8],
    width: u32,
    height: u32,
    scale: f32,
    kind: i32,
    points: &[(f32, f32)],
    color: u32,
    size: f32,
    opacity: f32,
    number: u32,
    dark: bool,
) {
    draw_with_smoothing(
        pixels, width, height, scale, kind, points, color, size, opacity, number, dark, 50,
    );
}

/// As [draw], with a pencil smoothing percentage. Zero preserves raw samples,
/// 50 is the default, and 100 is strongest. Other tools are unaffected.
#[allow(clippy::too_many_arguments)]
pub fn draw_with_smoothing(
    pixels: &mut [u8],
    width: u32,
    height: u32,
    scale: f32,
    kind: i32,
    points: &[(f32, f32)],
    color: u32,
    size: f32,
    opacity: f32,
    number: u32,
    dark: bool,
    smoothing: u8,
) {
    if !(1..=8).contains(&kind)
        || !(0.0..=256.0).contains(&scale)
        || scale == 0.0
        || !size.is_finite()
        || points.is_empty()
        || points.iter().any(|(x, y)| !x.is_finite() || !y.is_finite())
        || (kind != 8 && (!opacity.is_finite() || opacity <= 0.0))
    {
        return;
    }
    let Some(mut target) = PixmapMut::from_bytes(pixels, width, height) else {
        return;
    };
    let (x, y) = points[0];
    let (u, v) = points[points.len() - 1];
    let a = Point::from_xy(x, y);
    let b = Point::from_xy(u, v);
    let size = size.clamp(0.5, 128.0);
    let mut paint = Paint::default();
    let [red, green, blue] = ink_color(color, dark && kind != 8);
    if kind == 8 {
        if let Some(rect) = Rect::from_ltrb(
            (x.min(u) * scale).floor(),
            (y.min(v) * scale).floor(),
            (x.max(u) * scale).ceil(),
            (y.max(v) * scale).ceil(),
        ) {
            paint.anti_alias = false;
            paint.set_color_rgba8(red, green, blue, 255);
            target.fill_rect(rect, &paint, Transform::identity(), None);
        }
        return;
    }
    let mut outline = PathBuilder::new();
    match kind {
        1 => freehand(&mut outline, points, size, smoothing),
        2 => line(&mut outline, a, b, size),
        3 => arrow(&mut outline, a, b, size),
        4 => rectangle(&mut outline, a, b, size),
        5 => ellipse(
            &mut outline,
            (a + b) * Point::from_xy(0.5, 0.5),
            (u - x).abs() / 2.,
            (v - y).abs() / 2.,
            size,
        ),
        6 => {
            paint.blend_mode = if dark {
                BlendMode::Screen
            } else {
                BlendMode::Multiply
            };
            highlight(&mut outline, a, b, marker_width(size));
        }
        7 => {
            let radius = number_radius(size);
            let pen = 0.106 * radius;
            let mut d = b - a;
            if d.length() > radius + 2.0 {
                d.set_length(radius);
                line(&mut outline, a + d, b, pen * 0.85);
            }
            ellipse(&mut outline, a, radius, radius * 0.95, pen);
            digits::write(&mut outline, a, radius, number.min(999), scale);
        }
        _ => return,
    }
    paint.set_color_rgba8(red, green, blue, (opacity.min(1.) * 255.).round() as u8);
    if let Some(path) = outline.finish() {
        // One non-zero winding fill keeps line crossings, arrowheads and the
        // loop of a number from accidentally compounding the user's opacity.
        target.fill_path(
            &path,
            &paint,
            FillRule::Winding,
            Transform::from_scale(scale, scale),
            None,
        );
    }
}
