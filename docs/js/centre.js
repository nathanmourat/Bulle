// Petit centre de contrôle de démonstration : il change la page, jamais l'ordinateur du visiteur.
import { symbole, pile } from './icones.js';
import { $, $$, anime, annonce } from './outils.js';
import { t, ajoute, lang, nombre } from './langue.js';

ajoute({
  fr: {
    'cc.nom': 'Centre de contrôle de démonstration', 'cc.fermer': 'Fermer', 'cc.retour': 'Retour au centre de contrôle',
    'cc.maison': 'Maison', 'cc.active': 'Activé', 'cc.coupe': 'Coupé', 'cc.choisir': 'Choisir un réseau', 'cc.appareils': 'Voir les appareils',
    'cc.chanson': 'Une chanson inventée', 'cc.groupe': 'Un groupe imaginaire', 'cc.lire': 'Lire', 'cc.pause': 'Mettre en pause',
    'cc.batterie': 'Batterie', 'cc.son': 'Son', 'cc.minuteur': 'Minuteur', 'cc.lum': 'Luminosité', 'cc.volume': 'Volume', 'cc.min': '{n} minutes', 'cc.arreter': 'Arrêter le minuteur', 'cc.lance': 'Minuteur de {n} minutes lancé', 'cc.fini': 'Minuteur terminé',
    'cc.parapp': 'Volume par app', 'cc.musique': 'Musique', 'cc.navigateur': 'Navigateur', 'cc.visio': 'Visioconférence', 'cc.sortie': 'Sortie', 'cc.hp': 'Haut-parleurs du Mac', 'cc.casque': 'Casque',
    'cc.surbat': 'Sur batterie', 'cc.encore': 'encore 6\u00a0h\u00a012', 'cc.ilya': 'il y a 24\u00a0h', 'cc.maintenant': 'maintenant', 'cc.puissance': 'Puissance', 'cc.capacite': 'Capacité', 'cc.cycles': 'Cycles', 'cc.a': 'il y a {h}, {n}', 'cc.charge': 'en charge', 'cc.courbe': 'Niveau de la batterie sur 24\u00a0heures\u00a0: descente de 78 à 34\u00a0%, charge jusqu\'à 100\u00a0%, puis 84\u00a0% maintenant.',
    'cc.reseaux': 'Réseaux', 'cc.connecte': 'Connecté', 'cc.touche': 'Toucher pour connecter', 'cc.voisin': 'Voisin du dessus', 'cc.bu': 'Bibliothèque', 'cc.tel': 'Partage du téléphone',
    'cc.souris': 'Souris', 'cc.clavier': 'Clavier', 'cc.jumeles': 'Appareils jumelés', 'cc.demo': 'Données inventées, pour l\'exemple.',
  },
  en: {
    'cc.nom': 'Demo control center', 'cc.fermer': 'Close', 'cc.retour': 'Back to the control center',
    'cc.maison': 'Home', 'cc.active': 'On', 'cc.coupe': 'Off', 'cc.choisir': 'Choose a network', 'cc.appareils': 'Show devices',
    'cc.chanson': 'A made-up song', 'cc.groupe': 'An imaginary band', 'cc.lire': 'Play', 'cc.pause': 'Pause',
    'cc.batterie': 'Battery', 'cc.son': 'Sound', 'cc.minuteur': 'Timer', 'cc.lum': 'Brightness', 'cc.volume': 'Volume', 'cc.min': '{n} minutes', 'cc.arreter': 'Stop the timer', 'cc.lance': '{n}-minute timer started', 'cc.fini': 'Timer finished',
    'cc.parapp': 'Volume per app', 'cc.musique': 'Music', 'cc.navigateur': 'Browser', 'cc.visio': 'Video call', 'cc.sortie': 'Output', 'cc.hp': 'Mac speakers', 'cc.casque': 'Headphones',
    'cc.surbat': 'On battery', 'cc.encore': '6\u00a0h\u00a012\u00a0min left', 'cc.ilya': '24\u00a0h ago', 'cc.maintenant': 'now', 'cc.puissance': 'Power', 'cc.capacite': 'Capacity', 'cc.cycles': 'Cycles', 'cc.a': '{h} ago, {n}', 'cc.charge': 'charging', 'cc.courbe': 'Battery level over 24 hours: down from 78 to 34%, charged to 100%, then 84% now.',
    'cc.reseaux': 'Networks', 'cc.connecte': 'Connected', 'cc.touche': 'Tap to connect', 'cc.voisin': 'Upstairs neighbor', 'cc.bu': 'Library', 'cc.tel': 'Phone hotspot',
    'cc.souris': 'Mouse', 'cc.clavier': 'Keyboard', 'cc.jumeles': 'Paired devices', 'cc.demo': 'Made-up data, for the example.',
  },
});

export const etat = { wifi: true, reseau: 'cc.maison', bt: true, joint: ['cc.casque', 'cc.souris'], volume: 62, lum: 100, lecture: true, sortie: 'cc.casque', apps: { musique: 70, navigateur: 45, visio: 100 }, minuteur: null };
const suivis = [];
export const surEtat = f => suivis.push(f);
const change = () => suivis.forEach(f => f());

let panneau, page = null, origine = null, fin = 0, horloge = 0;
const pc = n => nombre(n) + (lang() === 'fr' ? '\u00a0' : '') + '%';

// Batterie sur 24 h : [heures écoulées, niveau], inventée. La charge est tracée en vert, comme dans l'app.
const courbe = [[0, 78], [3, 66], [6, 52], [9, 34], [10.5, 72], [12, 95], [13, 100], [16, 100], [19, 93], [22, 87], [24, 84]];
const cx = h => 6 + h / 24 * 268, cy = n => 96 - n * .84;
const niveau = h => { const i = Math.max(1, courbe.findIndex(p => p[0] >= h)); const [a, b] = [courbe[i - 1], courbe[i]]; return a[1] + (b[1] - a[1]) * (h - a[0]) / (b[0] - a[0]); };
const trace = (a, b) => courbe.filter(p => p[0] >= a && p[0] <= b).map((p, i) => (i ? 'L' : 'M') + cx(p[0]) + ' ' + cy(p[1])).join('');

const tete = cle => `<header><button type="button" class="rond" data-va="accueil" aria-label="${t('cc.retour')}">${symbole('retour')}</button><h3 tabindex="-1">${t(cle)}</h3></header>`;
const ligne = (attr, icone, titre, sous, oui) => `<button type="button" class="tuile rangee" ${attr} aria-pressed="${oui}"><span class="jeton">${symbole(icone)}</span><span><b>${titre}</b><small>${sous}</small></span></button>`;
const curseur = (cle, id, v, icone) => `<label class="glissiere" for="cc-${id}"><span>${symbole(icone)}${t(cle)}</span><output aria-hidden="true">${pc(v)}</output><input id="cc-${id}" type="range" min="0" max="100" value="${v}" data-c="${id}" style="--v:${v}%"></label>`;

const pages = {
  accueil: () => `<header class="sr"><h3 tabindex="-1">${t('cc.nom')}</h3></header><div class="damier">
<div class="tuile rangee double"><button type="button" class="jeton" data-b="wifi" aria-pressed="${etat.wifi}" aria-label="Wi-Fi">${symbole('wifi')}</button><button type="button" class="va" data-va="wifi"><span><b>Wi-Fi</b><small>${etat.wifi ? t(etat.reseau) : t('cc.coupe')}</small></span>${symbole('suite')}<span class="sr">, ${t('cc.choisir')}</span></button></div>
<div class="tuile morceau"><span class="pochette">${symbole('notemusique')}</span><span class="ondes${etat.lecture ? ' joue' : ''}" aria-hidden="true"><i></i><i></i><i></i><i></i></span><b>${t('cc.chanson')}</b><small>${t('cc.groupe')}</small><button type="button" class="rond" data-b="lecture" aria-label="${t(etat.lecture ? 'cc.pause' : 'cc.lire')}">${symbole(etat.lecture ? 'pause' : 'lecture')}</button></div>
<div class="tuile rangee double"><button type="button" class="jeton" data-b="bt" aria-pressed="${etat.bt}" aria-label="Bluetooth">${symbole('bluetooth')}</button><button type="button" class="va" data-va="bluetooth"><span><b>Bluetooth</b><small>${t(etat.bt ? 'cc.active' : 'cc.coupe')}</small></span>${symbole('suite')}<span class="sr">, ${t('cc.appareils')}</span></button></div>
</div><div class="tuile minuteurs" role="group" aria-label="${t('cc.minuteur')}"><span class="jeton orange">${symbole('minuteur')}</span>${etat.minuteur ? `<b class="mono compte">${etat.minuteur}</b><button type="button" class="pastille-min" data-m="0" aria-label="${t('cc.arreter')}">${symbole('fermer')}</button>` : [5, 10, 15, 30, 60].map(n => `<button type="button" class="pastille-min" data-m="${n}" aria-label="${t('cc.min', { n })}">${n}</button>`).join('')}</div>
<div class="tuile reglettes">${curseur('cc.lum', 'lum', etat.lum, 'soleil')}${curseur('cc.volume', 'volume', etat.volume, etat.volume ? 'son' : 'muet')}</div>
<div class="damier"><button type="button" class="tuile rangee" data-va="batterie"><span class="jeton">${pile(84)}</span><span><b>${t('cc.batterie')}</b><small>${pc(84)}</small></span>${symbole('suite')}</button><button type="button" class="tuile rangee" data-va="son"><span class="jeton">${symbole('casque')}</span><span><b>${t('cc.son')}</b><small>${t('cc.parapp')}</small></span>${symbole('suite')}</button></div>`,

  son: () => tete('cc.son') + `<div class="tuile reglettes">${curseur('cc.volume', 'volume', etat.volume, etat.volume ? 'son' : 'muet')}</div><h4>${t('cc.sortie')}</h4><div class="damier">${ligne('data-s="cc.hp"', 'son', t('cc.hp'), t(etat.sortie === 'cc.hp' ? 'cc.connecte' : 'cc.touche'), etat.sortie === 'cc.hp')}${ligne('data-s="cc.casque"', 'casque', t('cc.casque'), t(etat.sortie === 'cc.casque' ? 'cc.connecte' : 'cc.touche'), etat.sortie === 'cc.casque')}</div><h4>${t('cc.parapp')}</h4><div class="tuile reglettes">${[['musique', 'notemusique'], ['navigateur', 'fenetres'], ['visio', 'visio']].map(([a, s]) => curseur('cc.' + a, a, etat.apps[a], s)).join('')}</div>`,

  batterie: () => tete('cc.batterie') + `<div class="gros"><b>${pc(84)}</b><span><strong>${t('cc.surbat')}</strong><small>${t('cc.encore')}</small></span></div>
<div class="tuile courbe"><svg viewBox="0 0 280 104" role="img" aria-label="${t('cc.courbe')}"><path d="M6 54h268M6 96h268" class="repere"/><path d="${trace(0, 9)}" class="usage"/><path d="${trace(9, 13)}" class="charge"/><path d="${trace(13, 24)}" class="usage"/><g class="lecteur"><path d="M0 10v86"/><circle r="4"/></g></svg><p><span>${t('cc.ilya')}</span><output class="mono"></output><span>${t('cc.maintenant')}</span></p></div>
<div class="trio">${[[`${lang() === 'fr' ? '−7,4' : '−7.4'}\u00a0W`, 'cc.puissance'], [pc(98), 'cc.capacite'], ['48', 'cc.cycles']].map(([v, k]) => `<div class="tuile"><b>${v}</b><small>${t(k)}</small></div>`).join('')}</div>`,

  wifi: () => tete('Wi-Fi') + `<div class="pile-l">${['cc.maison', 'cc.bu', 'cc.tel', 'cc.voisin'].map(r => ligne(`data-r-wifi="${r}"`, 'wifi', t(r), t(etat.wifi && etat.reseau === r ? 'cc.connecte' : 'cc.touche'), etat.wifi && etat.reseau === r)).join('')}</div>`,

  bluetooth: () => tete('Bluetooth') + `<h4>${t('cc.jumeles')}</h4><div class="pile-l">${[['cc.casque', 'casque', 84], ['cc.souris', 'souris', 61], ['cc.clavier', 'clavier', 90]].map(([n, s, p]) => { const oui = etat.bt && etat.joint.includes(n); return ligne(`data-j="${n}"`, s, t(n), oui ? pc(p) : t('cc.touche'), oui); }).join('')}</div>`,
};

function peins(focus) {
  if (!page) return;
  $('.contenu', panneau).innerHTML = pages[page]() + `<p class="note">${t('cc.demo')}</p>`;
  panneau.setAttribute('aria-label', t('cc.nom'));
  $('.ferme', panneau).setAttribute('aria-label', t('cc.fermer'));
  if (focus) $('h3', panneau)?.focus({ preventScroll: true });
  if (page === 'batterie') lisCourbe(24);
}
function lisCourbe(h) {
  const g = $('.lecteur', panneau); if (!g) return;
  const n = niveau(h);
  g.setAttribute('transform', `translate(${cx(h)} 0)`); $('circle', g).setAttribute('cy', cy(n));
  const m = Math.round((24 - h) * 60), avant = lang() === 'fr' ? `${m / 60 | 0}\u00a0h\u00a0${String(m % 60).padStart(2, '0')}` : `${m / 60 | 0}\u00a0h\u00a0${m % 60}\u00a0min`;
  $('output', panneau).textContent = t('cc.a', { h: avant, n: pc(Math.round(n)) }) + (h > 9 && h < 13 ? ', ' + t('cc.charge') : '');
}

// Le bouton pressé disparaît avec le minuteur : le focus passe à celui qui le remplace.
function repeins() { const la = $('.minuteurs', panneau)?.contains(document.activeElement); peins(); if (la) $('.minuteurs button', panneau)?.focus({ preventScroll: true }); }
function minuteur(n) {
  clearInterval(horloge); etat.minuteur = null;
  if (n) {
    fin = Date.now() + n * 60_000;
    const bat = () => {
      const s = Math.max(0, Math.round((fin - Date.now()) / 1000));
      if (!s) { clearInterval(horloge); etat.minuteur = null; annonce(t('cc.fini')); repeins(); change(); return; }
      etat.minuteur = s >= 3600 ? `${s / 3600 | 0}:${String((s % 3600) / 60 | 0).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}` : `${s / 60 | 0}:${String(s % 60).padStart(2, '0')}`;
      const c = $$('.compte'); c.forEach(e => { e.textContent = etat.minuteur; });
    };
    horloge = setInterval(bat, 1000); bat();
    annonce(t('cc.lance', { n }));
  }
  repeins(); change();
}

export function ferme(rends = true) {
  if (!page) return;
  page = null; panneau.classList.remove('vu'); panneau.inert = true;
  // Le dock redessine sa zone d'état à chaque réglage : on retrouve alors le bouton par sa page.
  const b = origine?.isConnected ? origine : $(`.etat [data-page="${origine?.dataset.page}"]`);
  b?.setAttribute('aria-expanded', 'false');
  if (rends) b?.focus({ preventScroll: true });
}
export function ouvreCentre(p, bouton) {
  if (page === p && panneau.classList.contains('vu')) return ferme();
  page = pages[p] ? p : 'accueil'; origine = bouton;
  $$('.etat [aria-expanded=true]').forEach(b => b.setAttribute('aria-expanded', 'false'));   // passage direct d'un bouton à l'autre
  bouton?.setAttribute('aria-expanded', 'true');
  panneau.inert = false; peins(true); panneau.classList.add('vu');
}

export function init(el, ecran) {
  panneau = el; panneau.inert = true;
  // Redessine la page ouverte et garde le focus sur le même bouton.
  const refais = () => { const d = document.activeElement, l = $$('button', panneau), i = l.indexOf(d); peins(); change(); if (i >= 0) $$('button', panneau)[i]?.focus({ preventScroll: true }); };
  panneau.addEventListener('click', e => {
    const b = e.target.closest('button'); if (!b) return;
    const d = b.dataset;
    if (b.classList.contains('ferme')) ferme();
    else if (d.va) { page = d.va; peins(true); if (anime()) $('.contenu', panneau).animate([{ opacity: 0, transform: `translateX(${d.va === 'accueil' ? -24 : 24}px)` }, { opacity: 1, transform: 'none' }], { duration: 260, easing: 'cubic-bezier(.22,.8,.24,1)' }); }
    else if (d.b) { etat[d.b] = !etat[d.b]; refais(); }
    else if (d.m) minuteur(+d.m);
    else if (d.s) { etat.sortie = d.s; refais(); }
    else if (d.rWifi) { etat.wifi = true; etat.reseau = d.rWifi; refais(); }
    else if (d.j) { etat.joint = etat.bt && etat.joint.includes(d.j) ? etat.joint.filter(x => x !== d.j) : [...new Set([...(etat.bt ? etat.joint : []), d.j])]; etat.bt = true; refais(); }
  });
  panneau.addEventListener('input', e => {
    const i = e.target, v = +i.value, c = i.dataset.c; if (!c) return;
    i.style.setProperty('--v', v + '%'); i.closest('label').querySelector('output').textContent = pc(v);
    if (c in etat.apps) etat.apps[c] = v; else etat[c] = v;
    if (c === 'lum') ecran.style.setProperty('--nuit', (1 - v / 100) * .62);
  });
  panneau.addEventListener('change', change);
  panneau.addEventListener('pointermove', e => { const s = e.target.closest('.courbe svg'); if (!s) return; const r = s.getBoundingClientRect(); lisCourbe(Math.min(24, Math.max(0, ((e.clientX - r.left) / r.width * 280 - 6) / 268 * 24))); });
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && page) { e.preventDefault(); ferme(); } });
  document.addEventListener('pointerdown', e => { if (page && !panneau.contains(e.target) && !e.target.closest('[data-page]')) ferme(false); });
  document.addEventListener('bulle:langue', () => peins());
}
