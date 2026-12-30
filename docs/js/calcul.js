// Réponses de la recherche : mêmes règles que Calc, Science, Todo et Chain dans l'app.
// Fonctions pures, sans page ni réseau. Le texte est lu lettre par lettre et n'est jamais exécuté.

const LONGUEUR = 300;                       // un texte collé n'est pas un calcul
const PROFONDEUR = 200;                     // parenthèses et signes imbriqués
const table = o => new Map(Object.entries(o).flatMap(([noms, v]) => noms.split('|').map(n => [n, v])));
const lettre = x => x !== undefined && /\p{L}/u.test(x);
const chiffre = x => x !== undefined && x >= '0' && x <= '9';
const serre = s => [...s].filter(x => !/\s/.test(x));

/** Sans accents ni majuscules : « Éteindre » et « eteindre » se valent. */
export const plie = s => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().replace(/œ/g, 'oe').replace(/æ/g, 'ae');

const formats = new Map();
/** Nombre écrit comme dans l'app : 10 chiffres significatifs, écriture scientifique aux extrêmes. */
export function ecris(v, { langue = 'fr', groupes = true, chiffres = 10 } = {}) {
  const a = Math.abs(v), notation = a !== 0 && (a >= 1e15 || a < 1e-6) ? 'scientific' : 'standard';
  const k = [langue, groupes, chiffres, notation].join();
  if (!formats.has(k)) formats.set(k, new Intl.NumberFormat(langue === 'fr' ? 'fr-FR' : 'en-US', { maximumSignificantDigits: chiffres, useGrouping: groupes, notation }));
  return formats.get(k).format(v === 0 ? 0 : v).replace(/\u202f/g, '\u00a0');
}

// MARK: Calcul simple

/** Valeurs CODATA. La casse compte : g (pesanteur) et G (gravitation). */
export const constantes = table({
  c: 299792458, h: 6.62607015e-34, 'hbar|ℏ': 6.62607015e-34 / (2 * Math.PI), kB: 1.380649e-23, 'Na|NA': 6.02214076e23, R: 8.314462618, g: 9.80665, G: 6.6743e-11,
  'sigma|σ': 5.670374419e-8, 'eps0|ε0': 8.8541878188e-12, 'mu0|μ0': 1.25663706127e-6, qe: 1.602176634e-19, me: 9.1093837139e-31, mp: 1.67262192595e-27, F: 96485.33212,
});
const fonctions = table({ 'sqrt|racine': Math.sqrt, sin: Math.sin, cos: Math.cos, tan: Math.tan, asin: Math.asin, acos: Math.acos, atan: Math.atan, ln: Math.log, 'log|log10': Math.log10, exp: Math.exp, abs: Math.abs });
const courtes = new Set('RFGchg'), chiffrees = new Set(['log', 'log1', 'eps', 'ε', 'mu', 'μ']);

/** Analyse descendante. Rend { v, operations }, ou null si le texte n'est pas un calcul complet. */
export function expression(texte, ans = 0) {
  const c = serre(texte);
  let i = 0, profondeur = 0, operations = 0;
  const prend = s => i < c.length && s.includes(c[i]) ? c[i++] : null;

  function somme() {
    let v = produit(), op;
    while (v !== null && (op = prend('+-−'))) {
      const r = produit();
      if (r === null) return null;
      operations++;
      v = op === '+' ? v + r : v - r;
    }
    return v;
  }
  function produit() {
    let v = signe();
    while (v !== null) {
      const op = prend('*×·/÷:'), debut = i;
      if (!op && !(c[i] === '(' || c[i] === '√' || lettre(c[i]))) return v;
      const r = op ? signe() : puissance();                                       // sans signe : 2(3+4), 2pi
      if (r === null) return null;
      if (op || i - debut > 1 || c[debut] === 'π') operations++;                  // « 5 g » reste une recherche, « 5*g » un calcul
      v = op && '/÷:'.includes(op) ? v / r : v * r;
    }
    return null;
  }
  function signe() {
    if (++profondeur > PROFONDEUR) return null;
    let v;
    if (prend('-−')) { v = signe(); if (v !== null) v = -v; } else v = prend('+') ? signe() : puissance();
    profondeur--;
    return v;
  }
  function puissance() {
    let v = atome();
    if (v === null) return null;
    for (let s; (s = prend('%²³')); operations++) v = s === '%' ? v / 100 : s === '²' ? v * v : v ** 3;
    if (!prend('^')) return v;
    const e = signe();
    if (e === null) return null;
    operations++;
    return v ** e;
  }
  function atome() {
    if (prend('(')) { const v = somme(); return v !== null && prend(')') ? v : null; }
    if (prend('√')) { operations++; const v = puissance(); return v === null ? null : Math.sqrt(v); }
    return lettre(c[i]) ? mot() : nombre();
  }
  function nombre() {
    let s = '', virgule = false;
    for (; chiffre(c[i]) || (!virgule && (c[i] === ',' || c[i] === '.')); i++) {
      if (chiffre(c[i])) s += c[i]; else { virgule = true; s += '.'; }
    }
    if (!/\d/.test(s)) return null;
    const e = /^[eE]([+-]?\d+)/.exec(c.slice(i, i + 8).join(''));                 // 1e3, 2E-6
    if (e) { s += 'e' + e[1]; i += e[0].length; }
    return Number(s);
  }
  function mot() {
    let w = '';
    while (lettre(c[i]) || (chiffre(c[i]) && chiffrees.has(w))) w += c[i++];
    const bas = w.toLowerCase();
    if (constantes.has(w) && (c[i] !== '(' || courtes.has(w))) { if (w.length > 1) operations++; return constantes.get(w); }
    if (bas === 'ans' || bas === 'rep') { operations++; return ans; }
    if (bas === 'pi' || bas === 'π') { operations++; return Math.PI; }
    if (bas === 'e') return Math.E;
    if (!fonctions.has(bas) || !prend('(')) return null;
    const v = somme();
    if (v === null || !prend(')')) return null;
    operations++;
    return fonctions.get(bas)(v);
  }

  if (!c.length || c.length > LONGUEUR) return null;
  const v = somme();
  return v === null || i !== c.length ? null : { v, operations };
}

function calcul(s, ans) {
  const r = expression(s, ans);
  return r && r.operations > 0 && Number.isFinite(r.v) ? { genre: 'calcul', valeur: r.v } : null;
}

/** « 15 % de 230 », « 230 + 20 % » : comme on le dit, pas comme on le pose. */
function pourcent(s) {
  const lis = x => Number(x.replace(/\s/g, '').replace(',', '.'));
  let m = /^([\d.,]+)\s*%\s*(?:de|sur)\s*([\d.,\s]+)$/i.exec(s), v = m ? lis(m[1]) * lis(m[2]) / 100 : NaN;
  if (!m && (m = /^([\d.,\s]+)([+-])\s*([\d.,]+)\s*%$/.exec(s))) v = lis(m[1]) * (1 + (m[2] === '+' ? 1 : -1) * lis(m[3]) / 100);
  return Number.isFinite(v) ? { genre: 'calcul', valeur: v } : null;
}

// MARK: Conversions simples

const mesures = Object.values({
  energie: { J: 1, kJ: 1e3, MJ: 1e6, GJ: 1e9, TJ: 1e12, Wh: 3600, kWh: 3.6e6, MWh: 3.6e9, GWh: 3.6e12, TWh: 3.6e15, cal: 4.184, kcal: 4184, BTU: 1055.05585262, tep: 4.1868e10, 'thermie|th': 4.1868e6, ktep: 4.1868e13, Mtep: 4.1868e16, eV: 1.602176634e-19 },
  puissance: { mW: 1e-3, W: 1, kW: 1e3, MW: 1e6, GW: 1e9, 'ch|cv': 735.49875, hp: 745.69987158227, 'BTU/h': 1055.05585262 / 3600 },
  pression: { Pa: 1, hPa: 100, kPa: 1e3, MPa: 1e6, bar: 1e5, mbar: 100, atm: 101325, psi: 6894.757293168, mmHg: 133.322387415, mCE: 9806.65 },
  longueur: { nm: 1e-9, 'µm|um': 1e-6, mm: 1e-3, cm: 1e-2, dm: .1, m: 1, km: 1e3, 'in|po|pouce|pouces': .0254, 'ft|pied|pieds': .3048, yd: .9144, 'mi|mile|miles': 1609.344, NM: 1852 },
  masse: { mg: 1e-6, g: 1e-3, kg: 1, t: 1e3, 'lb|lbs': .45359237, oz: .028349523125 },
  duree: { ms: 1e-3, s: 1, min: 60, h: 3600, 'j|jour|jours': 86400, 'semaine|semaines': 604800, 'an|ans': 31557600 },
  surface: { 'mm2|mm²': 1e-6, 'cm2|cm²': 1e-4, 'm2|m²': 1, ha: 1e4, 'km2|km²': 1e6 },
  volume: { 'mL|ml': 1e-6, 'cL|cl': 1e-5, 'dL|dl': 1e-4, 'L|l': 1e-3, 'hL|hl': .1, 'cm3|cm³': 1e-6, 'dm3|dm³': 1e-3, 'm3|m³': 1, gal: .003785411784 },
  vitesse: { 'm/s': 1, 'km/h': 1 / 3.6, mph: .44704, 'kn|nœud|nœuds': 1852 / 3600 },
  debit: { 'm3/s|m³/s': 1, 'm3/h|m³/h': 1 / 3600, 'L/s|l/s': 1e-3, 'L/min|l/min': 1e-3 / 60, 'L/h|l/h': 1e-3 / 3600 },
  donnees: { bit: .125, 'o|octet|octets': 1, ko: 1e3, Mo: 1e6, Go: 1e9, To: 1e12, Kio: 1024, Mio: 1048576, Gio: 1073741824, Mbit: 125000, Gbit: 1.25e8 },
  angle: { rad: 1, 'deg|°': Math.PI / 180, tr: 2 * Math.PI },
  // Une température a aussi un zéro décalé : on ajoute ce décalage avant de changer d'échelle.
  temperature: { K: [1, 0], '°C|C|degC': [1, 273.15], '°F|F|degF': [5 / 9, 459.67 * 5 / 9] },
}).flatMap((l, dim) => [...table(l)].map(([nom, f]) => [nom, { nom, dim, f: f[0] ?? f, plus: f[1] ?? 0 }]));
const simples = new Map(mesures);

/** La casse compte (mW et MW) ; sinon, une seule unité possible sans la casse. */
function unite(s) {
  if (simples.has(s)) return simples.get(s);
  const l = [...simples.values()].filter(u => u.nom.toLowerCase() === s.toLowerCase());
  return l.length && l.every(u => u.dim === l[0].dim && u.f === l[0].f) ? l[0] : null;
}

const symboles = table({ '€|euro|euros': 'EUR', '$|dollar|dollars': 'USD', '£|livre|livres': 'GBP', '¥|yen|yens': 'JPY' });
const codes = new Set('EUR USD GBP JPY CHF CAD AUD CNY SEK NOK DKK PLN INR BRL MXN ZAR TRY KRW NZD SGD HKD'.split(' '));
const monnaie = s => symboles.get(s.toLowerCase()) ?? (codes.has(s.toUpperCase()) ? s.toUpperCase() : null);

/** « 5 kWh en MJ », « 100 °C to °F », « 100 eur en usd ». Pour les devises, aucun taux : la page n'en lit pas. */
function convertit(s) {
  for (const mot of [' en ', ' to ', ' vers ', ' -> ', ' → ', '=']) {
    const k = s.lastIndexOf(mot);
    if (k < 0) continue;
    const gauche = s.slice(0, k).trim(), droite = s.slice(k + mot.length).trim(), vers = unite(droite), billets = monnaie(droite);
    if (!vers && !billets) continue;
    // L'unité de départ est la fin la plus longue qui soit connue, précédée d'un calcul valide.
    for (let i = 1; i < gauche.length; i++) {
      const fin = gauche.slice(i).trim(), de = billets ? monnaie(fin) : unite(fin);
      if (!de || (vers && !billets && de.dim !== vers.dim)) continue;
      const r = expression(gauche.slice(0, i));
      if (!r || !Number.isFinite(r.v)) continue;
      if (billets) return { genre: 'monnaie', valeur: r.v, de, vers: billets };
      let v = (r.v * de.f + de.plus - vers.plus) / vers.f;
      if (de.plus !== vers.plus && Math.abs(v) < 1e-9) v = 0;                     // bruit de soustraction : 32 °F = 0 °C
      return Number.isFinite(v) ? { genre: 'conversion', valeur: v, unite: vers.nom } : null;
    }
  }
  return null;
}

// MARK: Grandeurs : les unités suivent tout le calcul

const base = ['m', 'kg', 's', 'A', 'K', 'mol'], nu = [0, 0, 0, 0, 0, 0];
const prefixes = Object.entries({ p: 1e-12, n: 1e-9, µ: 1e-6, u: 1e-6, m: 1e-3, k: 1e3, M: 1e6, G: 1e9, T: 1e12 });
const unites = new Map();
/** Une ligne par grandeur : noms, facteur, exposants de m kg s A K mol, puis « + » si l'unité prend des préfixes. */
const ajoute = (noms, f, d, prefixe = '') => {
  for (const n of noms.split('|')) {
    unites.set(n, { v: f, d });
    if (prefixe) for (const [p, k] of prefixes) if (!unites.has(p + n)) unites.set(p + n, { v: f * k, d });
  }
};
const L = [1, 0, 0, 0, 0, 0], M = [0, 1, 0, 0, 0, 0], T = [0, 0, 1, 0, 0, 0], P = [-1, 1, -2, 0, 0, 0], E = [2, 1, -2, 0, 0, 0], W = [2, 1, -3, 0, 0, 0];
ajoute('m', 1, L, '+'); ajoute('cm', .01, L); ajoute('dm', .1, L);
ajoute('g', 1e-3, M, '+'); ajoute('t', 1e3, M);
ajoute('s', 1, T, '+'); ajoute('min', 60, T); ajoute('h', 3600, T); ajoute('j|jour|jours', 86400, T); ajoute('an|ans', 31557600, T);
ajoute('A', 1, [0, 0, 0, 1, 0, 0], '+'); ajoute('Ah', 3600, [0, 0, 1, 1, 0, 0], '+'); ajoute('K', 1, [0, 0, 0, 0, 1, 0]); ajoute('mol', 1, [0, 0, 0, 0, 0, 1], '+');
ajoute('N', 1, [1, 1, -2, 0, 0, 0], '+'); ajoute('Pa', 1, P, '+'); ajoute('bar', 1e5, P, '+'); ajoute('atm', 101325, P); ajoute('mCE', 9806.65, P); ajoute('psi', 6894.757293168, P); ajoute('mmHg', 133.322387415, P);
ajoute('J', 1, E, '+'); ajoute('Wh', 3600, E, '+'); ajoute('cal', 4.184, E, '+'); ajoute('eV', 1.602176634e-19, E, '+'); ajoute('tep', 4.1868e10, E); ajoute('th|thermie', 4.1868e6, E);
ajoute('W|VA|var|Wc', 1, W, '+'); ajoute('ch|cv', 735.49875, W);
ajoute('V', 1, [2, 1, -3, -1, 0, 0], '+'); ajoute('Ω|ohm', 1, [2, 1, -3, -2, 0, 0], '+'); ajoute('S', 1, [-2, -1, 3, 2, 0, 0], '+'); ajoute('F', 1, [-2, -1, 4, 2, 0, 0], '+');
ajoute('H', 1, [2, 1, -2, -2, 0, 0], '+'); ajoute('C', 1, [0, 0, 1, 1, 0, 0], '+'); ajoute('Wb', 1, [2, 1, -2, -1, 0, 0]); ajoute('T', 1, [0, 1, -2, -1, 0, 0]); ajoute('Hz', 1, [0, 0, -1, 0, 0, 0], '+');
ajoute('L|l', 1e-3, [3, 0, 0, 0, 0, 0], '+'); ajoute('cL', 1e-5, [3, 0, 0, 0, 0, 0]); ajoute('ha', 1e4, [2, 0, 0, 0, 0, 0]);
/** Unité proposée quand rien n'est demandé. */
const naturelles = ['W', 'J', 'V', 'Ω', 'N', 'Pa', 'F', 'H', 'C', 'T', 'Hz', 'm', 's', 'A', 'K', 'mol', 'S'];

const memes = (a, b) => a.every((x, i) => Math.abs(x - b[i]) < 1e-9);
const fois = (a, b, k = 1) => ({ v: k > 0 ? a.v * b.v : a.v / b.v, d: a.d.map((x, i) => x + k * b.d[i]) });
const eleve = (a, n) => ({ v: a.v ** n, d: a.d.map(x => x * n) });
const symbole = d => base.map((n, i) => d[i] === 0 ? '' : d[i] === 1 ? n : n + [...String(d[i])].map(x => '⁰¹²³⁴⁵⁶⁷⁸⁹'[x] ?? { '-': '⁻', '.': '·' }[x]).join('')).filter(Boolean).join('·');

/** Même grammaire que le calcul simple, avec une unité après chaque nombre. `cible` : le texte est une unité seule. */
function lisGrandeur(texte, cible = false) {
  const c = serre(texte.replace(/²/g, '^2').replace(/³/g, '^3'));
  let i = 0, profondeur = 0, operations = 0, lues = 0;
  const noms = [];                                                                // unités écrites ; `par` : juste après une barre, comme l'heure de « km/h »
  const prend = s => i < c.length && s.includes(c[i]) ? c[i++] : null;
  const nom = () => { let j = i; while (lettre(c[j]) || c[j] === '°') j++; return c.slice(i, j).join(''); };

  function somme() {
    let a = produit(), op;
    while (a && (op = prend('+-−'))) {
      const b = produit();
      if (!b || !memes(a.d, b.d)) return null;                                    // des volts et des ampères ne s'ajoutent pas
      operations++;
      a = { v: op === '+' ? a.v + b.v : a.v - b.v, d: a.d };
    }
    return a;
  }
  function produit() {
    let a = puissance(), op;
    while (a && (op = prend('*×·./÷'))) {
      const b = puissance();
      if (!b) return null;
      operations++;
      a = fois(a, b, '/÷'.includes(op) ? -1 : 1);
    }
    return a;
  }
  function puissance() {
    if (++profondeur > PROFONDEUR) return null;
    let a;
    if (prend('-−')) { a = puissance(); profondeur--; return a && { v: -a.v, d: a.d }; }
    a = atome();
    while (a && nom()) { const u = uniteLue(); a = u && fois(a, u); }
    if (a && prend('^')) { const n = nombre(true); operations++; a = n === null ? null : eleve(a, n); }
    profondeur--;
    return a;
  }
  function atome() {
    if (prend('(')) { const q = somme(); return q && prend(')') ? q : null; }
    const w = nom();
    if (!w) { const v = nombre(false); return v === null ? null : { v, d: nu }; }
    if (w === 'sqrt' && c[i + 4] === '(') { i += 5; operations++; const q = somme(); return q && prend(')') ? eleve(q, .5) : null; }
    if (w === 'pi') { i += 2; return { v: Math.PI, d: nu }; }
    // Comme dans l'app, une unité passe avant la constante du même nom : « 5*g » compte des grammes.
    if (!cible && i === 0) return null;
    return uniteLue();
  }
  /** Nom d'unité avec son exposant : m2, m^2, cm3. */
  function uniteLue() {
    const w = nom(), u = unites.get(w);
    if (!u) return null;
    noms.push({ n: w, par: c[i - 1] === '/' });
    i += [...w].length;
    lues++;
    if ('23'.includes(c[i] ?? '?') && !chiffre(c[i + 1])) return eleve(u, Number(c[i++]));
    if (c[i] === '^' && i + 1 < c.length) { i++; const n = nombre(true); return n === null ? null : eleve(u, n); }
    return u;
  }
  function nombre(signe) {
    const m = (signe ? /^[-−]?\d+(?:[.,]\d+)?(?:[eE]-?\d+)?/ : /^(?:\d+(?:[.,]\d+)?|[.,]\d+)(?:[eE]-?\d+)?/).exec(c.slice(i, i + 40).join(''));
    if (!m) return null;
    i += m[0].length;
    return Number(m[0].replace('−', '-').replace(',', '.'));
  }

  const q = c.length ? somme() : null;
  return q && i === c.length ? { ...q, operations, lues, noms } : null;
}

/** Valeur ramenée au bon préfixe : 3680 W devient 3,68 kW. */
export function joli(v, unite) {
  if (v === 0 || !Number.isFinite(v)) return { valeur: v, unite };
  const e = Math.min(12, Math.max(-12, Math.floor(Math.log10(Math.abs(v)) / 3 + 1e-12) * 3));
  return { valeur: v / 10 ** e, unite: 'pnµm kMGT'[e / 3 + 4].trim() + unite };
}

/** Une énergie électrique se compte en heures, comme dans l'app : « 450 W * 6 h » donne des kWh, pas des MJ, et des Wh écrits restent des Wh. */
function enHeures({ v, d, noms }) {
  const taille = n => unites.get(n).v, heure = taille('Wh');
  if (!memes(d, E)) return null;
  const comme = u => noms.filter(x => !x.par && memes(unites.get(x.n).d, unites.get(u).d)).map(x => x.n);
  const energies = noms.map(x => x.n).filter(n => n.endsWith('Wh')), temps = comme('s');
  // « 8 h/j * 30 j » : les jours s'annulent, la durée est en heures.
  for (const x of noms) if (x.par && temps.includes(x.n)) temps.splice(temps.indexOf(x.n), 1);
  // Des VA fois des h ne sont pas des Wh.
  const puissances = comme('W').filter(n => !n.endsWith('VA') && !n.endsWith('var'));
  if (!energies.length && !(puissances.length && temps.length)) return null;
  // Des secondes, des jours ou des joules : on ne compte pas en heures.
  if (!temps.every(n => n === 'h' || n === 'min') || !comme('Wh').every(n => n.endsWith('Wh'))) return null;
  const grande = puissances.find(n => 'MGT'.includes(n[0])), dit = u => ({ valeur: v / taille(u), unite: u });
  const u = energies.length ? energies.reduce((a, b) => taille(b) > taille(a) ? b : a) : grande ? grande[0] + 'Wh' : 'kWh', a = Math.abs(v);
  if (a >= 1000 * heure && taille(u) < 1000 * heure) return dit('kWh');
  return a > 0 && a < .01 * taille(u) ? { ...joli(v / heure, 'Wh'), chiffres: 6 } : dit(u);
}

/** « 230 V * 16 A en kW », « 230 V * 16 A ». */
function grandeur(s) {
  const k = s.lastIndexOf(' en '), nom = k < 0 ? '' : s.slice(k + 4).trim(), cible = nom && !chiffre(nom[0]) ? lisGrandeur(nom, true) : null;
  if (k >= 0 && !cible) return null;
  const q = lisGrandeur(k < 0 ? s : s.slice(0, k));
  if (!q || !q.lues || (!q.operations && !cible) || !Number.isFinite(q.v)) return null;
  if (cible) return memes(q.d, cible.d) ? { genre: 'grandeur', valeur: q.v / cible.v, unite: nom } : { genre: 'incompatible', unite: symbole(q.d) };
  if (memes(q.d, nu)) return { genre: 'grandeur', valeur: q.v, unite: '' };
  const n = naturelles.find(x => memes(unites.get(x).d, q.d)), h = enHeures(q);
  if (h) return { genre: 'grandeur', ...h, brut: { valeur: q.v, unite: n } };
  return n ? { genre: 'grandeur', ...joli(q.v, n), chiffres: 6, brut: { valeur: q.v, unite: n } } : { genre: 'grandeur', valeur: q.v, unite: symbole(q.d) };
}

/** Réponse chiffrée, dans l'ordre de l'app. `dit` : l'app attend cette écriture-là, la page accepte aussi l'autre. */
export function calcule(brut, ans = 0) {
  const s = brut.trim();
  if (!s || s.length >= LONGUEUR) return null;
  const r = pourcent(s) ?? grandeur(s) ?? convertit(s) ?? calcul(s, ans);
  if (r) return r;
  const m = /^(.+)\s(?:to|in|vers|into|->|→)\s+(\S+)$/i.exec(s);
  if (!m) return null;
  const dit = `${m[1]} en ${m[2]}`, autre = grandeur(dit) ?? convertit(dit);
  return autre && { ...autre, dit };
}

// MARK: Minuteurs

/** « 12 min pâtes », « minuteur 5 », « 1h30 révisions ». */
export function minuteur(s) {
  let m = /^(?:minuteur|timer)\s+(\d{1,3})(?:\s*min)?(?:\s+(.+))?$/i.exec(s) ?? /^(\d{1,3})\s*min(?:utes?)?(?:\s+(?!en )(.+))?$/i.exec(s);
  if (m) return Number(m[1]) > 0 ? { minutes: Number(m[1]), nom: m[2] ?? '' } : null;
  m = /^(\d{1,2})\s*h\s*(\d{2})(?:\s+(?!en )(.+))?$/i.exec(s);
  const minutes = m ? m[1] * 60 + Number(m[2]) : 0;
  return minutes ? { minutes, nom: m[3] ?? '' } : null;
}
const deux = n => String(n).padStart(2, '0');
export const horloge = s => s >= 3600 ? `${Math.floor(s / 3600)}:${deux(Math.floor(s / 60) % 60)}:${deux(s % 60)}` : `${Math.floor(s / 60)}:${deux(s % 60)}`;
/** Séance suivante du Pomodoro : 25 min de travail, 5 min de pause, 15 min après la quatrième. */
export const pomodoro = e => !e ? { travail: true, tour: 1, minutes: 25 } : e.travail ? { travail: false, tour: e.tour, minutes: e.tour === 4 ? 15 : 5 } : { travail: true, tour: e.tour % 4 + 1, minutes: 25 };

// MARK: Tâche écrite en une phrase

const jours = ['dimanche', 'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi'];
const mois = ['janvier', 'fevrier', 'mars', 'avril', 'mai', 'juin', 'juillet', 'aout', 'septembre', 'octobre', 'novembre', 'decembre'];
const proches = table({ "aujourd'hui": 0, demain: 1, 'apres-demain': 2 });
const dans = (d, n) => new Date(d.getFullYear(), d.getMonth(), d.getDate() + n);
const heure = s => { const m = /^(\d{1,2})[h:](\d{2})?$/.exec(s); return m && m[1] < 24 && (m[2] ?? 0) < 60 ? m[1] * 60 + Number(m[2] ?? 0) : null; };

/** Date et heure en français dans une phrase : « jeudi 14h », « demain à 9h30 », « le 12 mars ». */
export function moment(s, maintenant = new Date()) {
  const mots = s.split(/\s+/).filter(Boolean), lus = [], mot = k => plie(mots[k] ?? '').replace(/’/g, "'").replace(/^[,.]+|[,.]+$/g, '');
  let jour = null, debut = null;
  const date = (j, m, a) => {
    const d = new Date(a ?? maintenant.getFullYear(), m, j);
    if (d.getMonth() !== m) return null;
    return !a && d < dans(maintenant, 0) ? new Date(d.getFullYear() + 1, m, j) : d;
  };
  for (let i = 0; i < mots.length;) {
    const w = mot(i);
    let n = 0;                                                                    // mots lus à partir d'ici
    if (!jour) {
      const k = i + (w === 'le' ? 1 : 0), j = /^(\d{1,2})(?:er)?$/.exec(mot(k)), m = mois.indexOf(mot(k + 1)), x = /^(\d{1,2})\/(\d{1,2})(?:\/(\d{4}))?$/.exec(mot(k));
      if (proches.has(w)) { jour = dans(maintenant, proches.get(w)); n = 1; }
      else if (jours.includes(w)) { jour = dans(maintenant, (jours.indexOf(w) - maintenant.getDay() + 7) % 7 || 7); n = mot(i + 1) === 'prochain' ? 2 : 1; }
      else if (w === 'dans' && /^\d{1,5}$/.test(mot(i + 1)) && mot(i + 2).startsWith('jour')) { jour = dans(maintenant, Number(mot(i + 1))); n = 3; }
      else if (j && m >= 0) { const a = /^2[01]\d\d$/.test(mot(k + 2)) ? Number(mot(k + 2)) : null; jour = date(Number(j[1]), m, a); if (jour) n = k - i + (a ? 3 : 2); }
      else if (x) { jour = date(Number(x[1]), x[2] - 1, x[3] && Number(x[3])); if (jour) n = k - i + 1; }
    }
    if (!n && debut === null) {
      const k = i + (['a', 'de', 'vers'].includes(w) ? 1 : 0), [a, b] = mot(k).split('-');
      if (heure(a) !== null && (b === undefined || heure(b) !== null)) { debut = heure(a); n = k - i + 1; }
    }
    if (n) lus.push(...mots.splice(i, n)); else i++;
  }
  if ((!jour && debut === null) || !mots.length) return null;
  let quand = jour ?? dans(maintenant, 0);
  const pose = d => new Date(d.getFullYear(), d.getMonth(), d.getDate(), Math.floor(debut / 60), debut % 60);
  if (debut !== null) { if (!jour && pose(quand) < maintenant) quand = dans(quand, 1); quand = pose(quand); }
  return { titre: mots.join(' '), quand, journee: debut === null, lu: lus.join(' ') };
}

/** « Rapport vendredi 17h pendant 2h !! #Stage » : titre, échéance, durée, priorité, projet, et les mots lus pour chacun. */
export function tache(brut, maintenant = new Date()) {
  let s = ` ${brut} `;
  const lu = {}, prend = (cle, motif) => { const m = motif.exec(s); if (m) { lu[cle] = m[0].trim(); s = s.slice(0, m.index) + s.slice(m.index + m[0].length); } return m; };
  const projet = prend('projet', /\s#([^\s#]+)/)?.[1].replace(/_/g, ' ') ?? '';
  const niveau = prend('priorite', /\s(!{1,2})(?=\s)/)?.[1].length ?? 0;
  const h = prend('duree', /\s(?:pendant|durée|duree)\s+(\d{1,4})\s*h\s*(\d{2})?(?=\s)/i), m = h ? null : prend('duree', /\s(?:pendant\s+)?(\d{1,5})\s*min(?:utes?)?(?=\s)/i);
  s = s.replace(/\s+/g, ' ').trim();
  const p = moment(s, maintenant);
  if (p) lu.echeance = p.lu;
  return {
    titre: (p?.titre ?? s).replace(/\s+(pour|avant)$/i, ''), projet, niveau, minutes: h ? h[1] * 60 + Number(h[2] ?? 0) : m ? Number(m[1]) : 0,
    echeance: p?.quand ?? null, journee: p?.journee ?? false, lu,
  };
}

// MARK: Actions enchaînées

const petits = new Set(['de', 'du', 'des', 'le', 'la', 'les', 'un', 'une', 'et', 'ou', 'à', 'au', 'aux', 'en', 'dans', 'sur', 'par', 'pour']);
const calculer = s => { const r = convertit(s) ?? calcul(s, 0); return !r || r.genre === 'monnaie' ? null : ecris(r.valeur, { groupes: false }); };
const suivi = /^(utm_.*|fbclid|gclid|dclid|msclkid|igshid|igsh|mc_cid|mc_eid|yclid|_hsenc|_hsmi|ref_src|vero_id|ttclid|twclid|wbraid|gbraid)$/i;
const nettoie = s => { try { const u = new URL(s); for (const k of [...u.searchParams.keys()]) if (suivi.test(k)) u.searchParams.delete(k); return u.href; } catch { return s; } };
const compte = s => { const n = s.split(/\s+/).filter(Boolean).length, c = [...s]; return `${n} mots, ${c.length} caractères, ${c.filter(x => !/\s/.test(x)).length} sans les espaces`; };
/** Les étapes de texte de l'app, dans le même ordre. `vite` : le résultat se voit pendant la frappe. */
export const etapes = [
  { nom: 'copier', fin: true }, { nom: 'coller', fin: true },
  { nom: 'majuscules', vite: s => s.toUpperCase() }, { nom: 'minuscules', vite: s => s.toLowerCase() },
  { nom: 'titre', vite: s => s.toLowerCase().split(' ').map((w, i) => i && petits.has(w) ? w : w.slice(0, 1).toUpperCase() + w.slice(1)).join(' ') },
  { nom: 'compter', vite: compte }, { nom: 'recoller', vite: s => s }, { nom: 'trier', vite: s => s }, { nom: 'uniques', vite: s => s }, { nom: 'nettoyer', vite: nettoie },
  { nom: 'calculer', vite: calculer },
  { nom: 'fois', arg: true, vite: (s, a) => { const [x, y] = [s, a].map(n => Number(n.replace(/\s/g, '').replace(',', '.'))); return Number.isFinite(x * y) ? ecris(x * y, { chiffres: 6 }) : null; } },
  { nom: 'remplacer', arg: true, vite: (s, a) => { const p = a.split(' par '); return p.length === 2 && p[0] ? s.replaceAll(p[0], () => p[1]) : null; } },
  { nom: 'traduire', aussi: ['traduis', 'trad'] }, { nom: 'corriger', aussi: ['corrige'] }, { nom: 'resumer' }, { nom: 'chercher', fin: true }, { nom: 'qr', fin: true }, { nom: 'epingler', fin: true },
];
function etape(s) {
  const [tete, ...mots] = s.split(' '), arg = mots.join(' ').trim(), e = etapes.find(x => [x.nom, ...(x.aussi ?? [])].includes(plie(tete)));
  return e && !(e.arg && !arg) ? { ...e, arg } : null;
}
/** « notes de cours > majuscules > copier ». Rend le départ, les étapes, et le résultat déjà visible après chacune. */
export function suite(brut) {
  const s = brut.trim();
  if (!s.includes(' >') || s.startsWith('>') || s.length >= LONGUEUR) return null;
  const p = s.split(' > ').map(x => x.trim());
  if (p.at(-1).endsWith(' >')) p.splice(-1, 1, p.at(-1).slice(0, -2).trim(), '');      // l'étape suivante reste à choisir
  if (p.length < 2 || !p[0] || ['copie', 'choix'].includes(plie(p[0]))) return null;
  const depart = calculer(p[0]) ?? p[0], faites = [];
  let valeur = depart, propose = null;
  for (const [i, x] of p.slice(1).entries()) {
    const e = etape(x);
    if (!e) {
      const q = plie(x);
      propose = i === p.length - 2 && q.length !== 1 ? etapes.filter(v => !v.arg && [v.nom, ...(v.aussi ?? [])].some(n => n.startsWith(q))).slice(0, 8) : [];
      if (!propose.length) return null;
      break;
    }
    valeur = valeur === null ? null : e.vite ? e.vite(valeur, e.arg) : e.nom === 'copier' ? valeur : null;
    if (valeur?.length > 2000) return null;                                       // « remplacer a par aaaa », répété, enfle vite
    faites.push({ ...e, valeur });
  }
  return { depart, etapes: faites, propose, visible: faites.every(e => e.vite) ? valeur : null };
}

// MARK: Sites

export const sites = [
  ['yt', 'YouTube', 'https://www.youtube.com/results?search_query='], ['w', 'Wikipédia', 'https://fr.wikipedia.org/w/index.php?search='], ['gh', 'GitHub', 'https://github.com/search?q='],
  ['maps', 'Plans', 'https://maps.apple.com/?q='], ['wa', 'WolframAlpha', 'https://www.wolframalpha.com/input?i='], ['sch', 'Google Scholar', 'https://scholar.google.com/scholar?q='],
  ['hal', 'HAL', 'https://hal.science/search/index?q='], ['tr', 'DeepL', 'https://www.deepl.com/translator#fr/en/'], ['img', 'Google Images', 'https://www.google.com/search?udm=2&q='], ['sp', 'Spotify', 'https://open.spotify.com/search/'],
].map(([cle, nom, url]) => ({ cle, nom, url }));
export const web = 'https://www.google.com/search?q=';
/** Un emoji coupé en deux ne s'encode pas : toWellFormed le remplace. */
export const adresse = (url, q) => url + encodeURIComponent(q.toWellFormed?.() ?? q);

// MARK: Apps et commandes

/** Lettres à changer, ajouter, ôter ou échanger entre deux mots ; s'arrête au-delà de `max`. */
export function distance(a, b, max = 2) {
  if (Math.abs(a.length - b.length) > max) return max + 1;
  let avant = [], ligne = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) {
    const l = [i];
    for (let j = 1; j <= b.length; j++) {
      l[j] = Math.min(ligne[j] + 1, l[j - 1] + 1, ligne[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
      if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) l[j] = Math.min(l[j], avant[j - 2] + 1);
    }
    if (Math.min(...l) > max) return max + 1;
    [avant, ligne] = [ligne, l];
  }
  return ligne[b.length];
}
/** 0 : le nom commence ainsi ; 1 : un de ses mots ou ses initiales ; 2 : au milieu ; 3 : avec une faute ; null : rien. */
export function rang(q, nom) {
  const n = plie(nom), mots = n.split(/[ -]/).filter(Boolean);
  if (n.startsWith(q)) return 0;
  if (mots.some(w => w.startsWith(q)) || (q.length > 1 && mots.map(w => w[0]).join('').startsWith(q))) return 1;
  if (n.includes(q)) return 2;
  if (q.length < 4) return null;
  const max = q.length >= 8 ? 2 : 1;                                              // une faute, deux à partir de huit lettres
  return [...mots, n].some(w => w.length >= 3 && (distance(q, w, max) <= max || distance(q, w.slice(0, q.length), max) <= max)) ? 3 : null;
}
/** Cinq apps au plus, les plus proches d'abord. `nom` donne le nom affiché. */
export function cherche(q, liste, nom = x => x) {
  const s = plie(q.trim());
  if (!s || s.length > 60) return [];
  return liste.map(x => [rang(s, nom(x)), x]).filter(([r]) => r !== null).sort((a, b) => a[0] - b[0] || nom(a[1]).length - nom(b[1]).length).slice(0, 5).map(([, x]) => x);
}
/** Quatre commandes au plus : trois lettres au début d'un mot de leur nom ou de leurs mots clés. */
export function commandes(q, liste, texte = x => x) {
  const s = plie(q.trim());
  return s.length < 3 ? [] : liste.filter(x => (' ' + plie(texte(x))).includes(' ' + s)).slice(0, 4);
}

// MARK: Tout ensemble

/** Réponses à une saisie, de la plus précise à la plus large, sans aucun texte d'interface. */
export function interprete(brut, { ans = 0, maintenant = new Date() } = {}) {
  const s = brut.replace(/[\u00a0\u202f]/g, ' ').trim(), k = s.indexOf(' '), tete = plie(k < 0 ? s : s.slice(0, k)), reste = k < 0 ? '' : s.slice(k + 1).trim(), l = [];
  if (!s || s.length >= LONGUEUR) return l;
  const chaine = suite(s);
  if (chaine) l.push({ genre: 'suite', ...chaine });
  if (reste && (tete === 'tache' || tete === 'todo')) { const t = tache(reste, maintenant); if (t.titre) l.push({ genre: 'tache', ...t }); }
  const site = reste && sites.find(x => x.cle === tete);
  if (site) l.push({ genre: 'site', site, texte: reste });
  const m = minuteur(s);
  if (m) l.push({ genre: 'minuteur', ...m });
  const r = calcule(s, ans);
  if (r) l.push(r);
  if (!l.length) {
    // La même phrase sans « tâche » devant : l'app ne la prend que dans « Nouvelle tâche… », la page le dit.
    const t = tache(s, maintenant);
    if (t.titre && [t.projet, t.niveau, t.minutes, t.echeance].filter(Boolean).length > 1) l.push({ genre: 'tache', ...t, sansMot: true });
  }
  return l;
}
