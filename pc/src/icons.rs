//! Symboles de Bulle, dessinés au trait sur une grille de 24.
pub fn path(n: &str) -> &'static str {
    match n {
        "recherche" => r#"<circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5 21 21"/>"#,
        "grille" => r#"<g fill="W" stroke="none"><circle cx="5.5" cy="5.5" r="2"/><circle cx="12" cy="5.5" r="2"/><circle cx="18.5" cy="5.5" r="2"/><circle cx="5.5" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="18.5" cy="12" r="2"/><circle cx="5.5" cy="18.5" r="2"/><circle cx="12" cy="18.5" r="2"/><circle cx="18.5" cy="18.5" r="2"/></g>"#,
        "wifi" => r#"<path d="M2.5 9.5a14 14 0 0 1 19 0M5.8 13a9 9 0 0 1 12.4 0M9 16.4a4.5 4.5 0 0 1 6 0"/><circle cx="12" cy="19.3" r="1.2" fill="W" stroke="none"/>"#,
        "wifi-non" => r#"<path d="M3 3l18 18M2.5 9.5a14 14 0 0 1 4-2.6M10.5 5.8a14 14 0 0 1 11 3.7M5.8 13a9 9 0 0 1 4.6-2.4M9 16.4a4.5 4.5 0 0 1 6 0"/><circle cx="12" cy="19.3" r="1.2" fill="W" stroke="none"/>"#,
        "son" => r#"<path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5z" fill="W"/><path d="M15.5 9a4.5 4.5 0 0 1 0 6M18.3 6.2a8.5 8.5 0 0 1 0 11.6"/>"#,
        "son-bas" => r#"<path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5z" fill="W"/><path d="M15.5 9a4.5 4.5 0 0 1 0 6"/>"#,
        "muet" => r#"<path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5z" fill="W"/><path d="M16 9.5l5 5M21 9.5l-5 5"/>"#,
        "lecture" => r#"<path d="M7 4.5v15l12.5-7.5z" fill="W"/>"#, "pause" => r#"<path d="M7 5h3v14H7zM14 5h3v14h-3z" fill="W"/>"#,
        "suivant" => r#"<path d="M4 6v12l8-6zM12 6v12l8-6z" fill="W"/>"#, "precedent" => r#"<path d="M20 6v12l-8-6zM12 6v12l-8-6z" fill="W"/>"#,
        "corbeille" => r#"<path d="M4 6.5h16M9 6.5V4h6v2.5M6 6.5 7 20.5h10l1-14M10 10.5v6M14 10.5v6"/>"#,
        "dossier" => r#"<path d="M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2.2 2.5h8.3A1.5 1.5 0 0 1 21 9v8.5a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5z"/>"#,
        "fichier" => r#"<path d="M6 3h8l4.5 4.5V21H6zM14 3v4.5h4.5"/>"#,
        "copies" => r#"<rect x="5" y="4.5" width="14" height="16.5" rx="2"/><path d="M9 4.5V3h6v1.5M9 10h6M9 14h6"/>"#,
        "horloge" => r#"<circle cx="12" cy="12" r="8.5"/><path d="M12 7v5l3.5 2"/>"#,
        "minuteur" => r#"<circle cx="12" cy="13.5" r="7.5"/><path d="M12 9.5v4M9.5 3h5M12 3v3M18 7l1.5-1.5"/>"#,
        "note" => r#"<path d="M5 4h14v10.5L13.5 20H5zM19 14.5h-5.5V20M8.5 8.5h7M8.5 12h4"/>"#,
        "coche" => r#"<path d="M5 12.5l4.5 4.5L19 7"/>"#, "tache" => r#"<circle cx="12" cy="12" r="8.5"/><path d="M8.3 12.3l2.6 2.6 4.8-5.3"/>"#,
        "fiches" => r#"<rect x="3" y="8" width="14" height="11" rx="2"/><path d="M7 8V6.5A1.5 1.5 0 0 1 8.500 5h11A1.500 1.500 0 0 1 21 6.500V14a1.500 1.500 0 0 1-1.500 1.500H17M6.500 13.500h7"/>"#,
        "calendrier" => r#"<rect x="3.500" y="5" width="17" height="15.500" rx="2"/><path d="M3.500 10h17M8 3v4M16 3v4"/>"#,
        "reglages" => r#"<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2.200"/><circle cx="9" cy="17" r="2.200"/>"#,
        "plus" => r#"<path d="M12 5v14M5 12h14"/>"#, "moins" => r#"<path d="M5 12h14"/>"#, "croix" => r#"<path d="M6 6l12 12M18 6L6 18"/>"#,
        "epingle" => r#"<path d="M9 3.500h6l-.8 6 3.300 3.500h-11l3.300-3.500zM12 13v7.500"/>"#,
        "capture" => r#"<path d="M3.500 8.500a1.500 1.500 0 0 1 1.500-1.500h2.500L9 4.500h6L16.500 7H19a1.500 1.500 0 0 1 1.500 1.500V18a1.500 1.500 0 0 1-1.500 1.500H5A1.500 1.500 0 0 1 3.500 18z"/><circle cx="12" cy="13" r="3.500"/>"#,
        "zone" => r#"<path d="M4 8V4h4M16 4h4v4M20 16v4h-4M8 20H4v-4" /><path d="M9.500 12h5M12 9.500v5"/>"#,
        "soleil" => r#"<circle cx="12" cy="12" r="4"/><path d="M12 2.500v2.500M12 19v2.500M2.500 12H5M19 12h2.500M5.300 5.300l1.800 1.800M16.900 16.900l1.800 1.800M5.300 18.700l1.800-1.800M16.900 7.100l1.800-1.800"/>"#,
        "lune" => r#"<path d="M19.500 14.500A8 8 0 0 1 9.500 4.500a8 8 0 1 0 10 10z"/>"#, "verrou" => r#"<rect x="5" y="10.500" width="14" height="10" rx="2"/><path d="M8 10.500V7.500a4 4 0 0 1 8 0v3"/>"#,
        "marche" => r#"<path d="M12 3v8M7 6.300a8 8 0 1 0 10 0"/>"#, "relance" => r#"<path d="M19.500 12a7.500 7.500 0 1 1-2.300-5.400M19.500 3.500v4h-4"/>"#, "sortie" => r#"<path d="M10 4H5v16h5M14 8l4 4-4 4M18 12H9"/>"#,
        "bluetooth" => r#"<path d="M7 7.500l10 9-5 4.500V3l5 4.500-10 9"/>"#, "image" => r#"<rect x="3.500" y="4.500" width="17" height="15" rx="2"/><circle cx="9" cy="10" r="1.700"/><path d="M4 17.500l5-4.500 3 2.500 4-4 4.500 4.500"/>"#,
        "gauche" => r#"<path d="M14.500 5.500 8 12l6.500 6.500"/>"#, "droite" => r#"<path d="M9.500 5.500 16 12l-6.500 6.500"/>"#, "bas" => r#"<path d="M12 4v11M7 10.500l5 5 5-5M4.500 20h15"/>"#, "globe" => r#"<circle cx="12" cy="12" r="8.500"/><path d="M3.500 12h17M12 3.500c5 5 5 12 0 17M12 3.500c-5 5-5 12 0 17"/>"#,
        "calcul" => r#"<rect x="5" y="3" width="14" height="18" rx="2"/><path d="M8.500 7h7M9 12h.01M12 12h.01M15 12h.01M9 16.500h.01M12 16.500h.01M15 16.500h.01"/>"#, "app" => r#"<rect x="4" y="4" width="16" height="16" rx="4.500"/>"#,
        "widget" => r#"<rect x="3.500" y="3.500" width="7" height="7" rx="1.800"/><rect x="13.500" y="3.500" width="7" height="7" rx="1.800"/><rect x="3.500" y="13.500" width="17" height="7" rx="1.800"/>"#, "jauge" => r#"<path d="M4 17a8.500 8.500 0 1 1 16 0M12 15l4-5"/>"#,
        "sablier" => r#"<path d="M6.500 3h11M6.500 21h11M7.500 3c0 5 9 6 9 9s-9 4-9 9M16.500 3c0 5-9 6-9 9s9 4 9 9"/>"#, "commande" => r#"<path d="M5 7l5 5-5 5M12.500 17.500H19"/>"#, _ => r#"<circle cx="12" cy="12" r="8"/>"#,
    }
}
pub fn svg(n: &str) -> String { format!(r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">{}</svg>"##, path(n).replace(r#""W""#, r##""#fff""##)) }
pub const ALL: [&str; 49] = ["gauche", "recherche", "grille", "wifi", "wifi-non", "son", "son-bas", "muet", "lecture", "pause", "suivant", "precedent", "corbeille", "dossier", "fichier", "copies", "horloge", "minuteur", "note", "coche", "tache", "fiches", "calendrier", "reglages", "plus", "moins", "croix", "epingle", "capture", "zone", "soleil", "lune", "verrou", "marche", "relance", "sortie", "bluetooth", "image", "droite", "bas", "globe", "calcul", "app", "widget", "jauge", "sablier", "commande", "autre", "rond"];
#[cfg(test)]
mod tests { #[test] fn tous_dessines() { for n in super::ALL { let i = crate::art::svg(super::svg(n).as_bytes(), 48).unwrap_or_else(|| panic!("{n}")); assert!(i.pixels().filter(|p| p.0[3] > 100).count() > 40, "{n}"); } } }
