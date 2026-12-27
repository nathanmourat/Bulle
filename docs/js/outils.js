// Petits outils partagés par toutes les sections.
import { t, ajoute } from './langue.js';

export const $ = (s, r = document) => r.querySelector(s);
export const $$ = (s, r = document) => [...r.querySelectorAll(s)];
export const borne = (v, a, b) => Math.min(Math.max(v, a), b);
export const echappe = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

ajoute({
  fr: { 'copie.ok': 'Copié', 'copie.non': 'Copie refusée par le navigateur' },
  en: { 'copie.ok': 'Copied', 'copie.non': 'The browser refused the copy' },
});

// Animations : permises sauf si le système ou le visiteur les réduit.
const calme = matchMedia('(prefers-reduced-motion: reduce)');
let choix = null;
try { choix = localStorage.getItem('bulle.anim'); } catch { /* stockage refusé */ }
export const anime = () => choix ? choix === 'on' : !calme.matches;
const pose = () => { document.documentElement.dataset.anim = anime() ? 'on' : 'off'; };
export function regleAnim(v) {
  choix = v ? 'on' : 'off';
  try { localStorage.setItem('bulle.anim', choix); } catch { /* stockage refusé */ }
  pose();
  document.dispatchEvent(new Event('bulle:anim'));
}
calme.addEventListener('change', () => { pose(); document.dispatchEvent(new Event('bulle:anim')); });
pose();

/** Appelle entre() quand l'élément arrive à l'écran, sort() quand il le quitte. */
export function enVue(el, entre, sort, marge = '0px') {
  const o = new IntersectionObserver(l => { for (const e of l) (e.isIntersecting ? entre : sort)?.(e); }, { rootMargin: marge });
  o.observe(el);
  return () => o.disconnect();
}

/** Groupe d'onglets accessible, avec un indicateur de verre qui glisse. */
export function onglets(racine, auChangement) {
  const liste = racine.matches('[role=tablist]') ? racine : $('[role=tablist]', racine);
  const tous = $$('[role=tab]', liste), glisse = $('.glisse', liste);
  const place = () => {
    const b = tous.find(x => x.getAttribute('aria-selected') === 'true');
    if (!glisse || !b || !b.offsetWidth) return;
    glisse.style.transform = `translate(${b.offsetLeft}px, ${b.offsetTop}px)`;
    glisse.style.width = b.offsetWidth + 'px';
    glisse.style.height = b.offsetHeight + 'px';
  };
  const choisis = (id, focus = false) => {
    const b = tous.find(x => x.id === id);
    if (!b) return;
    for (const x of tous) {
      const oui = x === b;
      x.setAttribute('aria-selected', oui);
      x.tabIndex = oui ? 0 : -1;
      const p = document.getElementById(x.getAttribute('aria-controls'));
      if (p) p.hidden = !oui;
    }
    if (focus) b.focus();
    if (liste.scrollWidth > liste.clientWidth) liste.scrollTo({ left: b.offsetLeft - (liste.clientWidth - b.offsetWidth) / 2, behavior: anime() ? 'smooth' : 'auto' });
    place();
    auChangement?.(id);
  };
  liste.addEventListener('click', e => { const b = e.target.closest('[role=tab]'); if (b) choisis(b.id); });
  liste.addEventListener('keydown', e => {
    const i = tous.indexOf(document.activeElement);
    if (i < 0) return;
    const j = { ArrowRight: i + 1, ArrowLeft: i - 1, Home: 0, End: tous.length - 1 }[e.key];
    if (j === undefined) return;
    e.preventDefault();
    choisis(tous[(j + tous.length) % tous.length].id, true);
  });
  new ResizeObserver(place).observe(liste);
  document.addEventListener('bulle:langue', () => requestAnimationFrame(place));
  choisis((tous.find(x => x.getAttribute('aria-selected') === 'true') ?? tous[0]).id);
  return { choisis };
}

/** Annonce lue par VoiceOver. */
export function annonce(s) {
  const z = document.getElementById('annonce');
  if (z) { z.textContent = ''; requestAnimationFrame(() => { z.textContent = s; }); }
}

/** Boutons « copier » de toute la page. */
export function ecouteCopies() {
  document.addEventListener('click', async e => {
    const b = e.target.closest('.copier');
    if (!b) return;
    const s = b.dataset.copie ?? $(b.dataset.copieDe)?.textContent.trim() ?? '';
    let ok = true;
    try { await navigator.clipboard.writeText(s); } catch {
      const z = Object.assign(document.createElement('textarea'), { value: s });
      z.style.cssText = 'position:fixed;opacity:0';
      document.body.append(z); z.select(); ok = document.execCommand('copy'); z.remove(); b.focus();
    }
    const m = t(ok ? 'copie.ok' : 'copie.non');
    b.dataset.etat = m; b.classList.add('fait'); annonce(m);
    clearTimeout(b._fin);
    b._fin = setTimeout(() => { b.classList.remove('fait'); }, 1600);
  });
}
