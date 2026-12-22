//! Run with cargo run --release -p jieping-editor --example latency.
//! Measures the editor only, excluding native capture, copying to CGImage and presentation.
use jieping_editor::{Editor, Tool};
use std::{hint::black_box, time::Instant};

fn main() {
    let (w, h) = (3840, 2160);
    let mut source = vec![255u8; w * h * 4];
    for (i, p) in source.as_chunks_mut::<4>().0.iter_mut().enumerate() {
        *p = [(i % 256) as u8, (i % 133) as u8, (i % 79) as u8, 255]
    }
    let mut e = Editor::new(source, w as u32, h as u32, 2.).unwrap();
    for i in 0..24 {
        e.begin(Tool::Number, (100. + 70. * i as f32, 130.), 0x9988ff, 2.);
        e.end();
    }
    black_box(e.render());
    for (tool, end, count) in [
        (Tool::Pen, (1680., 80.), 120),
        (Tool::Marker, (1680., 1.), 60),
        (Tool::Number, (270., 100.), 60),
        (Tool::Blur, (320., 72.), 30),
        (Tool::Mosaic, (320., 72.), 30),
        (Tool::Blur, (1680., 800.), 12),
    ] {
        let mut elapsed = Vec::new();
        e.begin(tool, (80., 210.), 0x70dbc1, 2.);
        for i in 1..=count {
            let t = i as f32 / count as f32;
            let start = Instant::now();
            e.drag((80. + end.0 * t, 210. + end.1 * t));
            black_box(e.render());
            elapsed.push(start.elapsed().as_secs_f64() * 1000.);
        }
        e.end();
        elapsed.sort_by(f64::total_cmp);
        println!(
            "{tool:?} {end:?} · {count} samples · p50 {:.2} ms · p95 {:.2} ms",
            elapsed[count / 2],
            elapsed[count * 95 / 100]
        );
    }
}
