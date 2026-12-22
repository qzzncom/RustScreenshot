//! Original single-line numerals, with open counters and a small forward slant.
//! Each glyph occupies roughly 60 by 100 design units around the origin.
use tiny_skia::{LineCap, LineJoin, PathBuilder, Point, Stroke};

pub(super) fn write(out: &mut PathBuilder, center: Point, radius: f32, number: u32, scale: f32) {
    let mut glyphs = PathBuilder::new();
    let label = number.to_string();
    let height = match label.len() {
        1 => radius * 1.11,
        2 => radius * 0.98,
        _ => radius * 0.67,
    };
    let spacing = height * 0.765;
    for (i, digit) in label.bytes().enumerate() {
        let center_x = center.x + (i as f32 - (label.len() - 1) as f32 * 0.5) * spacing;
        let center_y = center.y - radius * 0.013;
        let x = |v: f32| center_x + v * height * 0.01;
        let y = |v: f32| center_y + v * height * 0.01;
        for &(sx, sy, curves) in glyph(digit) {
            glyphs.move_to(x(sx), y(sy));
            for &[x1, y1, x2, y2, ex, ey] in curves {
                glyphs.cubic_to(x(x1), y(y1), x(x2), y(y2), x(ex), y(ey));
            }
        }
    }
    let stroke = Stroke {
        width: height * if label.len() == 3 { 0.125 } else { 0.111 },
        line_cap: LineCap::Round,
        line_join: LineJoin::Round,
        ..Stroke::default()
    };
    if let Some(path) = glyphs.finish().and_then(|p| p.stroke(&stroke, scale)) {
        out.push_path(&path);
    }
}

type PenDown = (f32, f32, &'static [[f32; 6]]);

fn glyph(digit: u8) -> &'static [PenDown] {
    match digit {
        b'0' => &[(
            6.,
            -50.,
            &[
                [-36., -50., -47., 50., -6., 50.],
                [33., 50., 45., -50., 6., -50.],
            ],
        )],
        b'1' => &[(
            -20.,
            -21.,
            &[
                [-9., -27., 3., -37., 15., -50.],
                [10., -18., 6., 22., 5., 50.],
            ],
        )],
        b'2' => &[(
            -30.,
            -22.,
            &[
                [-24., -54., 29., -62., 26., -30.],
                [24., -10., -13., 28., -28., 50.],
                [-11., 46., 11., 44., 31., 46.],
            ],
        )],
        b'3' => &[(
            -25.,
            -37.,
            &[
                [25., -66., 59., -39., -8., -4.],
                [55., -8., 20., 72., -31., 43.],
            ],
        )],
        b'4' => &[
            (
                7.,
                -50.,
                &[
                    [-3., -33., -23., -4., -34., 15.],
                    [-13., 14., 13., 10., 34., 8.],
                ],
            ),
            (20., -26., &[[18., -6., 15., 26., 12., 50.]]),
        ],
        b'5' => &[(
            30.,
            -50.,
            &[
                [12., -46., -5., -44., -21., -43.],
                [-22., -29., -24., -14., -25., 1.],
                [5., -20., 33., -7., 24., 24.],
                [17., 49., -5., 55., -29., 45.],
            ],
        )],
        b'6' => &[(
            24.,
            -50.,
            &[
                [-6., -38., -33., 0., -28., 31.],
                [-21., 68., 34., 45., 25., 12.],
                [20., -8., -6., -5., -26., 7.],
            ],
        )],
        b'7' => &[
            (
                -33.,
                -43.,
                &[
                    [-16., -48., 13., -51., 33., -49.],
                    [14., -18., -2., 19., -8., 50.],
                ],
            ),
            (-17., 1., &[[-4., -1., 6., -2., 23., -3.]]),
        ],
        b'8' => &[(
            5.,
            -50.,
            &[
                [-13., -50., -35., -31., -10., -12.],
                [8., 2., 29., 9., 26., 26.],
                [19., 57., -36., 58., -27., 23.],
                [-21., 0., 24., -13., 27., -35.],
                [28., -46., 16., -50., 5., -50.],
            ],
        )],
        b'9' => &[(
            26.,
            -30.,
            &[
                [22., -67., -44., -47., -27., -4.],
                [-18., 18., 18., -5., 28., -32.],
                [22., -4., 14., 27., -8., 50.],
            ],
        )],
        _ => &[],
    }
}
