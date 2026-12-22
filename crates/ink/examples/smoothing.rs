//! Raster comparison of the same synthetic pen events, without drawing over a
//! captured screen. Save a baseline before updating the pen, and compare later.
//! cargo run -p jieping-ink --example smoothing -- target/qa/pencil-before.png
//! cargo run -p jieping-ink --example smoothing -- target/qa/pencil-before.png target/qa/pencil-smoothing.png
use jieping_ink::draw;
use tiny_skia::{Color, Pixmap, PixmapPaint, Transform};

const W: u32 = 680;
const H: u32 = 520;
type Pt = (f32, f32);

// Replayable small hand tremors, rather than random noise that might differ
// between builds. The first and last points of each stroke are exact.
fn tremor(i: usize) -> f32 {
    let t = i as f32;
    0.85 * (t * 1.62).sin() + 0.75 * (t * 2.82).sin() + 0.47 * (t * 0.77).cos()
}

fn panel() -> Pixmap {
    let mut tile = Pixmap::new(W, H).unwrap();
    tile.fill(Color::from_rgba8(253, 251, 247, 255));
    let mut pen = |points: &[Pt], ink| {
        draw(tile.data_mut(), W, H, 2., 1, points, ink, 2., 1., 0, false);
    };
    // A horizontal line. Pixel offsets vary while the overall direction holds.
    let mut line = Vec::new();
    for i in 0..=154 {
        let f = i as f32 / 154.;
        let dy = if i == 0 || i == 154 { 0. } else { tremor(i) };
        line.push((26. + 288. * f, 48. - f * 6. + dy));
    }
    pen(&line, 0x648faf);
    // Continuous cursive gesture with two loops and an upward flick.
    let mut path = vec![(25., 136.)];
    for &(b, c, d) in &[
        ((56., 136.), (96., 63.), (77., 76.)),
        ((60., 88.), (32., 162.), (78., 127.)),
        ((108., 100.), (98., 147.), (125., 119.)),
        ((147., 93.), (166., 94.), (152., 116.)),
        ((121., 154.), (122., 116.), (151., 102.)),
        ((170., 102.), (135., 146.), (179., 123.)),
        ((207., 104.), (232., 60.), (217., 74.)),
        ((196., 88.), (161., 168.), (238., 120.)),
        ((266., 103.), (283., 91.), (312., 99.)),
    ] {
        let (x, y) = *path.last().unwrap();
        let n = 28;
        for i in 1..=n {
            let t = i as f32 / n as f32;
            let f = 1. - t;
            let cubic = |a: f32, b: f32, c: f32, d: f32| {
                a * f * f * f + 3. * b * t * f * f + 3. * c * t * t * f + d * t * t * t
            };
            let delta = if i == n { 0. } else { 0.64 };
            path.push((
                cubic(x, b.0, c.0, d.0) + delta * tremor(path.len() + 3),
                cubic(y, b.1, c.1, d.1) + delta * tremor(path.len()),
            ));
        }
    }
    pen(&path, 0xb67583);
    // Sparse deliberate corners and a small loop.
    pen(&[(27., 199.), (49., 222.), (94., 167.)], 0x58988f);
    let mut looped = Vec::new();
    for i in 0..=170 {
        let t = i as f32 / 170.;
        let phase = t * std::f32::consts::TAU * 3.;
        let jitter = if i == 0 || i == 170 {
            0.
        } else {
            0.47 * tremor(i)
        };
        looped.push((
            126. + 185. * t - 24. * phase.cos(),
            199. + 19. * phase.sin() + jitter,
        ));
    }
    pen(&looped, 0x967fa9);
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
