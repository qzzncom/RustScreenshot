use std::{
    ffi::CString,
    sync::{Arc, Mutex, MutexGuard, OnceLock},
};

pub type Pt = (f32, f32);

/// Tools shared with the native shells. Move and Erase are gestures, never stored as layers.
#[derive(Debug, Copy, Clone, PartialEq, Eq)]
#[repr(i32)]
pub enum Tool {
    Move = 0,
    Pen,
    Line,
    Arrow,
    Rectangle,
    Ellipse,
    Marker,
    Number,
    Fill,
    Mosaic,
    Blur,
    Text,
    Erase,
}

impl TryFrom<i32> for Tool {
    type Error = ();
    fn try_from(n: i32) -> Result<Self, ()> {
        use Tool::*;
        let tools = [
            Move, Pen, Line, Arrow, Rectangle, Ellipse, Marker, Number, Fill, Mosaic, Blur, Text,
            Erase,
        ];
        tools.get(n as usize).copied().ok_or(())
    }
}

pub(crate) struct TextMask {
    pub content: Option<CString>,
    pub alpha: Vec<u8>,
    pub width: usize,
    pub height: usize,
    pub base_size: f32,
}

impl TextMask {
    pub fn zoom(&self, size: f32) -> f32 {
        // Same point-size mapping as the Mac text entry field.
        (14. + 2. * size) / (14. + 2. * self.base_size)
    }

    pub fn sample(&self, x: f32, y: f32) -> f32 {
        // Interpolate from the original mask every time. Repeated edits never resample a
        // previously scaled bitmap. Pixel centers coincide for unscaled labels.
        let u = (x - 0.5).clamp(0., (self.width - 1) as f32);
        let v = (y - 0.5).clamp(0., (self.height - 1) as f32);
        let (x0, y0) = (u as usize, v as usize);
        let (dx, dy) = (u - x0 as f32, v - y0 as f32);
        let x1 = (x0 + 1).min(self.width - 1);
        let row = |j: usize| {
            let a = self.alpha[j * self.width + x0] as f32;
            let b = self.alpha[j * self.width + x1] as f32;
            a + dx * (b - a)
        };
        let a = row(y0);
        let b = row((y0 + 1).min(self.height - 1));
        a + dy * (b - a)
    }
}

// Cache only derived geometry. History snapshots can share a layer, but the next lookup
// must use the current slider value even if the layer was off-canvas during an edit.
struct PencilGeometry {
    smoothing: u8,
    points: Vec<Pt>,
    bounds: [f32; 4],
}

impl PencilGeometry {
    fn new(raw: &[Pt], smoothing: u8) -> Self {
        let points = jieping_ink::smooth_path_with_smoothing(raw, smoothing);
        let (mut l, mut t) = raw[0];
        let (mut r, mut b) = (l, t);
        for &(x, y) in &points {
            l = l.min(x);
            t = t.min(y);
            r = r.max(x);
            b = b.max(y);
        }
        Self {
            smoothing,
            points,
            bounds: [l, t, r - l, b - t],
        }
    }
}

#[derive(Clone)]
pub(crate) struct Layer {
    pub tool: Tool,
    pub path: Vec<Pt>,
    // Lazy so a long eraser swipe samples the same smoothed centerline once per stroke.
    pen_hit_path: OnceLock<Arc<Mutex<PencilGeometry>>>,
    pub rgb: u32,
    pub size: f32,
    pub number: u32,
    // Relative creation order of numbered circles, independent of z-order and label.
    pub step_order: usize,
    pub text: Option<Arc<TextMask>>,
}

pub(crate) fn size_or_default(size: f32) -> f32 {
    if size.is_finite() && size > 0.0 {
        size.clamp(0.5, 128.0)
    } else {
        2.0
    }
}

pub(crate) fn valid(p: Pt) -> bool {
    // Limit hostile or accidental coordinates before doing path arithmetic.
    p.0.abs() <= 1e6 && p.1.abs() <= 1e6
}

fn distance(a: Pt, b: Pt) -> f32 {
    (a.0 - b.0).hypot(a.1 - b.1)
}

fn segment_distance(p: Pt, a: Pt, b: Pt) -> f32 {
    let (dx, dy) = (b.0 - a.0, b.1 - a.1);
    let length2 = dx * dx + dy * dy;
    if length2 < 1e-6 {
        return distance(p, a);
    }
    let t = (((p.0 - a.0) * dx + (p.1 - a.1) * dy) / length2).clamp(0., 1.);
    distance(p, (a.0 + dx * t, a.1 + dy * t))
}

impl Layer {
    pub fn new(tool: Tool, origin: Pt, rgb: u32, size: f32) -> Self {
        Self {
            tool,
            path: vec![origin],
            pen_hit_path: OnceLock::new(),
            rgb: rgb & 0xffffff,
            size: size_or_default(size),
            number: 0,
            step_order: 0,
            text: None,
        }
    }

    pub fn first(&self) -> Pt {
        self.path[0]
    }
    pub fn last(&self) -> Pt {
        self.path[self.path.len() - 1]
    }

    pub fn update_path(&mut self, p: Pt) {
        self.pen_hit_path.take();
        if self.path.len() == 1 || self.tool == Tool::Pen {
            self.path.push(p);
        } else {
            self.path[1] = p;
        }
    }

    pub fn translate(&mut self, dx: f32, dy: f32) {
        self.pen_hit_path.take();
        for (x, y) in &mut self.path {
            *x = (*x + dx).clamp(-1e6, 1e6);
            *y = (*y + dy).clamp(-1e6, 1e6);
        }
    }

    pub fn drawable(&self) -> bool {
        use Tool::*;
        let (x, y) = self.first();
        let (u, v) = self.last();
        match self.tool {
            Line | Arrow => distance((x, y), (u, v)) >= 0.25,
            Rectangle | Ellipse | Fill | Mosaic | Blur => {
                (x - u).abs() >= 0.25 && (y - v).abs() >= 0.25
            }
            _ => true,
        }
    }

    fn pencil(&self, smoothing: u8) -> MutexGuard<'_, PencilGeometry> {
        let cache = self
            .pen_hit_path
            .get_or_init(|| Arc::new(Mutex::new(PencilGeometry::new(&self.path, smoothing))));
        let mut geometry = cache.lock().unwrap_or_else(|err| err.into_inner());
        if geometry.smoothing != smoothing {
            *geometry = PencilGeometry::new(&self.path, smoothing);
        }
        geometry
    }

    /// Logical points. Includes the ink's visual padding, not the larger grab target.
    pub fn bounds(&self, scale: f32, smoothing: u8) -> [f32; 4] {
        use Tool::*;
        if self.tool == Pen {
            let [x, y, w, h] = self.pencil(smoothing).bounds;
            let r = self.size * 0.65 + 0.75;
            return [x - r, y - r, w + 2. * r, h + 2. * r];
        }
        let (mut left, mut top) = self.first();
        if let Some(mask) = &self.text {
            let k = mask.zoom(self.size) / scale;
            return [left, top, mask.width as f32 * k, mask.height as f32 * k];
        }
        let (mut right, mut bottom) = (left, top);
        if self.tool == Number {
            let r = jieping_ink::number_radius(self.size);
            left -= r;
            right += r;
            top -= r;
            bottom += r;
        }
        for &(x, y) in &self.path[1..] {
            left = left.min(x);
            top = top.min(y);
            right = right.max(x);
            bottom = bottom.max(y);
        }
        let r = match self.tool {
            Fill | Blur | Mosaic => 0.,
            Marker => jieping_ink::marker_width(self.size) * 0.6,
            Arrow => {
                let d = distance(self.first(), self.last());
                (self.size * 2. + 5.)
                    .max((d * 0.052).min(11.) + 2.)
                    .min(d * 0.5 + self.size)
            }
            _ => self.size * 0.65 + 0.75,
        };
        [
            left - r,
            top - r,
            right - left + 2. * r,
            bottom - top + 2. * r,
        ]
    }

    pub fn hits_circle(&self, p: Pt) -> bool {
        if self.tool != Tool::Number {
            return false;
        }
        let (x, y) = self.first();
        let radius = jieping_ink::number_radius(self.size);
        // The journal ring is slightly wider than tall. Include half the pen width.
        ((p.0 - x) / (radius * 1.053)).hypot((p.1 - y) / (radius * 1.003)) <= 1.
    }

    pub fn hit(&self, p: Pt, scale: f32, slop: f32, smoothing: u8) -> bool {
        use Tool::*;
        let [x, y, w, h] = self.bounds(scale, smoothing);
        if p.0 < x - slop || p.0 > x + w + slop || p.1 < y - slop || p.1 > y + h + slop {
            return false;
        }
        let r = slop + self.size * 0.65 + 0.75;
        let a = self.first();
        let b = self.last();
        match self.tool {
            Pen => {
                distance(p, a) <= r
                    || self
                        .pencil(smoothing)
                        .points
                        .windows(2)
                        .any(|v| segment_distance(p, v[0], v[1]) <= r)
            }
            Marker => {
                segment_distance(p, a, b) <= slop + jieping_ink::marker_width(self.size) * 0.6
            }
            Line => segment_distance(p, a, b) <= r,
            Arrow => {
                let mut prev = a;
                let wing = (self.size * 2.8 + 8.).min(distance(a, b) * 0.4) * 1.2;
                distance(p, b) <= slop + wing
                    || (1..=12).any(|n| {
                        let next = jieping_ink::arrow_body(a, b, n as f32 / 12.);
                        let hit = segment_distance(p, prev, next) <= r;
                        prev = next;
                        hit
                    })
            }
            Number => {
                distance(p, a) <= jieping_ink::number_radius(self.size) + r
                    || segment_distance(p, a, b) <= r
            }
            Rectangle => {
                (p.0 - a.0).abs().min((p.0 - b.0).abs()) <= r
                    || (p.1 - a.1).abs().min((p.1 - b.1).abs()) <= r
            }
            Ellipse => {
                let (rx, ry) = ((b.0 - a.0).abs() * 0.5, (b.1 - a.1).abs() * 0.5);
                let (dx, dy) = (p.0 - (a.0 + b.0) * 0.5, p.1 - (a.1 + b.1) * 0.5);
                (dx / (rx + r)).hypot(dy / (ry + r)) <= 1.
                    && (rx <= r || ry <= r || (dx / (rx - r)).hypot(dy / (ry - r)) >= 1.)
            }
            _ => true,
        }
    }
}
