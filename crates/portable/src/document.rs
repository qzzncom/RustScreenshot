//! Keep the editable scene at native resolution. Crop by moving the viewport,
//! never by flattening layers. Decorations are added to the preview only.
use image::{ImageReader, RgbaImage};
use jieping_editor::{Editor, Pt, Tool};
use std::{io::Cursor, path::Path};
pub fn open(path: &Path) -> Result<RgbaImage, String> {
    read(ImageReader::open(path).map_err(|e| e.to_string())?)
}
pub fn decode(bytes: &[u8]) -> Result<RgbaImage, String> {
    read(ImageReader::new(Cursor::new(bytes)))
}
fn read<R: std::io::BufRead + std::io::Seek>(reader: ImageReader<R>) -> Result<RgbaImage, String> {
    let reader = reader.with_guessed_format().map_err(|e| e.to_string())?;
    let decoder = reader.into_decoder().map_err(|e| e.to_string())?;
    let (w, h) = image::ImageDecoder::dimensions(&decoder);
    if w == 0 || h == 0 || u64::from(w) * u64::from(h) > 64_000_000 {
        return Err("Image exceeds 64 megapixels".into());
    }
    image::DynamicImage::from_decoder(decoder)
        .map(|im| im.into_rgba8())
        .map_err(|e| e.to_string())
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Mode {
    Crop,
    Ink(Tool),
}
pub struct Document {
    pub editor: Editor,
    full: [f32; 4],
    pub bounds: [f32; 4],
    start: Option<Pt>,
    end: Pt,
}
impl Document {
    pub fn new(image: RgbaImage) -> Option<Self> {
        let (w, h) = image.dimensions();
        let full = [0., 0., w as f32, h as f32];
        Some(Self {
            editor: Editor::new(image.into_raw(), w, h, 1.)?,
            full,
            bounds: full,
            start: None,
            end: (0., 0.),
        })
    }
    pub fn reset_crop(&mut self) {
        self.cancel();
        self.bounds = self.full;
    }
    pub fn point(&self, p: Pt, view: Pt, clamp: bool) -> Option<Pt> {
        let [x, y, w, h] = self.bounds;
        let scale = (view.0 / w).min(view.1 / h);
        if scale <= 0. {
            return None;
        }
        let dx = (p.0 - (view.0 - w * scale) * 0.5) / scale;
        let dy = (p.1 - (view.1 - h * scale) * 0.5) / scale;
        if !clamp && (dx < 0. || dy < 0. || dx > w || dy > h) {
            return None;
        }
        Some((x + dx.clamp(0., w), y + dy.clamp(0., h)))
    }
    pub fn begin(&mut self, p: Pt, mode: Mode, ink: u32, size: f32) {
        self.cancel();
        match mode {
            Mode::Crop => {
                self.start = Some(p);
                self.end = p;
            }
            Mode::Ink(tool) => self.editor.begin(tool, p, ink, size),
        }
    }
    pub fn drag(&mut self, p: Pt) {
        if self.start.is_some() {
            self.end = p
        } else {
            self.editor.drag(p)
        }
    }
    fn rect(&self) -> Option<[f32; 4]> {
        let (x, y) = self.start?;
        let (u, v) = self.end;
        let left = x.min(u).floor();
        let top = y.min(v).floor();
        Some([left, top, x.max(u).ceil() - left, y.max(v).ceil() - top])
    }
    pub fn finish(&mut self) -> bool {
        if let Some(r) = self.rect() {
            self.start = None;
            if r[2] >= 2. && r[3] >= 2. {
                self.bounds = r;
                return true;
            }
        } else {
            self.editor.end()
        }
        false
    }
    pub fn cancel(&mut self) {
        self.start = None;
        self.editor.cancel();
    }
    pub fn preview(&mut self) -> (u32, u32, Vec<u8>) {
        let [x, y, w, h] = self.bounds;
        let mut bytes = if self.bounds == self.full {
            self.editor.render().to_vec()
        } else {
            self.editor.crop(self.bounds).unwrap().2
        };
        if let Some([l, t, rw, rh]) = self.rect() {
            let x0 = (l - x) as usize;
            let y0 = (t - y) as usize;
            let x1 = x0 + rw as usize;
            let y1 = y0 + rh as usize;
            for (iy, row) in bytes.chunks_exact_mut(w as usize * 4).enumerate() {
                for (ix, p) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                    if ix < x0 || ix >= x1 || iy < y0 || iy >= y1 {
                        for c in &mut p[..3] {
                            *c /= 2
                        }
                    } else if ix == x0 || ix + 1 == x1 || iy == y0 || iy + 1 == y1 {
                        p.copy_from_slice(&[38, 150, 255, 255]);
                    }
                }
            }
        }
        (w as u32, h as u32, bytes)
    }
    pub fn png(&mut self) -> Result<Vec<u8>, String> {
        use image::ImageEncoder;
        let (w, h, data) = self.editor.crop(self.bounds).ok_or("Empty region")?;
        let mut out = vec![];
        image::codecs::png::PngEncoder::new(&mut out)
            .write_image(&data, w, h, image::ExtendedColorType::Rgba8)
            .map_err(|e| e.to_string())?;
        Ok(out)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn scale_crop_and_undo() {
        let img = RgbaImage::from_pixel(200, 100, image::Rgba([255; 4]));
        let mut d = Document::new(img.clone()).unwrap();
        assert!(d.point((5., 5.), (100., 100.), false).is_none());
        assert_eq!(d.point((50., 50.), (100., 100.), false), Some((100., 50.)));
        d.begin((180., 80.), Mode::Crop, 0, 1.);
        d.drag((20., 10.));
        assert_ne!(d.preview().2, img.as_raw().clone());
        assert_eq!(decode(&d.png().unwrap()).unwrap(), img);
        assert!(d.finish());
        assert_eq!(d.point((0., 0.), (160., 70.), false), Some((20., 10.)));
        d.begin((55., 35.), Mode::Ink(Tool::Number), 0xff0000, 4.);
        d.finish();
        let saved = decode(&d.png().unwrap()).unwrap();
        assert_eq!(saved.dimensions(), (160, 70));
        assert!(saved.pixels().any(|p| p.0 != [255; 4]));
        d.reset_crop();
        assert!(d.editor.undo());
        assert_eq!(decode(&d.png().unwrap()).unwrap(), img);
    }
}

#[test]
fn nested_crops_round_outward_and_cancel_is_lossless() {
    let source = RgbaImage::from_fn(40, 80, |x, y| image::Rgba([x as u8, y as u8, 0, 255]));
    let mut d = Document::new(source.clone()).unwrap();
    assert_eq!(d.point((-2., 200.), (100., 80.), true), Some((0., 80.)));
    d.begin((4.8, 3.5), Mode::Crop, 0, 1.);
    d.drag((24.4, 34.6));
    assert!(d.finish());
    assert_eq!(d.bounds, [4., 3., 21., 32.]);
    d.begin((20., 15.), Mode::Crop, 0, 1.);
    d.drag((10., 4.));
    d.cancel();
    assert_eq!(d.bounds, [4., 3., 21., 32.]);
    d.begin((20., 15.), Mode::Crop, 0, 1.);
    d.drag((10., 4.));
    assert!(d.finish());
    let saved = decode(&d.png().unwrap()).unwrap();
    assert_eq!(
        saved,
        image::imageops::crop_imm(&source, 10, 4, 10, 11).to_image()
    );
    d.reset_crop();
    assert_eq!(decode(&d.png().unwrap()).unwrap(), source);
}
