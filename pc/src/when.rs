//! Dates écrites en toutes lettres : « vendredi 17h », « demain », « 12 janvier », « dans 3 jours ».
use crate::i18n::{DAYS, MONTHS, fold};
use chrono::{Datelike, Duration, NaiveDate, NaiveDateTime, NaiveTime};

#[derive(Debug, PartialEq)]
pub struct Found { pub title: String, pub at: NaiveDateTime, pub all_day: bool }

fn hour(w: &str) -> Option<NaiveTime> {
    // « 5pm », « 11:30am »
    if let Some((t, add)) = w.strip_suffix("pm").map(|t| (t, 12)).or(w.strip_suffix("am").map(|t| (t, 0))) { let (h, m) = t.split_once(':').unwrap_or((t, "0")); let h = h.parse::<u32>().ok().filter(|h| (1..=12).contains(h))?; return NaiveTime::from_hms_opt(h % 12 + add, m.parse().ok()?, 0) }
    let (h, m) = w.split_once(['h', ':'])?;
    let (h, m) = (h.parse::<u32>().ok()?, if m.is_empty() { 0 } else if m.len() == 2 { m.parse().ok()? } else { return None });
    NaiveTime::from_hms_opt(h, m, 0)
}
/// Rend le titre sans la date, et la date. Une heure passée aujourd'hui vaut pour demain.
pub fn parse(raw: &str, now: NaiveDateTime) -> Option<Found> {
    let words: Vec<&str> = raw.split_whitespace().collect(); let f: Vec<String> = words.iter().map(|w| fold(w.trim_end_matches([',', '.']))).collect();
    let mut used = vec![false; words.len()]; let today = now.date();
    let (mut date, mut time): (Option<NaiveDate>, Option<NaiveTime>) = (None, None);
    let mut i = 0;
    while i < f.len() {
        let w = f[i].as_str(); let next = f.get(i + 1).map(String::as_str).unwrap_or("");
        let mut n = 0;
        if date.is_none() {
            let day = DAYS.iter().find_map(|l| l.iter().position(|d| fold(d) == w));
            let count = next.parse::<i64>().ok().filter(|k| (1..4000).contains(k)); let unit = f.get(i + 2).map(String::as_str).unwrap_or("");
            if ["aujourd'hui", "today", "hoy"].contains(&w) { date = Some(today); n = 1 }
            else if ["demain", "tomorrow", "manana"].contains(&w) { date = Some(today + Duration::days(1)); n = 1 }
            else if ["apres-demain", "overmorrow"].contains(&w) { date = Some(today + Duration::days(2)); n = 1 }
            else if ["ce", "this"].contains(&w) && ["soir", "evening"].contains(&next) { date = Some(today); time = time.or(NaiveTime::from_hms_opt(20, 0, 0)); n = 2 }
            else if let Some(d) = day {
                let mut k = (d as i64 - today.weekday().num_days_from_monday() as i64).rem_euclid(7); if k == 0 { k = 7 }
                n = 1; if ["prochain", "next", "proximo"].contains(&next) { n = 2; }
                date = Some(today + Duration::days(k));
            }
            else if ["dans", "in", "en"].contains(&w) && let Some(k) = count {
                let days = if ["jour", "jours", "day", "days", "dia", "dias"].contains(&unit) { k } else if ["semaine", "semaines", "week", "weeks", "semana", "semanas"].contains(&unit) { k * 7 } else { 0 };
                if days > 0 { date = Some(today + Duration::days(days)); n = 3 }
                else if ["h", "heure", "heures", "hour", "hours", "hora", "horas", "min", "minutes", "minutos"].contains(&unit) {
                    let t = now + if unit.starts_with('h') { Duration::hours(k) } else { Duration::minutes(k) }; date = Some(t.date()); time = Some(t.time()); n = 3
                }
            }
            else if let Some(d) = w.trim_end_matches("er").parse::<u32>().ok().filter(|d| (1..=31).contains(d)) && let Some(m) = MONTHS.iter().find_map(|l| l.iter().position(|m| fold(m) == next)) {
                let year = unit.parse::<i32>().ok().filter(|y| (2000..2200).contains(y)); n = if year.is_some() { 3 } else { 2 };
                date = NaiveDate::from_ymd_opt(year.unwrap_or(today.year()), m as u32 + 1, d); if year.is_none() && date.is_some_and(|x| x < today) { date = NaiveDate::from_ymd_opt(today.year() + 1, m as u32 + 1, d) }
                if date.is_none() { n = 0 }
            }
            else if w.contains('/') {
                let p: Vec<u32> = w.split('/').filter_map(|x| x.parse().ok()).collect();
                if p.len() == w.split('/').count() && (p.len() == 2 || p.len() == 3) {
                    let y = p.get(2).map(|y| if *y < 100 { 2000 + *y as i32 } else { *y as i32 }); let mut d = NaiveDate::from_ymd_opt(y.unwrap_or(today.year()), p[1], p[0]);
                    if y.is_none() && d.is_some_and(|x| x < today) { d = NaiveDate::from_ymd_opt(today.year() + 1, p[1], p[0]) }
                    if d.is_some() { date = d; n = 1 }
                }
            }
            if n > 0 && i > 0 && ["le", "on", "el", "pour", "avant"].contains(&f[i - 1].as_str()) { used[i - 1] = true }
        }
        if n == 0 && time.is_none() && let Some(t) = hour(w) { time = Some(t); n = 1; if i > 0 && ["a", "vers", "at", "las"].contains(&f[i - 1].as_str()) { used[i - 1] = true } }
        for k in i..(i + n).min(used.len()) { used[k] = true }
        i += n.max(1);
    }
    if date.is_none() && time.is_none() { return None }
    let d = date.unwrap_or_else(|| if time.unwrap() <= now.time() { today + Duration::days(1) } else { today });
    let title = words.iter().zip(&used).filter(|(_, u)| !**u).map(|(w, _)| *w).collect::<Vec<_>>().join(" ");
    Some(Found { title, at: d.and_time(time.unwrap_or_default()), all_day: time.is_none() })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn dates() {
        let now = NaiveDate::from_ymd_opt(2026, 12, 26).unwrap().and_hms_opt(18, 0, 0).unwrap();      // un samedi
        for (q, title, at, all) in [("Rapport vendredi 17h", "Rapport", "2027-01-01 17:00", false), ("Appeler Paul demain à 9h30", "Appeler Paul", "2026-12-27 09:30", false), ("Dentiste le 12 janvier", "Dentiste", "2027-01-12 00:00", true),
            ("Rendu 3/02", "Rendu", "2027-02-03 00:00", true), ("Relance dans 3 jours", "Relance", "2026-12-29 00:00", true), ("Film ce soir", "Film", "2026-12-26 20:00", false), ("Courses 9h", "Courses", "2026-12-27 09:00", false),
            ("Noël 25 décembre 2027", "Noël", "2027-12-25 00:00", true), ("Samedi sport", "sport", "2027-01-02 00:00", true), ("Report friday 17:00", "Report", "2027-01-01 17:00", false), ("Report friday 5pm", "Report", "2027-01-01 17:00", false), ("Call tomorrow 12:15am", "Call", "2026-12-27 00:15", false), ("Cita mañana", "Cita", "2026-12-27 00:00", true)] {
            let f = parse(q, now).unwrap_or_else(|| panic!("{q}")); assert_eq!((f.title.as_str(), f.at.format("%Y-%m-%d %H:%M").to_string().as_str(), f.all_day), (title, at, all), "{q}");
        }
        for q in ["Acheter du pain", "Version 2", "31 février", "99h", "chapitre 3/77", "13pm", "spam"] { assert_eq!(parse(q, now), None, "{q}"); }
    }
}
