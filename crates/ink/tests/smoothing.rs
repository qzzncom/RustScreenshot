use jieping_ink::smooth_path;
use std::f32::consts::TAU;
type Pt = (f32, f32);

fn distance(a: Pt, b: Pt) -> f32 {
    (a.0 - b.0).hypot(a.1 - b.1)
}

#[test]
fn reduces_tremor_at_different_pointer_speeds() {
    let rms =
        |path: &[Pt]| (path.iter().map(|p| p.1.powi(2)).sum::<f32>() / path.len() as f32).sqrt();
    for dx in [0.3, 1., 1.87, 3.2, 6., 12.] {
        let samples: Vec<_> = (0..=160)
            .map(|i| {
                let t = i as f32;
                let jitter =
                    0.85 * (t * 1.62).sin() + 0.75 * (t * 2.82).sin() + 0.47 * (t * 0.77).cos();
                (t * dx, jitter)
            })
            .collect();
        let smooth = smooth_path(&samples);
        let after = rms(&smooth);
        let before = rms(&samples);
        println!("dx={dx:.2} pt, RMS {before:.3} -> {after:.3} pt");
        assert!(after < before * 0.58);
    }
}

#[test]
fn deliberate_turn_does_not_get_cut_off() {
    let elbow = (50., 0.);
    for n in [1, 5, 50, 250] {
        let x = |i| 50. * i as f32 / n as f32;
        let samples: Vec<_> = (0..=n)
            .map(|i| (x(i), 0.))
            .chain((1..=n).map(|i| (50., x(i))))
            .collect();
        let path = smooth_path(&samples);
        let gap = path
            .iter()
            .map(|&p| distance(p, elbow))
            .fold(f32::INFINITY, f32::min);
        println!("90 degree turn, {n} samples per arm, nearest offset {gap:.3} pt");
        assert!(gap < 0.6);
    }
}

#[test]
fn small_closed_loops_keep_their_shape() {
    for r in [1.5, 2., 3., 5., 8.] {
        let samples: Vec<_> = (0..=64)
            .map(|i| {
                let a = TAU * i as f32 / 64.;
                (r * a.cos(), r * a.sin())
            })
            .collect();
        let path = smooth_path(&samples);
        let min = path
            .iter()
            .map(|&p| distance(p, (0., 0.)))
            .fold(f32::INFINITY, f32::min);
        let avg = path.iter().map(|&p| distance(p, (0., 0.))).sum::<f32>() / path.len() as f32;
        println!("r={r:.2} pt, minimum {min:.3} pt, average {avg:.3} pt");
        assert!(min >= r * 0.82 && avg >= r * 0.9);
    }
}

#[test]
fn follows_every_tip_including_duplicate_and_subpixel_events() {
    let path = [
        (0., 0.),
        (0., 0.),
        (0.02, 0.),
        (1., 0.),
        (2., 1.),
        (1.999, 1.),
        (6., 8.),
        (6., 8.),
        (0., 0.),
    ];
    assert!(smooth_path(&[]).is_empty());
    for count in 1..=path.len() {
        let current = &path[..count];
        let smoothed = smooth_path(current);
        assert_eq!(current.first(), smoothed.first());
        assert_eq!(current.last(), smoothed.last());
        assert!(smoothed.windows(2).all(|pair| pair[0] != pair[1]));
    }
    assert!(smooth_path(&[(1., 2.), (f32::INFINITY, 0.)]).is_empty());
}
