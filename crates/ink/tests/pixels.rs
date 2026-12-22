use jieping_ink::{draw, ink_color};

const EDGE: u32 = 128;
const N: usize = (EDGE * EDGE * 4) as usize;
const INK: u32 = 0x747da5;
const PATH: &[(f32, f32)] = &[(24., 29.), (35., 16.), (49., 48.)];

fn render(kind: i32, opacity: f32, dark: bool, path: &[(f32, f32)], number: u32) -> Vec<u8> {
    let mut pixels = vec![0; N];
    draw(
        &mut pixels,
        EDGE,
        EDGE,
        2.,
        kind,
        path,
        INK,
        2.,
        opacity,
        number,
        dark,
    );
    pixels
}

fn px(img: &[u8], x: usize, y: usize) -> &[u8] {
    let i = 4 * (EDGE as usize * y + x);
    &img[i..i + 4]
}

#[test]
fn drawings_are_visible_premultiplied_and_respect_alpha() {
    for dark in [false, true] {
        for kind in 1..=7 {
            let clear = render(kind, 0., dark, PATH, 42);
            assert!(clear.iter().all(|v| *v == 0), "kind={kind}");
            let image = render(kind, 0.5, dark, PATH, 42);
            let mut covered = 0;
            for p in image.as_chunks::<4>().0 {
                assert!(p[0] <= p[3] && p[1] <= p[3] && p[2] <= p[3]);
                assert!(p[3] <= 129, "kind={kind}, alpha={}", p[3]);
                if p[3] >= 126 {
                    covered += 1;
                }
            }
            assert!(covered > 30, "kind={kind}, covered={covered}");
        }
    }
}

#[test]
fn cover_rounds_out_to_device_pixels_even_when_all_ink_is_clear() {
    let image = render(8, 0., true, &[(8.45, 9.2), (3.1, 4.6)], 0);
    for y in 0..128 {
        for x in 0..128 {
            let expected = if (6..17).contains(&x) && (9..19).contains(&y) {
                [0x74, 0x7d, 0xa5, 255]
            } else {
                [0; 4]
            };
            assert_eq!(px(&image, x, y), expected, "at {x},{y}");
        }
    }
}

#[test]
fn highlighter_preserves_black_or_white_type() {
    for dark in [false, true] {
        let bg = if dark { 0 } else { 255 };
        let fg = 255 - bg;
        let mut pixels = [bg, bg, bg, 255].repeat(N / 4);
        let point = (32 * EDGE as usize + 32) * 4;
        pixels[point..point + 3].fill(fg);
        draw(
            &mut pixels,
            EDGE,
            EDGE,
            1.,
            6,
            &[(8., 32.), (58., 32.)],
            0xffda79,
            2.,
            0.5,
            0,
            dark,
        );
        assert_eq!(px(&pixels, 32, 32), [fg, fg, fg, 255]);
        assert_ne!(px(&pixels, 31, 32), [bg, bg, bg, 255]);
    }
}

#[test]
fn muted_ink_lifts_on_dark_screens() {
    let plain = ink_color(INK, false);
    assert_eq!(plain, [0x74, 0x7d, 0xa5]);
    let lifted = ink_color(INK, true);
    assert!(plain
        .iter()
        .zip(lifted)
        .all(|(before, after)| *before < after));
    assert_eq!(ink_color(0xffffff, true), [255; 3]);
    let mark = render(2, 1., true, PATH, 0);
    assert!(mark
        .as_chunks::<4>()
        .0
        .iter()
        .any(|p| p[..3] == lifted && p[3] == 255));
}

#[test]
fn handwritten_numbers_have_unique_centered_ink_and_open_rings() {
    let mut samples = Vec::new();
    for n in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 28, 100, 999] {
        let image = render(7, 1., false, &[(32., 32.)], n);
        let mut center = Vec::new();
        for y in 42..86 {
            for x in 43..85 {
                let alpha = px(&image, x, y)[3];
                center.push(alpha);
            }
        }
        let used = center.iter().filter(|&&a| a > 64).count();
        assert!((95..1050).contains(&used), "number={n} used={used}");
        assert!(!samples.contains(&center));
        samples.push(center);
        assert!(px(&image, 29, 64)[3] > 0 && px(&image, 99, 64)[3] > 0);
    }
}

#[test]
fn number_leader_starts_at_ring_and_ends_at_cursor() {
    let plain = render(7, 1., false, &[(22., 22.)], 5);
    let linked = render(7, 1., false, &[(22., 22.), (58., 22.)], 5);
    for y in 14..74 {
        for x in 14..74 {
            assert_eq!(px(&plain, x, y), px(&linked, x, y));
        }
    }
    assert!(px(&linked, 115, 44)[3] > 0);
    assert_eq!(px(&plain, 115, 44)[3], 0);
}

#[test]
fn offscreen_clipping_empty_input_and_duplicate_samples_are_safe() {
    for kind in 1..=8 {
        let image = render(kind, 1., false, &[(-30., -30.), (-19., -20.)], 1);
        assert!(image.iter().all(|v| *v == 0));
        let image = render(kind, 1., false, &[], 1);
        assert!(image.iter().all(|v| *v == 0));
        let image = render(kind, 1., false, &[(f32::NAN, 0.)], 1);
        assert!(image.iter().all(|v| *v == 0));
    }
    let dot = render(1, 1., false, &[(5., 5.); 12], 1);
    assert!(px(&dot, 10, 10)[3] > 0);
    let clipped = render(1, 1., false, &[(-10., 5.), (100., 6.)], 1);
    assert!(clipped.iter().any(|v| *v != 0));
    let mut short = [0u8; 16];
    draw(&mut short, EDGE, EDGE, 1., 3, PATH, INK, 2., 1., 0, false);
    assert_eq!(short, [0u8; 16]);
}

#[test]
fn arrow_hit_testing_follows_the_visible_curve() {
    let first = (4., 28.);
    let last = (60., 28.);
    let arrow = render(3, 1., false, &[first, last], 0);
    assert_eq!(jieping_ink::arrow_body(first, last, 0.), first);
    assert_eq!(jieping_ink::arrow_body(first, last, 1.), last);
    assert_eq!(jieping_ink::arrow_body(first, first, 0.5), first);
    for i in 1..10 {
        let (x, y) = jieping_ink::arrow_body(first, last, i as f32 * 0.1);
        assert!(y > 28.);
        assert!(px(&arrow, (x * 2.) as usize, (y * 2.) as usize)[3] > 0);
    }
}

#[test]
fn matte_black_marker_stays_visible_on_charcoal() {
    let mut pixels = [20u8, 21, 24, 255].repeat(N / 4);
    draw(
        &mut pixels,
        EDGE,
        EDGE,
        1.,
        6,
        &[(8., 32.), (58., 32.)],
        0,
        2.,
        0.5,
        0,
        true,
    );
    assert!(px(&pixels, 32, 32)[0] > 90);
}
