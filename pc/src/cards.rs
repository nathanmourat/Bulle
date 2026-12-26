//! Fiches de révision et paquets Anki (.apkg).
use crate::{i18n::tr, store, todo::now};
use chrono::{Duration, NaiveDateTime};
use rusqlite::{Connection, OpenFlags, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha1::Sha1;
use sha2::{Digest, Sha256};
use std::{collections::{BTreeMap, BTreeSet, HashMap}, fs::File, io::{Read, Write}, path::Path};

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(default)]
pub struct Card { pub id: u64, pub deck: String, pub front: String, pub back: String, pub pic: String, pub pic_back: String, pub origin: String, pub step: f64, pub ease: f64, pub next: NaiveDateTime }
impl Default for Card { fn default() -> Self { Card { id: store::id(), deck: String::new(), front: String::new(), back: String::new(), pic: String::new(), pic_back: String::new(), origin: String::new(), step: 0.0, ease: 2.5, next: now() } } }
impl Card {
    /// 0 oublié, 1 difficile, 2 bien, 3 facile. L'écart grandit avec la facilité de la fiche.
    pub fn grade(&mut self, g: u8, now: NaiveDateTime) {
        self.step = match g { 0 => 0.0, 1 => (self.step * 1.2).max(1.0), 2 => if self.step < 1.0 { 1.0 } else if self.step < 2.0 { 3.0 } else { self.step * self.ease }, _ => if self.step < 1.0 { 4.0 } else { self.step * self.ease * 1.3 } }.min(3650.0);
        self.ease = (self.ease + [-0.2, -0.15, 0.0, 0.15][g.min(3) as usize]).clamp(1.3, 3.0);
        self.next = now + if g == 0 { Duration::minutes(10) } else { Duration::minutes((self.step * 1440.0) as i64) };
    }
}
#[derive(Serialize, Deserialize, Default)]
#[serde(transparent)]
pub struct Cards { pub list: Vec<Card> }
impl Cards {
    pub fn load() -> Self { store::load("fiches") }
    pub fn save(&self) { store::save("fiches", self) }
    pub fn decks(&self) -> Vec<String> { self.list.iter().map(|c| c.deck.clone()).collect::<BTreeSet<_>>().into_iter().collect() }
    pub fn due(&self, deck: Option<&str>, now: NaiveDateTime) -> Vec<u64> { let mut l: Vec<_> = self.list.iter().filter(|c| c.next <= now && deck.is_none_or(|d| c.deck == d)).collect(); l.sort_by_key(|c| c.next); l.iter().map(|c| c.id).collect() }
    /// Ajoute les nouvelles fiches. Celles déjà connues changent de texte et gardent leur avance.
    pub fn merge(&mut self, new: Vec<Card>) -> (usize, usize) {
        let mut at: HashMap<String, usize> = self.list.iter().enumerate().filter(|c| !c.1.origin.is_empty()).map(|(i, c)| (c.origin.clone(), i)).collect(); let (mut n, mut m) = (0, 0);
        for c in new {
            if let Some(i) = at.get(&c.origin) { let o = &mut self.list[*i]; if (&o.front, &o.back, &o.pic, &o.pic_back) != (&c.front, &c.back, &c.pic, &c.pic_back) { m += 1; o.front = c.front; o.back = c.back; o.pic = c.pic; o.pic_back = c.pic_back } }
            else { at.insert(c.origin.clone(), self.list.len()); self.list.push(c); n += 1 }
        }
        (n, m)
    }
}

// MARK: Modèles de cartes

/// Remplit un modèle : {{Champ}}, {{#Champ}}…{{/Champ}}, {{^Champ}}…{{/Champ}}, {{cloze:Champ}}.
fn fill(t: &str, f: &HashMap<String, String>, card: i64, back: bool) -> String {
    let mut s = t.to_string(); let mut from = 0;
    while let Some(a) = s[from..].find("{{").map(|a| a + from) {
        let Some(b) = s[a..].find("}}").map(|b| b + a) else { break };
        let tag = s[a + 2..b].trim().to_string(); let after = b + 2;
        match tag.chars().next() {
            Some(k @ ('#' | '^')) => {
                let name = tag[1..].trim().to_string(); let Some((c, d)) = closing(&s, after, &name) else { s.replace_range(a..after, ""); continue };
                let full = match name.strip_prefix('c').and_then(|n| n.parse::<i64>().ok()) { Some(n) => n == card + 1, None => f.get(&name).is_some_and(|v| v.contains("<img") || !plain(v).is_empty()) };
                let inner = if (k == '#') == full { s[after..c].to_string() } else { String::new() }; s.replace_range(a..d, &inner);
            }
            _ => {
                let p: Vec<&str> = tag.split(':').map(str::trim).collect(); let v = f.get(*p.last().unwrap_or(&"")).cloned().unwrap_or_default();
                let v = if p.contains(&"cloze") { cloze(&v, card + 1, back) } else { v }; from = a + v.len(); s.replace_range(a..after, &v);
            }
        }
    }
    s
}
fn closing(s: &str, from: usize, name: &str) -> Option<(usize, usize)> {
    let mut i = from;
    while let Some(a) = s[i..].find("{{/").map(|a| a + i) { let b = s[a..].find("}}")? + a; if s[a + 3..b].trim() == name { return Some((a, b + 2)) } i = b + 2 }
    None
}
/// « La {{c1::Terre::planète}} tourne » : le trou de la carte devient […] ou [planète]. Le plus profond d'abord.
fn cloze(s: &str, n: i64, back: bool) -> String {
    let mut out = s.to_string(); let mut end = 0;
    while let Some(b) = out[end..].find("}}").map(|b| b + end) {
        let Some(a) = out[..b].rfind("{{c") else { end = b + 2; continue };
        let Some((k, body)) = out[a + 3..b].split_once("::").and_then(|(k, r)| Some((k.parse::<i64>().ok()?, r.to_string()))) else { end = b + 2; continue };
        let mut p = body.split("::"); let word = p.next().unwrap_or("").to_string();
        let r = if k != n { word } else if back { format!("[{word}]") } else { format!("[{}]", p.next().unwrap_or("…")) };
        out.replace_range(a..b + 2, &r); end = a;
    }
    out
}
/// Texte lisible d'un morceau de HTML.
pub fn plain(h: &str) -> String {
    let mut out = String::new(); let mut i = 0; let low = h.to_ascii_lowercase();
    while i < h.len() {
        let r = &h[i..];
        if let Some(t) = ["style", "script"].iter().find(|t| low[i..].starts_with(&format!("<{t}"))) { let end = format!("</{t}>"); i = low[i..].find(&end).map_or(h.len(), |e| i + e + end.len()); continue }
        if (r.starts_with("[sound:") || r.starts_with("[anki:")) && let Some(e) = r.find(']') { i += e + 1; continue }
        if r.starts_with('<') && let Some(e) = r.find('>') {
            let name: String = low[i + 1..i + e].trim_start_matches('/').chars().take_while(char::is_ascii_alphanumeric).collect();
            if ["br", "div", "p", "li", "tr", "hr", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6"].contains(&name.as_str()) { out.push('\n') }
            i += e + 1; continue
        }
        if r.starts_with('&') && let Some(e) = r.find(';').filter(|e| *e < 10) {
            let c = match &r[1..e] { "nbsp" => Some(' '), "lt" => Some('<'), "gt" => Some('>'), "quot" => Some('"'), "amp" => Some('&'), "apos" => Some('\''),
                x => x.strip_prefix('#').and_then(|x| match x.strip_prefix('x') { Some(h) => u32::from_str_radix(h, 16).ok(), None => x.parse().ok() }).and_then(char::from_u32) };
            if let Some(c) = c { out.push(c); i += e + 1; continue }
        }
        let c = r.chars().next().unwrap(); out.push(if c == '\n' || c == '\r' { ' ' } else { c }); i += c.len_utf8();
    }
    out.lines().map(str::trim).filter(|l| !l.is_empty()).collect::<Vec<_>>().join("\n")
}
fn picture(h: &str) -> Option<String> {
    let low = h.to_ascii_lowercase(); let a = low.find("<img")?; let e = h[a..].find('>').map_or(h.len(), |e| a + e); let s = low[a..e].find("src")? + a + 3;
    let v = h[s..e].trim_start().strip_prefix('=')?.trim_start(); let q = v.chars().next()?;
    let v = if q == '"' || q == '\'' { v[1..].split(q).next()? } else { v.split_whitespace().next()? };
    let b = v.as_bytes(); let (mut out, mut i) = (vec![], 0);
    while i < b.len() { if b[i] == b'%' && let Some(x) = v.get(i + 1..i + 3).and_then(|x| u8::from_str_radix(x, 16).ok()) { out.push(x); i += 3 } else { out.push(b[i]); i += 1 } }
    String::from_utf8(out).ok()
}

// MARK: Lecture

const MOST: u64 = 1 << 30;
fn unzstd(b: Vec<u8>) -> Option<Vec<u8>> {
    if !b.starts_with(&[0x28, 0xB5, 0x2F, 0xFD]) { return Some(b) }
    let mut out = vec![]; ruzstd::decoding::StreamingDecoder::new(b.as_slice()).ok()?.take(MOST).read_to_end(&mut out).ok()?; Some(out)
}
/// Champs d'un message Protocol Buffers : le strict nécessaire pour lire les paquets récents.
fn proto(b: &[u8]) -> Vec<(u64, u64, &[u8])> {
    let (mut i, mut out) = (0, vec![]);
    let num = |i: &mut usize| { let (mut v, mut s) = (0u64, 0); while *i < b.len() && s < 63 { let x = b[*i]; *i += 1; v |= ((x & 127) as u64) << s; if x < 128 { return Some(v) } s += 7 } None };
    while i < b.len() {
        let Some(k) = num(&mut i) else { break };
        match k & 7 {
            0 => { let Some(v) = num(&mut i) else { break }; out.push((k >> 3, v, &b[..0])) }
            2 => { let Some(n) = num(&mut i).map(|n| n as usize).filter(|n| *n <= b.len() - i) else { break }; out.push((k >> 3, 0, &b[i..i + n])); i += n }
            1 => i += 8, 5 => i += 4, _ => break,
        }
    }
    out
}
fn ptext(b: &[u8], f: u64) -> String { proto(b).iter().rev().find(|x| x.0 == f).map(|x| String::from_utf8_lossy(x.2).into_owned()).unwrap_or_default() }

#[derive(Default)]
struct Kind { fields: Vec<String>, cloze: bool, faces: HashMap<i64, (String, String)> }

/// Rien n'est déplié sur le disque, sauf la base, sous un nom choisi par Bulle : un paquet piégé ne peut écrire nulle part.
pub fn read(from: &Path, pictures: &Path) -> Result<Vec<Card>, String> {
    let bad = || tr("Ce fichier n'est pas un paquet Anki.").to_string(); let broken = |_| tr("Ce paquet est abîmé ou d'un format inconnu.").to_string();
    let mut zip = zip::ZipArchive::new(File::open(from).map_err(|e| e.to_string())?).map_err(|_| bad())?;
    let mut get = |n: &str| -> Option<Vec<u8>> { let f = zip.by_name(n).ok()?; let mut b = vec![]; f.take(MOST).read_to_end(&mut b).ok()?; Some(b) };
    let recent = get("collection.anki21b"); let new = recent.is_some();
    let base = recent.and_then(unzstd).or_else(|| get("collection.anki21")).or_else(|| get("collection.anki2")).ok_or_else(bad)?;
    let tmp = std::env::temp_dir().join(format!("bulle-anki-{:x}.db", store::id())); std::fs::write(&tmp, base).map_err(|e| e.to_string())?;
    let r = (|| {
        let db = Connection::open_with_flags(&tmp, OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX).map_err(broken)?;
        // Les noms de l'Anki récent se trient avec une règle à lui.
        let _ = db.create_collation("unicase", |a, b| a.to_lowercase().cmp(&b.to_lowercase()));
        let mut names: HashMap<String, String> = HashMap::new();
        if let Some(m) = get("media") {
            if new { for (i, e) in proto(&unzstd(m).unwrap_or_default()).iter().filter(|e| e.0 == 1).enumerate() { names.insert(ptext(e.2, 1), i.to_string()); } }
            else if let Ok(j) = serde_json::from_slice::<HashMap<String, String>>(&m) { for (k, v) in j { if k.bytes().all(|b| b.is_ascii_digit()) { names.insert(v, k); } } }
        }
        let made: i64 = db.query_row("SELECT crt FROM col", [], |r| r.get(0)).map_err(broken)?;
        let (mut kinds, mut decks): (HashMap<i64, Kind>, HashMap<i64, String>) = Default::default();
        if new {
            let mut each = |sql: &str, f: &mut dyn FnMut(&rusqlite::Row) -> rusqlite::Result<()>| -> Result<(), String> { let mut s = db.prepare(sql).map_err(broken)?; let mut r = s.query([]).map_err(broken)?; while let Some(x) = r.next().map_err(broken)? { f(x).map_err(broken)? } Ok(()) };
            each("SELECT id, config FROM notetypes", &mut |r| { let c: Vec<u8> = r.get(1)?; kinds.insert(r.get(0)?, Kind { cloze: proto(&c).iter().any(|x| x.0 == 1 && x.1 == 1), ..Default::default() }); Ok(()) })?;
            each("SELECT ntid, name FROM fields ORDER BY ntid, ord", &mut |r| { if let Some(k) = kinds.get_mut(&r.get(0)?) { k.fields.push(r.get(1)?) } Ok(()) })?;
            each("SELECT ntid, ord, config FROM templates", &mut |r| { let c: Vec<u8> = r.get(2)?; if let Some(k) = kinds.get_mut(&r.get(0)?) { k.faces.insert(r.get(1)?, (ptext(&c, 1), ptext(&c, 2))); } Ok(()) })?;
            each("SELECT id, name FROM decks", &mut |r| { decks.insert(r.get(0)?, r.get::<_, String>(1)?.replace('\u{1f}', "::")); Ok(()) })?;
        } else {
            let col = |c: &str| -> HashMap<String, Value> { db.query_row(&format!("SELECT {c} FROM col"), [], |r| r.get::<_, String>(0)).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default() };
            let text = |v: &Value, k: &str| v[k].as_str().unwrap_or("").to_string();
            for (k, m) in col("models") {
                let Ok(id) = k.parse() else { continue }; let none = vec![]; let mut f: Vec<&Value> = m["flds"].as_array().unwrap_or(&none).iter().collect(); f.sort_by_key(|x| x["ord"].as_i64());
                kinds.insert(id, Kind { fields: f.iter().map(|x| text(x, "name")).collect(), cloze: m["type"] == 1, faces: m["tmpls"].as_array().unwrap_or(&none).iter().map(|t| (t["ord"].as_i64().unwrap_or(0), (text(t, "qfmt"), text(t, "afmt")))).collect() });
            }
            for (k, d) in col("decks") { if let Ok(id) = k.parse() { decks.insert(id, text(&d, "name")); } }
        }
        let mut used: HashMap<String, String> = HashMap::new();
        let mut image = |h: &str| -> String {
            let Some((n, f)) = picture(h).and_then(|n| names.get(&n).map(|f| (n, f.clone()))) else { return String::new() }; if let Some(u) = used.get(&n) { return u.clone() }
            let Some(d) = get(&f).and_then(unzstd) else { return String::new() }; let Ok(kind) = image::guess_format(&d) else { return String::new() };
            // Nom tiré du contenu : deux paquets peuvent avoir chacun leur « image1.png ».
            let name = format!("{}.{}", hex(&Sha256::digest(&d)[..10]), kind.extensions_str().first().unwrap_or(&"png")); let _ = std::fs::create_dir_all(pictures);
            if std::fs::write(pictures.join(&name), d).is_err() { return String::new() } used.insert(n, name.clone()); name
        };
        let mut st = db.prepare("SELECT n.guid, n.mid, n.flds, c.ord, c.did, c.type, c.due, c.ivl, c.factor, c.odid, c.odue FROM cards c JOIN notes n ON n.id = c.nid ORDER BY c.id").map_err(broken)?;
        let mut rows = st.query([]).map_err(broken)?; let mut out = vec![];
        while let Some(r) = rows.next().map_err(broken)? {
            let int = |i: usize| r.get::<_, i64>(i).unwrap_or(0); let Some(k) = kinds.get(&int(1)) else { continue }; let ord = int(3); let Some(face) = k.faces.get(&if k.cloze { 0 } else { ord }) else { continue };
            let flds: String = r.get(2).map_err(broken)?; let f: HashMap<String, String> = k.fields.iter().cloned().zip(flds.split('\u{1f}').map(String::from)).collect();
            let q = fill(&face.0, &f, ord, false); let a = fill(&face.1.replace("{{FrontSide}}", ""), &f, ord, true);
            let mut c = Card { deck: decks.get(&if int(9) != 0 { int(9) } else { int(4) }).cloned().unwrap_or("Anki".into()), front: plain(&q), back: plain(&a), pic: image(&q), pic_back: image(&a), origin: format!("{}:{ord}", r.get::<_, String>(0).unwrap_or_default()), ..Default::default() };
            if c.front.is_empty() && c.pic.is_empty() { continue }
            // Une carte déjà apprise garde son avance : intervalle, facilité et prochaine date.
            if int(5) == 2 && int(7) > 0 { c.step = int(7) as f64; c.ease = (int(8) as f64 / 1000.0).clamp(1.3, 3.0); let due = if int(9) != 0 { int(10) } else { int(6) }; if let Some(d) = chrono::DateTime::from_timestamp(made.saturating_add(due.saturating_mul(86_400)), 0) { c.next = d.with_timezone(&chrono::Local).naive_local() } }
            out.push(c);
        }
        if out.len() == 1 && out[0].front.contains("Anki 2.1") { return Err(tr("Ce paquet demande une version plus récente de Bulle.").into()) }
        Ok(out)
    })();
    let _ = std::fs::remove_file(&tmp); r
}
fn hex(b: &[u8]) -> String { b.iter().map(|x| format!("{x:02x}")).collect() }

// MARK: Écriture

/// Écrit dans le format que toutes les versions d'Anki ouvrent.
pub fn write(l: &[&Card], to: &Path, pictures: &Path, now: NaiveDateTime) -> Result<(), String> {
    let e = |e: rusqlite::Error| e.to_string(); let local = |d: NaiveDateTime| d.and_local_timezone(chrono::Local).earliest().map_or(d.and_utc().timestamp(), |x| x.timestamp());
    let (s, day) = (local(now), local(now.date().and_time(Default::default()))); let model: i64 = 1_735_200_000_001;
    let number = |t: &str| Sha256::digest(t)[..5].iter().fold(0i64, |a, b| a << 8 | *b as i64) + 1_600_000_000_000;      // le même paquet garde le même numéro
    let html = |t: &str, p: &str| t.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;").replace('\n', "<br>") + &if p.is_empty() { String::new() } else { format!("<br><img src=\"{p}\">") };
    let name = |c: &Card| if c.deck.is_empty() { "Bulle".to_string() } else { c.deck.clone() }; let names: BTreeSet<String> = l.iter().map(|c| name(c)).collect();
    let deck = |id: i64, n: &str| json!({"id": id, "name": n, "desc": "", "conf": 1, "dyn": 0, "collapsed": false, "extendNew": 10, "extendRev": 50, "mod": s, "usn": -1, "lrnToday": [0, 0], "newToday": [0, 0], "revToday": [0, 0], "timeToday": [0, 0]});
    let mut decks = serde_json::Map::from_iter([("1".to_string(), deck(1, "Default"))]); for n in &names { decks.insert(number(n).to_string(), deck(number(n), n)); }
    let field = |n: &str, o: i64| json!({"name": n, "ord": o, "font": "Arial", "size": 20, "media": [], "rtl": false, "sticky": false});
    let models = json!({model.to_string(): {"id": model, "name": "Bulle", "type": 0, "mod": s, "usn": -1, "sortf": 0, "did": number(names.first().map_or("Bulle", |n| n)), "tags": [], "vers": [], "latexPre": "\\documentclass[12pt]{article}\n\\begin{document}\n", "latexPost": "\\end{document}", "req": [[0, "any", [0]]],
        "css": ".card { font-family: Arial; font-size: 20px; text-align: center; }", "flds": [field("Recto", 0), field("Verso", 1)], "tmpls": [{"name": "Carte 1", "ord": 0, "qfmt": "{{Recto}}", "afmt": "{{FrontSide}}\n\n<hr id=answer>\n\n{{Verso}}", "bqfmt": "", "bafmt": "", "did": null}]}});
    let conf = json!({"activeDecks": [1], "addToCur": true, "collapseTime": 1200, "curDeck": 1, "curModel": model.to_string(), "dueCounts": true, "estTimes": true, "newBury": true, "newSpread": 0, "nextPos": l.len() + 1, "sortBackwards": false, "sortType": "noteFld", "timeLim": 0});
    let dconf = json!({"1": {"id": 1, "name": "Default", "autoplay": true, "maxTaken": 60, "mod": 0, "replayq": true, "timer": 0, "usn": 0, "lapse": {"delays": [10], "leechAction": 0, "leechFails": 8, "minInt": 1, "mult": 0},
        "new": {"bury": true, "delays": [1, 10], "initialFactor": 2500, "ints": [1, 4, 7], "order": 1, "perDay": 20, "separate": true}, "rev": {"bury": true, "ease4": 1.3, "fuzz": 0.05, "ivlFct": 1, "maxIvl": 36500, "minSpace": 1, "perDay": 100}}});
    let tmp = std::env::temp_dir().join(format!("bulle-anki-{:x}.db", store::id()));
    let r = (|| {
        let mut db = Connection::open(&tmp).map_err(e)?; db.execute_batch(SCHEMA).map_err(e)?; let tx = db.transaction().map_err(e)?;
        tx.execute("INSERT INTO col VALUES(1,?,?,?,11,0,0,0,?,?,?,?,'{}')", params![day, s * 1000, s * 1000, conf.to_string(), models.to_string(), Value::Object(decks).to_string(), dconf.to_string()]).map_err(e)?;
        for (i, c) in l.iter().enumerate() {
            let (id, a, b) = (s * 1000 + i as i64, html(&c.front, &c.pic), html(&c.back, &c.pic_back)); let first = plain(&a); let sum = Sha1::digest(&first)[..4].iter().fold(0i64, |a, b| a << 8 | *b as i64);
            let guid = if c.origin.is_empty() { format!("bulle{:x}", c.id) } else { c.origin.clone() }; let learnt = c.step >= 1.0; let due = if learnt { ((local(c.next) - day) / 86_400).max(0) } else { i as i64 + 1 };
            tx.execute("INSERT INTO notes VALUES(?,?,?,?,-1,'',?,?,?,0,'')", params![id, guid, model, s, format!("{a}\u{1f}{b}"), first, sum]).map_err(e)?;
            let q = if learnt { 2 } else { 0 }; tx.execute("INSERT INTO cards VALUES(?,?,?,0,?,-1,?,?,?,?,?,?,0,0,0,0,0,'')", params![id, id, number(&name(c)), s, q, q, due, if learnt { c.step.round() as i64 } else { 0 }, if learnt { (c.ease * 1000.0) as i64 } else { 0 }, learnt as i64]).map_err(e)?;
        }
        tx.commit().map_err(e)?; drop(db);
        let io = |e: std::io::Error| e.to_string(); let zi = |e: zip::result::ZipError| e.to_string(); let opt = zip::write::SimpleFileOptions::default(); let mut z = zip::ZipWriter::new(std::io::Cursor::new(vec![]));
        z.start_file("collection.anki2", opt).map_err(zi)?; z.write_all(&std::fs::read(&tmp).map_err(io)?).map_err(io)?;
        let mut media = BTreeMap::new();
        for p in l.iter().flat_map(|c| [&c.pic, &c.pic_back]).filter(|p| !p.is_empty()).collect::<BTreeSet<_>>() {
            // Seulement un nom de fichier : une image ne peut pas désigner un autre endroit du disque.
            if Path::new(p).file_name().is_none_or(|n| n != p.as_str()) { continue } let Ok(b) = std::fs::read(pictures.join(p)) else { continue };
            let k = media.len().to_string(); z.start_file(&k, opt).map_err(zi)?; z.write_all(&b).map_err(io)?; media.insert(k, p.clone());
        }
        z.start_file("media", opt).map_err(zi)?; z.write_all(json!(media).to_string().as_bytes()).map_err(io)?;
        store::write(to, &z.finish().map_err(zi)?.into_inner()).map_err(io)
    })();
    let _ = std::fs::remove_file(&tmp); r
}
const SCHEMA: &str = "
CREATE TABLE col (id integer primary key, crt integer not null, mod integer not null, scm integer not null, ver integer not null, dty integer not null, usn integer not null, ls integer not null, conf text not null, models text not null, decks text not null, dconf text not null, tags text not null);
CREATE TABLE notes (id integer primary key, guid text not null, mid integer not null, mod integer not null, usn integer not null, tags text not null, flds text not null, sfld integer not null, csum integer not null, flags integer not null, data text not null);
CREATE TABLE cards (id integer primary key, nid integer not null, did integer not null, ord integer not null, mod integer not null, usn integer not null, type integer not null, queue integer not null, due integer not null, ivl integer not null, factor integer not null, reps integer not null, lapses integer not null, left integer not null, odue integer not null, odid integer not null, flags integer not null, data text not null);
CREATE TABLE revlog (id integer primary key, cid integer not null, usn integer not null, ease integer not null, ivl integer not null, lastIvl integer not null, factor integer not null, time integer not null, type integer not null);
CREATE TABLE graves (usn integer not null, oid integer not null, type integer not null);
CREATE INDEX ix_notes_usn on notes (usn); CREATE INDEX ix_cards_usn on cards (usn); CREATE INDEX ix_revlog_usn on revlog (usn); CREATE INDEX ix_cards_nid on cards (nid); CREATE INDEX ix_cards_sched on cards (did, queue, due); CREATE INDEX ix_revlog_cid on revlog (cid); CREATE INDEX ix_notes_csum on notes (csum);";

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn modeles() {
        let f = HashMap::from([("Q".to_string(), "Capitale ?".to_string()), ("Vide".into(), "<br>".into()), ("T".into(), "La {{c1::Terre::planète}} et la {{c2::Lune}}".into())]);
        assert_eq!(fill("{{#Vide}}non{{/Vide}}{{^Vide}}oui {{/Vide}}{{Q}}", &f, 0, false), "oui Capitale ?");
        assert_eq!(fill("{{cloze:T}}", &f, 0, false), "La [planète] et la Lune"); assert_eq!(fill("{{cloze:T}}", &f, 1, true), "La Terre et la [Lune]");
        assert_eq!(cloze("{{c1::a {{c2::b}}}}", 2, false), "a […]"); assert_eq!(fill("{{#Q}}ouvert", &f, 0, false), "ouvert");
        assert_eq!(plain("<style>x{}</style>A<br>B &amp; C &#233;[sound:a.mp3]<div>D</div>"), "A\nB & C é\nD"); assert_eq!(picture("<IMG class=a src=\"mon%20image.png\">").as_deref(), Some("mon image.png"));
        for s in ["{{", "}}", "{{c1::", "<", "&", "&#x", "<img src=", "{{#a}}{{/b}}", "é<é&é;"] { plain(s); cloze(s, 1, true); fill(s, &f, 0, true); picture(s); }
    }
    #[test] fn aller_retour() {
        let d = std::env::temp_dir().join(format!("bulle-essai-{:x}", store::id())); let (a, b) = (d.join("a"), d.join("b")); std::fs::create_dir_all(&a).unwrap();
        let mut png = std::io::Cursor::new(vec![]); image::RgbaImage::from_pixel(4, 4, image::Rgba([200, 30, 30, 255])).write_to(&mut png, image::ImageFormat::Png).unwrap(); std::fs::write(a.join("rouge.png"), png.into_inner()).unwrap();
        let n = now(); let learnt = Card { deck: "Énergie::PV".into(), front: "Rendement < 25 % & plus\n?".into(), back: "Oui".into(), step: 12.0, ease: 2.3, next: n + Duration::days(5), ..Default::default() };
        let pic = Card { front: "Couleur ?".into(), back: "Rouge".into(), pic: "rouge.png".into(), pic_back: "../secret".into(), ..Default::default() }; let f = d.join("x.apkg");
        write(&[&learnt, &pic], &f, &a, n).unwrap(); let l = read(&f, &b).unwrap(); assert_eq!(l.len(), 2);
        assert_eq!((l[0].deck.as_str(), l[0].front.as_str(), l[0].back.as_str(), l[0].step, l[0].ease), ("Énergie::PV", "Rendement < 25 % & plus\n?", "Oui", 12.0, 2.3)); assert!((l[0].next.date() - (n + Duration::days(5)).date()).num_days().abs() <= 1);
        assert_eq!(l[1].deck, "Bulle"); assert!(b.join(&l[1].pic).exists() && l[1].pic_back.is_empty());
        let mut c = Cards { list: l.clone() }; let mut again = l; again[0].back = "Non".into(); again[0].step = 0.0; assert_eq!(c.merge(again), (0, 1)); assert_eq!((c.list[0].back.as_str(), c.list[0].step), ("Non", 12.0));
        std::fs::write(&f, b"pas un zip").unwrap(); assert!(read(&f, &b).is_err()); std::fs::remove_dir_all(d).unwrap();
    }
    #[test] fn revision() { let n = now(); let mut c = Card::default(); c.grade(2, n); assert_eq!(c.step, 1.0); c.grade(2, n); assert_eq!(c.step, 3.0); c.grade(2, n); assert_eq!(c.step, 7.5); c.grade(0, n); assert_eq!((c.step, c.next), (0.0, n + Duration::minutes(10))); assert!(c.ease < 2.5); for _ in 0..50 { c.grade(3, n) } assert_eq!(c.step, 3650.0); }
}
