// Point de départ du site : langue, apparence, ouverture, puis chaque section.
import { ajoute, applique, lang, lisPage, nombre, t } from './langue.js';
import { $, $$, anime, ecouteCopies, regleAnim } from './outils.js';
import { creeDock } from './dock.js';
import * as centre from './centre.js';
import { fond } from './fond.js';
import { complet, themes } from './themes.js';
import { symbole } from './icones.js';
import * as mouvement from './mouvement.js';
import page from './en/page.js';
import * as recherche from './recherche.js';
import rechercheEn from './en/recherche.js';
import * as fonctions from './fonctions.js';
import fonctionsEn from './en/fonctions.js';
import * as legerete from './legerete.js';
import legereteEn from './en/legerete.js';
import * as confiance from './confiance.js';
import confianceEn from './en/confiance.js';
import * as telechargement from './telechargement.js';
import telechargerEn from './en/telecharger.js';

const racine = document.documentElement;
const garde = (k, v) => { try { localStorage.setItem(k, v); } catch { /* stockage refusé */ } };

ajoute({ fr: { 'film.pause': 'Mettre le film en pause' }, en: { 'film.pause': 'Pause the film' } });
lisPage();
for (const en of [page, rechercheEn, fonctionsEn, legereteEn, confianceEn, telechargerEn]) ajoute({ en });

// Une section qui échoue ne doit jamais empêcher les autres de marcher.
const lance = (nom, f) => { try { return f(); } catch (e) { console.error(nom, e); return null; } };

const lumiere = lance('fond', () => fond($('.lumiere')));
const dock = lance('dock', () => creeDock($('#dock')));
if (!dock) $('#dock').innerHTML = '<img class="secours" src="./images/dock.png" width="1200" height="226" alt="">';

// Animations coupées : l'image animée du dock laisse la place à sa version fixe.
const figeGif = () => { for (const i of $$('img[src*="images/dock."]')) i.src = anime() ? './images/dock.gif' : './images/dock.png'; };
figeGif(); document.addEventListener('bulle:anim', figeGif);
lance('centre', () => centre.init($('#centre'), $('.fond-ecran')));

// Thèmes du dock et apparence du site

let theme = racine.dataset.mode === 'light' ? 1 : 0, touche = false;
const rgba = (h, a) => { const n = parseInt(h, 16); return `rgb(${n >> 16} ${n >> 8 & 255} ${n & 255} / ${a})`; };
function vignette(th, i) {
  const c = complet(th), o = c.options, bar = o['look.bar'] ?? 0, clair = c.mode === 1;
  const fondBarre = bar === 7 ? '#f7f2e6' : bar === 6 ? '#1f1f1f' : bar === 4 ? 'transparent' : c.mode === 2 ? rgba(c.couleur, .12 + c.verre * .75) : clair ? `rgb(255 255 255 / ${.3 + c.verre})` : `rgb(0 0 0 / ${.12 + c.verre * .75})`;
  const degrade = o['look.gradient'] ? `linear-gradient(90deg, #${o['look.gradientA']}, #${o['look.gradientB']})` : 'none';
  const arete = bar === 6 ? '#fff' : bar === 4 || o['look.rim'] === false ? 'transparent' : o['look.rimTint'] ? '#' + o['look.rimColor'] : 'rgb(255 255 255 / .5)';
  const pastilles = o['look.gray'] ? ['#d9d9de', '#f9a97c', '#a5a5ad', '#77777f'] : ['#4fb6ff', '#f9a97c', '#30d158', '#ff6b81'];
  return `<label><input type="radio" name="theme" value="${i}"><span class="ciel"><i style="border-radius:${Math.min(12, c.arrondi * .36)}px;background:${fondBarre};--g:${degrade};--a:${arete};--ep:${bar === 5 || bar === 6 ? 2 : 1}px;--ri:${o['look.iconShape'] === 2 ? 0 : 28}%">${pastilles.map(p => `<b style="--c:${p}"></b>`).join('')}</i></span><span data-nom="${i}">${th.nom}</span></label>`;
}
const grille = $('.themes');
grille.insertAdjacentHTML('beforeend', themes.map(vignette).join(''));

const molettes = [['taille', v => v, v => v, 'pt'], ['loupe', v => v / 100, v => v * 100, '%'], ['arrondi', v => v, v => v, 'pt']];
function montreMolettes() {
  for (const [k, , vers, unite] of molettes) {
    const i = $('#r-' + k), v = Math.round(vers(dock.style[k]));
    i.value = v; i.style.setProperty('--v', (v - i.min) / (i.max - i.min) * 100 + '%');
    i.closest('label').querySelector('output').textContent = nombre(v) + (unite === '%' && lang() === 'en' ? '' : '\u00a0') + unite;
  }
}
function metsTheme(i) {
  theme = i;
  $(`[name=theme][value="${i}"]`).checked = true;
  dock.theme(themes[i]); montreMolettes(); $('#origine').hidden = true;
  apparence(racine.dataset.apparence, false);
}
function apparence(a, choisie = true) {
  const t0 = themes[theme], suit = a === 'bulle', clair = suit ? t0.mode === 1 : a === 'clair', s = racine.style;
  racine.dataset.apparence = a; racine.dataset.mode = clair ? 'light' : 'dark';
  const c = suit ? t0.page : null;
  for (const [k, v] of [['--halo-1', c?.[0]], ['--halo-2', c?.[1]], ['--halo-3', c?.[2]], ['--accent', c?.[0]], ['--accent-texte', c?.[0]], ['--sur-accent', c && (clair ? '#fff' : '#14101c')]]) if (v) s.setProperty(k, v); else s.removeProperty(k);
  lumiere?.couleurs(...(c ?? ['#f9a97c', '#d0496f', clair ? '#8f7bd6' : '#3b1e6b']), clair);
  $('meta[name=theme-color]').content = clair ? '#eceef4' : '#0c0b12';
  dock?.regle({});   // l'encre du dock dépend aussi du fond de la page
  if (choisie) garde('bulle.mode', a);
}
if (dock) {
  grille.addEventListener('change', e => { touche = true; metsTheme(+e.target.value); dock.vague(); });
  for (const [k, lit] of molettes) $('#r-' + k).addEventListener('input', e => {
    dock.regle({ [k]: lit(+e.target.value) }); montreMolettes(); $('#origine').hidden = false;
    // Montre l'effet de la loupe pendant qu'on la règle.
    if (k === 'loupe' || k === 'taille') dock.pointe(4);
  });
  for (const [k] of molettes) for (const n of ['change', 'blur']) $('#r-' + k).addEventListener(n, () => dock.quitte());
  $('#origine').addEventListener('click', () => { metsTheme(theme); $(`[name=theme][value="${theme}"]`).focus(); });
  metsTheme(theme);
}
($(`[name=apparence][value="${racine.dataset.apparence}"]`) ?? $('[name=apparence]')).checked = true;
$('#apparence').addEventListener('change', e => {
  apparence(e.target.value);
  // Tant que le visiteur n'a pas choisi de thème, le dock suit l'apparence du site.
  if (!touche && dock && e.target.value !== 'bulle') metsTheme(e.target.value === 'clair' ? 1 : 0);
});

// Langue

document.addEventListener('bulle:langue', () => {
  const en = lang() === 'en';
  $$('[data-nom]').forEach(e => { e.textContent = en ? themes[e.dataset.nom].en : themes[e.dataset.nom].nom; });
  document.title = en ? 'Bulle, a glass dock for Mac' : 'Bulle, un dock en verre pour Mac';
  if (dock) montreMolettes();
  requestAnimationFrame(mouvement.recale);
});
$('#langue').addEventListener('change', e => applique(e.target.value));

// Sections

lance('recherche', () => recherche.init());
lance('fonctions', () => fonctions.init());
lance('legerete', () => legerete.init());
lance('confiance', () => confiance.init());
lance('telechargement', () => telechargement.init());

const debut = racine.lang === 'en' ? 'en' : 'fr';
$(`[name=langue][value="${debut}"]`).checked = true;
applique(debut, false);

ecouteCopies();
mouvement.navigation();
mouvement.curseur();
mouvement.visionneuse();
mouvement.film(t, symbole);

const bouton = $('#anim');
bouton.checked = anime();
bouton.addEventListener('change', () => regleAnim(bouton.checked));
// Vaut aussi pour la commande de la recherche et pour le réglage du système.
document.addEventListener('bulle:anim', () => { bouton.checked = anime(); if (anime() && !window.gsap) location.reload(); else mouvement.defile(); });

const zone = $('.scene-dock');
new ResizeObserver(() => zone.style.setProperty('--dock-h', $('#dock').offsetHeight + 'px')).observe($('#dock'));
$('#accueil').addEventListener('pointermove', e => lumiere?.regarde(e.clientX / innerWidth * 2 - 1, 1 - e.clientY / innerHeight * 2), { passive: true });

if (dock) mouvement.prepare().then(() => { mouvement.ouvre(dock); mouvement.defile(); });
else racine.classList.remove('attend');
