//! Run with cargo run -p jieping-ink --example journal -- /tmp/journal.png
use jieping_ink::draw;

const W: u32 = 1440;
const H: u32 = 760;
const PALETTE: [u32; 12] = [
    0xb67583, 0x648faf, 0x58988f, 0x967fa9, 0xff91b2, 0x747da5, 0xbc866e, 0x8e9f77, 0x80c8f8,
    0xcc9bfa, 0x70dbc1, 0xb59c64,
];

fn main() {
    let name = std::env::args_os()
        .nth(1)
        .expect("Output PNG path required");
    let mut canvas = tiny_skia::Pixmap::new(W, H).unwrap();
    for (row, dark) in [false, true].into_iter().enumerate() {
        let bg: [u8; 4] = if dark {
            [20, 21, 24, 255]
        } else {
            [253, 251, 247, 255]
        };
        let row_len = (W * H * 2) as usize;
        for px in canvas.data_mut()[row * row_len..(row + 1) * row_len]
            .as_chunks_mut::<4>()
            .0
        {
            px.copy_from_slice(&bg);
        }
        let mut mark = |kind, pts: &[(f32, f32)], rgb, alpha, num| {
            let pts: Vec<_> = pts
                .iter()
                .map(|(x, y)| (*x, y + row as f32 * 190.))
                .collect();
            draw(
                canvas.data_mut(),
                W,
                H,
                2.,
                kind,
                &pts,
                rgb,
                2.,
                alpha,
                num,
                dark,
            );
        };
        for (index, num) in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 28, 999]
            .into_iter()
            .enumerate()
        {
            let x = 41. + 58. * index as f32;
            mark(7, &[(x, 40.)], PALETTE[index], 1., num);
        }
        mark(5, &[(24., 83.), (139., 131.)], 0xff91b2, 1., 0);
        mark(3, &[(161., 122.), (245., 92.)], 0x648faf, 1., 0);
        mark(4, &[(271., 85.), (387., 129.)], 0x58988f, 1., 0);
        mark(7, &[(431., 95.), (478., 128.)], 0x747da5, 1., 12);
        mark(
            1,
            &[
                (507., 119.),
                (553., 91.),
                (580., 103.),
                (612., 114.),
                (638., 116.),
                (682., 86.),
                (697., 103.),
            ],
            0xb67583,
            1.,
            0,
        );
        for i in 0..4 {
            let x = 25. + 121. * i as f32;
            mark(
                6,
                &[(x, 162.), (x + 90., 160.)],
                [0xffda79, 0x70dbc1, 0xff91b2, 0x99a8ff][i],
                0.50,
                0,
            );
        }
        mark(2, &[(507., 162.), (697., 158.)], 0x967fa9, 1., 0);
    }
    canvas.save_png(name).expect("Could not save preview");
}
