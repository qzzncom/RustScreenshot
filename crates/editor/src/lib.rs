//! Platform-independent layers, pointer gestures, history, raster caching and export.
//! All user-facing coordinates use logical points from the top-left of the capture.
//! Image buffers are tightly packed opaque RGBA at the original pixel scale.

mod ffi;
mod layer;
mod raster;
use layer::{size_or_default, valid, Layer, TextMask};
pub use layer::{Pt, Tool};
use raster::Frame;
use std::{
    collections::VecDeque,
    ffi::{CStr, CString},
    fs::File,
    io::{self, BufWriter, Write},
    path::Path,
    sync::Arc,
};

const HISTORY_LIMIT: usize = 128;

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Opacity {
    pub lines: f32,
    pub numbers: f32,
    pub marker: f32,
}

impl Default for Opacity {
    fn default() -> Self {
        Self {
            lines: 1.,
            numbers: 1.,
            marker: 0.5,
        }
    }
}

/// Native glyph raster at screen resolution, plus optional UTF-8 text for future edits.
pub struct Label<'a> {
    pub rgba: &'a [u8],
    pub width: u32,
    pub height: u32,
    pub text: Option<&'a str>,
}

#[derive(Clone, Default)]
struct Scene {
    // Unchanged layers and text masks are shared across undo states. No frame buffers in history.
    layers: Vec<Arc<Layer>>,
    selection: Option<usize>,
    // Manual override is consumed by the next circle only. Keeping it in the scene
    // restores the chosen start on cancel or undo without a separate slider undo step.
    start_number: Option<u32>,
}

impl Scene {
    fn latest_circle(&self) -> Option<&Layer> {
        self.layers
            .iter()
            .filter(|l| l.tool == Tool::Number)
            .max_by_key(|l| l.step_order)
            .map(Arc::as_ref)
    }

    fn remove(&mut self, i: usize) {
        let removed = self.layers.remove(i);
        if removed.tool == Tool::Number {
            // Deleting the most recently placed circle makes that value available again,
            // including when an earlier circle has a higher label or z-order.
            match self.latest_circle() {
                None => self.start_number = None,
                Some(l) if l.step_order < removed.step_order && self.start_number.is_none() => {
                    self.start_number = Some(removed.number);
                }
                _ => {}
            }
        }
    }
}

struct Gesture {
    before: Scene,
    tool: Tool,
    last: Pt,
    /// The first layer affected by a drag. Layers below it remain cached.
    changing: Option<usize>,
    modified: bool,
}

pub struct Editor {
    frame: Frame,
    source: Vec<u8>,
    opacity: Opacity,
    smoothing: u8,
    scene: Scene,
    undo: VecDeque<Scene>,
    redo: Vec<Scene>,
    gesture: Option<Gesture>,
    // cache stores the stable prefix of the layer stack. preview is a single scratch
    // buffer for active gestures. A release promotes the preview without redrawing.
    cache: Vec<u8>,
    cached_layers: Option<usize>,
    preview: Vec<u8>,
    preview_ready: bool,
}

pub(crate) fn rgba_len(w: u32, h: u32) -> Option<usize> {
    let n = (w as usize).checked_mul(h as usize)?.checked_mul(4)?;
    // Also keeps offsets in the rasterizer representable on 32-bit targets.
    (n > 0 && n <= i32::MAX as usize).then_some(n)
}

impl Editor {
    pub fn new(source: Vec<u8>, width: u32, height: u32, scale: f32) -> Option<Self> {
        if rgba_len(width, height)? != source.len() || !(0.0625..=32.).contains(&scale) {
            return None;
        }
        Some(Self {
            frame: Frame {
                w: width as usize,
                h: height as usize,
                scale,
            },
            source,
            opacity: Opacity::default(),
            smoothing: 50,
            scene: Scene::default(),
            undo: VecDeque::new(),
            redo: Vec::new(),
            gesture: None,
            cache: Vec::new(),
            cached_layers: None,
            preview: Vec::new(),
            preview_ready: false,
        })
    }

    fn invalidate_from(&mut self, layer: usize) {
        if self.cached_layers.is_some_and(|n| n > layer) {
            self.cached_layers = None;
        }
        self.preview_ready = false;
    }

    fn checkpoint(&mut self, before: Scene) {
        if self.undo.len() == HISTORY_LIMIT {
            self.undo.pop_front();
        }
        self.undo.push_back(before);
        self.redo.clear();
    }

    pub fn set_opacity(&mut self, values: Opacity) {
        fn clamp(v: f32, fallback: f32) -> f32 {
            if v.is_finite() {
                v.clamp(0., 1.)
            } else {
                fallback
            }
        }
        let new = Opacity {
            lines: clamp(values.lines, 1.),
            numbers: clamp(values.numbers, 1.),
            marker: clamp(values.marker, 0.5),
        };
        if self.opacity != new {
            self.opacity = new;
            self.invalidate_from(0);
        }
    }

    /// A document-wide preference. Never bake it into pointer samples or undo history.
    pub fn set_smoothing(&mut self, percent: i32) {
        let value = percent.clamp(0, 100) as u8;
        if self.smoothing != value {
            self.smoothing = value;
            if let Some(first) = self.scene.layers.iter().position(|l| l.tool == Tool::Pen) {
                self.invalidate_from(first);
            }
        }
    }

    pub fn count(&self) -> usize {
        self.scene.layers.len()
    }
    pub fn kind(&self, i: usize) -> Option<Tool> {
        self.scene.layers.get(i).map(|l| l.tool)
    }
    pub fn index(&self) -> Option<usize> {
        self.scene.selection
    }
    pub fn selection(&self) -> Option<(Tool, [f32; 4], u32, f32)> {
        let layer = self.scene.layers.get(self.index()?)?;
        Some((
            layer.tool,
            layer.bounds(self.frame.scale, self.smoothing),
            layer.rgb,
            layer.size,
        ))
    }

    pub fn select(&mut self, index: Option<usize>) {
        self.end();
        self.scene.selection = index.filter(|&i| i < self.count());
    }

    fn hit(&self, p: Pt, slop: f32) -> Option<usize> {
        self.scene
            .layers
            .iter()
            .rposition(|l| l.hit(p, self.frame.scale, slop, self.smoothing))
    }

    pub fn begin(&mut self, tool: Tool, p: Pt, color: u32, size: f32) {
        if !valid(p) || tool == Tool::Text {
            return;
        }
        self.end();
        let mut gesture = Gesture {
            before: self.scene.clone(),
            tool,
            last: p,
            changing: None,
            modified: false,
        };
        self.scene.selection = None;
        match tool {
            Tool::Move => {
                // The layer is left in place in the z-order while dragging.
                let Some(i) = self.hit(p, 5.) else { return };
                self.scene.selection = Some(i);
                gesture.changing = Some(i);
            }
            Tool::Erase => gesture.modified = self.erase_at(p),
            _ => {
                let mut layer = Layer::new(tool, p, color, size);
                if tool == Tool::Number {
                    let previous = self.scene.latest_circle();
                    layer.step_order = previous.map_or(1, |l| l.step_order + 1);
                    layer.number = self.next_number();
                    self.scene.start_number = None;
                }
                gesture.changing = Some(self.count());
                self.scene.layers.push(Arc::new(layer));
                gesture.modified = true;
                self.preview_ready = false;
            }
        }
        self.gesture = Some(gesture);
    }

    fn erase_at(&mut self, p: Pt) -> bool {
        if let Some(i) = self.hit(p, 4.) {
            self.scene.remove(i);
            self.invalidate_from(i);
            return true;
        }
        false
    }

    pub fn drag(&mut self, p: Pt) {
        if !valid(p) {
            return;
        }
        let Some(mut g) = self.gesture.take() else {
            return;
        };
        let (dx, dy) = (p.0 - g.last.0, p.1 - g.last.1);
        if dx != 0. || dy != 0. {
            if let Some(i) = g.changing {
                let layer = Arc::make_mut(&mut self.scene.layers[i]);
                if g.tool == Tool::Move {
                    layer.translate(dx, dy);
                } else {
                    layer.update_path(p);
                }
                self.invalidate_from(i);
                g.modified = true;
            } else {
                // Sample between coalesced pointer events so a quick swipe catches thin lines.
                let steps = ((dx.hypot(dy) / 3.).ceil() as usize).clamp(1, 8192);
                for step in 1..=steps {
                    let t = step as f32 / steps as f32;
                    g.modified |= self.erase_at((g.last.0 + dx * t, g.last.1 + dy * t));
                    if self.count() == 0 {
                        break;
                    }
                }
            }
            g.last = p;
        }
        self.gesture = Some(g);
    }

    pub fn cancel(&mut self) {
        if let Some(g) = self.gesture.take() {
            self.scene = g.before;
            self.invalidate_from(0);
        }
    }

    pub fn end(&mut self) {
        let Some(g) = self.gesture.take() else { return };
        if let Some(i) = g.changing {
            if !self.scene.layers[i].drawable() {
                self.scene = g.before;
                self.invalidate_from(i);
                return;
            }
        }
        if self.preview_ready {
            std::mem::swap(&mut self.cache, &mut self.preview);
            self.cached_layers = Some(self.count());
            self.preview_ready = false;
        }
        if g.modified {
            self.checkpoint(g.before);
        }
    }

    pub fn text(&mut self, p: Pt, rgba: &[u8], w: u32, h: u32, color: u32, size: f32) {
        self.label(
            p,
            Label {
                rgba,
                width: w,
                height: h,
                text: None,
            },
            color,
            size,
            false,
        );
    }

    /// Replacing a label is one undoable operation. Its index and selection survive the edit.
    pub fn label(
        &mut self,
        p: Pt,
        label: Label<'_>,
        color: u32,
        size: f32,
        replace_selected: bool,
    ) -> bool {
        if !valid(p) || rgba_len(label.width, label.height) != Some(label.rgba.len()) {
            return false;
        }
        let content = match label.text {
            None => None,
            Some("") => return false,
            Some(s) => {
                let Ok(c) = CString::new(s) else { return false };
                Some(c)
            }
        };
        self.end();
        let target = if replace_selected {
            let Some(i) = self.index().filter(|&i| self.kind(i) == Some(Tool::Text)) else {
                return false;
            };
            Some(i)
        } else {
            None
        };
        let mut layer = Layer::new(Tool::Text, p, color, size);
        layer.text = Some(Arc::new(TextMask {
            content,
            alpha: label.rgba.iter().skip(3).step_by(4).copied().collect(),
            width: label.width as usize,
            height: label.height as usize,
            base_size: layer.size,
        }));
        self.checkpoint(self.scene.clone());
        if let Some(i) = target {
            self.scene.layers[i] = Arc::new(layer);
            self.invalidate_from(i);
        } else {
            self.scene.selection = None;
            self.scene.layers.push(Arc::new(layer));
        }
        true
    }

    pub fn label_text(&self) -> Option<&CStr> {
        self.scene
            .layers
            .get(self.index()?)?
            .text
            .as_ref()?
            .content
            .as_deref()
    }

    pub fn number(&self) -> u32 {
        self.index().map_or(0, |i| self.scene.layers[i].number)
    }

    pub fn set_number(&mut self, number: u32) {
        let old = self.number();
        if old != 0 && old != number && (1..=999).contains(&number) {
            let latest = self.scene.latest_circle().map(|l| l.step_order);
            let edited = self.index().map(|i| self.scene.layers[i].step_order);
            self.change_selection(|layer| layer.number = number);
            if edited == latest {
                self.scene.start_number = None;
            }
        }
    }

    pub fn next_number(&self) -> u32 {
        self.scene.start_number.unwrap_or_else(|| {
            self.scene
                .latest_circle()
                .map_or(1, |l| (l.number + 1).min(999))
        })
    }

    pub fn start_number(&mut self, number: u32) {
        if (1..=999).contains(&number) {
            self.scene.start_number = Some(number);
            if let Some(gesture) = &mut self.gesture {
                gesture.before.start_number = Some(number);
            }
        }
    }

    pub fn number_at(&self, p: Pt) -> Option<usize> {
        self.scene.layers.iter().rposition(|l| l.hits_circle(p))
    }

    fn change_selection(&mut self, f: impl FnOnce(&mut Layer)) {
        self.end();
        if let Some(i) = self.index() {
            self.checkpoint(self.scene.clone());
            f(Arc::make_mut(&mut self.scene.layers[i]));
            self.invalidate_from(i);
        }
    }

    pub fn set_color(&mut self, color: u32) {
        let color = color & 0xffffff;
        self.end();
        if let Some(i) = self.index() {
            let l = &self.scene.layers[i];
            if l.rgb != color && !matches!(l.tool, Tool::Blur | Tool::Mosaic) {
                self.change_selection(|l| l.rgb = color);
            }
        }
    }

    pub fn set_size(&mut self, value: f32) {
        let value = size_or_default(value);
        self.end();
        if let Some(i) = self.index() {
            let l = &self.scene.layers[i];
            if l.size != value && l.tool != Tool::Fill {
                self.change_selection(|l| l.size = value);
            }
        }
    }

    pub fn translate(&mut self, d: Pt) {
        if valid(d) && d != (0., 0.) {
            self.change_selection(|l| l.translate(d.0, d.1));
        }
    }

    pub fn reorder(&mut self, to: usize) {
        self.end();
        let Some(i) = self.index() else { return };
        if i == to || to >= self.count() {
            return;
        }
        self.checkpoint(self.scene.clone());
        let layer = self.scene.layers.remove(i);
        self.scene.layers.insert(to, layer);
        self.scene.selection = Some(to);
        self.invalidate_from(i.min(to));
    }

    pub fn delete(&mut self) {
        self.end();
        if let Some(i) = self.index() {
            self.checkpoint(self.scene.clone());
            self.scene.remove(i);
            self.scene.selection = None;
            self.invalidate_from(i);
        }
    }

    pub fn clear(&mut self) {
        self.end();
        if self.count() > 0 {
            let old = std::mem::take(&mut self.scene);
            self.checkpoint(old);
            self.invalidate_from(0);
        } else {
            self.scene.start_number = None;
        }
    }

    pub fn can_undo(&self) -> bool {
        !self.undo.is_empty() || self.gesture.is_some()
    }
    pub fn can_redo(&self) -> bool {
        !self.redo.is_empty() && self.gesture.is_none()
    }
    pub fn undo(&mut self) -> bool {
        if self.gesture.is_some() {
            self.cancel();
            return true;
        }
        let Some(old) = self.undo.pop_back() else {
            return false;
        };
        self.redo.push(std::mem::replace(&mut self.scene, old));
        self.invalidate_from(0);
        true
    }
    pub fn redo(&mut self) -> bool {
        if self.gesture.is_some() {
            return false;
        }
        let Some(next) = self.redo.pop() else {
            return false;
        };
        self.undo
            .push_back(std::mem::replace(&mut self.scene, next));
        self.invalidate_from(0);
        true
    }

    pub fn render(&mut self) -> &[u8] {
        let prefix = self
            .gesture
            .as_ref()
            .and_then(|g| g.changing)
            .unwrap_or(self.count());
        if self.count() == 0 {
            return &self.source;
        }
        if self.preview_ready {
            return &self.preview;
        }
        if self.cached_layers.is_none_or(|cached| cached > prefix) {
            self.cache.clone_from(&self.source);
            self.cached_layers = Some(0);
        }
        let done = self.cached_layers.unwrap_or(0);
        for layer in &self.scene.layers[done..prefix] {
            self.frame.draw(
                &mut self.cache,
                &self.source,
                layer,
                self.opacity,
                self.smoothing,
            );
        }
        self.cached_layers = Some(prefix);
        if prefix == self.count() {
            return &self.cache;
        }
        self.preview.clone_from(&self.cache);
        for layer in &self.scene.layers[prefix..] {
            self.frame.draw(
                &mut self.preview,
                &self.source,
                layer,
                self.opacity,
                self.smoothing,
            );
        }
        self.preview_ready = true;
        &self.preview
    }

    pub fn crop(&mut self, bounds: [f32; 4]) -> Option<(u32, u32, Vec<u8>)> {
        let frame = self.frame;
        let rect = frame.clip(bounds)?;
        let mut result = Vec::with_capacity(rect.w() * rect.h() * 4);
        for row in frame.rows(self.render(), rect) {
            result.extend_from_slice(row);
        }
        Some((rect.w() as u32, rect.h() as u32, result))
    }

    pub fn save_png(&mut self, path: &Path, bounds: [f32; 4]) -> io::Result<()> {
        let (w, h, rgba) = self
            .crop(bounds)
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "empty crop"))?;
        let mut file = BufWriter::new(File::create(path)?);
        let mut encoder = png::Encoder::new(&mut file, w, h);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        encoder.set_source_srgb(png::SrgbRenderingIntent::Perceptual);
        encoder.set_compression(png::Compression::Fast);
        let mut writer = encoder.write_header()?;
        writer.write_image_data(&rgba)?;
        writer.finish()?;
        file.flush()
    }
}

#[cfg(test)]
mod tests;
