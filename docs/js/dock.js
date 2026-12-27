// Le dock jouable du haut de page : même géométrie que l'app, dessinée en SVG et en HTML.
import { DockLayout, liquidBar, Ressort } from './geometrie.js';
import { apps, symbole, pile, miniatures } from './icones.js';
import { complet, themes } from './themes.js';
import { $, $$, anime, borne, enVue } from './outils.js';
import { t, ajoute, lang, nombre } from './langue.js';
import { ouvreCentre, etat, surEtat } from './centre.js';

ajoute({
  fr: {
    'dock.nom': 'Dock de démonstration', 'dock.lanceur': 'Rechercher', 'dock.calendrier': 'Calendrier', 'dock.mail': 'Mail', 'dock.web': 'Navigateur', 'dock.notes': 'Notes',
    'dock.photos': 'Photos', 'dock.musique': 'Musique', 'dock.terminal': 'Terminal', 'dock.reglages': 'Réglages', 'dock.dossier': 'Cours', 'dock.corbeille': 'Corbeille',
    'dock.w.calendrier': 'Semaine 52', 'dock.w.mail': 'Boîte de réception', 'dock.w.web': 'La Loire à vélo', 'dock.w.web2': 'Recettes', 'dock.w.notes': 'Triphasé', 'dock.w.musique': 'Une chanson inventée', 'dock.w.terminal': 'Bulle', 'dock.w.dossier': '6 fichiers', 'dock.w.photos': 'Photothèque', 'dock.w.reglages': 'Général',
    'dock.ouvertes': '{n} fenêtre ouverte', 'dock.ouvertes+': '{n} fenêtres ouvertes', 'dock.nonlus': '{n} messages non lus', 'dock.fermee': 'fermée',
    'dock.agenda': 'TD Thermique', 'dock.dans': 'dans 25\u00a0min',
    'dock.meteo': 'Météo, 19\u00a0°C', 'dock.wifi': 'Wi-Fi, réseau Maison', 'dock.wifi0': 'Wi-Fi coupé', 'dock.son': 'Son, {n}\u00a0%', 'dock.batterie': 'Batterie, 84\u00a0%, encore 6\u00a0h\u00a012', 'dock.heure': 'Ouvrir le centre de contrôle', 'dock.debit': 'Débit de téléchargement',
  },
  en: {
    'dock.nom': 'Demo dock', 'dock.lanceur': 'Search', 'dock.calendrier': 'Calendar', 'dock.mail': 'Mail', 'dock.web': 'Browser', 'dock.notes': 'Notes',
    'dock.photos': 'Photos', 'dock.musique': 'Music', 'dock.terminal': 'Terminal', 'dock.reglages': 'Settings', 'dock.dossier': 'Coursework', 'dock.corbeille': 'Trash',
    'dock.w.calendrier': 'Week 52', 'dock.w.mail': 'Inbox', 'dock.w.web': 'Cycling the Loire', 'dock.w.web2': 'Recipes', 'dock.w.notes': 'Three-phase', 'dock.w.musique': 'A made-up song', 'dock.w.terminal': 'Bulle', 'dock.w.dossier': '6 files', 'dock.w.photos': 'Library', 'dock.w.reglages': 'General',
    'dock.ouvertes': '{n} open window', 'dock.ouvertes+': '{n} open windows', 'dock.nonlus': '{n} unread messages', 'dock.fermee': 'closed',
    'dock.agenda': 'Heat transfer class', 'dock.dans': 'in 25\u00a0min',
    'dock.meteo': 'Weather, 19\u00a0°C', 'dock.wifi': 'Wi-Fi, Home network', 'dock.wifi0': 'Wi-Fi off', 'dock.son': 'Sound, {n}%', 'dock.batterie': 'Battery, 84%, 6\u00a0h\u00a012\u00a0min left', 'dock.heure': 'Open the control center', 'dock.debit': 'Download rate',
  },
});

// Mêmes largeurs relatives que DockModel.units : 1 pour une icône, 0,3 pour un séparateur.
const tout = [
  { id: 'lanceur', ouvertes: 0 }, { id: 'calendrier', ouvertes: 1 }, { id: 'mail', ouvertes: 1, pastille: 3 }, { id: 'web', ouvertes: 2 }, { id: 'notes', ouvertes: 1 },
  { id: 'photos', ouvertes: 0 }, { id: 'musique', ouvertes: 1 }, { id: 'terminal', ouvertes: 3 }, { id: 'reglages', ouvertes: 0 }, { id: 'sep', u: .3 }, { id: 'dossier', ouvertes: 0 }, { id: 'corbeille', ouvertes: 0 },
];
const petit = ['lanceur', 'calendrier', 'mail', 'web', 'musique', 'reglages'];
const grille = '<span class="tuile-lanceur"><svg viewBox="0 0 24 24" aria-hidden="true"><g fill="currentColor">' + [5, 12, 19].flatMap(y => [5, 12, 19].map(x => `<circle cx="${x}" cy="${y}" r="2.3"/>`)).join('') + '</g></svg></span>';
const NS = 'http://www.w3.org/2000/svg';

export function creeDock(zone) {
  let cases = [], units = [], status = 0, W = 0, detache = false;
  let style = complet(themes[0]);
  const amp = new Ressort(), souris = new Ressort(), bosse = new Ressort(), etiquette = new Ressort();
  let layout, survole = -1, actif = false, image = 0, avant = 0, visible = true, vague = null, tactile = 0;

  zone.innerHTML = `<div class="ombre" aria-hidden="true"></div><div class="barre-verre" aria-hidden="true"></div>
<svg class="barre" aria-hidden="true"><defs>
<linearGradient id="d-arete" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#fff" stop-opacity=".95"/><stop offset=".33" stop-color="#fff" stop-opacity=".35"/><stop offset=".66" stop-color="#fff" stop-opacity=".2"/><stop offset="1" stop-color="#fff" stop-opacity=".75"/></linearGradient>
<linearGradient id="d-degrade"><stop class="g1"/><stop offset="1" class="g2"/></linearGradient>
<radialGradient id="d-reflet"><stop stop-color="#fff" stop-opacity=".34"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient><clipPath id="d-coupe"><path/></clipPath></defs>
<path class="teinte"/><path class="degrade" fill="url(#d-degrade)"/><g clip-path="url(#d-coupe)"><ellipse class="reflet" rx="120" ry="46" fill="url(#d-reflet)"/><path class="interieur"/></g><path class="arete"/></svg>
<div class="cases" role="toolbar"></div><div class="etat"></div>
<div class="nom-app" aria-hidden="true"></div><div class="apercu" aria-hidden="true"></div>`;
  const verre = $('.barre-verre', zone), svg = $('.barre', zone), chemins = $$('path', svg), reflet = $('.reflet', svg), rangee = $('.cases', zone), zoneEtat = $('.etat', zone), nom = $('.nom-app', zone), apercu = $('.apercu', zone), ombre = $('.ombre', zone);

  // Contenu

  const dessin = c => c.id === 'lanceur' ? grille : c.id === 'calendrier' ? apps.calendrier(new Date().getDate()) : apps[c.id]();
  function decris(c) {
    const l = [t('dock.' + c.id)];
    if (c.pastille) l.push(t('dock.nonlus', { n: c.pastille }));
    if (c.ouvertes) l.push(t(c.ouvertes > 1 ? 'dock.ouvertes+' : 'dock.ouvertes', { n: c.ouvertes }));
    return l.join(', ');
  }
  function construis() {
    detache = zone.clientWidth < 760;
    cases = tout.filter(c => !detache || petit.includes(c.id));
    units = cases.map(c => c.u ?? 1);
    rangee.setAttribute('aria-label', t('dock.nom'));
    rangee.innerHTML = cases.map((c, i) => c.u ? '<span class="sep" aria-hidden="true"></span>'
      : `<button type="button" class="case" data-id="${c.id}" data-i="${i}" tabindex="${i ? -1 : 0}" aria-label="${decris(c)}"><span class="saute"><span class="icone">${dessin(c)}</span>${c.pastille ? `<b class="pastille" aria-hidden="true">${c.pastille}</b>` : ''}</span></button><span class="temoin" aria-hidden="true"></span>`).join('');
    cases.forEach((c, i) => { c.el = rangee.querySelector(`[data-i="${i}"]`) ?? $('.sep', rangee); c.saute = $('.saute', c.el); c.marque = c.u ? null : c.el.nextElementSibling; });
    construisEtat();
    habille();
  }
  function construisEtat() {
    const b = (page, contenu, cle, vars, classe = '') => `<button type="button" data-page="${page}" class="${classe}" aria-haspopup="dialog"${page === 'accueil' ? '' : ` aria-label="${t(cle, vars)}"`}>${contenu}${page === 'accueil' ? `<span class="sr">, ${t(cle, vars)}</span>` : ''}</button>`;
    const ouverte = $('[aria-expanded=true]', zoneEtat)?.dataset.page, l = zone.clientWidth, d = new Date(), loc = lang() === 'fr' ? 'fr-FR' : 'en-GB';
    const heure = d.toLocaleTimeString(loc, { hour: '2-digit', minute: '2-digit' }), date = d.toLocaleDateString(lang() === 'fr' ? 'fr-FR' : 'en-US', { weekday: 'short', day: 'numeric', month: 'short' });
    const tenu = zoneEtat.contains(document.activeElement) && document.activeElement.dataset.page;
    zoneEtat.innerHTML = [
      detache ? '' : '<span class="filet" aria-hidden="true"></span>',
      l > 1330 ? `<span class="agenda"><b>${t('dock.agenda')}</b><small>${symbole('visio')}${t('dock.dans')}</small></span>` : '',
      l > 900 ? `<span class="meteo" role="img" aria-label="${t('dock.meteo')}">${symbole('soleil')}19°</span>` : '',
      l > 1120 && etat.wifi ? `<span class="debit" role="img" aria-label="${t('dock.debit')}, ${nombre(2.4)}\u00a0${lang() === 'fr' ? 'Mo/s' : 'MB/s'}"><span>↓ ${nombre(2.4)}\u00a0${lang() === 'fr' ? 'Mo/s' : 'MB/s'}</span><span>↑ 180\u00a0${lang() === 'fr' ? 'Ko/s' : 'KB/s'}</span></span>` : '',
      b('wifi', symbole('wifi'), etat.wifi ? 'dock.wifi' : 'dock.wifi0', {}, etat.wifi ? '' : 'coupe'),
      b('son', symbole(etat.volume ? 'son' : 'muet'), 'dock.son', { n: etat.volume }),
      b('batterie', `${pile(84)}<span class="niveau">84${lang() === 'fr' ? '\u00a0' : ''}%<i> · 6\u00a0h\u00a012</i></span>`, 'dock.batterie', {}, 'batterie'),
      b('accueil', etat.minuteur ? `<b class="compte">${etat.minuteur}</b><small>${heure}</small>` : `<b>${heure}</b><small>${date}</small>`, 'dock.heure', {}, 'heure'),
    ].join('');
    if (ouverte) $(`[data-page="${ouverte}"]`, zoneEtat)?.setAttribute('aria-expanded', 'true');
    if (tenu) $(`[data-page="${tenu}"]`, zoneEtat)?.focus({ preventScroll: true });
    zoneEtat.classList.toggle('detache', detache);
    status = detache ? 0 : Math.ceil(zoneEtat.getBoundingClientRect().width);
    mesure();
  }

  // Apparence

  const opt = (k, d) => style.options[k] ?? d;
  function habille() {
    const clair = style.mode === 1, forme = opt('look.bar', 0), z = zone.style, hex = v => '#' + v;
    // Barre presque transparente sur une page claire : l'encre passe au noir pour rester lisible.
    const sombre = clair || style.mode === 0 && forme !== 6 && style.verre < .3 && document.documentElement.dataset.mode === 'light';
    zone.dataset.barre = forme; zone.dataset.clair = clair; zone.dataset.encre = sombre ? 'noire' : 'blanche'; zone.dataset.marque = opt('look.dots', 0); zone.dataset.gris = !!opt('look.gray', false);
    z.setProperty('--teinte', style.mode === 2 ? hex(style.couleur) : clair ? '#fff' : '#000');
    z.setProperty('--teinte-o', forme === 7 ? 1 : style.mode === 2 ? Math.min(.9, style.verre + .2) : clair ? Math.min(.9, style.verre + .3) : style.verre);
    z.setProperty('--dock-encre', sombre ? '#141414' : '#fff');
    z.setProperty('--degrade-o', opt('look.gradient', false) ? .4 : 0);
    z.setProperty('--g1', hex(opt('look.gradientA', '4d66f2'))); z.setProperty('--g2', hex(opt('look.gradientB', 'e659b3')));
    z.setProperty('--arete-dock', opt('look.rimTint', false) ? hex(opt('look.rimColor', '66ccff')) : 'url(#d-arete)');
    z.setProperty('--arete-o', opt('look.rim', true) && forme !== 4 && forme !== 6 ? 1 : 0);
    z.setProperty('--marque', opt('look.dotTint', false) ? hex(opt('look.dotColor', '4dcc80')) : sombre ? '#141414' : '#fff');
    z.setProperty('--ferme', opt('look.closed', 100) / 100);
    z.setProperty('--ombre-o', forme === 7 ? .28 : style.ombre);
    zone.classList.toggle('chasse', opt('look.labelFont', 0) === 3);
    if (forme === 6) pixellise(); else $$('.pixels', rangee).forEach(e => e.remove());
    marques(); mesure();
  }
  // Rétro : l'icône est réduite à 11 points puis agrandie sans lissage, comme dans l'app.
  async function pixellise() {
    for (const c of cases) {
      if (c.u || c.id === 'lanceur' || $('.pixels', c.el)) continue;
      const im = new Image(); im.src = 'data:image/svg+xml,' + encodeURIComponent(dessin(c).replace('<svg ', `<svg xmlns="${NS}" width="100" height="100" `));
      try { await im.decode(); } catch { continue; }
      if (zone.dataset.barre !== '6' || $('.pixels', c.el)) return;
      const k = Object.assign(document.createElement('canvas'), { width: 11, height: 11, className: 'pixels' });
      k.getContext('2d').drawImage(im, 0, 0, 11, 11);
      $('.icone', c.el).append(k);
    }
  }
  function marques() {
    const points = opt('look.dots', 0) === 0;
    for (const c of cases) if (c.marque) {
      c.marque.innerHTML = c.ouvertes ? '<i></i>'.repeat(points ? Math.min(3, c.ouvertes) : 1) : '';
      c.el.classList.toggle('fermee', !c.ouvertes && !['lanceur', 'dossier', 'corbeille'].includes(c.id));
    }
  }

  // Géométrie

  const calcule = () => new DockLayout(units, { mouse: souris.v, amp: amp.v, status, length: W, size: style.taille, magnify: style.loupe, gap: style.ecart, room: detache ? 1.2 : 3.2 });
  function mesure() {
    W = zone.clientWidth;
    if (!W || !units.length) return;
    layout = calcule();
    const grand = layout.icon * (1 + layout.boost);
    zone.style.setProperty('--icone', layout.icon + 'px'); zone.style.setProperty('--grand', grand + 'px');
    zone.style.setProperty('--barre', layout.height + 'px'); zone.style.setProperty('--deborde', layout.overflow + 'px');
    // Un clavier ou un doigt doit trouver une case d'au moins 24 points, même quand le dock est petit.
    dessine();
  }
  function dessine() {
    layout = calcule();
    const l = layout, rayon = zone.dataset.barre === '6' ? 0 : zone.dataset.barre === '7' ? Math.min(16, style.arrondi) : style.arrondi;
    const gauche = (W - l.baseLength) / 2 + (l.baseLength - l.length) / 2 + l.offset;
    const forme = zone.dataset.barre, leve = ['4', '6', '7'].includes(forme) ? 0 : borne(bosse.v, 0, 36);
    const d = liquidBar(l.length, l.height, survole >= 0 || leve > .5 ? etiquette.v : 0, leve, rayon);
    verre.style.transform = svg.style.transform = `translate3d(${gauche}px,0,0)`;
    verre.style.clipPath = `path("${d}")`;
    for (const c of chemins) c.setAttribute('d', d);
    reflet.setAttribute('cx', etiquette.v); reflet.setAttribute('cy', 40 - leve * .4); reflet.style.opacity = amp.v;
    ombre.style.transform = `translate3d(${gauche}px,0,0) scaleX(${l.length / 1000})`;
    let x = gauche + DockLayout.padH;
    const plein = 1 + l.boost;
    cases.forEach((c, i) => {
      const w = l.width(i), m = x + w / 2;
      c.el.style.transform = c.u ? `translate3d(${m}px,0,0)` : `translate3d(${m - l.icon * plein / 2}px,0,0) scale(${l.scale(i) / plein})`;
      if (c.marque) c.marque.style.transform = `translate3d(${m}px,0,0)`;
      x += w;
    });
    if (!detache) zoneEtat.style.transform = `translate3d(${gauche + l.length - DockLayout.padH - status}px,0,0)`;
    if (survole >= 0) {
      const b = apercu.classList.contains('vu') ? apercu : nom, c = borne(gauche + etiquette.v, demi + 6, W - demi - 6);
      b.style.setProperty('--x', c + 'px');
    }
  }

  // Mouvement : les ressorts de Dock.swift, arrêtés dès que plus rien ne bouge.

  let demi = 0;   // demi-largeur de l'étiquette, mesurée quand elle change
  function survol(i) {
    if (i === survole) return;
    if (survole >= 0) cases[survole]?.el.classList.remove('survolee');
    survole = i;
    const c = cases[i];
    if (!c || c.u) { nom.classList.remove('vu'); apercu.classList.remove('vu'); return; }
    c.el.classList.add('survolee');
    const mini = miniatures[c.id], fen = c.ouvertes && mini && !detache;
    nom.textContent = t('dock.' + c.id);
    nom.classList.toggle('vu', !fen); apercu.classList.toggle('vu', !!fen);
    if (fen) {
      const titres = [t('dock.w.' + c.id), t('dock.w.web2')];
      apercu.innerHTML = `<b>${t('dock.' + c.id)}</b><div>${Array.from({ length: Math.min(2, c.ouvertes) }, (_, k) => `<figure>${mini()}<figcaption>${c.id === 'web' ? titres[k] : titres[0]}</figcaption></figure>`).join('')}</div>`;
    }
    demi = (fen ? apercu : nom).offsetWidth / 2;
  }
  function tourne(ms) {
    image = 0;
    const dt = avant ? Math.min(.05, (ms - avant) / 1000) : 1 / 120;
    avant = ms;
    if (vague) {
      const p = (ms - vague.t0) / vague.duree;
      if (vague.t0 === 0) vague.t0 = ms;
      else if (p >= 1) { vague = null; amp.vers(0); }
      else { souris.pose(layout.starts[0] + (layout.starts.at(-1) - layout.starts[0]) * (p < .5 ? 2 * p * p : 1 - (2 - 2 * p) ** 2 / 2)); amp.pose(Math.sin(Math.PI * p) ** .6); }
    }
    const net = !anime();
    if (net) { amp.pose(amp.cible); souris.pose(souris.cible); } else {
      amp.avance(dt, amp.cible ? .28 : .35);
      souris.avance(dt, .12, .9);
    }
    const i = amp.v > (net ? 0 : .02) && (actif || vague) ? layout.index(souris.v) : -1;
    survol(vague ? -1 : i);
    layout = calcule();
    // Même règle que l'app : la bosse vise le centre de l'icône survolée.
    const vise = i >= 0 ? layout.center(i) : Math.min(souris.v, layout.length);
    const haut = i >= 0 ? Math.min(36, layout.icon * .5 * amp.v * Math.min(1, layout.boost / .62)) : 0;
    if (net || bosse.v < .5) etiquette.pose(vise); else { etiquette.vers(vise); etiquette.avance(dt, .12, .9); }
    if (net) bosse.pose(haut); else { bosse.vers(haut); bosse.avance(dt, .12, .9); }
    dessine();
    if (visible && !document.hidden && (vague || !(amp.calme() && souris.calme(.05) && bosse.calme(.05) && etiquette.calme(.05)))) image = requestAnimationFrame(tourne);
    else { avant = 0; if (!amp.cible) { amp.pose(0); bosse.pose(0); dessine(); } }
  }
  const reveille = () => { if (!image) image = requestAnimationFrame(tourne); };
  // Animations réduites : la souris montre le nom sans loupe, et seul le clavier grossit, comme dans l'app.
  function pointe(x, loupe = anime()) {
    vague = null;
    if (!actif) { actif = true; if (amp.v < .05) souris.pose(x); zone.classList.add('active'); }
    amp.vers(loupe ? 1 : .001); souris.vers(x); reveille();
  }
  function quitte() { if (!actif) return; actif = false; amp.vers(0); survol(-1); zone.classList.remove('active'); reveille(); }

  // Le curseur est lu dans le repère de la barre au repos, comme DockLayout.mouse.
  const lieu = e => { const r = zone.getBoundingClientRect(); return { x: (e.clientX - r.left) * W / r.width - (W - layout.baseLength) / 2, y: r.bottom - DockLayout.bottom - e.clientY }; };
  zone.addEventListener('pointermove', e => {
    if (e.pointerType === 'touch' && !tactile) return;
    const p = lieu(e), haut = layout.height + (actif ? layout.overflow + 6 : 0);
    if (p.y > -DockLayout.bottom && p.y < haut && p.x > 0 && p.x < layout.starts.at(-1)) pointe(p.x); else if (!tactile) quitte(); else pointe(borne(p.x, 1, layout.starts.at(-1) - 1));
  });
  zone.addEventListener('pointerleave', () => { if (!tactile) quitte(); });
  zone.addEventListener('pointerdown', e => { if (e.pointerType !== 'touch' || !e.target.closest('.case')) return; clearTimeout(tactile); tactile = 1; pointe(lieu(e).x); });
  const leve = () => { if (tactile) { clearTimeout(tactile); tactile = setTimeout(() => { tactile = 0; quitte(); }, 900); } };
  addEventListener('pointerup', leve); addEventListener('pointercancel', leve);

  // Clavier : une seule étape de tabulation, puis les flèches, avec la même loupe.
  rangee.addEventListener('focusin', e => { const i = +e.target.dataset.i; if (e.target.matches(':focus-visible')) pointe(layout.middle(i), true); });
  rangee.addEventListener('focusout', () => { if (!tactile) quitte(); });
  rangee.addEventListener('keydown', e => {
    const l = cases.filter(c => !c.u).map(c => c.el), i = l.indexOf(document.activeElement), j = { ArrowRight: i + 1, ArrowLeft: i - 1, Home: 0, End: l.length - 1 }[e.key];
    if (i < 0 || j === undefined) return;
    e.preventDefault(); l.forEach(b => { b.tabIndex = -1; });
    const b = l[(j + l.length) % l.length]; b.tabIndex = 0; b.focus();
  });
  rangee.addEventListener('click', e => {
    const c = cases[+(e.target.closest('.case')?.dataset.i ?? -1)];
    if (!c) return;
    if (c.id === 'lanceur') { document.getElementById('recherche')?.scrollIntoView(); $('#recherche input')?.focus({ preventScroll: true }); return; }
    if (c.ouvertes || ['dossier', 'corbeille'].includes(c.id)) { if (anime()) c.saute.animate([{ transform: 'scale(1)' }, { transform: 'scale(.88)' }, { transform: 'scale(1)' }], { duration: 260, easing: 'ease-out' }); return; }
    // Rebond de lancement : 20 points vers le haut en 0,3 s, puis retour.
    const fin = () => { c.ouvertes = 1; marques(); c.el.setAttribute('aria-label', decris(c)); survole = -1; reveille(); };
    if (!anime()) return fin();
    c.saute.animate([{ transform: 'translateY(0)', easing: 'cubic-bezier(.2,.7,.4,1)' }, { transform: 'translateY(-20px)', easing: 'cubic-bezier(.6,0,.8,.3)' }, { transform: 'translateY(0)' }], { duration: 600 }).onfinish = fin;
  });
  // Près de l'heure, la loupe se repose.
  for (const n of ['pointerover', 'focusin', 'pointerdown']) zoneEtat.addEventListener(n, () => { tactile = 0; quitte(); });
  zoneEtat.addEventListener('click', e => { const b = e.target.closest('[data-page]'); if (b) ouvreCentre(b.dataset.page, b); });

  surEtat(construisEtat);
  document.addEventListener('bulle:langue', construis);
  let large = 0;
  new ResizeObserver(() => { const l = zone.clientWidth; if (l === large) return; large = l; construis(); }).observe(zone);
  enVue(zone, () => { visible = true; reveille(); }, () => { visible = false; });
  setInterval(() => { if (visible && !document.hidden && !zoneEtat.contains(document.activeElement)) construisEtat(); }, 20_000);
  construis(); large = zone.clientWidth;

  return {
    regle(s) { style = complet({ ...style, ...s, options: s.options ?? style.options }); habille(); reveille(); },
    theme(s) { style = complet(s); habille(); reveille(); },
    /** Une vague douce traverse le dock une seule fois, puis rend la main. */
    vague() { if (anime() && !actif) { vague = { t0: 0, duree: 1400 }; reveille(); } },
    get layout() { return layout; }, get style() { return style; },
    pointe: i => pointe(layout.middle(i), true), quitte,
  };
}
