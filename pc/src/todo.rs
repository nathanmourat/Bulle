//! Tâches, projets, diagramme de Gantt et placement des séances.
use crate::{store, when};
use chrono::{Duration, Local, NaiveDate, NaiveDateTime, Timelike};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};

pub fn now() -> NaiveDateTime { Local::now().naive_local().with_nanosecond(0).unwrap() }

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(default)]
pub struct Todo { pub id: u64, pub title: String, pub project: String, pub level: i8, pub minutes: u32, pub start: Option<NaiveDate>, pub due: Option<NaiveDateTime>, pub done: Option<NaiveDateTime>, pub after: Vec<u64>, pub slots: Vec<(NaiveDateTime, NaiveDateTime)>, pub made: NaiveDateTime }
impl Default for Todo { fn default() -> Self { Todo { id: store::id(), title: String::new(), project: String::new(), level: 0, minutes: 0, start: None, due: None, done: None, after: vec![], slots: vec![], made: now() } } }

impl Todo {
    pub fn length(&self) -> i64 { if self.minutes > 0 { self.minutes as i64 } else { 60 } }
    pub fn late(&self, now: NaiveDateTime) -> bool { self.done.is_none() && self.due.is_some_and(|d| d < now) }
    /// « Rapport thermique vendredi 17h pendant 2h30 !! #Stage »
    pub fn parse(raw: &str, now: NaiveDateTime) -> Todo {
        let mut t = Todo { made: now, ..Default::default() }; let mut keep: Vec<&str> = vec![]; let w: Vec<&str> = raw.split_whitespace().collect(); let mut i = 0;
        while i < w.len() {
            let low = w[i].to_lowercase();
            if t.project.is_empty() && w[i].len() > 1 && let Some(p) = w[i].strip_prefix('#') { t.project = p.replace('_', " "); i += 1; continue }
            if w[i] == "!" || w[i] == "!!" { t.level = w[i].len() as i8; i += 1; continue }
            if t.minutes == 0 {
                let long = ["pendant", "durée", "for", "durante"].contains(&low.as_str());
                if let Some((m, n)) = w.get(i + long as usize).and_then(|a| span(a, w.get(i + 1 + long as usize).copied(), long)) { t.minutes = m; i += n + long as usize; continue }
            }
            keep.push(w[i]); i += 1;
        }
        let s = keep.join(" ");
        match when::parse(&s, now).filter(|f| !f.title.is_empty()) {
            Some(f) => { t.title = f.title; t.due = Some(if f.all_day { f.at.date().and_hms_opt(23, 59, 0).unwrap() } else { f.at }) }
            None => t.title = s,
        }
        t
    }
}
/// « 2h30 » ou « 45 min » ; une heure seule n'est une durée qu'après « pendant ».
fn span(a: &str, b: Option<&str>, long: bool) -> Option<(u32, usize)> {
    let low = a.to_lowercase(); let end = b.map(str::to_lowercase).unwrap_or_default();
    if let Some(n) = low.strip_suffix("min").and_then(|n| n.parse().ok()) { return Some((n, 1)) }
    if ["min", "minutes", "minute", "minutos"].contains(&end.as_str()) && let Ok(n) = low.parse() { return Some((n, 2)) }
    if !long { return None }
    if ["h", "heure", "heures", "hour", "hours", "hora", "horas"].contains(&end.as_str()) && let Ok(n) = low.parse::<u32>() { return Some((n.min(999) * 60, 2)) }
    let (h, m) = low.split_once('h')?; Some((h.parse::<u32>().ok()?.min(999) * 60 + if m.is_empty() { 0 } else { m.parse().ok()? }, 1))
}

#[derive(Serialize, Deserialize, Default)]
#[serde(transparent)]
pub struct Todos { pub list: Vec<Todo> }
impl Todos {
    pub fn load() -> Self { store::load("taches") }
    pub fn save(&self) { store::save("taches", self) }
    pub fn projects(&self) -> Vec<String> { let mut p: Vec<String> = self.list.iter().map(|t| t.project.clone()).collect::<HashSet<_>>().into_iter().collect(); p.sort_by_key(|p| (p.is_empty(), p.to_lowercase())); p }
    pub fn get(&mut self, id: u64) -> Option<&mut Todo> { self.list.iter_mut().find(|t| t.id == id) }
    pub fn remove(&mut self, id: u64) { self.list.retain(|t| t.id != id); for t in &mut self.list { t.after.retain(|a| *a != id) } }
    /// Une tâche ne peut pas attendre une tâche qui l'attend déjà.
    pub fn loops(&self, from: u64, to: u64) -> bool {
        let (mut seen, mut stack) = (HashSet::new(), vec![to]);
        while let Some(x) = stack.pop() { if x == from { return true } if seen.insert(x) { stack.extend(self.list.iter().filter(|t| t.id == x).flat_map(|t| &t.after)) } }
        false
    }
}

#[derive(Debug, PartialEq, Clone, Copy)]
pub struct Bar { pub start: NaiveDate, pub end: NaiveDate, pub late: bool }
/// Début : date choisie, ou fin des tâches attendues. Fin : échéance, ou durée au rythme de `hours` heures par jour. `end` est exclu.
pub fn bars(l: &[Todo], hours: f64, now: NaiveDateTime) -> Vec<Bar> {
    fn bar(t: &Todo, by: &HashMap<u64, &Todo>, made: &mut HashMap<u64, Bar>, hours: f64, now: NaiveDateTime, deep: usize) -> Bar {
        if let Some(b) = made.get(&t.id) { return *b }
        let wait = if deep > 60 { None } else { t.after.iter().filter_map(|a| by.get(a)).map(|a| bar(a, by, made, hours, now, deep + 1).end).max() };
        let days = ((t.length() as f64 / 60.0 / hours).ceil() as i64).max(1);
        let mut a = t.start.unwrap_or(match t.due { Some(d) if wait.is_none() => d.date() - Duration::days(days - 1), _ => t.made.date() });
        if let Some(w) = wait { a = a.max(w) }
        let end = a + Duration::days(days); let limit = t.due.map(|d| d.date() + Duration::days(1));
        let b = Bar { start: a, end: match limit { Some(l) if t.start.is_some() && l > end => l, _ => end }, late: t.done.is_none() && (limit.is_some_and(|l| end > l) || t.late(now)) };
        made.insert(t.id, b); b
    }
    let by = l.iter().map(|t| (t.id, t)).collect(); let mut made = HashMap::new();
    l.iter().map(|t| bar(t, &by, &mut made, hours, now, 0)).collect()
}

#[derive(Default, Debug)]
pub struct Plan { pub pieces: Vec<(u64, NaiveDateTime, NaiveDateTime)>, pub late: Vec<u64>, pub left: Vec<u64> }
/// Remplit les trous : d'abord ce qui presse, jamais avant une tâche attendue, par séances courtes.
pub fn place(l: &[Todo], gaps: &[(NaiveDateTime, NaiveDateTime)], chunk: i64, rest: i64) -> Plan {
    let mut out = Plan::default(); let open: Vec<&Todo> = l.iter().filter(|t| t.done.is_none()).collect(); let known: HashSet<u64> = open.iter().map(|t| t.id).collect();
    let mut need: HashMap<u64, i64> = HashMap::new(); let mut free: HashMap<u64, NaiveDateTime> = HashMap::new();
    for t in &open {
        let n = (t.length() - t.slots.iter().map(|s| (s.1 - s.0).num_minutes().max(0)).sum::<i64>()).max(0); need.insert(t.id, n);
        if n == 0 && let Some(e) = t.slots.iter().map(|s| s.1).max() { free.insert(t.id, e); }
    }
    let mut gaps = gaps.to_vec(); gaps.sort();
    for (a, b) in gaps {
        let mut at = a;
        while (b - at).num_minutes() >= 15 {
            let ready = |t: &&&Todo| need[&t.id] > 0 && t.start.is_none_or(|s| s <= at.date()) && t.after.iter().all(|x| !known.contains(x) || free.get(x).is_some_and(|f| *f <= at));
            let weight = |t: &Todo| (t.due.map_or(30 * 1440, |d| (d - at).num_minutes()) - t.level as i64 * 3 * 1440, t.made);
            let Some(t) = open.iter().filter(ready).min_by_key(|t| weight(t)) else {
                // Rien de prêt : on saute au prochain moment où une tâche se libère.
                let next = open.iter().filter(|t| need[&t.id] > 0).flat_map(|t| t.start.map(|s| s.and_time(Default::default())).into_iter().chain(t.after.iter().filter_map(|x| free.get(x).copied()))).filter(|x| *x > at).min();
                match next { Some(n) if n < b => { at = n; continue } _ => break }
            };
            let len = need[&t.id].min(chunk).min((b - at).num_minutes()); let end = at + Duration::minutes(len); out.pieces.push((t.id, at, end));
            let n = need.get_mut(&t.id).unwrap(); *n -= len;
            if *n == 0 { free.insert(t.id, end); if t.due.is_some_and(|d| end > d) { out.late.push(t.id) } }
            at = end + Duration::minutes(rest);
        }
    }
    out.left = open.iter().filter(|t| need[&t.id] > 0).map(|t| t.id).collect(); out
}
/// Heures de travail libres des quatorze prochains jours.
pub fn gaps(l: &[Todo], now: NaiveDateTime, from: u32, to: u32, weekend: bool) -> Vec<(NaiveDateTime, NaiveDateTime)> {
    use chrono::Datelike;
    let mut busy: Vec<_> = l.iter().flat_map(|t| t.slots.iter().copied()).collect(); busy.sort(); let mut out = vec![];
    for d in 0..14 {
        let day = now.date() + Duration::days(d); if !weekend && day.weekday().num_days_from_monday() > 4 { continue }
        let (Some(a), Some(b)) = (day.and_hms_opt(from.min(23), 0, 0), day.and_hms_opt(to.min(23), 0, 0)) else { continue };
        let soon = now + Duration::minutes(15 - now.minute() as i64 % 15) - Duration::seconds(now.second() as i64); let mut at = a.max(soon);
        for s in busy.iter().filter(|s| s.0 < b && s.1 > a) { if s.0 > at { out.push((at, s.0)) } at = at.max(s.1) }
        if at < b { out.push((at, b)) }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    fn n() -> NaiveDateTime { "2026-12-28T10:00:00".parse().unwrap() }        // un lundi
    #[test] fn phrases() {
        let t = Todo::parse("Rapport thermique vendredi 17h pendant 2h30 !! #Stage_M1", n());
        assert_eq!((t.title.as_str(), t.project.as_str(), t.level, t.minutes, t.due.unwrap().to_string().as_str()), ("Rapport thermique", "Stage M1", 2, 150, "2027-01-01 17:00:00"));
        let t = Todo::parse("Relire 45 min demain", n()); assert_eq!((t.title.as_str(), t.minutes, t.due.unwrap().to_string().as_str()), ("Relire", 45, "2026-12-29 23:59:00"));
        let t = Todo::parse("Acheter 2 pains !", n()); assert_eq!((t.title.as_str(), t.minutes, t.level, t.due), ("Acheter 2 pains", 0, 1, None));
    }
    #[test] fn gantt_et_boucles() {
        let a = Todo { id: 1, minutes: 480, start: Some(n().date()), ..Default::default() }; let b = Todo { id: 2, after: vec![1], minutes: 60, due: Some(n()), ..Default::default() }; let l = Todos { list: vec![a, b] };
        let g = bars(&l.list, 4.0, n()); assert_eq!((g[0].end, g[1].start, g[1].late), ("2026-12-30".parse().unwrap(), "2026-12-30".parse().unwrap(), true));
        assert!(l.loops(1, 2)); assert!(!l.loops(2, 1));
        let mut tour = l.list; tour[0].after = vec![2]; assert_eq!(bars(&tour, 4.0, n()).len(), 2);       // une boucle abîmée ne bloque pas
    }
    #[test] fn placement() {
        let mk = |id, minutes, due: &str, after| Todo { id, minutes, due: due.parse().ok(), after, made: n(), ..Default::default() };
        let l = vec![mk(1, 120, "2027-01-08T10:00:00", vec![]), mk(2, 60, "2026-12-28T18:00:00", vec![]), mk(3, 30, "2026-12-28T12:00:00", vec![1])];
        let g = gaps(&l, n(), 9, 18, false); assert_eq!(g[0].0.to_string(), "2026-12-28 10:15:00"); assert_eq!(g.len(), 10);
        let p = place(&l, &g, 90, 10); let order: Vec<u64> = p.pieces.iter().map(|x| x.0).collect();
        assert_eq!(order, [2, 1, 1, 3]); assert_eq!(p.late, [3]); assert!(p.left.is_empty()); assert!(p.pieces.windows(2).all(|w| w[0].2 < w[1].1));
    }
}
