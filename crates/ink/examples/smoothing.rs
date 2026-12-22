//! Raster comparison of the same synthetic pen events, without drawing over a
//! captured screen. Save a baseline before updating the pen, and compare later.
//! cargo run -p jieping-ink --example smoothing -- target/qa/pencil-before.png
//! cargo run -p jieping-ink --example smoothing -- target/qa/pencil-before.png target/qa/pencil-smoothing.png
use jieping_ink::draw;
use tiny_skia::{Color, Pixmap, PixmapPaint, Transform};

const W: u32 = 680;
const H: u32 = 520;
mod common;

fn panel() -> Pixmap {
    let mut tile = Pixmap::new(W, H).unwrap();
    tile.fill(Color::from_rgba8(253, 251, 247, 255));
    common::pencil_samples(|points, ink| {
        draw(tile.data_mut(), W, H, 2., 1, points, ink, 2., 1., 0, false);
    });
    tile
}

// Compare the ink centroid at each x in the top row to its ideal y.
// Identical device pixels are measured even if path subdivision changes.
fn line_error(tile: &Pixmap) -> f32 {
    let columns = 52..628;
    let mut sum = 0.;
    for x in columns.clone() {
        let mut moment = 0.;
        let mut mass = 0.;
        for y in 64..124 {
            let coverage = (253. - tile.pixel(x, y).unwrap().red() as f32).max(0.);
            mass += coverage;
            moment += coverage * (y as f32 + 0.5) * 0.5;
        }
        assert!(mass > 0.);
        let ideal = 48. - 6. * ((x as f32 + 0.5) * 0.5 - 26.) / 288.;
        sum += (moment / mass - ideal).powi(2);
    }
    (sum / columns.len() as f32).sqrt()
}

fn main() {
    let mut args = std::env::args_os().skip(1);
    let baseline = args.next().expect("Baseline path required");
    let current = panel();
    let Some(dest) = args.next() else {
        current.save_png(baseline).expect("Save baseline");
        return;
    };
    let before = Pixmap::load_png(baseline).expect("Load baseline");
    assert_eq!(before.width(), W);
    assert_eq!(before.height(), H);
    let original = line_error(&before);
    let filtered = line_error(&current);
    println!(
        "Top line RMS, 576 columns at 2x: {original:.3} -> {filtered:.3} pt ({:.1}% less)",
        100. * (1. - filtered / original)
    );
    let mut canvas = Pixmap::new(2 * W + 80, H).unwrap();
    canvas.fill(Color::from_rgba8(253, 251, 247, 255));
    for (offset, image) in [(0, before), ((W + 80) as i32, current)] {
        canvas.draw_pixmap(
            offset,
            0,
            image.as_ref(),
            &PixmapPaint::default(),
            Transform::identity(),
            None,
        );
    }
    for y in [46., 112., 200.] {
        draw(
            canvas.data_mut(),
            2 * W + 80,
            H,
            2.,
            3,
            &[(342., y), (377., y - 2.)],
            0x8e9f77,
            1.5,
            0.8,
            0,
            false,
        );
    }
    canvas.save_png(dest).expect("Save comparison");
}
