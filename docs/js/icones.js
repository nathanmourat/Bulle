// Icônes dessinées pour ce site : aucune n'est reprise de macOS ni d'une autre app.

const carre = 'M50 2C84 2 98 16 98 50S84 98 50 98 2 84 2 50 16 2 50 2Z';
const app = (nom, haut, bas, dedans) => `<svg viewBox="0 0 100 100" aria-hidden="true"><defs>
<linearGradient id="i-${nom}" x1="0" y1="0" x2="0" y2="1"><stop stop-color="${haut}"/><stop offset="1" stop-color="${bas}"/></linearGradient>
<clipPath id="c-${nom}"><path d="${carre}"/></clipPath></defs>
<path d="${carre}" fill="url(#i-${nom})"/><g clip-path="url(#c-${nom})">${dedans}</g>
<path d="${carre}" fill="none" stroke="#fff" stroke-opacity=".28" stroke-width="1.6"/></svg>`;

const petales = [0, 60, 120, 180, 240, 300].map((a, i) =>
  `<ellipse cx="50" cy="31" rx="12.500" ry="19" fill="${['#F9A97C', '#FFD60A', '#30D158', '#00D0E0', '#6E7BFF', '#D0496F'][i]}" fill-opacity=".86" transform="rotate(${a} 50 50)"/>`).join('');

export const apps = {
  calendrier: j => app('cal', '#ffffff', '#e9e7ee', `<rect width="100" height="31" fill="#e5484d"/><circle cx="31" cy="15.500" r="4" fill="#fff" fill-opacity=".85"/><circle cx="69" cy="15.500" r="4" fill="#fff" fill-opacity=".85"/><text x="50" y="78" text-anchor="middle" font-family="-apple-system,system-ui,sans-serif" font-size="46" font-weight="600" fill="#241f2e">${j}</text>`),
  mail: () => app('mail', '#4fb6ff', '#1763e6', '<rect x="17" y="29" width="66" height="44" rx="8" fill="#fff"/><path d="M20 34 45 55q5 4 10 0L80 34" fill="none" stroke="#1763e6" stroke-width="4.500" stroke-linecap="round" stroke-linejoin="round"/>'),
  web: () => app('web', '#2fd4c4', '#0a6f8f', '<circle cx="50" cy="50" r="31" fill="none" stroke="#fff" stroke-width="4"/><path d="M50 19v62M19 50h62M50 19c-22 18-22 44 0 62M50 19c22 18 22 44 0 62" fill="none" stroke="#fff" stroke-width="3.200" stroke-opacity=".9"/>'),
  notes: () => app('notes', '#fffdf6', '#efeade', '<rect width="100" height="27" fill="#ffc93c"/><path d="M20 44h60M20 58h60M20 72h38" stroke="#8d8674" stroke-width="4.500" stroke-linecap="round"/>'),
  photos: () => app('photos', '#ffffff', '#ece9f1', petales),
  musique: () => app('mus', '#ff7a7f', '#d0275f', '<path d="M40 68V32l30-7v36" fill="none" stroke="#fff" stroke-width="6" stroke-linejoin="round"/><ellipse cx="32" cy="69" rx="10" ry="8" fill="#fff"/><ellipse cx="62" cy="62" rx="10" ry="8" fill="#fff"/>'),
  terminal: () => app('term', '#3a3644', '#15131b', '<path d="m24 34 17 15-17 15" fill="none" stroke="#30D158" stroke-width="6.500" stroke-linecap="round" stroke-linejoin="round"/><path d="M50 66h26" stroke="#fff" stroke-width="6.500" stroke-linecap="round"/>'),
  reglages: () => app('reg', '#a7a3b3', '#5e5a6b', '<g stroke="#fff" stroke-width="5" stroke-linecap="round"><path d="M22 32h56M22 50h56M22 68h56"/></g><g fill="#5e5a6b" stroke="#fff" stroke-width="5"><circle cx="62" cy="32" r="7.500"/><circle cx="36" cy="50" r="7.500"/><circle cx="66" cy="68" r="7.500"/></g>'),
  dossier: () => `<svg viewBox="0 0 100 100" aria-hidden="true"><defs><linearGradient id="i-dos" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#8fd0ff"/><stop offset="1" stop-color="#3b8fe0"/></linearGradient></defs><path d="M8 26q0-9 9-9h21q5 0 8 4l4 5h33q9 0 9 9v6H8Z" fill="#2f78c4"/><rect x="8" y="32" width="84" height="54" rx="10" fill="url(#i-dos)"/><rect x="8.800" y="32.800" width="82.400" height="52.400" rx="9.500" fill="none" stroke="#fff" stroke-opacity=".4" stroke-width="1.600"/><path d="m50 47 17 7-17 7-17-7Zm-10 11v7q10 7 20 0v-7" fill="none" stroke="#fff" stroke-width="3.400" stroke-linejoin="round"/></svg>`,
  corbeille: () => '<svg viewBox="0 0 100 100" aria-hidden="true"><defs><linearGradient id="i-cor" x1="0" y1="0" x2="1" y2="0"><stop stop-color="#fff" stop-opacity=".62"/><stop offset=".5" stop-color="#fff" stop-opacity=".22"/><stop offset="1" stop-color="#fff" stop-opacity=".5"/></linearGradient></defs><path d="M20 22h60l-6 64q-1 8-9 8H35q-8 0-9-8Z" fill="url(#i-cor)" stroke="#fff" stroke-opacity=".7" stroke-width="2"/><path d="M36 34l3 48M50 34v48M64 34l-3 48" stroke="#fff" stroke-opacity=".55" stroke-width="2.600" stroke-linecap="round"/><ellipse cx="50" cy="21" rx="33" ry="7" fill="#fff" fill-opacity=".45" stroke="#fff" stroke-opacity=".85" stroke-width="2"/></svg>',
};

/** Symboles au trait, à la couleur du texte. */
const trait = {
  grille: '<g fill="currentColor" stroke="none"><circle cx="5" cy="5" r="2.200"/><circle cx="12" cy="5" r="2.200"/><circle cx="19" cy="5" r="2.200"/><circle cx="5" cy="12" r="2.200"/><circle cx="12" cy="12" r="2.200"/><circle cx="19" cy="12" r="2.200"/><circle cx="5" cy="19" r="2.200"/><circle cx="12" cy="19" r="2.200"/><circle cx="19" cy="19" r="2.200"/></g>',
  menus: '<rect x="3" y="4" width="18" height="16" rx="3.500"/><path d="M3 8.500h18M7 12.500h5M7 16h3"/>',
  wifi: '<path d="M2.500 9.500a14 14 0 0 1 19 0M5.800 13a9 9 0 0 1 12.400 0M9 16.300a4.300 4.300 0 0 1 6 0"/><circle cx="12" cy="19.300" r="1" fill="currentColor"/>',
  son: '<path d="M4 9.500v5h3.500L12 18.500v-13L7.500 9.500Z" fill="currentColor"/><path d="M15.500 9a4.200 4.200 0 0 1 0 6M18 6.500a7.800 7.800 0 0 1 0 11"/>',
  muet: '<path d="M4 9.500v5h3.500L12 18.500v-13L7.500 9.500Z" fill="currentColor"/><path d="m16 9.500 5 5m0-5-5 5"/>',
  bluetooth: '<path d="m7 7.500 10 9-5 4.500V3l5 4.500-10 9"/>',
  soleil: '<circle cx="12" cy="12" r="4" fill="currentColor"/><path d="M12 2.500v2.300M12 19.200v2.300M2.500 12h2.300M19.200 12h2.300M5.300 5.300l1.600 1.600M17.100 17.100l1.600 1.600M5.300 18.700l1.600-1.600M17.100 6.900l1.600-1.600"/>',
  nuage: '<path d="M7 18.500h10a4 4 0 0 0 .6-7.950A5.700 5.700 0 0 0 6.700 9.900 4.350 4.350 0 0 0 7 18.500Z"/>',
  agenda: '<rect x="3.500" y="5" width="17" height="15.500" rx="3"/><path d="M3.500 9.500h17M8 3v3.500M16 3v3.500"/>',
  note: '<rect x="4" y="3.500" width="16" height="17" rx="3"/><path d="M8 8.500h8M8 12h8M8 15.500h4.500"/>',
  fenetres: '<rect x="3" y="4" width="13" height="10.500" rx="2.500"/><path d="M8 18h10.500a2.500 2.500 0 0 0 2.500-2.500V8.500"/>',
  minuteur: '<circle cx="12" cy="13" r="7.500"/><path d="M12 9.500V13l2.500 1.700M9.500 2.800h5"/>',
  casque: '<path d="M4 15v-2.500a8 8 0 0 1 16 0V15"/><rect x="3" y="14" width="4.500" height="6.500" rx="2" fill="currentColor"/><rect x="16.500" y="14" width="4.500" height="6.500" rx="2" fill="currentColor"/>',
  micro: '<rect x="9" y="3" width="6" height="11" rx="3" fill="currentColor"/><path d="M5.500 11.500a6.500 6.500 0 0 0 13 0M12 18v3"/>',
  lune: '<path d="M19.500 14.500A8 8 0 0 1 9.500 4.500a8 8 0 1 0 10 10Z" fill="currentColor"/>',
  texte: '<path d="M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2M8 9.500h8M8 12.500h8M8 15.500h5"/>',
  capture: '<path d="M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2"/>',
  bureau: '<rect x="3" y="4.500" width="18" height="15" rx="3"/><path d="M6.500 16h11"/>',
  cadenas: '<rect x="5.500" y="10.500" width="13" height="9.500" rx="2.500" fill="currentColor"/><path d="M8.500 10.500V7.500a3.500 3.500 0 0 1 7 0v3"/>',
  relance: '<path d="M19 12a7 7 0 1 1-2.200-5.100M17.500 3v4.300h-4.300"/>',
  arret: '<path d="M7.500 6.700a7.500 7.500 0 1 0 9 0M12 3v8"/>',
  retour: '<path d="m14.500 5.500-6.500 6.500 6.500 6.500"/>',
  suite: '<path d="m9.500 6 6 6-6 6"/>',
  fermer: '<path d="m6 6 12 12M18 6 6 18"/>',
  notemusique: '<path d="M9 17V6l10-2v11"/><circle cx="6.500" cy="17" r="2.500" fill="currentColor"/><circle cx="16.500" cy="15" r="2.500" fill="currentColor"/>',
  souris: '<rect x="7" y="3.500" width="10" height="17" rx="5"/><path d="M12 7v3"/>',
  clavier: '<rect x="2.500" y="6" width="19" height="12" rx="2.500"/><path d="M6 10h.01M9 10h.01M12 10h.01M15 10h.01M18 10h.01M8 14h8"/>',
  pause: '<path d="M9 6v12M15 6v12" stroke-width="3"/>',
  lecture: '<path d="M8 5.500v13l10.500-6.500Z" fill="currentColor"/>',
  avant: '<path d="M4 7v10l7-5ZM12 7v10l7-5Z" fill="currentColor"/>',
  arriere: '<path d="M20 7v10l-7-5ZM12 7v10l-7-5Z" fill="currentColor"/>',
  visio: '<rect x="2.500" y="7" width="12.500" height="10" rx="3" fill="currentColor"/><path d="m17 11 4.500-3v8L17 13Z" fill="currentColor"/>',
};
export const symbole = (n, classe = '') => `<svg class="sym ${classe}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${trait[n] ?? ''}</svg>`;

/** Batterie remplie selon le niveau. */
export const pile = p => `<svg class="sym pile" viewBox="0 0 28 14" aria-hidden="true"><rect x=".8" y=".8" width="23" height="12.400" rx="3.800" fill="none" stroke="currentColor" stroke-opacity=".55" stroke-width="1.300"/><rect x="2.600" y="2.600" width="${19.4 * p / 100}" height="8.800" rx="2.200" fill="currentColor"/><path d="M25.500 5v4q1.800-.5 1.800-2t-1.800-2Z" fill="currentColor" fill-opacity=".55"/></svg>`;

/** Miniatures de fenêtres, dessinées : un fond, puis ce qu'on reconnaît de l'app. */
const l = (x, y, w, o = .5, h = 4) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${h / 2}" fill="currentColor" fill-opacity="${o}"/>`;
const fen = (fond, encre, dedans) => `<svg viewBox="0 0 176 108" style="color:${encre}" aria-hidden="true"><rect width="176" height="108" rx="9" fill="${fond}"/><circle cx="10" cy="9" r="2.600" fill="#ff5f57"/><circle cx="18" cy="9" r="2.600" fill="#febc2e"/><circle cx="26" cy="9" r="2.600" fill="#28c840"/>${dedans}</svg>`;
export const miniatures = {
  calendrier: () => fen('#fbfafc', '#2a2533', Array.from({ length: 28 }, (_, i) => `<rect x="${10 + i % 7 * 22.6}" y="${22 + (i / 7 | 0) * 20.5}" width="20.600" height="18.500" rx="3" fill="#2a2533" fill-opacity=".05"/>`).join('') + '<rect x="55" y="45" width="43" height="7" rx="3.500" fill="#e5484d"/><rect x="100.500" y="66" width="20" height="7" rx="3.500" fill="#1763e6"/><rect x="10" y="86" width="66" height="7" rx="3.500" fill="#30a46c"/>'),
  mail: () => fen('#fbfafc', '#2a2533', '<rect x="0" y="18" width="62" height="90" fill="#2a2533" fill-opacity=".06"/>' + [26, 46, 66, 86].map((y, i) => l(8, y, 34, .7) + l(8, y + 7, 46, .28) + (i < 2 ? `<circle cx="55" cy="${y + 2}" r="2.500" fill="#1763e6"/>` : '')).join('') + l(74, 28, 62, .8, 6) + l(74, 42, 90, .3) + l(74, 51, 84, .3) + l(74, 60, 90, .3) + l(74, 69, 50, .3) + '<rect x="74" y="82" width="44" height="14" rx="7" fill="#1763e6"/>'),
  web: () => fen('#fbfafc', '#2a2533', '<rect x="40" y="4.500" width="96" height="9" rx="4.500" fill="#2a2533" fill-opacity=".08"/><rect x="12" y="24" width="152" height="38" rx="6" fill="#2fd4c4" fill-opacity=".45"/><path d="M12 62l36-24 26 16 30-22 60 30Z" fill="#0a6f8f" fill-opacity=".55"/>' + l(12, 72, 88, .75, 6) + l(12, 85, 140, .3) + l(12, 94, 118, .3)),
  notes: () => fen('#fffdf6', '#3b3526', '<rect y="0" width="46" height="108" rx="0" fill="#3b3526" fill-opacity=".05"/>' + l(8, 26, 30, .6) + l(8, 38, 26, .3) + l(8, 50, 30, .3) + l(56, 24, 70, .8, 6) + `<text x="56" y="54" font-family="Georgia,serif" font-size="13" fill="#3b3526">P = √3 · U · I · cos φ</text>` + l(56, 66, 104, .3) + l(56, 75, 96, .3) + l(56, 84, 60, .3)),
  musique: () => fen('#221d2b', '#fff', '<rect x="12" y="24" width="56" height="56" rx="7" fill="#d0496f"/><circle cx="40" cy="52" r="17" fill="#f9a97c"/><circle cx="40" cy="52" r="5" fill="#3b1e6b"/>' + l(80, 32, 74, .9, 6) + l(80, 45, 46, .45) + l(80, 72, 82, .25, 3) + l(80, 72, 34, .95, 3) + '<circle cx="114" cy="73.500" r="3.500" fill="#fff"/>' + l(12, 92, 152, .12, 3)),
  terminal: () => fen('#15131b', '#fff', '<g font-family="ui-monospace,Menlo,monospace" font-size="9" fill="#fff"><text x="10" y="32"><tspan fill="#30d158">$</tspan> ./installe.sh</text><text x="10" y="47" fill-opacity=".6">OK : build/Bulle.app</text><text x="10" y="62" fill-opacity=".6">Installée</text><text x="10" y="77"><tspan fill="#30d158">$</tspan></text></g><rect x="20" y="70" width="5" height="9" fill="#fff" fill-opacity=".8"/>'),
  dossier: () => fen('#fbfafc', '#2a2533', [0, 1, 2, 3, 4, 5].map(i => `<g transform="translate(${20 + i % 3 * 50} ${22 + (i / 3 | 0) * 42})"><rect width="24" height="28" rx="3" fill="#2a2533" fill-opacity=".09"/><rect x="4" y="16" width="16" height="7" rx="2" fill="${['#e5484d', '#1763e6', '#30a46c'][i % 3]}"/><rect x="-3" y="32" width="30" height="3" rx="1.500" fill="#2a2533" fill-opacity=".35"/></g>`).join('')),
};
