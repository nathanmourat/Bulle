//! Images : fichiers, SVG et les symboles dessinés pour Bulle.
use std::path::Path;

/// Une icône vide ne sert à rien : l'initiale de l'app la remplace.
pub fn visible(i: &image::RgbaImage) -> bool { i.pixels().filter(|p| p.0[3] > 40).count() * 50 > (i.width() * i.height()) as usize }
pub fn load(p: &Path) -> Option<image::RgbaImage> {
    if p.extension().is_some_and(|e| e.eq_ignore_ascii_case("svg") || e.eq_ignore_ascii_case("svgz")) { return svg(&std::fs::read(p).ok()?, 128) }
    let r = image::ImageReader::open(p).ok()?.with_guessed_format().ok()?; if r.into_dimensions().ok().is_none_or(|(w, h)| w as u64 * h as u64 > 80_000_000) { return None }
    let i = image::ImageReader::open(p).ok()?.with_guessed_format().ok()?.decode().ok()?; Some(i.into_rgba8())
}
pub fn svg(b: &[u8], size: u32) -> Option<image::RgbaImage> {
    use resvg::{tiny_skia::{Pixmap, Transform}, usvg};
    let t = usvg::Tree::from_data(b, &usvg::Options::default()).ok()?; let s = t.size(); let k = size as f32 / s.width().max(s.height()); let mut m = Pixmap::new(size, size)?;
    resvg::render(&t, Transform::from_scale(k, k).post_translate((size as f32 - s.width() * k) / 2.0, (size as f32 - s.height() * k) / 2.0), &mut m.as_mut());
    image::RgbaImage::from_raw(size, size, m.pixels().iter().flat_map(|p| { let c = p.demultiply(); [c.red(), c.green(), c.blue(), c.alpha()] }).collect())
}
