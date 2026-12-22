//! cargo run -p jieping-ink --example smoothing_levels -- target/qa/smoothing-levels.png
//! All three rows replay the same simulated pointer events. Append "stress"
//! for the zigzag and drift samples. Use "before" to save the current 100%
//! row as a baseline prior to changes. Pass "compare BASELINE.png" later to
//! render old and new 100% rows, in that order.
mod common;
use jieping_ink::draw_with_smoothing;
use tiny_skia::{Color, Pixmap, PixmapPaint, Transform};

const W: u32 = 1920;
const H: u32 = 240;

fn row(level: u8, stress: bool) -> Pixmap {
    let mut tile = Pixmap::new(W, H).unwrap();
    tile.fill(Color::from_rgba8(253, 251, 247, 255));
    draw_with_smoothing(
        tile.data_mut(),
        W,
        H,
        2.,
        7,
        &[(45., 60.)],
        0x596476,
        4.,
        1.,
        level as u32,
        false,
        level,
    );
    let mut i = 0;
    common::pencil_samples(|points, ink| {
        let (x0, y0, f) = [
            (79., 15., 1.),
            (502., -32., 0.87),
            (402., -115., 0.9),
            (745., -59., 0.60),
        ][i];
        i += 1;
        let translated: Vec<_> = points
            .iter()
            .map(|&(x, y)| (x0 + x * f, y0 + y * f))
            .collect();
        if stress && i == 1 {
            for (dy, n, ink) in [
                (-24., 144, 0x648faf),
                (0., 36, 0x747da5),
                (24., 96, 0x967fa9),
            ] {
                let path: Vec<_> = (0..=n)
                    .map(|j| {
                        let x = 288. * j as f32 / n as f32;
                        let sign = if j % 2 == 0 { 1. } else { -1. };
                        let y = if j == 0 || j == n {
                            0.
                        } else {
                            match n {
                                144 => 1.5 * sign,
                                36 => 4. * sign + 1.5 * (x * 0.16).sin(),
                                _ => 3.5 * (x * 0.17).sin() + 2. * (x * 0.31).cos() + 0.7 * sign,
                            }
                        };
                        (105. + x, 60. + dy + y)
                    })
                    .collect();
                draw_with_smoothing(
                    tile.data_mut(),
                    W,
                    H,
                    2.,
                    1,
                    &path,
                    ink,
                    2.,
                    1.,
                    0,
                    false,
                    level,
                );
            }
            return;
        }
        draw_with_smoothing(
            tile.data_mut(),
            W,
            H,
            2.,
            1,
            &translated,
            ink,
            2.,
            1.,
            0,
            false,
            level,
        );
    });
    tile
}

fn rms(tile: &Pixmap, y0: u32, slope: f32) -> f32 {
    let mut sum = 0.;
    for x in 210..786 {
        let mut mass = 0.;
        let mut moment = 0.;
        for y in y0 - 21..y0 + 21 {
            let coverage = (253. - tile.pixel(x, y).unwrap().red() as f32).max(0.);
            mass += coverage;
            moment += coverage * (y as f32 + 0.5) * 0.5;
        }
        assert!(mass > 0.);
        let ideal = y0 as f32 * 0.5 - slope * ((x as f32 + 0.5) * 0.5 - 105.) / 288.;
        sum += (moment / mass - ideal).powi(2);
    }
    (sum / 576f32).sqrt()
}

fn main() {
    let target = std::env::args_os()
        .nth(1)
        .expect("Output PNG path required");
    let mode = std::env::args().nth(2).unwrap_or_default();
    let stress = !mode.is_empty();
    let comparison = mode == "compare";
    let mut canvas = Pixmap::new(W, if comparison { H * 2 + 1 } else { H * 3 + 2 }).unwrap();
    canvas.fill(Color::from_rgba8(229, 226, 221, 255));
    for (i, level) in [0, 50, 100].into_iter().enumerate() {
        if comparison && i == 2 {
            break;
        }
        let tile = if comparison && i == 0 {
            Pixmap::load_png(std::env::args().nth(3).unwrap()).unwrap()
        } else {
            row(if comparison { 100 } else { level }, stress)
        };
        if mode == "before" && i == 2 {
            tile.save_png(target).unwrap();
            return;
        }
        if stress {
            println!(
                "Row {i}: dense {:.3}, sparse {:.3}, low frequency {:.3} pt RMS",
                rms(&tile, 72, 0.),
                rms(&tile, 120, 0.),
                rms(&tile, 168, 0.)
            );
        } else {
            println!("Smoothing {level}%, line RMS {:.3} pt", rms(&tile, 126, 6.));
        }
        canvas.draw_pixmap(
            0,
            i as i32 * (H as i32 + 1),
            tile.as_ref(),
            &PixmapPaint::default(),
            Transform::identity(),
            None,
        );
    }
    canvas.save_png(target).expect("Save comparison");
}
