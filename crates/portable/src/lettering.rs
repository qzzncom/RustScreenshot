use fontdue::{
    Font, FontSettings,
    layout::{CoordinateSystem, Layout, TextStyle},
};
use std::sync::OnceLock;

// Only a glyph mask enters the scene. System fonts are never bundled.
pub fn mask(text: &str, size: f32) -> Result<(Vec<u8>, u32, u32), String> {
    static FONT: OnceLock<Option<Font>> = OnceLock::new();
    let font = FONT
        .get_or_init(|| {
            let win = std::env::var("WINDIR").unwrap_or_else(|_| "C:\\Windows".into());
            [
                format!("{win}\\Fonts\\msyh.ttc"),
                format!("{win}\\Fonts\\segoeui.ttf"),
                "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc".into(),
                "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf".into(),
                "/System/Library/Fonts/PingFang.ttc".into(),
                "/System/Library/Fonts/Helvetica.ttc".into(),
            ]
            .iter()
            .find_map(|p| Font::from_bytes(std::fs::read(p).ok()?, FontSettings::default()).ok())
        })
        .as_ref()
        .ok_or("Install a TrueType font")?;
    if text.trim().is_empty() || text.chars().count() > 160 {
        return Err("1–160 characters".into());
    }
    let mut layout = Layout::new(CoordinateSystem::PositiveYDown);
    layout.append(&[font], &TextStyle::new(text, 18. + size * 2., 0));
    let glyphs = layout.glyphs();
    let w = glyphs
        .iter()
        .map(|g| g.x.max(0.) as usize + g.width)
        .max()
        .unwrap_or_default();
    let h = glyphs
        .iter()
        .map(|g| g.y.max(0.) as usize + g.height)
        .max()
        .unwrap_or_default();
    if w * h == 0 || w * h > 4_000_000 {
        return Err("Invalid label size".into());
    }
    let mut bytes = vec![0; w * h * 4];
    for glyph in glyphs {
        let (_, alpha) = font.rasterize_config(glyph.key);
        for (i, a) in alpha.into_iter().enumerate() {
            let x = glyph.x.max(0.) as usize + i % glyph.width;
            let y = glyph.y.max(0.) as usize + i / glyph.width;
            bytes[(y * w + x) * 4 + 3] = a;
        }
    }
    Ok((bytes, w as u32, h as u32))
}
