use jieping_ink::{draw, draw_with_smoothing, smooth_path, smooth_path_with_smoothing};
use std::f32::consts::TAU;

type Pt = (f32, f32);

fn samples() -> Vec<Pt> {
    (0..=154)
        .map(|i| {
            let t = i as f32;
            let jitter =
                0.85 * (t * 1.62).sin() + 0.75 * (t * 2.82).sin() + 0.47 * (t * 0.77).cos();
            let y = if i == 0 || i == 154 { 0. } else { jitter };
            (16. + t * 1.87, 24. + y)
        })
        .collect()
}

fn render(kind: i32, smoothing: Option<u8>) -> Vec<u8> {
    let mut out = vec![0; 320 * 64 * 4];
    let mut points = samples();
    if kind != 1 {
        points = vec![(24., 16.), (295., 48.)];
    }
    if let Some(level) = smoothing {
        draw_with_smoothing(
            &mut out, 320, 64, 1., kind, &points, 0x648faf, 2., 0.78, 28, false, level,
        );
    } else {
        draw(
            &mut out, 320, 64, 1., kind, &points, 0x648faf, 2., 0.78, 28, false,
        );
    }
    out
}

#[test]
fn midpoint_matches_default_and_only_the_pencil_changes() {
    let input = samples();
    assert_eq!(smooth_path_with_smoothing(&input, 50), smooth_path(&input));
    assert_eq!(
        smooth_path_with_smoothing(&input, 100),
        smooth_path_with_smoothing(&input, 255)
    );
    let classic = render(1, None);
    assert!(classic == render(1, Some(50)));
    assert!(classic != render(1, Some(0)));
    assert!(classic != render(1, Some(100)));
    assert!(render(1, Some(100)) == render(1, Some(255)));
    for kind in 2..=8 {
        let baseline = render(kind, None);
        for pct in [0, 50, 100] {
            assert!(baseline == render(kind, Some(pct)));
        }
    }
}

#[test]
fn off_means_raw_input_and_all_levels_preserve_endpoints() {
    let input = [
        (1., 3.),
        (1.01, 3.01),
        (1.01, 3.01),
        (1.012, 3.01),
        (1.3, 9.),
        (2., 8.),
        (2.02, 8.067),
    ];
    assert_eq!(smooth_path_with_smoothing(&input, 0), input);
    for level in 0..=100 {
        for n in 1..=input.len() {
            let path = smooth_path_with_smoothing(&input[..n], level);
            assert_eq!(path.first(), input.first());
            assert_eq!(path.last(), Some(&input[n - 1]));
        }
    }
}

#[test]
fn stronger_setting_filters_more_without_large_steps() {
    let input = samples();
    let mut previous = vec![];
    let mut rms = Vec::new();
    for level in 0..=100 {
        let path = smooth_path_with_smoothing(&input, level);
        // Measure every half-point in x, independent of path subdivision.
        let values: Vec<f32> = (36..600)
            .map(|i| {
                let x = i as f32 * 0.5;
                let idx = path.partition_point(|pt| pt.0 < x);
                let (a, b) = (path[idx - 1], path[idx]);
                a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0) - 24.
            })
            .collect();
        if !previous.is_empty() {
            let max = values
                .iter()
                .zip(previous.iter())
                .map(|(a, b): (&f32, &f32)| (a - b).abs())
                .fold(0., f32::max);
            assert!(max < 0.2, "level {level}, largest movement {max} pt");
        }
        rms.push((values.iter().map(|y| y * y).sum::<f32>() / values.len() as f32).sqrt());
        previous = values;
    }
    for level in (0..=100).step_by(10) {
        println!("{level}% rms {:.3} pt", rms[level]);
    }
    for i in 0..=90 {
        assert!(rms[i + 10] < rms[i]);
    }
    assert!(rms[50] < rms[0] * 0.55);
    assert!(rms[100] < rms[50] * 0.8);
}

#[test]
fn strong_smoothing_keeps_small_loops_open_and_checkmarks_sharp() {
    for radius in [1.5, 2., 3., 5., 8.] {
        let path: Vec<_> = (0..=64)
            .map(|i| {
                let angle = TAU * i as f32 / 64.;
                (radius * angle.cos(), radius * angle.sin())
            })
            .collect();
        for level in [25, 50, 75, 100] {
            let smooth = smooth_path_with_smoothing(&path, level);
            let minimum = smooth
                .iter()
                .map(|&(x, y)| x.hypot(y))
                .fold(f32::INFINITY, f32::min);
            assert!(
                minimum > 0.75 * radius,
                "level={level} radius={radius} minimum={minimum}"
            );
        }
    }
    let elbow = [(0., 24.), (35., 59.), (86., 8.)];
    let smooth = smooth_path_with_smoothing(&elbow, 100);
    assert!(smooth.iter().any(|&(x, y)| (x - 35.).hypot(y - 59.) < 0.6));
}

#[test]
fn maximum_cancels_teeth_and_slow_wobble_across_event_rates() {
    for (dx, amplitude) in [
        (2., 1.5),
        (4., 4.),
        (6., 4.),
        (8., 4.),
        (10., 4.),
        (12., 4.),
        (3., 0.),
    ] {
        let input: Vec<_> = (0..=100)
            .map(|i| {
                let x: f32 = dx * i as f32;
                let sign = if i % 2 == 0 { 1. } else { -1. };
                let y = if i == 0 || i == 100 {
                    0.
                } else if amplitude == 0. {
                    3.5 * (x * 0.17).sin() + 2. * (x * 0.31).cos() + 0.7 * sign
                } else {
                    amplitude * sign
                };
                (x, y)
            })
            .collect();
        let rms = |strength| {
            let path = smooth_path_with_smoothing(&input, strength);
            let values: Vec<_> = (0..1000)
                .map(|i| {
                    let x = dx * (0.05 + i as f32 * 0.1);
                    let j = path.partition_point(|p| p.0 < x);
                    let (a, b) = (path[j - 1], path[j]);
                    a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
                })
                .collect();
            (values.iter().map(|p| p * p).sum::<f32>() / values.len() as f32).sqrt()
        };
        let (normal, strong) = (rms(50), rms(100));
        println!("dx={dx} amp={amplitude}, RMS {normal:.3} -> {strong:.3}");
        assert!(strong < 0.44 * normal);
    }
}
