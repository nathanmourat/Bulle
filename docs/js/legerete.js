// Légèreté : les mesures de la version 4.0 dessinées à l'échelle, puis trois schémas qui font marcher les principes du code.
import { t, ajoute, nombre } from './langue.js';
import { $, $$, borne, anime, enVue, onglets } from './outils.js';
import { DockLayout, Ressort } from './geometrie.js';

ajoute({
  fr: {
    'leg.ouv.temps': '{s}\u00a0s',
    'leg.lou.bouge': '{n} icônes redessinées sur {tout}, {f} images par seconde',
    'leg.lou.repos': 'Au repos\u00a0: plus aucune image calculée ({n} depuis ton arrivée)',
    'leg.pul.dit': '{n} battements en 12\u00a0s, montrés en temps réel',
    'leg.pul.rien': "Aucun battement\u00a0: l'horloge est arrêtée",
    'leg.geo.entree': "curseur {x}, 9 icônes de {i}, écart {e}",
    'leg.geo.sortie': 'case {n}, agrandie {z} fois, décalage {d}',
    'leg.geo.verif': "Cette page vient de refaire le même essai en JavaScript\u00a0: {n} positions du curseur, {e} erreur.",
    'leg.prv.oui': 'trouvée', 'leg.prv.non': 'absente',
    'leg.prv.tout': "Les quatre fonctions sont trouvées, Bulle s'en sert.",
    'leg.prv.reste': "Bulle en trouve {n} sur 4 et s'ouvre normalement, sans ce qui manque.",
    'leg.prv.rien': "Aucune n'est trouvée\u00a0: le dock, la recherche et tout le reste marchent encore.",
  },
  en: {
    'leg.ouv.temps': '{s} s',
    'leg.lou.bouge': '{n} icons redrawn out of {tout}, {f} frames per second',
    'leg.lou.repos': 'At rest: no more frames computed ({n} since you arrived)',
    'leg.pul.dit': '{n} beats in 12 s, shown in real time',
    'leg.pul.rien': 'No beat: the clock is stopped',
    'leg.geo.entree': 'cursor {x}, 9 icons of {i}, gap {e}',
    'leg.geo.sortie': 'cell {n}, magnified {z} times, offset {d}',
    'leg.geo.verif': 'This page has just run the same test again in JavaScript: {n} cursor positions, {e} errors.',
    'leg.prv.oui': 'found', 'leg.prv.non': 'missing',
    'leg.prv.tout': 'All four functions are found, and Bulle uses them.',
    'leg.prv.reste': 'Bulle finds {n} out of 4 and opens normally, without what is missing.',
    'leg.prv.rien': 'None is found: the dock, the search and everything else still work.',
  },
});

// Réglages d'origine de l'app : icônes de 50 points, loupe à 62 %, écart de 8.
const DOCK = { size: 50, magnify: .62, gap: 8 };
const deux = { minimumFractionDigits: 2, maximumFractionDigits: 2 };
const surLangue = f => { document.addEventListener('bulle:langue', f); f(); };

// MARK: fonctions pures, essayées avec node

/** Battements de Pulse sur 12 s : toutes les 3 s, 6 s en mode léger, aucun en veille. Un sur deux relit aussi corbeille et pastilles. */
export function battements(etat) {
  const pas = { secteur: 3, batterie: 6 }[etat];
  return pas ? Array.from({ length: 12 / pas }, (_, i) => ({ s: i * pas + 1.5, tous: i % 2 === 0 })) : [];
}

/** Bord gauche de la barre et de chaque icône, loupe comprise, depuis le bord gauche du dock au repos. */
export function places(d) {
  const barre = d.offset + (d.baseLength - d.length) / 2;
  return { barre, icones: d.units.map((_, i) => barre + d.center(i) - d.size(i) / 2) };
}

/** L'essai de Sources/Tests.swift : un curseur tous les 7 points, et l'icône trouvée doit être celle dessinée dessous. */
export function verifie(apps) {
  const unites = [1, ...Array.from({ length: apps }, (_, i) => i % 5 === 4 ? .3 : 1), 1];
  const p = { ...DOCK, amp: 1, status: 200, length: 1715 }, fin = new DockLayout(unites, { ...p, mouse: 300 });
  let essais = 0, erreurs = 0;
  for (let x = DockLayout.padH; x < fin.baseLength - p.status - DockLayout.padH; x += 7) {
    const d = new DockLayout(unites, { ...p, mouse: x }), i = d.index(x), gauche = places(d).barre + d.center(i) - d.width(i) / 2;
    essais++;
    if (i < 0 || x < gauche - .01 || x > gauche + d.width(i) + .01) erreurs++;
  }
  return { essais, erreurs };
}

// MARK: ouverture, en temps réel

const OUVERTURE = 480;                                   // ms, le plus lent des trois essais

function ouverture() {
  const mini = $('#leg-mini'), tete = $('#leg-tete'), temps = $('#leg-temps');
  let image = 0, ms = OUVERTURE;
  const ecris = () => { temps.textContent = t('leg.ouv.temps', { s: nombre(ms / 1000, deux) }); };
  const joue = () => {
    cancelAnimationFrame(image);
    for (const a of mini.getAnimations({ subtree: true })) a.cancel();
    if (anime()) {
      const easing = 'cubic-bezier(.2, .85, .25, 1)';
      mini.animate([{ transform: 'translateY(140%)' }, { transform: 'none' }], { duration: OUVERTURE, easing });
      // Chaque icône part un peu après la précédente, et toutes arrivent à 0,48 s.
      [...mini.children].forEach((e, i) => e.animate([{ transform: 'scale(.2)', opacity: 0 }, { transform: 'none', opacity: 1 }],
        { delay: i * 28, duration: OUVERTURE - i * 28, easing, fill: 'backwards' }));
    }
    // Sans animations, le dock attend 0,48 s et s'affiche d'un coup : la durée reste visible, sans mouvement.
    mini.classList.toggle('absent', !anime());
    const debut = performance.now();
    const suis = () => {
      ms = Math.min(performance.now() - debut, OUVERTURE);
      tete.style.transform = `scaleX(${ms / OUVERTURE})`;
      ecris();
      if (ms < OUVERTURE) image = requestAnimationFrame(suis); else mini.classList.remove('absent');
    };
    suis();
  };
  $('#leg-rejoue').addEventListener('click', joue);
  const arrete = enVue($('#leg-ouv .scene'), () => { arrete(); joue(); }, null, '0px 0px -25% 0px');
  surLangue(ecris);
}

// MARK: loupe, calculée seulement quand elle bouge

const LARGE = 480, CASES = 9, TRAITS = 80;

function loupe() {
  const svg = $('#leg-loupe'), rang = $('#leg-rang'), etat = $('#leg-etat'), unites = Array(CASES).fill(1);
  const calcule = (mouse, amp) => new DockLayout(unites, { ...DOCK, mouse, amp, status: 0, length: LARGE });
  const repos = calcule(0, 0), x0 = (LARGE - repos.baseLength) / 2, bas = 80;
  svg.innerHTML = `<rect class="leg-barre" y="${bas - repos.icon - 9}" height="${repos.icon + 18}" rx="17"/>`
    + unites.map((_, i) => `<rect class="leg-icone c${i % 6}" width="${repos.icon}" height="${repos.icon}" rx="${repos.icon * .26}"/>`).join('')
    + Array.from({ length: TRAITS }, (_, i) => `<rect class="trait" x="${i * LARGE / TRAITS + 2}" y="100" width="2" height="10" rx="1"/>`).join('');
  const barre = $('.leg-barre', svg), icones = $$('.leg-icone', svg), traits = $$('.trait', svg), amp = new Ressort(0);
  let souris = LARGE / 2, vue = -1, image = 0, avant = 0, dernier = 0, total = 0, rythme = 0, dit = 0, proches = 0, pause = 0;

  const dessine = () => {
    const d = calcule(souris - x0, amp.v), p = places(d);
    barre.setAttribute('x', x0 + p.barre); barre.setAttribute('width', d.length);
    proches = 0;
    icones.forEach((e, i) => {
      const z = d.scale(i), pres = z > 1.001;
      e.setAttribute('transform', `translate(${x0 + p.icones[i]} ${bas - repos.icon * z}) scale(${z})`);
      e.classList.toggle('pres', pres);
      proches += pres;
    });
    vue = souris;
  };
  const ecris = () => {
    etat.textContent = image ? t('leg.lou.bouge', { n: proches, tout: CASES, f: Math.round(rythme) }) : t('leg.lou.repos', { n: nombre(total) });
  };
  const compte = () => {                                 // un trait par image, sur un ruban qui tourne en rond
    traits[total % TRAITS].classList.add('fait');
    traits[(total + 8) % TRAITS].classList.remove('fait');
    total++;
  };
  const boucle = h => {
    const dt = avant ? borne((h - avant) / 1000, .001, .05) : 1 / 60;
    if (avant) rythme = rythme ? rythme * .9 + .1 / dt : 1 / dt;
    avant = h;
    const bouge = souris !== vue || !amp.calme();
    if (bouge) {
      amp.avance(dt, .32);
      if (amp.calme()) amp.pose(amp.cible);
      dessine(); compte(); dernier = h;
    }
    if (h - dernier < 160) {                             // un court sursis, pour ne pas couper entre deux gestes
      image = requestAnimationFrame(boucle);
      if (h - dit > 150) { dit = h; ecris(); }
      return;
    }
    image = avant = rythme = 0;
    ecris();
  };
  const demande = cible => {
    amp.vers(cible);
    if (!anime()) { amp.pose(cible); dessine(); compte(); ecris(); return; }
    if (!image) { dernier = performance.now(); image = requestAnimationFrame(boucle); }
  };
  svg.addEventListener('pointermove', e => {
    clearTimeout(pause);
    const r = svg.getBoundingClientRect();
    souris = borne((e.clientX - r.left) / r.width * LARGE, x0, LARGE - x0);
    rang.value = (souris - x0) / repos.baseLength * 100;
    demande(1);
  });
  for (const n of ['pointerleave', 'pointercancel']) svg.addEventListener(n, () => demande(0));
  // Même chose au clavier et au doigt ; la loupe retombe quand on s'arrête.
  rang.addEventListener('input', () => {
    clearTimeout(pause);
    souris = x0 + rang.value / 100 * repos.baseLength;
    demande(1);
    pause = setTimeout(() => demande(0), 1400);
  });
  dessine();
  surLangue(ecris);
}

// MARK: principe 1, un seul rythme

function pulse() {
  const boite = $('#leg-pulse'), temps = $('#leg-piste'), dit = $('#leg-pul-dit');
  let etat = 'secteur';
  const ecris = () => { const n = battements(etat).length; dit.textContent = t(n ? 'leg.pul.dit' : 'leg.pul.rien', { n }); };
  const montre = () => {
    boite.dataset.etat = etat;
    // Tout est recréé ensemble : le balayage et les battements repartent donc de la même seconde.
    temps.innerHTML = battements(etat).map(b => `<i class="coup${b.tous ? ' tous' : ''}" style="--s:${b.s}">${'<b></b>'.repeat(b.tous ? 4 : 2)}</i>`).join('')
      + (etat === 'veille' ? '' : '<i class="balai"></i>');
    ecris();
  };
  onglets(boite, id => { etat = id.replace('leg-o-', ''); montre(); });
  enVue(temps, () => temps.classList.add('joue'), () => temps.classList.remove('joue'));
  surLangue(ecris);
}

// MARK: principe 2, la géométrie à part

function plan() {
  const svg = $('#leg-plan'), unites = Array(CASES).fill(1), haut = 84;
  const calcule = mouse => new DockLayout(unites, { ...DOCK, mouse, amp: 1, status: 0, length: LARGE });
  const repos = calcule(0), x0 = (LARGE - repos.baseLength) / 2, positions = [];
  for (let x = DockLayout.padH; x < repos.baseLength - DockLayout.padH; x += 7) positions.push(x);
  svg.innerHTML = '<rect class="leg-barre" rx="17"/>' + '<rect class="leg-boite"/>'.repeat(CASES) + '<path class="mire"/>'
    + positions.map(x => `<path class="pas" d="M${x0 + x} 118v9"/>`).join('');
  const barre = $('.leg-barre', svg), cases = $$('.leg-boite', svg), mire = $('.mire', svg), pas = $$('.pas', svg);
  let k = positions.length >> 1, minuteur = 0;

  const montre = () => {
    const x = positions[k], d = calcule(x), p = places(d), ici = d.index(x), un = { maximumFractionDigits: 0 };
    const pose = (e, l) => { for (const n in l) e.setAttribute(n, l[n]); };
    pose(barre, { x: x0 + p.barre, y: haut - d.icon - 9, width: d.length, height: d.icon + 18 });
    cases.forEach((e, i) => {
      const c = d.size(i);
      pose(e, { x: x0 + p.icones[i], y: haut - c, width: c, height: c, rx: c * .26 });
      e.classList.toggle('ici', i === ici);
    });
    mire.setAttribute('d', `M${x0 + x} 8V114`);
    pas.forEach((e, i) => e.classList.toggle('bon', i <= k || !anime()));
    $('#leg-entree').textContent = t('leg.geo.entree', { x: nombre(x, un), i: nombre(d.icon, un), e: nombre(d.gap, un) });
    $('#leg-sortie').textContent = t('leg.geo.sortie', { n: ici + 1, z: nombre(d.scale(ici), deux), d: nombre(Math.round(d.offset) + 0) });
  };
  const stop = () => { clearInterval(minuteur); minuteur = 0; };
  const part = () => { stop(); if (anime()) minuteur = setInterval(() => { k = (k + 1) % positions.length; montre(); }, 70); };
  let visible = false;
  enVue(svg, () => { visible = true; part(); }, () => { visible = false; stop(); });
  document.addEventListener('bulle:anim', () => { montre(); if (visible) part(); else stop(); });

  const bilan = [3, 12, 30].map(verifie).reduce((a, b) => ({ essais: a.essais + b.essais, erreurs: a.erreurs + b.erreurs }));
  surLangue(() => {
    montre();
    $('#leg-verif').textContent = t('leg.geo.verif', { n: nombre(bilan.essais), e: bilan.erreurs });
  });
}

// MARK: principe 3, des fonctions privées facultatives

const PRISE = `<svg viewBox="0 0 84 28" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
<path d="M1 14h22M23 6h10a8 8 0 0 1 0 16H23Z"/><g class="fiche"><path d="M83 14H63M63 6H55a8 8 0 0 0 0 16h8ZM47 10.500h-6M47 17.500h-6"/></g></svg>`;

function prises() {
  const boutons = $$('#leg-prises button'), dit = $('#leg-prv-dit');
  for (const b of boutons) b.insertAdjacentHTML('beforeend', PRISE + '<em class="mono"></em>');
  const ecris = () => {
    const la = b => b.getAttribute('aria-checked') === 'true', n = boutons.filter(la).length;
    for (const b of boutons) $('em', b).textContent = t(la(b) ? 'leg.prv.oui' : 'leg.prv.non');
    const s = t(n === 4 ? 'leg.prv.tout' : n ? 'leg.prv.reste' : 'leg.prv.rien', { n });
    if (dit.textContent !== s) dit.textContent = s;
  };
  $('#leg-prises').addEventListener('click', e => {
    const b = e.target.closest('button');
    if (!b) return;
    b.setAttribute('aria-checked', b.getAttribute('aria-checked') !== 'true');
    ecris();
  });
  surLangue(ecris);
}

export function init() {
  if (!$('#legerete')) return;
  // Les dessins à l'échelle se posent une seule fois, à leur arrivée à l'écran.
  for (const e of $$('#legerete .leg-attend')) {
    const arrete = enVue(e, () => { e.classList.add('vu'); arrete(); }, null, '0px 0px -20% 0px');
  }
  ouverture(); loupe(); pulse(); plan(); prises();
}
