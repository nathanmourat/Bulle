// Mouvements de la page. Sans GSAP ou sans animations, rien n'est caché et tout reste lisible.
import { $, $$, anime, borne, enVue } from './outils.js';

const racine = document.documentElement;
let gsap = null, contexte = null;

/** Attend GSAP au plus trois secondes ; sinon la page reste telle quelle. */
export async function prepare() {
  if (!anime()) return false;
  try { await window.gsapPret; } catch { return false; }
  gsap = window.gsap;
  if (!gsap || !window.ScrollTrigger) return false;
  gsap.registerPlugin(window.ScrollTrigger);
  gsap.ticker.lagSmoothing(0);   // sur une machine lente, une animation saute des images mais finit à l'heure
  return true;
}

/** Entrée en scène : version, titre ligne par ligne, texte, téléchargement, panneau, puis le dock. */
export function ouvre(dock) {
  const attendait = racine.classList.contains('attend');
  if (!gsap || !attendait) { racine.classList.remove('attend'); dock.vague(); return; }
  const h = $$('#accueil [data-h]'), lignes = $$('#titre .masque > span'), scene = $('.scene-dock');
  gsap.set(h, { autoAlpha: 0, y: 26 }); gsap.set(lignes, { yPercent: 112 }); gsap.set(scene, { autoAlpha: 0, y: 130 });
  racine.classList.remove('attend');
  const entree = gsap.timeline({ defaults: { ease: 'power3.out', duration: .9 } });
  entree
    .to(h[0], { autoAlpha: 1, y: 0, duration: .7 }, .1)
    .to(lignes, { yPercent: 0, duration: 1.05, stagger: .1, ease: 'power4.out' }, .2)
    .to(h.slice(1, -1), { autoAlpha: 1, y: 0, stagger: .09 }, .6)
    .to(h.at(-1), { autoAlpha: 1, y: 0, duration: 1 }, .75)
    .to(scene, { autoAlpha: 1, y: 0, duration: 1.15, ease: 'elastic.out(1, .72)', clearProps: 'transform' }, .8)
    .add(() => { gsap.set([...h, ...lignes], { clearProps: 'all' }); dock.vague(); });
  // Le titre et le téléchargement ne dépendent jamais du rythme de l'affichage.
  setTimeout(() => { if (entree.progress() < 1) entree.progress(1); }, 3200);
}

/** Tout ce qui dépend du défilement. Recréé quand on coupe ou remet les animations. */
export function defile() {
  contexte?.revert(); contexte = null;
  racine.classList.remove('revele');
  const epingle = $('.epingle'); epingle.classList.remove('fixe');
  if (!gsap && window.gsap && window.ScrollTrigger) { gsap = window.gsap; gsap.registerPlugin(window.ScrollTrigger); gsap.ticker.lagSmoothing(0); }
  if (!gsap || !anime()) return;
  const ST = window.ScrollTrigger;
  contexte = gsap.context(() => {
    const mm = gsap.matchMedia();

    // Apparition par groupes : un léger mouvement, une seule fois.
    const l = $$('[data-r]').filter(e => e.getBoundingClientRect().top > innerHeight * .9);
    if (l.length) gsap.set(l, { opacity: 0, y: 34 });   // opacité seule : le clavier et VoiceOver atteignent toujours le contenu
    l.forEach(e => e.addEventListener('focusin', () => gsap.to(e, { opacity: 1, y: 0, duration: .2, clearProps: 'all', overwrite: true }), { once: true }));
    if (l.length) ST.batch(l, { start: 'top 90%', once: true, onEnter: g => gsap.to(g, { opacity: 1, y: 0, duration: .95, stagger: .08, ease: 'power3.out', clearProps: 'all', overwrite: true }) });

    // Fond de l'ouverture : il s'éloigne un peu quand on descend.
    gsap.to('.fond-ecran canvas', { yPercent: 9, ease: 'none', scrollTrigger: { trigger: '#accueil', start: 'top top', end: 'bottom top', scrub: true } });

    // Une journée, épinglée sur grand écran.
    mm.add('(min-width: 1200px) and (min-height: 780px)', () => {
      epingle.classList.add('fixe');
      const etapes = $$('.etape'), boutons = $$('.rail button'), fil = $('.rail .fil i');
      const pas = 1, duree = .34;
      gsap.set(etapes.slice(1), { autoAlpha: 0 });
      const tl = gsap.timeline({ defaults: { ease: 'none' } });
      etapes.forEach((e, i) => {
        const t0 = i * pas, mots = $$('.mots > *', e), photos = $$('.photo', e);
        // Chaque image glisse à sa propre vitesse pendant toute son étape.
        photos.forEach(p => { const d = +p.dataset.p || 0; if (d) tl.fromTo(p, { y: d }, { y: -d, duration: pas + duree }, t0 - duree); });
        if (i) {
          tl.set(e, { autoAlpha: 1 }, t0 - duree / 2);
          tl.fromTo(mots, { autoAlpha: 0, y: 56 }, { autoAlpha: 1, y: 0, duration: duree * .8, stagger: .035, ease: 'power2.out' }, t0 - duree / 2);
          photos.forEach((p, k) => {
            tl.fromTo(p, { clipPath: 'inset(100% 0% 0% 0% round 0px)' }, { clipPath: 'inset(0% 0% 0% 0% round 0px)', duration: duree, ease: 'power2.out' }, t0 - duree / 2 + k * .04);
            tl.fromTo($('img', p), { scale: 1.06 }, { scale: 1, duration: duree * 1.3, ease: 'power2.out' }, t0 - duree / 2 + k * .04);
          });
        }
        if (i < etapes.length - 1) {
          tl.to(mots, { autoAlpha: 0, y: -40, duration: .14, stagger: .012, ease: 'power2.in' }, t0 + pas - .35);
          tl.to($('.vue', e), { autoAlpha: 0, duration: .14, ease: 'power1.in' }, t0 + pas - .32);
          tl.set(e, { autoAlpha: 0 }, t0 + pas - .175);
        }
      });
      tl.to({}, { duration: .5 });
      const total = tl.duration();
      let courante = -1;
      const st = ST.create({
        animation: tl, trigger: '.etapes', pin: true, refreshPriority: 1, start: 'top top', end: () => '+=' + innerHeight * 4.4, scrub: .5, invalidateOnRefresh: true, anticipatePin: 1,
        onUpdate: s => {
          const i = borne(Math.floor((s.progress * total + duree / 2) / pas), 0, etapes.length - 1);
          fil.style.transform = `scaleY(${borne(s.progress * total / (pas * (etapes.length - 1)), 0, 1)})`;
          if (i !== courante) { courante = i; boutons.forEach((b, k) => { if (k === i) b.setAttribute('aria-current', 'step'); else b.removeAttribute('aria-current'); }); }
        },
      });
      const va = boutons.map((b, i) => { const f = () => scrollTo({ top: st.start + (st.end - st.start) * Math.min(1, (i * pas + .2) / total), behavior: 'smooth' }); b.addEventListener('click', f); return f; });
      return () => { epingle.classList.remove('fixe'); boutons.forEach((b, i) => b.removeEventListener('click', va[i])); gsap.set(etapes, { clearProps: 'all' }); };
    });
    // Sur petit écran, les images se dévoilent une par une.
    mm.add('(max-width: 1199px), (max-height: 779px)', () => {
      const p = $$('.etape .photo').filter(e => e.getBoundingClientRect().top > innerHeight);
      if (!p.length) return;
      gsap.set(p, { clipPath: 'inset(100% 0% 0% 0% round 0px)' });
      p.forEach(e => gsap.set($('img', e), { scale: 1.06 }));
      ST.batch(p, { start: 'top 96%', once: true, onEnter: g => { gsap.to(g, { clipPath: 'inset(0% 0% 0% 0% round 0px)', duration: 1, stagger: .1, ease: 'power3.out', clearProps: 'clipPath' }); gsap.to(g.map(e => $('img', e)), { scale: 1, duration: 1.3, stagger: .1, ease: 'power3.out', clearProps: 'transform' }); } });
    });

    // Le mot Bulle au pied de page : le reflet le traverse avec le défilement.
    gsap.fromTo('.monogramme .eclat', { attr: { x: -340 } }, { attr: { x: 1240 }, ease: 'none', scrollTrigger: { trigger: '.monogramme', start: 'top bottom', end: 'bottom 55%', scrub: .6 } });
    gsap.fromTo('.monogramme svg', { yPercent: 16 }, { yPercent: 0, ease: 'none', scrollTrigger: { trigger: '.monogramme', start: 'top bottom', end: 'bottom bottom', scrub: .4 } });
  });
  addEventListener('load', () => ST.refresh(), { once: true });
}
export const recale = () => window.ScrollTrigger?.refresh();

/** Reflet qui suit le curseur sur le verre, et boutons légèrement attirés par lui. */
export function curseur() {
  if (!matchMedia('(pointer: fine)').matches) return;
  let e = null, image = 0;
  const lis = () => {
    image = 0;
    const v = e.target.closest?.('.verre'), r = v?.getBoundingClientRect();
    const l = anime() ? $$('.aimant').map(b => [b, b.getBoundingClientRect()]) : [];   // tout lire avant d'écrire
    if (v) { v.style.setProperty('--mx', e.clientX - r.left + 'px'); v.style.setProperty('--my', e.clientY - r.top + 'px'); }
    for (const [b, r] of l) {
      const x = e.clientX - r.left - r.width / 2, y = e.clientY - r.top - r.height / 2;
      const pres = Math.abs(x) < r.width / 2 + 36 && Math.abs(y) < r.height / 2 + 36;
      b.style.setProperty('--px', pres ? borne(x * .1, -9, 9) + 'px' : '0px'); b.style.setProperty('--py', pres ? borne(y * .18, -6, 6) + 'px' : '0px');
    }
  };
  document.addEventListener('pointermove', ev => { e = ev; if (!image) image = requestAnimationFrame(lis); }, { passive: true });
}

/** Indicateur de la section en cours dans la barre du haut. */
export function navigation() {
  const nav = $('#nav'), liens = $$('nav a', nav), repere = $('.repere-nav'), ouvre = $('.ouvre-menu');
  let actif = null;
  const place = () => {
    if (!actif || !actif.offsetWidth) { repere.style.opacity = 0; return; }
    repere.style.opacity = 1; repere.style.width = actif.offsetWidth + 'px'; repere.style.transform = `translateX(${actif.offsetLeft}px)`;
  };
  const vus = new Map();
  const o = new IntersectionObserver(l => {
    for (const e of l) vus.set(e.target.id, e.isIntersecting);
    const id = [...vus].filter(([, v]) => v).map(([k]) => k).at(-1);
    actif = liens.find(a => a.hash === '#' + id) ?? null;
    liens.forEach(a => { if (a === actif) a.setAttribute('aria-current', 'true'); else a.removeAttribute('aria-current'); });
    place();
  }, { rootMargin: '-45% 0px -54% 0px' });
  $$('main > section').forEach(s => o.observe(s));
  new ResizeObserver(place).observe(nav);
  document.addEventListener('bulle:langue', () => requestAnimationFrame(place));
  const menu = v => { nav.classList.toggle('ouvert', v); ouvre.setAttribute('aria-expanded', v); };
  ouvre.addEventListener('click', e => { const v = !nav.classList.contains('ouvert'); menu(v); if (v && e.detail === 0) liens[0].focus(); });   // au clavier, le focus entre dans le menu
  nav.addEventListener('click', e => { if (e.target.closest('nav a')) menu(false); });
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && nav.classList.contains('ouvert')) { menu(false); ouvre.focus(); } });
  document.addEventListener('pointerdown', e => { if (!nav.contains(e.target)) menu(false); });
}

/** Film : lecture muette à l'arrivée dans l'écran, si les animations sont permises. */
export function film(t, symbole) {
  const v = $('#film'), b = $('#film-lecture'), barre = $('.commandes .temps i');
  let choisi = false;
  v.controls = false;   // les commandes du navigateur ne servent que sans JavaScript
  const montre = () => { b.innerHTML = symbole(v.paused ? 'lecture' : 'pause'); b.setAttribute('aria-label', t(v.paused ? 'jour.lire' : 'film.pause')); };
  b.addEventListener('click', () => { choisi = true; if (v.paused) v.play().catch(() => {}); else v.pause(); });
  v.addEventListener('click', () => b.click());
  $('#film-debut').addEventListener('click', () => { choisi = true; v.currentTime = 0; v.play().catch(() => {}); });
  $('#film-plein').addEventListener('click', () => (v.requestFullscreen?.() ?? v.webkitEnterFullscreen?.()));
  ['play', 'pause', 'ended'].forEach(n => v.addEventListener(n, montre));
  v.addEventListener('timeupdate', () => { barre.style.transform = `scaleX(${v.duration ? v.currentTime / v.duration : 0})`; });
  document.addEventListener('bulle:langue', montre);
  let auto = false;
  enVue(v, () => { if (!choisi && anime()) { auto = true; v.play().catch(() => {}); } }, () => { if (!v.paused && !document.fullscreenElement) { v.pause(); if (auto) choisi = false; } }, '-20% 0px');
}

/** Visionneuse : Échap, flèches, clic autour, et le focus revient sur l'image de départ. */
export function visionneuse() {
  const d = $('#visionneuse'), im = $('img', d), p = $('p', d), photos = $$('.photo');
  let i = 0, depart = null;
  const montre = k => {
    i = (k + photos.length) % photos.length;
    const s = $('img', photos[i]);
    im.src = s.currentSrc || s.src; im.width = s.getAttribute('width'); im.height = s.getAttribute('height'); im.alt = s.alt; p.textContent = s.alt;
    im.classList.toggle('nue', photos[i].classList.contains('nue'));
  };
  const grandit = depuis => {
    if (!anime()) return;
    const c = $('.cadre-vis', d), a = depuis.getBoundingClientRect(), r = c.getBoundingClientRect();
    c.animate([{ transform: `translate(${a.left + a.width / 2 - r.left - r.width / 2}px, ${a.top + a.height / 2 - r.top - r.height / 2}px) scale(${Math.max(.1, a.width / r.width)})`, opacity: .4 }, { transform: 'none', opacity: 1 }], { duration: 420, easing: 'cubic-bezier(.22,.8,.24,1)' });
  };
  document.addEventListener('click', e => { const b = e.target.closest('.photo'); if (!b) return; depart = b; montre(photos.indexOf(b)); d.showModal(); im.decode().catch(() => {}).then(() => grandit(b)); });
  d.addEventListener('click', e => {
    const b = e.target.closest('[data-vis]');
    if (b?.dataset.vis === '0' || !b && !e.target.closest('.cadre-vis')) d.close(); else if (b) montre(i + +b.dataset.vis);
  });
  d.addEventListener('keydown', e => { const s = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (s) montre(i + s); });
  d.addEventListener('close', () => depart?.focus({ preventScroll: true }));
}
