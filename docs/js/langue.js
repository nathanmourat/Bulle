// Langue du site : le français est écrit dans la page, l'anglais dans js/en/.
const textes = { fr: Object.create(null), en: Object.create(null) };
let choisie = 'fr';

export const lang = () => choisie;

/** Ajoute des textes : { fr: { cle: '…' }, en: { cle: '…' } }. */
export function ajoute(d) {
  for (const l of ['fr', 'en']) Object.assign(textes[l], d[l] ?? {});
}

/** Texte de la langue en cours, avec {nom} remplacé. */
export function t(cle, vars) {
  const s = textes[choisie][cle] ?? textes.fr[cle] ?? cle;
  return vars ? s.replace(/\{(\w+)\}/g, (m, k) => vars[k] ?? m) : s;
}

const formats = new Map();
/** Nombre écrit selon la langue : 3,68 ou 3.68. */
export function nombre(v, options = {}) {
  const k = choisie + JSON.stringify(options);
  if (!formats.has(k)) formats.set(k, new Intl.NumberFormat(choisie === 'fr' ? 'fr-FR' : 'en-US', options));
  return formats.get(k).format(v).replace(/\u202f/g, '\u00a0');
}

const paires = e => e.dataset.ta.split(';').map(p => p.split(':').map(x => x.trim()));

/** Garde le français écrit dans la page. À appeler une fois, avant applique(). */
export function lisPage() {
  for (const e of document.querySelectorAll('[data-t]')) textes.fr[e.dataset.t] ??= e.innerHTML;
  for (const e of document.querySelectorAll('[data-ta]')) for (const [a, k] of paires(e)) textes.fr[k] ??= e.getAttribute(a) ?? '';
}

export function applique(l, garde = true) {
  choisie = l === 'en' ? 'en' : 'fr';
  document.documentElement.lang = choisie;
  for (const e of document.querySelectorAll('[data-t]')) {
    const s = t(e.dataset.t);
    if (e.innerHTML !== s) e.innerHTML = s;
  }
  for (const e of document.querySelectorAll('[data-ta]')) for (const [a, k] of paires(e)) e.setAttribute(a, t(k));
  if (garde) try { localStorage.setItem('bulle.langue', choisie); } catch { /* stockage refusé */ }
  document.dispatchEvent(new CustomEvent('bulle:langue', { detail: choisie }));
}

/** Clés connues, pour les essais. */
export const connues = () => textes;
