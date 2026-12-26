//! Calculs et conversions tapés dans la recherche : « 12*3,5 », « 5 kWh en MJ ».
use std::{collections::HashMap, f64::consts::PI, sync::OnceLock};

#[derive(Debug, PartialEq, Clone)]
pub struct Answer { pub text: String, pub copy: String }

fn constant(w: &str) -> Option<f64> {
    Some(match w {
        "c" => 299_792_458.0, "h" => 6.62607015e-34, "hbar" | "ℏ" => 6.62607015e-34 / (2.0 * PI), "kB" => 1.380649e-23, "Na" | "NA" => 6.02214076e23,
        "R" => 8.314462618, "g" => 9.80665, "G" => 6.6743e-11, "sigma" | "σ" => 5.670374419e-8, "eps0" | "ε0" => 8.8541878188e-12, "mu0" | "μ0" => 1.25663706127e-6,
        "qe" => 1.602176634e-19, "me" => 9.1093837139e-31, "mp" => 1.67262192595e-27, "F" => 96485.33212, _ => return None })
}

pub fn answer(raw: &str) -> Option<Answer> {
    let s = raw.trim();
    if let Some(a) = convert(s) { return Some(a) }
    let mut p = Parser::new(s); let v = p.parse()?;
    (p.ops > 0 && v.is_finite()).then(|| Answer { text: format(v, true), copy: format(v, false) })
}

/// Dix chiffres utiles, virgule en français et en espagnol.
pub fn format(v: f64, group: bool) -> String {
    if v == 0.0 { return "0".into() }
    let a = v.abs(); let point = crate::i18n::lang() == 1;
    let trim = |s: String| if s.contains('.') { s.trim_end_matches('0').trim_end_matches('.').to_string() } else { s };
    let mut s = if !(1e-6..1e15).contains(&a) {
        let t = format!("{v:.9e}"); let (m, e) = t.split_once('e').unwrap(); format!("{}E{e}", trim(m.into()))
    } else { trim(format!("{v:.*}", (9 - a.log10().floor() as i32).max(0) as usize)) };
    if group && a < 1e15 {
        let (neg, body) = s.strip_prefix('-').map_or(("", s.as_str()), |b| ("-", b)); let (int, dec) = body.split_once('.').map_or((body, None), |(i, d)| (i, Some(d)));
        let mut out = String::new();
        for (i, c) in int.chars().enumerate() { if i > 0 && (int.len() - i).is_multiple_of(3) { out.push(if point { ',' } else { '\u{202f}' }); } out.push(c); }
        s = match dec { Some(d) => format!("{neg}{out}.{d}"), None => format!("{neg}{out}") };
        if !point && let Some(i) = s.rfind('.') { s.replace_range(i..=i, ","); }
        return s;
    }
    if point { s } else { s.replace('.', ",") }
}

#[derive(Clone, Copy, PartialEq)]
struct Unit { dim: u8, factor: f64, offset: f64 }

fn units() -> &'static HashMap<&'static str, Unit> {
    static U: OnceLock<HashMap<&'static str, Unit>> = OnceLock::new();
    U.get_or_init(|| {
        let mut u = HashMap::new();
        let groups: &[&[(&'static str, f64)]] = &[
            &[("J", 1.0), ("kJ", 1e3), ("MJ", 1e6), ("GJ", 1e9), ("TJ", 1e12), ("Wh", 3600.0), ("kWh", 3.6e6), ("MWh", 3.6e9), ("GWh", 3.6e12), ("TWh", 3.6e15), ("cal", 4.184), ("kcal", 4184.0), ("BTU", 1055.05585262), ("tep", 4.1868e10), ("thermie|th", 4.1868e6), ("ktep", 4.1868e13), ("Mtep", 4.1868e16), ("eV", 1.602176634e-19)],
            &[("mW", 1e-3), ("W", 1.0), ("kW", 1e3), ("MW", 1e6), ("GW", 1e9), ("ch|cv", 735.49875), ("hp", 745.69987158227), ("BTU/h", 1055.05585262 / 3600.0)],
            &[("Pa", 1.0), ("hPa", 100.0), ("kPa", 1e3), ("MPa", 1e6), ("bar", 1e5), ("mbar", 100.0), ("atm", 101325.0), ("psi", 6894.757293168), ("mmHg", 133.322387415), ("mCE", 9806.65)],
            &[("nm", 1e-9), ("µm|um", 1e-6), ("mm", 1e-3), ("cm", 1e-2), ("dm", 0.1), ("m", 1.0), ("km", 1e3), ("in|po|pouce|pouces", 0.0254), ("ft|pied|pieds", 0.3048), ("yd", 0.9144), ("mi|mile|miles", 1609.344), ("nmi", 1852.0)],
            &[("mg", 1e-6), ("g", 1e-3), ("kg", 1.0), ("t", 1e3), ("lb|lbs", 0.45359237), ("oz", 0.028349523125)],
            &[("ms", 1e-3), ("s", 1.0), ("min", 60.0), ("h", 3600.0), ("j|jour|jours", 86400.0), ("semaine|semaines", 604800.0), ("an|ans", 31557600.0)],
            &[("mm2|mm²", 1e-6), ("cm2|cm²", 1e-4), ("m2|m²", 1.0), ("ha", 1e4), ("km2|km²", 1e6)],
            &[("mL|ml", 1e-6), ("cL|cl", 1e-5), ("dL|dl", 1e-4), ("L|l", 1e-3), ("hL|hl", 0.1), ("cm3|cm³", 1e-6), ("dm3|dm³", 1e-3), ("m3|m³", 1.0), ("gal", 0.003785411784)],
            &[("m/s", 1.0), ("km/h", 1.0 / 3.6), ("mph", 0.44704), ("kn|nœud|nœuds", 1852.0 / 3600.0)],
            &[("m3/s|m³/s", 1.0), ("m3/h|m³/h", 1.0 / 3600.0), ("L/s|l/s", 1e-3), ("L/min|l/min", 1e-3 / 60.0), ("L/h|l/h", 1e-3 / 3600.0)],
            &[("kg/s", 1.0), ("kg/h", 1.0 / 3600.0), ("t/h", 1000.0 / 3600.0), ("g/s", 1e-3)],
            &[("kWh/m2|kWh/m²", 3.6e6), ("MJ/m2|MJ/m²", 1e6), ("J/m2|J/m²", 1.0)],
            &[("bit", 0.125), ("o|octet|octets", 1.0), ("ko", 1e3), ("Mo", 1e6), ("Go", 1e9), ("To", 1e12), ("Kio", 1024.0), ("Mio", 1048576.0), ("Gio", 1073741824.0), ("Mbit", 125000.0), ("Gbit", 1.25e8)],
            &[("rad", 1.0), ("deg|°", PI / 180.0), ("tr", 2.0 * PI)],
        ];
        for (d, g) in groups.iter().enumerate() { for (names, f) in *g { for n in names.split('|') { u.insert(n, Unit { dim: d as u8, factor: *f, offset: 0.0 }); } } }
        for n in ["K"] { u.insert(n, Unit { dim: 99, factor: 1.0, offset: 0.0 }); }
        for n in ["°C", "C", "degC"] { u.insert(n, Unit { dim: 99, factor: 1.0, offset: 273.15 }); }
        for n in ["°F", "F", "degF"] { u.insert(n, Unit { dim: 99, factor: 5.0 / 9.0, offset: 459.67 * 5.0 / 9.0 }); }
        u
    })
}
/// La casse compte (mW et MW) ; sinon une correspondance unique sans la casse est acceptée.
fn unit(s: &str) -> Option<(&'static str, Unit)> {
    if let Some((k, u)) = units().get_key_value(s) { return Some((k, *u)) }
    let low = s.to_lowercase(); let mut near: Vec<_> = units().iter().filter(|(k, _)| k.to_lowercase() == low).collect();
    near.sort_by_key(|x| *x.0); let first = near.first()?;
    near.iter().all(|x| x.1 == first.1).then(|| (*first.0, *first.1))
}
fn convert(s: &str) -> Option<Answer> {
    for word in [" en ", " to ", " in ", " vers ", " a ", " -> ", " → ", "="] {
        let Some(at) = s.rfind(word) else { continue };
        let (left, right) = (s[..at].trim(), s[at + word.len()..].trim());
        let Some((name, to)) = unit(right) else { continue };
        // L'unité de départ est la fin la plus longue qui soit une unité connue, précédée d'un calcul valide.
        for (i, _) in left.char_indices().skip(1) {
            let Some((_, from)) = unit(left[i..].trim()).filter(|f| f.1.dim == to.dim) else { continue };
            let Some(v) = Parser::new(&left[..i]).parse() else { continue };
            let mut out = ((v * from.factor + from.offset) - to.offset) / to.factor;
            if from.offset != to.offset && out.abs() < 1e-9 { out = 0.0 }
            return out.is_finite().then(|| Answer { text: format!("{} {name}", format(out, true)), copy: format(out, false) });
        }
    }
    None
}

/// Analyse descendante : + - × ÷ ^ %, parenthèses, fonctions usuelles (angles en radians).
struct Parser { c: Vec<char>, i: usize, depth: usize, ops: usize }
impl Parser {
    fn new(s: &str) -> Self { Parser { c: s.chars().filter(|c| !matches!(c, ' ' | '\u{a0}' | '\u{202f}')).collect(), i: 0, depth: 0, ops: 0 } }
    fn parse(&mut self) -> Option<f64> { let v = self.sum()?; (self.i == self.c.len()).then_some(v) }
    fn peek(&self) -> Option<char> { self.c.get(self.i).copied() }
    fn take(&mut self, set: &str) -> Option<char> { let p = self.peek().filter(|p| set.contains(*p))?; self.i += 1; Some(p) }
    fn sum(&mut self) -> Option<f64> {
        let mut v = self.product()?;
        while let Some(op) = self.take("+-−") { let r = self.product()?; self.ops += 1; v = if op == '+' { v + r } else { v - r } }
        Some(v)
    }
    fn product(&mut self) -> Option<f64> {
        let mut v = self.signed()?;
        loop {
            if let Some(op) = self.take("*×·/÷:") { let r = self.signed()?; self.ops += 1; v = if "*×·".contains(op) { v * r } else { v / r } }
            else if self.peek().is_some_and(|p| p == '(' || p.is_alphabetic() || p == '√') {
                let start = self.i; let r = self.power()?;
                if self.i - start > 1 || self.c[start] == 'π' { self.ops += 1 }     // « 5 g » reste une recherche, « 5*g » un calcul
                v *= r
            } else { return Some(v) }
        }
    }
    fn signed(&mut self) -> Option<f64> {
        if self.depth >= 200 { return None }
        self.depth += 1;
        let v = if self.take("-−").is_some() { self.signed().map(|v| -v) } else if self.take("+").is_some() { self.signed() } else { self.power() };
        self.depth -= 1; v
    }
    fn power(&mut self) -> Option<f64> {
        let mut v = self.atom()?;
        while let Some(o) = self.take("%²³") { v = match o { '%' => v / 100.0, '²' => v * v, _ => v * v * v }; self.ops += 1 }
        if self.take("^").is_none() { return Some(v) }
        let e = self.signed()?; self.ops += 1; Some(v.powf(e))
    }
    fn atom(&mut self) -> Option<f64> {
        if self.take("(").is_some() { let v = self.sum()?; self.take(")")?; return Some(v) }
        if self.take("√").is_some() { self.ops += 1; return self.power().map(f64::sqrt) }
        if self.peek()?.is_alphabetic() { self.word() } else { self.number() }
    }
    fn number(&mut self) -> Option<f64> {
        let mut s = String::new(); let mut dot = false;
        while let Some(p) = self.peek() { if p.is_ascii_digit() { s.push(p) } else if (p == ',' || p == '.') && !dot { dot = true; s.push('.') } else { break } self.i += 1 }
        if !s.contains(|c: char| c.is_ascii_digit()) { return None }
        if self.peek().is_some_and(|p| p == 'e' || p == 'E') {
            let (mut j, mut e) = (self.i + 1, String::from("e"));
            if let Some(c) = self.c.get(j).filter(|c| "+-".contains(**c)) { e.push(*c); j += 1 }
            let start = j; while let Some(c) = self.c.get(j).filter(|c| c.is_ascii_digit()) { e.push(*c); j += 1 }
            if j > start { s += &e; self.i = j }
        }
        s.parse().ok()
    }
    fn word(&mut self) -> Option<f64> {
        let mut w = String::new();
        while let Some(p) = self.peek().filter(|p| p.is_alphabetic() || (p.is_numeric() && ["log", "eps", "ε", "mu", "μ", "log1"].contains(&w.as_str()))) { w.push(p); self.i += 1 }
        let call = self.peek() == Some('(');
        if (!call || ["R", "F", "G", "c", "h", "g"].contains(&w.as_str())) && let Some(k) = constant(&w) { if w.chars().count() > 1 { self.ops += 1 } return Some(k) }
        let f: fn(f64) -> f64 = match w.to_lowercase().as_str() {
            "pi" | "π" => { self.ops += 1; return Some(PI) } "e" => return Some(std::f64::consts::E),
            "sqrt" | "racine" => f64::sqrt, "sin" => f64::sin, "cos" => f64::cos, "tan" => f64::tan, "asin" => f64::asin, "acos" => f64::acos, "atan" => f64::atan,
            "ln" => f64::ln, "log" | "log10" => f64::log10, "exp" => f64::exp, "abs" => f64::abs, _ => return None };
        self.take("(")?; let v = self.sum()?; self.take(")")?; self.ops += 1; Some(f(v))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn t(s: &str) -> String { answer(s).map_or("rien".into(), |a| a.text.replace('\u{202f}', " ")) }
    #[test] fn calculs() {
        for (q, r) in [("12*3,5", "42"), ("2(3+4)", "14"), ("2^10", "1 024"), ("-2^2", "-4"), ("1/3", "0,3333333333"), ("20%*150", "30"), ("√16+1", "5"), ("sin(pi/2)", "1"), ("1e3*2", "2 000"), ("racine(2)^2", "2"),
            ("0,1+0,2", "0,3"), ("5²", "25"), ("log10(1000)", "3"), ("1234567,5*2", "2 469 135"), ("1e20*3", "3E20"), ("2^-2", "0,25")] { assert_eq!(t(q), r, "{q}"); }
    }
    #[test] fn conversions() {
        for (q, r) in [("5 kWh en MJ", "18 MJ"), ("230*16 W en kW", "3,68 kW"), ("32 °F en °C", "0 °C"), ("100 km/h en m/s", "27,77777778 m/s"), ("1 bar en Pa", "100 000 Pa"), ("2 gio en mio", "2 048 Mio"), ("1 mW en W", "0,001 W")] { assert_eq!(t(q), r, "{q}"); }
    }
    #[test] fn pas_des_calculs() { for q in ["firefox", "g", "5", "5 g", "e", "", "(", "3+", "1/0", "word 2024", "5 kWh en m"] { assert_eq!(t(q), "rien", "{q}"); } assert_eq!(t(&"(".repeat(9000)), "rien"); assert_eq!(t(&"-".repeat(9000)), "rien"); }
}
