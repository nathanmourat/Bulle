// Fonctions et raccourcis : un clavier qui s'enfonce, le petit écran qui montre l'effet, puis l'explorateur.
import { ajoute, lang, t } from './langue.js';
import { $, $$, anime, annonce, echappe, enVue, onglets } from './outils.js';
import * as dessins from './icones.js';
import { ancres, apps, fiches, raccourcis } from './donnees-fonctions.js';

ajoute({
  fr: {
    'fon.azerty': 'Passer en AZERTY', 'fon.qwerty': 'Passer en QWERTY', 'fon.espace': 'Espace', 'fon.a': 'à',
    'fon.dit': 'Contrôle|Option|Majuscule|Espace|Tabulation|Entrée|flèche gauche|flèche droite|flèche haut|flèche bas',
    'fon.rac.un': '1 raccourci', 'fon.rac.n': '{n} raccourcis', 'fon.rac.zero': 'Aucun raccourci ne correspond à cette recherche.',
    'fon.exp.tout': '104 fonctions', 'fon.exp.un': '1 fonction trouvée sur 104', 'fon.exp.n': '{n} fonctions trouvées sur 104',
    'fon.exp.zero': 'Aucune des 104 fonctions ne correspond. Essaie un autre mot, ou cherche dans le catalogue complet.',
    'fon.exp.plus': 'Voir les réglages de cette partie dans le catalogue',
    'fon.ile.micro': 'Micro coupé', 'fon.ile.micro.non': 'Micro activé', 'fon.ile.casque': 'Casque connecté', 'fon.ile.casque.non': 'Casque déconnecté',
    'fon.ile.pomodoro': 'Travail 1/4  25:00', 'fon.ile.texte': 'Texte copié ({n} caractères)',
  },
  en: {
    'fon.azerty': 'Switch to AZERTY', 'fon.qwerty': 'Switch to QWERTY', 'fon.espace': 'Space', 'fon.a': 'to',
    'fon.dit': 'Control|Option|Shift|Space|Tab|Return|left arrow|right arrow|up arrow|down arrow',
    'fon.rac.un': '1 shortcut', 'fon.rac.n': '{n} shortcuts', 'fon.rac.zero': 'No shortcut matches this search.',
    'fon.exp.tout': '104 features', 'fon.exp.un': '1 feature found out of 104', 'fon.exp.n': '{n} features found out of 104',
    'fon.exp.zero': 'None of the 104 features match. Try another word, or look in the full catalogue.',
    'fon.exp.plus': 'See the settings for this part in the catalogue (in French)',
    'fon.ile.micro': 'Microphone muted', 'fon.ile.micro.non': 'Microphone on', 'fon.ile.casque': 'Headphones connected', 'fon.ile.casque.non': 'Headphones disconnected',
    'fon.ile.pomodoro': 'Work 1/4  25:00', 'fon.ile.texte': 'Text copied ({n} characters)',
  },
});

const CATALOGUE = 'https://github.com/nathanmourat/Bulle/blob/main/docs/CATALOGUE.md';
const reste = (n, d) => ((n % d) + d) % d;

// MARK: Clavier, calculé à part de la page

/** Rangées d'un MacBook : code de la touche, puis ce qui est gravé (en haut, en bas). */
const RANGS = {
  azerty: [
    'IntlBackslash:@# Digit1:1& Digit2:2é Digit3:3" Digit4:4\' Digit5:5( Digit6:6§ Digit7:7è Digit8:8! Digit9:9ç Digit0:0à Minus:°) Equal:_- Backspace:⌫',
    'Tab:⇥ KeyQ:A KeyW:Z KeyE:E KeyR:R KeyT:T KeyY:Y KeyU:U KeyI:I KeyO:O KeyP:P BracketLeft:¨^ BracketRight:*$ Enter:↩',
    'CapsLock:⇪ KeyA:Q KeyS:S KeyD:D KeyF:F KeyG:G KeyH:H KeyJ:J KeyK:K KeyL:L Semicolon:M Quote:%ù Backslash:£`',
    'ShiftLeft:⇧ Backquote:>< KeyZ:W KeyX:X KeyC:C KeyV:V KeyB:B KeyN:N KeyM:?, Comma:.; Period:/: Slash:+= ShiftRight:⇧',
  ],
  qwerty: [
    'Backquote:\x7e` Digit1:!1 Digit2:@2 Digit3:#3 Digit4:$4 Digit5:%5 Digit6:^6 Digit7:&7 Digit8:*8 Digit9:(9 Digit0:)0 Minus:_- Equal:+= Backspace:⌫',
    'Tab:⇥ KeyQ:Q KeyW:W KeyE:E KeyR:R KeyT:T KeyY:Y KeyU:U KeyI:I KeyO:O KeyP:P BracketLeft:{[ BracketRight:}] Backslash:|\\',
    'CapsLock:⇪ KeyA:A KeyS:S KeyD:D KeyF:F KeyG:G KeyH:H KeyJ:J KeyK:K KeyL:L Semicolon::; Quote:"\' Enter:↩',
    'ShiftLeft:⇧ KeyZ:Z KeyX:X KeyC:C KeyV:V KeyB:B KeyN:N KeyM:M Comma:<, Period:>. Slash:?/ ShiftRight:⇧',
  ],
};
const HAUT = 'Escape:esc F1:F1 F2:F2 F3:F3 F4:F4 F5:F5 F6:F6 F7:F7 F8:F8 F9:F9 F10:F10 F11:F11 F12:F12 Power:';
const BAS = 'Fn:fn ControlLeft:⌃ AltLeft:⌥ MetaLeft:⌘ Space: MetaRight:⌘ AltRight:⌥';
const MOTS = { ControlLeft: 'control', AltLeft: 'option', MetaLeft: 'command', MetaRight: 'command', AltRight: 'option' };

/** Largeurs en quarts de touche : chaque rangée en fait 58, soit 14,5 touches. */
const LARGES = { Escape: 6, Backspace: 6, Tab: 6, CapsLock: 7, ShiftRight: 9, MetaLeft: 5, MetaRight: 5, Space: 20 };

/** Petit écran : seulement les rangées utiles, dix touches de large, comptées en demi-touches. */
const CHIFFRES = 'Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0';
const LETTRES = 'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP';
const POCHE = {
  azerty: [CHIFFRES, LETTRES, 'KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon', 'ShiftLeft*3 KeyZ KeyX KeyC KeyV KeyB KeyN Tab Enter*3'],
  qwerty: [CHIFFRES, LETTRES, '+1 KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL', 'ShiftLeft KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Tab Enter'],
};

function poche(dispo) {
  const p = {};
  [...POCHE[dispo], 'ControlLeft AltLeft Space*10'].forEach((rang, i) => {
    let c = 1;
    for (const m of rang.split(' ')) {
      if (m[0] === '+') { c += +m.slice(1); continue; }
      const [code, large] = m.split('*'), w = +(large ?? 2);
      p[code] = [c, 1 + 2 * i, w, 2];
      c += w;
    }
  });
  return Object.assign(p, { ArrowLeft: [15, 10, 2, 1], ArrowUp: [17, 9, 2, 1], ArrowDown: [17, 10, 2, 1], ArrowRight: [19, 10, 2, 1] });
}

/** Toutes les touches d'une disposition, avec leur place : colonne, ligne, largeur, hauteur, puis la même chose sur un petit écran. */
export function clavier(dispo) {
  const petit = poche(dispo), touches = [];
  [HAUT, ...RANGS[dispo], BAS].forEach((rang, i) => {
    let c = 1;
    for (const m of rang.split(' ')) {
      const deux = m.indexOf(':'), code = m.slice(0, deux), signes = m.slice(deux + 1), azerty = dispo === 'azerty';
      const w = code === 'Enter' ? (azerty ? 4 : 7) : code === 'ShiftLeft' ? (azerty ? 5 : 9) : LARGES[code] ?? 4;
      // La touche Entrée européenne occupe deux rangées.
      touches.push({ code, signes, place: [c, 1 + 2 * i, w, code === 'Enter' && azerty ? 4 : 2], petit: petit[code] });
      c += w;
    }
  });
  for (const [code, signes, c, l] of [['ArrowLeft', '←', 47, 12], ['ArrowUp', '↑', 51, 11], ['ArrowDown', '↓', 51, 12], ['ArrowRight', '→', 55, 12]])
    touches.push({ code, signes, place: [c, l, 4, 1], petit: petit[code] });
  return touches;
}

const lettres = Object.fromEntries(Object.keys(RANGS).map(d => [d, Object.fromEntries(RANGS[d].join(' ').split(' ').filter(m => /:[A-Z]$/.test(m)).map(m => [m.at(-1), m.slice(0, -2)]))]));
/** Touche physique où une lettre est gravée : comme Shortcut.key dans Prefs.swift, M et W changent de place avec la disposition. */
export const codeDe = (k, dispo) => lettres[dispo][k] ?? k;

/** Touches à enfoncer pour un raccourci, dans l'ordre où on les presse. */
export function codes({ m, k }, dispo, n = 0) {
  return [...m].map(x => ({ c: 'ControlLeft', a: 'AltLeft', s: 'ShiftLeft' })[x]).concat(k === '1-9' ? 'Digit' + (reste(n, 9) + 1) : codeDe(k, dispo));
}

/** Raccourci tapé pour de vrai, ou null. */
export function reconnais(e, dispo) {
  if (e.metaKey || !e.altKey) return null;
  const chiffre = /^Digit([1-9])$/.exec(e.code)?.[1];
  if (chiffre) return e.ctrlKey && !e.shiftKey ? { id: 'apps', n: chiffre - 1 } : null;
  const x = raccourcis.find(({ id, m, k }) => codeDe(k, dispo) === e.code && m.includes('c') === e.ctrlKey && (m.includes('s') === e.shiftKey || id === 'selecteur'));
  return x ? { id: x.id, pas: x.id === 'selecteur' && e.shiftKey ? -1 : 1 } : null;
}

/** Disposition trahie par une lettre tapée sans rien tenir, sinon null. */
export function devine({ code, key = '', altKey, ctrlKey, metaKey }) {
  if (altKey || ctrlKey || metaKey) return null;
  const l = key.toUpperCase(), oui = d => /^[A-Z]$/.test(l) && lettres[d][l] === code;
  return oui('azerty') === oui('qwerty') ? null : oui('azerty') ? 'azerty' : 'qwerty';
}

// MARK: Petit écran

/** Cadres en fraction de la place sous la barre des menus : x, y, largeur, hauteur. */
const A = [.05, .07, .5, .62], B = [.36, .2, .36, .58], DOCK = [.13, .87, .74, .11];
const touche = ([x, y, w, h], [X, Y, W, H]) => x < X + W && X < x + w && y < Y + H && Y < y + h;

/** Ce que montre l'écran quand le raccourci est fait n fois de plus. Refaire une moitié donne un tiers puis deux tiers, comme Zones.next. */
export function scene(id, n = 0) {
  const s = { vue: 'repos', a: A, b: B, rang: 0, ile: null, devant: 'a' }, ferme = reste(n, 2) === 1, w = [1 / 2, 1 / 3, 2 / 3][reste(n, 3)];
  const cadres = {
    gauche: [0, 0, w, 1], droite: [1 - w, 0, w, 1], haut: [0, 0, 1, w], bas: [0, 1 - w, 1, w], plein: [0, 0, 1, 1],
    hautgauche: [0, 0, .5, .5], hautdroit: [.5, 0, .5, .5], basgauche: [0, .5, .5, .5], basdroit: [.5, .5, .5, .5], centrer: [(1 - A[2]) / 2, (1 - A[3]) / 2, A[2], A[3]],
  };
  if (cadres[id]) s.a = cadres[id];
  else if (id === 'apps') Object.assign(s, { vue: 'apps', rang: reste(n, 9), b: [.27, .12, .5, .64], devant: 'b' });
  else if (id === 'selecteur') Object.assign(s, { vue: 'selecteur', rang: reste(n + 1, 3) });
  else if (id === 'micro' || id === 'casque') Object.assign(s, { vue: 'ile', ile: ferme ? id + '.non' : id });
  else if (id === 'pomodoro') Object.assign(s, { vue: 'ile', ile: id });
  else if (id === 'texte') Object.assign(s, { vue: id, ile: id });
  else if (id === 'bureau' && !ferme) Object.assign(s, { vue: id, a: [-.485, .07, .5, .62], b: [.985, .2, .36, .58] });
  else if (!ferme && id !== 'bureau') s.vue = id;
  // Réglage d'origine du masquage : le dock s'efface quand une fenêtre le recouvre.
  s.cache = touche(s.a, DOCK) || touche(s.b, DOCK);
  return s;
}

/** Transformation qui ramène un élément de sa nouvelle place à l'ancienne. */
export const inverse = (a, b) => `translate(${a.left - b.left}px, ${a.top - b.top}px) scale(${a.width / b.width}, ${a.height / b.height})`;

// MARK: Recherche

/** Texte sans accents ni majuscules. */
export const plie = s => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/œ/g, 'oe').replace(/\u00a0/g, ' ').replace(/[’‘]/g, '\'');
export const mots = s => plie(s).replace(/[⌃⌥⇧`]/g, ' ').split(/\s+/).filter(Boolean);

/** Numéros des entrées { titre, texte } qui contiennent tous les mots, les titres d'abord. */
export function filtre(entrees, requete) {
  const q = mots(requete), dans = s => q.every(m => s.includes(m));
  const l = entrees.map((e, i) => ({ i, titre: plie(e.titre), tout: plie(e.titre + ' ' + e.texte) })).filter(e => dans(e.tout));
  return [...l.filter(e => dans(e.titre)), ...l.filter(e => !dans(e.titre))].map(e => e.i);
}

/** Découpe un texte en morceaux [texte, trouvé], même si les accents diffèrent. */
export function surligne(texte, q) {
  const place = [], oui = new Set();
  // Une lettre peut en donner deux une fois simplifiée (œ) : on retient d'où vient chacune.
  const simple = [...texte].map((c, i) => { const p = plie(c); place.push(...Array(p.length).fill(i)); return p; }).join('');
  for (const m of q) for (let i = simple.indexOf(m); i >= 0; i = simple.indexOf(m, i + m.length)) for (let j = i; j < i + m.length; j++) oui.add(place[j]);
  return [...texte].reduce((l, c, i) => { const o = oui.has(i); if (l.length && l.at(-1)[1] === o) l.at(-1)[0] += c; else l.push([c, o]); return l; }, []);
}
const marque = (s, q) => q.length ? surligne(s, q).map(([x, o]) => o ? `<mark>${echappe(x)}</mark>` : echappe(x)).join('') : echappe(s);
/** Phrase avec ses exemples de saisie, notés entre accents graves. */
const phrase = (s, q = []) => s.split('`').map((x, i) => i % 2 ? `<code>${marque(x, q)}</code>` : marque(x, q)).join('');

/** Case voisine dans la direction de la flèche, quelle que soit la grille. */
export function voisin(cases, i, sens) {
  const [dx, dy] = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[sens];
  let mieux = i, cout = Infinity;
  cases.forEach((b, j) => {
    const x = b.x - cases[i].x, y = b.y - cases[i].y, loin = x * dx + y * dy, c = loin + 4 * (Math.abs(x * dy) + Math.abs(y * dx));
    if (loin > 1 && c < cout) { mieux = j; cout = c; }
  });
  return mieux;
}

// MARK: Dans la page

const GRAVE = { Space: 'fon.espace', Tab: '⇥', Enter: '↩', ArrowLeft: '←', ArrowRight: '→', ArrowUp: '↑', ArrowDown: '↓' };
const SYMBOLES = { c: '⌃', a: '⌥', s: '⇧' };
const kbd = (s, classe = '') => `<kbd${classe && ` class="${classe}"`}>${echappe(s)}</kbd>`;

/** Touches d'un raccourci, écrites. */
function ecrites({ m, k }, classe) {
  const fin = k === '1-9' ? `${kbd('1', classe)} ${t('fon.a')} ${kbd('9', classe)}` : kbd(GRAVE[k] ? t(GRAVE[k]) : k, classe);
  return [...m].map(x => kbd(SYMBOLES[x], classe)).join('') + fin;
}
/** La même chose en mots, pour VoiceOver qui lit mal ⌃ et ⌥. */
function dites({ m, k }) {
  const [c, a, s, espace, tab, entree, ...fleches] = t('fon.dit').split('|'), noms = { Space: espace, Tab: tab, Enter: entree, ArrowLeft: fleches[0], ArrowRight: fleches[1], ArrowUp: fleches[2], ArrowDown: fleches[3] };
  return [...[...m].map(x => ({ c, a, s })[x]), k === '1-9' ? `1 ${t('fon.a')} 9` : noms[k] ?? k].join(' ') + ', ';
}

function initClavier() {
  const plateau = $('#fon-plateau'), socle = $('#fon-clavier'), ecran = $('#fon-ecran'), liste = $('#fon-rac-liste'), champ = $('#fon-rac-champ');
  const fenetres = { a: $('#fon-fen-a'), b: $('#fon-fen-b') }, vols = new Map(), tenues = new Set();
  const trouve = id => raccourcis.find(x => x.id === id);
  // vu : montré au survol ou au clavier, mais pas encore « pressé » par un clic.
  let dispo = 'azerty', choisie = false, etat = { id: 'recherche', n: 0, vu: true }, eveil = false, attente = 0, parle = 0;

  function dessineClavier() {
    const utiles = new Set(raccourcis.flatMap(x => codes(x, dispo).slice(-1)).concat(Array.from({ length: 9 }, (_, i) => 'Digit' + (i + 1))));
    socle.dataset.dispo = dispo;
    socle.innerHTML = clavier(dispo).map(({ code, signes, place, petit }) => {
      const deux = signes.length === 2 && !/^[A-Za-z]/.test(signes), mot = MOTS[code];
      const v = place.map((x, i) => `--${'clwh'[i]}:${x}`).concat((petit ?? []).map((x, i) => `--p${'clwh'[i]}:${x}`)).join(';');
      const grave = code === 'Space' ? `<b class="nom">${t('fon.espace')}</b>` : deux ? [...signes].map(x => `<b${/^Digit/.test(code) && !/\d/.test(x) ? ' class="bis"' : ''}>${echappe(x)}</b>`).join('') : `<b>${echappe(signes)}</b>${mot ? `<small>${mot}</small>` : ''}`;
      return `<div class="t${deux ? ' deux' : ''}${mot ? ' mod' : ''}${/^(Arrow|F\d|Esc|Fn|Pow)/.test(code) ? ' mini' : ''}${petit ? '' : ' grand'}${utiles.has(code) ? ' utile' : ''}" data-code="${code}" style="${v}"><i>${grave}</i></div>`;
    }).join('');
    $('#fon-dispo').textContent = t(dispo === 'azerty' ? 'fon.qwerty' : 'fon.azerty');
  }

  /** Enfonce les touches tenues pour de vrai, sinon celles du raccourci choisi. */
  function enfonce() {
    const l = tenues.size ? [...tenues] : eveil ? codes(trouve(etat.id), dispo, etat.n) : [];
    for (const e of $$('.t', socle)) {
      const i = l.indexOf(e.dataset.code);
      e.style.setProperty('--retard', i > 0 && !tenues.size && anime() ? i * 55 + 'ms' : '0ms');
      e.classList.toggle('bas', i >= 0);
    }
    ecran.classList.toggle('chiffres', etat.id === 'apps' && eveil || tenues.has('ControlLeft') && tenues.has('AltLeft'));
  }
  /** Relève puis réenfonce, pour qu'un clic se voie même si rien d'autre ne change. */
  function frappe() {
    if (!tenues.size) for (const e of $$('.t.bas', socle)) e.classList.remove('bas');
    setTimeout(enfonce, 110);
  }

  function glisse(fen, [x, y, w, h]) {
    const place = { left: x, top: y, width: w, height: h }, style = Object.fromEntries(Object.entries(place).map(([k, v]) => [k, +(v * 100).toFixed(3) + '%']));
    if (Object.keys(style).every(k => fen.style[k] === style[k])) return;
    const avant = fen.getBoundingClientRect();
    vols.get(fen)?.cancel();
    Object.assign(fen.style, style);
    const apres = fen.getBoundingClientRect();
    if (anime() && avant.width && avant.height && apres.width && apres.height) vols.set(fen, fen.animate([{ transform: inverse(avant, apres) }, { transform: 'none' }], { duration: 460, easing: 'cubic-bezier(.22, .8, .24, 1)' }));
  }

  function montre() {
    const s = scene(etat.id, eveil ? etat.n : 1);
    for (const e of $$('[data-vues]', ecran)) {
      // En se fermant, un panneau garde son contenu : seule son enveloppe s'efface.
      const la = e.dataset.vues.split(' ').includes(s.vue);
      if (la || e.matches('.pan, .ile, .wid, .fleche, .fon-cadre') || e.parentElement.closest('.pan')?.dataset.vues.split(' ').includes(s.vue)) e.classList.toggle('la', la);
    }
    glisse(fenetres.a, s.a);
    glisse(fenetres.b, s.b);
    fenetres.b.classList.toggle('devant', s.devant === 'b');
    ecran.classList.toggle('sansdock', s.cache);
    $('#fon-choix').style.setProperty('--rang', s.rang);
    $('#fon-fen-app').textContent = apps[s.vue === 'apps' ? s.rang : 0][lang() === 'en' ? 2 : 1];
    if (s.ile) {
      $('#fon-ile b').textContent = t('fon.ile.' + s.ile, { n: t('fon.ec.phrase').length });
      $('#fon-ile span').innerHTML = dessins.symbole?.({ pomodoro: 'minuteur', texte: 'texte', casque: 'casque', 'casque.non': 'casque' }[s.ile] ?? 'micro') ?? '';
      $('#fon-ile').classList.toggle('coupe', s.ile === 'micro');
    }
    $$('.app', ecran).forEach((e, i) => {
      const oui = s.vue === 'apps' && i === s.rang;
      e.classList.toggle('ouverte', oui || i === 0 || i === 3);
      if (oui && anime()) e.animate([{ transform: 'none' }, { transform: 'translateY(-38%)', offset: .38 }, { transform: 'none', offset: .72 }, { transform: 'translateY(-9%)', offset: .85 }, { transform: 'none' }], { duration: 620, easing: 'ease-out' });
    });
  }

  function legende() {
    const x = trouve(etat.id);
    $('#fon-touches').innerHTML = ecrites(x, 'enfonce');
    $('#fon-nom').textContent = x.nom[lang()];
    $('#fon-effet').textContent = x.effet[lang()];
    for (const li of $$('[role=option]', liste)) {
      const oui = li.dataset.id === x.id;
      li.setAttribute('aria-selected', oui);
      li.tabIndex = oui ? 0 : -1;
      for (const k of $$('kbd', li)) k.classList.toggle('enfonce', oui);
    }
    // Une ligne filtrée ne reçoit pas le focus : la première visible prend le relais.
    if (!$('[role=option][tabindex="0"]:not([hidden])', liste)) $('[role=option]:not([hidden])', liste)?.setAttribute('tabindex', '0');
  }

  /** Choisit un raccourci. Le refaire compte une fois de plus : il ferme, ou passe à la suite. */
  function presse(id, { n, pas = 1, vu = false, dire = false, suit = false } = {}) {
    etat = { id, n: n ?? (id === etat.id && eveil ? etat.n + pas : 0), vu };
    eveil = true;
    legende();
    enfonce();
    clearTimeout(attente);
    attente = setTimeout(montre, anime() && !tenues.size ? 150 : 0);
    // Sur petit écran, la liste rejoint le raccourci tapé. Jamais au survol : elle filerait sous le curseur.
    const li = suit && liste.scrollWidth > liste.clientWidth && $(`[data-id="${id}"]`, liste);
    if (li) liste.scrollTo({ left: li.offsetLeft - (liste.clientWidth - li.offsetWidth) / 2, behavior: anime() ? 'smooth' : 'auto' });
    clearTimeout(parle);
    if (dire) parle = setTimeout(() => annonce(trouve(id).effet[lang()]), 600);
  }
  /** Clic ou Entrée : le premier appui montre, les suivants refont le raccourci. */
  const appuie = (id, nouveau) => {
    if (id !== etat.id) return presse(id);
    if (nouveau || etat.vu) { etat.vu = false; return frappe(); }
    presse(id);
    frappe();
  };

  function dessineListe() {
    liste.innerHTML = raccourcis.map(x => `<li role="option" data-id="${x.id}" aria-selected="false" tabindex="-1"><span class="sr">${dites(x)}</span><span class="touches" aria-hidden="true">${ecrites(x)}</span><span>${echappe(x.nom[lang()])}</span></li>`).join('');
    trie();
    legende();
  }
  function trie() {
    // Une lettre seule désigne la touche elle-même : « V » donne le presse-papiers, comme « ⌃⌥V » ou « ctrl alt V ».
    const q = mots(champ.value), est = (x, m) => x.k.toLowerCase() === m, seuls = q.filter(m => raccourcis.some(x => est(x, m)));
    const entrees = raccourcis.map(x => ({ titre: x.nom[lang()], texte: `${x.effet[lang()]} ${dites(x)} ${[...x.m].map(c => ({ c: 'ctrl', a: 'alt', s: 'shift maj' })[c]).join(' ')}` }));
    const l = filtre(entrees, q.filter(m => !seuls.includes(m)).join(' ')).filter(i => seuls.every(m => est(raccourcis[i], m)));
    $$('[role=option]', liste).forEach((li, i) => { li.hidden = !l.includes(i); });
    $('#fon-rac-nombre').textContent = t(l.length === 0 ? 'fon.rac.zero' : l.length === 1 ? 'fon.rac.un' : 'fon.rac.n', { n: l.length });
    return l;
  }

  // Le petit dock et les dessins du petit écran.
  const calcul = '<svg viewBox="0 0 100 100"><path d="M50 2C84 2 98 16 98 50S84 98 50 98 2 84 2 50 16 2 50 2Z" fill="#4a4554"/><rect x="24" y="20" width="52" height="16" rx="5" fill="#f4f2f7"/><g fill="#b3aebf"><circle cx="31" cy="52" r="6"/><circle cx="50" cy="52" r="6"/><circle cx="31" cy="72" r="6"/><circle cx="50" cy="72" r="6"/></g><rect x="63" y="46" width="12" height="32" rx="6" fill="#f9a97c"/></svg>';
  const icone = n => n === 'calcul' ? calcul : dessins.apps?.[n]?.(26) ?? '';
  const loupe = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="10.500" cy="10.500" r="6.500"/><path d="m15.500 15.500 5 5"/></svg>';
  const symbole = n => n === 'loupe' ? loupe : dessins.symbole?.(n) ?? '';
  $('#fon-dock').innerHTML = `<span class="grille">${symbole('grille')}</span>${apps.map(([n], i) => `<span class="app">${icone(n)}<b>${i + 1}</b></span>`).join('')}<hr><span class="fon-etat">${symbole('wifi')}${symbole('son')}<b>13:10</b></span>`;
  for (const e of $$('[data-app]', ecran)) e.innerHTML = icone(e.dataset.app);
  for (const e of $$('[data-sym]', ecran)) e.innerHTML = symbole(e.dataset.sym);

  dessineClavier();
  dessineListe();
  enfonce();
  montre();
  // Le premier raccourci se fait tout seul à l'arrivée, une seule fois.
  const arrete = enVue(plateau, () => { if (!eveil) presse('recherche', { n: 0, vu: true }); arrete(); }, null, '-25% 0px');

  // Liste : survol à la souris, toucher, flèches.
  let survol = 0, avant = null;
  const ligne = e => e.target.closest?.('[role=option]')?.dataset.id;
  liste.addEventListener('pointerover', e => {
    const id = ligne(e);
    clearTimeout(survol);
    if (e.pointerType === 'mouse' && id && id !== etat.id) survol = setTimeout(() => presse(id, { n: 0, vu: true }), 60);
  });
  liste.addEventListener('pointerleave', () => clearTimeout(survol));
  liste.addEventListener('pointerdown', () => { clearTimeout(survol); avant = etat.id; });
  liste.addEventListener('click', e => { const id = ligne(e); if (id) appuie(id, avant !== id); });
  liste.addEventListener('focusin', e => { const id = ligne(e); if (id && id !== etat.id) presse(id, { n: 0, vu: true, dire: true }); });
  liste.addEventListener('keydown', e => {
    if (e.ctrlKey || e.altKey || e.metaKey) return;      // c'est un vrai raccourci, pas un déplacement
    if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); appuie(ligne(e)); return; }
    const l = $$('[role=option]:not([hidden])', liste), i = l.indexOf(e.target.closest('[role=option]'));
    const j = e.key === 'Home' ? 0 : e.key === 'End' ? l.length - 1 : /^Arrow/.test(e.key) && i >= 0 ? voisin(l.map(x => ({ x: x.offsetLeft, y: x.offsetTop })), i, e.key) : -1;
    if (j < 0) return;
    e.preventDefault();
    l[j].focus();
  });

  champ.addEventListener('input', () => { const l = trie(); legende(); if (l.length === 1) presse(raccourcis[l[0]].id, { n: 0, vu: true }); });
  champ.addEventListener('keydown', e => {
    if (e.key === 'ArrowDown' || e.key === 'Enter') { e.preventDefault(); $('[role=option]:not([hidden])', liste)?.focus(); }
    if (e.key === 'Escape' && champ.value) { champ.value = ''; trie(); legende(); }
  });

  // Dessin du clavier : une touche utile lance son raccourci. Espace en a deux, elle passe de l'un à l'autre.
  socle.addEventListener('click', e => {
    const code = e.target.closest('.t')?.dataset.code;
    if (/^Digit[1-9]$/.test(code)) return presse('apps', { n: code[5] - 1, suit: true });
    const l = raccourcis.filter(x => codes(x, dispo).at(-1) === code).map(x => x.id);
    if (l.length === 1) appuie(l[0]);
    else if (l.length) presse(l[(l.indexOf(etat.id) + 1) % l.length], { n: 0, suit: true });
  });

  const change = d => { dispo = d; dessineClavier(); enfonce(); };
  $('#fon-dispo').addEventListener('click', () => { choisie = true; change(dispo === 'azerty' ? 'qwerty' : 'azerty'); });

  // Vrai clavier : le dessin suit les doigts. Rien n'est retenu ni bloqué, le navigateur garde ses raccourcis.
  const droite = { ControlRight: 'ControlLeft' };
  addEventListener('keydown', e => {
    if (e.repeat || !e.code || e.code === 'CapsLock') return;
    const d = choisie ? null : devine(e);
    if (d && d !== dispo) change(d);
    tenues.add(droite[e.code] ?? e.code);
    const x = reconnais(e, dispo);
    if (x) presse(x.id, { ...x, dire: true, suit: true }); else enfonce();
  });
  const relache = e => {
    // macOS ne signale pas toujours le relâcher d'une lettre tenue avec ⌘.
    if (!e.code || /^Meta/.test(e.code)) tenues.clear(); else tenues.delete(droite[e.code] ?? e.code);
    enfonce();
  };
  addEventListener('keyup', relache);
  addEventListener('blur', relache);

  document.addEventListener('bulle:langue', () => { dessineClavier(); dessineListe(); enfonce(); montre(); });
}

function initExplorateur() {
  const champ = $('#fon-exp-champ'), panneaux = $('#fon-panneaux'), resultats = $('#fon-resultats'), racine = $('#fon-explorateur');
  const tout = Object.entries(fiches).flatMap(([cat, l]) => l.map(f => ({ cat, f })));
  const ici = f => lang() === 'en' ? f.slice(2) : f.slice(0, 2);
  const ligne = (f, q, cat) => `<div><dt>${marque(ici(f)[0], q)}${cat ? `<small>${t('fon.cat.' + cat)}</small>` : ''}</dt><dd>${phrase(ici(f)[1], q)}</dd></div>`;

  function remplis() {
    for (const [cat, l] of Object.entries(fiches))
      $('#fon-p-' + cat).innerHTML = `<dl class="lignes">${l.map(f => ligne(f, [])).join('')}</dl><p class="note"><a class="lien" href="${CATALOGUE}#${encodeURIComponent(ancres[cat])}">${t('fon.exp.plus')}</a></p>`;
    cherche();
  }
  function cherche() {
    const s = champ.value.trim(), q = mots(s), l = q.length ? filtre(tout.map(({ cat, f }) => ({ titre: ici(f)[0], texte: ici(f)[1].replaceAll('`', '') + ' ' + t('fon.cat.' + cat) })), s) : [];
    panneaux.hidden = q.length > 0;
    resultats.hidden = !q.length;
    racine.classList.toggle('cherche', q.length > 0);
    resultats.innerHTML = l.length ? `<dl class="lignes">${l.map(i => ligne(tout[i].f, q, tout[i].cat)).join('')}</dl>` : '';
    $('#fon-exp-nombre').textContent = !q.length ? t('fon.exp.tout') : t(l.length === 0 ? 'fon.exp.zero' : l.length === 1 ? 'fon.exp.un' : 'fon.exp.n', { n: l.length });
  }

  remplis();
  champ.addEventListener('input', cherche);
  champ.addEventListener('keydown', e => { if (e.key === 'Escape' && champ.value) { champ.value = ''; cherche(); } });
  // Choisir une catégorie quitte la recherche : une seule liste est montrée à la fois.
  onglets($('.onglets', racine), () => { if (champ.value) { champ.value = ''; cherche(); } });
  document.addEventListener('bulle:langue', remplis);
}

export function init() {
  if (!$('#fonctions')) return;
  initClavier();
  initExplorateur();
}
