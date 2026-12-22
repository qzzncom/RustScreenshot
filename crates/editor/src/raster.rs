use crate::{Layer, Opacity, Tool};

#[derive(Copy, Clone)]
pub(crate) struct Frame {
    pub w: usize,
    pub h: usize,
    pub scale: f32,
}

#[derive(Copy, Clone)]
pub(crate) struct Rect {
    pub l: usize,
    pub t: usize,
    pub r: usize,
    pub b: usize,
}

impl Rect {
    pub fn w(self) -> usize {
        self.r - self.l
    }
    pub fn h(self) -> usize {
        self.b - self.t
    }
}

impl Frame {
    pub fn clip(self, [x, y, w, h]: [f32; 4]) -> Option<Rect> {
        if w <= 0. || h <= 0. || ![x, y, w, h].iter().all(|v| v.is_finite()) {
            return None;
        }
        // Snap to the enclosing device pixels, even with a fractional scale.
        let s = self.scale;
        let l = (x * s).floor() as usize;
        let t = (y * s).floor() as usize;
        let r = (((x + w) * s).ceil() as usize).min(self.w);
        let b = (((y + h) * s).ceil() as usize).min(self.h);
        (l < r && t < b).then_some(Rect { l, t, r, b })
    }

    pub fn rows(self, pixels: &[u8], rect: Rect) -> impl Iterator<Item = &[u8]> {
        pixels[rect.t * self.w * 4..rect.b * self.w * 4]
            .chunks_exact(self.w * 4)
            .map(move |row| &row[rect.l * 4..rect.r * 4])
    }

    /// Base the choice on the captured screen, never on overlaid ink. A thin bright line
    /// across a dark editor should not switch a stroke back to dark ink.
    fn dark(self, source: &[u8], layer: &Layer) -> bool {
        let mut luma = 0u32;
        let mut count = 0;
        let step = self.scale * 3.;
        let (x, y) = layer.first();
        let (u, v) = layer.last();
        let samples = if layer.tool == Tool::Number { 1 } else { 7 };
        for n in 0..samples {
            let f = n as f32 / 6.;
            let (cx, cy) = if layer.path.len() > 2 {
                layer.path[(n * (layer.path.len() - 1)) / 6]
            } else {
                (x * (1. - f) + u * f, y * (1. - f) + v * f)
            };
            for dy in [-step, 0., step] {
                for dx in [-step, 0., step] {
                    let x = ((cx * self.scale + dx) as usize).min(self.w - 1);
                    let y = ((cy * self.scale + dy) as usize).min(self.h - 1);
                    let i = 4 * (y * self.w + x);
                    luma += source[i] as u32 * 54
                        + source[i + 1] as u32 * 183
                        + source[i + 2] as u32 * 19;
                    count += 256;
                }
            }
        }
        luma < 120 * count
    }

    pub fn draw(
        self,
        out: &mut [u8],
        source: &[u8],
        layer: &Layer,
        opacity: Opacity,
        smoothing: u8,
    ) {
        use Tool::*;
        if !layer.drawable() {
            return;
        }
        let alpha = match layer.tool {
            Number => opacity.numbers,
            Marker => opacity.marker,
            Fill | Mosaic | Blur => 1.,
            _ => opacity.lines,
        };
        if alpha <= 0. {
            return;
        }
        match layer.tool {
            Mosaic | Blur | Text => {
                let Some(rect) = self.clip(layer.bounds(self.scale, smoothing)) else {
                    return;
                };
                match layer.tool {
                    Mosaic => {
                        let block = ((5. + 3. * layer.size) * self.scale).round() as usize;
                        self.mosaic(out, rect, block.clamp(3, 512));
                    }
                    Blur => {
                        let radius = ((2. + layer.size * 1.5) * self.scale).round() as usize;
                        self.blur(out, rect, radius.clamp(2, 128));
                    }
                    _ => self.text(out, rect, layer, alpha, self.dark(source, layer)),
                }
            }
            _ => {
                jieping_ink::draw_with_smoothing(
                    out,
                    self.w as u32,
                    self.h as u32,
                    self.scale,
                    layer.tool as i32,
                    &layer.path,
                    layer.rgb,
                    layer.size,
                    alpha,
                    layer.number,
                    self.dark(source, layer),
                    smoothing,
                );
            }
        }
    }

    fn mosaic(self, out: &mut [u8], rect: Rect, block: usize) {
        for t in (rect.t..rect.b).step_by(block) {
            let b = (t + block).min(rect.b);
            for l in (rect.l..rect.r).step_by(block) {
                let r = (l + block).min(rect.r);
                let mut sum = [0u32; 3];
                for row in self.rows(out, Rect { l, r, t, b }) {
                    for px in row.as_chunks::<4>().0 {
                        for c in 0..3 {
                            sum[c] += px[c] as u32;
                        }
                    }
                }
                let n = ((b - t) * (r - l)) as u32;
                let [red, green, blue] = sum.map(|s| ((s + n / 2) / n) as u8);
                for y in t..b {
                    let row = &mut out[4 * (y * self.w + l)..4 * (y * self.w + r)];
                    for px in row.as_chunks_mut::<4>().0 {
                        px.copy_from_slice(&[red, green, blue, 255]);
                    }
                }
            }
        }
    }

    fn text(self, out: &mut [u8], rect: Rect, layer: &Layer, alpha: f32, dark: bool) {
        let Some(mask) = layer.text.as_ref() else {
            return;
        };
        let (x, y) = layer.first();
        let (x, y) = ((x * self.scale).round(), (y * self.scale).round());
        let inv = 1. / mask.zoom(layer.size);
        let [red, green, blue] = jieping_ink::ink_color(layer.rgb, dark);
        for j in rect.t.max(y as usize)..rect.b {
            let v = (j as f32 + 0.5 - y) * inv;
            if v >= mask.height as f32 {
                continue;
            }
            for i in rect.l.max(x as usize)..rect.r {
                let u = (i as f32 + 0.5 - x) * inv;
                if u >= mask.width as f32 {
                    continue;
                }
                let a = (mask.sample(u, v) * alpha).round() as u32;
                if a == 0 {
                    continue;
                }
                let index = (j * self.w + i) * 4;
                for (p, c) in out[index..index + 3].iter_mut().zip([red, green, blue]) {
                    *p = ((c as u32 * a + *p as u32 * (255 - a) + 127) / 255) as u8;
                }
            }
        }
    }

    /// Two horizontal + vertical passes of a rolling box blur, bounded to the selected area.
    /// No color samples cross the boundary, even for marks flush with the screen edge.
    fn blur(self, out: &mut [u8], rect: Rect, radius: usize) {
        let (w, h) = (rect.w(), rect.h());
        if radius < 7 || w * h < 96 * 1024 {
            self.blur_passes(out, rect, radius);
            return;
        }
        // Wide soft brushes need only the low spatial frequencies. Average each 4×4 block
        // first, smooth at quarter resolution, then interpolate at the original pixel centers.
        // This reduces scratch space and large-area drag latency on Retina displays.
        let (sw, sh) = (w.div_ceil(4), h.div_ceil(4));
        let mut reduced = vec![0u8; 4 * sw * sh];
        let mut sums = vec![[0u16; 4]; sw];
        for (y, row) in self.rows(out, rect).enumerate() {
            let (groups, edge) = row.as_chunks::<16>();
            for (sum, group) in sums.iter_mut().zip(groups) {
                for c in 0..4 {
                    sum[c] += group[c] as u16
                        + group[c + 4] as u16
                        + group[c + 8] as u16
                        + group[c + 12] as u16;
                }
            }
            for pixel in edge.as_chunks::<4>().0 {
                for c in 0..4 {
                    sums[sw - 1][c] += pixel[c] as u16;
                }
            }
            if y % 4 == 3 || y + 1 == h {
                let start = (y / 4) * sw * 4;
                let dst = &mut reduced[start..start + sw * 4];
                for (x, (pixel, sum)) in
                    dst.as_chunks_mut::<4>().0.iter_mut().zip(&sums).enumerate()
                {
                    let count = ((1 + y % 4) * (w - x * 4).min(4)) as u16;
                    *pixel = sum.map(|v| ((v + count / 2) / count) as u8);
                }
                sums.fill([0; 4]);
            }
        }
        let small = Frame {
            w: sw,
            h: sh,
            scale: self.scale / 4.,
        };
        small.blur_passes(
            &mut reduced,
            Rect {
                l: 0,
                t: 0,
                r: sw,
                b: sh,
            },
            (radius + 1) / 4,
        );
        let expand = |y: usize, line: &mut [u8]| {
            let row = &reduced[y * sw * 4..(y + 1) * sw * 4];
            line[..4].copy_from_slice(&row[..4]);
            line[4..8].copy_from_slice(&row[..4]);
            for (group, pair) in line[8..]
                .as_chunks_mut::<16>()
                .0
                .iter_mut()
                .zip(row.as_chunks::<4>().0.windows(2))
            {
                for c in 0..4 {
                    let (a, b) = (pair[0][c] as u16, pair[1][c] as u16);
                    for k in 0..4 {
                        let t = (k * 2 + 1) as u16;
                        group[4 * k + c] = ((a * (8 - t) + b * t + 4) / 8) as u8;
                    }
                }
            }
            for pixel in line[(sw - 1) * 16 + 8..].as_chunks_mut::<4>().0 {
                pixel.copy_from_slice(&row[sw * 4 - 4..]);
            }
        };
        let mut top = vec![0u8; sw * 16];
        expand(0, &mut top);
        let mut bottom = top.clone();
        for y in 0..h {
            if y % 4 == 2 {
                std::mem::swap(&mut top, &mut bottom);
                expand((y / 4 + 1).min(sh - 1), &mut bottom);
            }
            let start = ((rect.t + y) * self.w + rect.l) * 4;
            let t = (((y + 2) % 4) * 2 + 1) as u16;
            let dst = &mut out[start..start + 4 * w];
            for ((v, &a), &b) in dst.iter_mut().zip(&top).zip(&bottom) {
                *v = ((a as u16 * (8 - t) + b as u16 * t + 4) / 8) as u8;
            }
        }
    }

    fn blur_passes(self, out: &mut [u8], rect: Rect, radius: usize) {
        let (w, h) = (rect.w(), rect.h());
        let mut tmp = vec![0u8; 4 * w * h];
        for _ in 0..2 {
            for (row, dst) in self.rows(out, rect).zip(tmp.chunks_exact_mut(4 * w)) {
                let mut sum = [0i32; 3];
                for x in 0..w {
                    if x == 0 {
                        for p in row.as_chunks::<4>().0.iter().take(radius + 1) {
                            for c in 0..3 {
                                sum[c] += p[c] as i32
                            }
                        }
                    } else if x + radius < w {
                        for c in 0..3 {
                            sum[c] += row[(x + radius) * 4 + c] as i32
                        }
                    }
                    if x > radius {
                        for c in 0..3 {
                            sum[c] -= row[(x - radius - 1) * 4 + c] as i32
                        }
                    }
                    let count = ((x + radius + 1).min(w) - x.saturating_sub(radius)) as i32;
                    for c in 0..3 {
                        dst[4 * x + c] = ((sum[c] + count / 2) / count) as u8;
                    }
                }
            }
            let mut sum = vec![0i32; 4 * w];
            for y in 0..h {
                let first = if y == 0 { 0 } else { y + radius };
                for src in first..(y + radius + 1).min(h) {
                    for (s, v) in sum.iter_mut().zip(&tmp[src * w * 4..]) {
                        *s += *v as i32
                    }
                }
                if y > radius {
                    for (s, v) in sum.iter_mut().zip(&tmp[(y - radius - 1) * w * 4..]) {
                        *s -= *v as i32;
                    }
                }
                let start = ((y + rect.t) * self.w + rect.l) * 4;
                let count = ((y + radius + 1).min(h) - y.saturating_sub(radius)) as i32;
                for (v, s) in out[start..start + w * 4].iter_mut().zip(&sum) {
                    *v = ((s + count / 2) / count) as u8;
                }
                for a in out[start + 3..start + 4 * w].iter_mut().step_by(4) {
                    *a = 255;
                }
            }
        }
    }
}
