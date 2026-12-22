type Pt = (f32, f32);

// Replayable small hand tremors, rather than random noise that might differ
// between builds. The first and last points of each stroke are exact.
fn tremor(i: usize) -> f32 {
    let t = i as f32;
    0.85 * (t * 1.62).sin() + 0.75 * (t * 2.82).sin() + 0.47 * (t * 0.77).cos()
}

pub(super) fn pencil_samples(mut pen: impl FnMut(&[Pt], u32)) {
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
}
