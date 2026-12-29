// Section « Télécharger » : onglets, chiffres lus sur GitHub, et boutons du haut de page.
import { ajoute, lang, t } from './langue.js';
import { $, $$, anime, enVue, onglets } from './outils.js';
import { SECOURS, charge, commandes, mo, notes, systeme } from './versions.js';

ajoute({
  fr: {
    'tel.source.direct': 'Chiffres lus en direct sur GitHub.',
    'tel.haut.mac': 'Télécharger Bulle pour Mac (.dmg)',
    'tel.haut.zip': 'ou le fichier .zip',
    'tel.haut.windows': "Télécharger pour Windows (.exe, version d'essai)",
    'tel.haut.linux': "Voir les paquets pour Linux (version d'essai)",
    'tel.haut.vers-mac': 'Voir la version pour Mac',
    'tel.haut.note-mac': 'Version {m}, {o}. macOS 26 ou plus récent, Mac Apple Silicon.',
    'tel.haut.note-pc': "Version d'essai {v}, qui n'a jamais tourné sur un vrai PC. La version principale de Bulle est celle du Mac.",
    'tel.haut.note-autre': 'À ouvrir sur un Mac Apple Silicon, avec macOS 26 ou plus récent.',
  },
  en: {
    'tel.source.direct': 'Figures read live from GitHub.',
    'tel.haut.mac': 'Download Bulle for Mac (.dmg)',
    'tel.haut.zip': 'or the .zip file',
    'tel.haut.windows': 'Download for Windows (.exe, trial version)',
    'tel.haut.linux': 'See the Linux packages (trial version)',
    'tel.haut.vers-mac': 'See the Mac version',
    'tel.haut.note-mac': 'Version {m}, {o}. macOS 26 or later, Apple Silicon Mac.',
    'tel.haut.note-pc': 'Trial version {v}, which has never run on a real PC. The main version of Bulle is the one for Mac.',
    'tel.haut.note-autre': 'To open on an Apple Silicon Mac running macOS 26 or later.',
  },
});

// Haut de page selon l'ordinateur : [texte, fichier à télécharger] ou [texte, onglet à ouvrir].
const HAUT = {
  mac: { principal: ['mac', 'mac.dmg'], second: ['zip', 'mac.zip'], note: 'note-mac' },
  windows: { principal: ['windows', 'pc.exe'], second: ['vers-mac', 'mac'], note: 'note-pc' },
  linux: { principal: ['linux', 'linux'], second: ['vers-mac', 'mac'], note: 'note-pc' },
  autre: { principal: ['mac', 'mac.dmg'], second: ['zip', 'mac.zip'], note: 'note-autre' },
};

let donnees = SECOURS, groupe = null;

const lit = chemin => chemin.split('.').reduce((o, k) => o[k], donnees);
const jour = iso => new Intl.DateTimeFormat(lang() === 'fr' ? 'fr-FR' : 'en-US', { dateStyle: 'long', timeZone: 'UTC' }).format(new Date(iso));
const formes = { date: jour, taille: mo, sha: s => s.slice(0, 8) + '…' };

/** Vrai si la version a (« 5.1.1 ») vient avant b (« 6.0 »). */
export function plusAncienne(a, b) {
  const [x, y] = [a, b].map(v => v.split('.').map(Number));
  for (let i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] ?? 0) !== (y[i] ?? 0)) return (x[i] ?? 0) < (y[i] ?? 0);
  return false;
}

/** Change un texte seulement s'il est différent, avec un court fondu. */
function ecrit(e, s) {
  if (e.textContent === s) return;
  e.textContent = s;
  if (anime()) e.animate?.({ opacity: [.2, 1] }, 350);
}

/** Texte d'un lien, sans toucher à son icône : dans son premier span, sinon dans le texte nu. */
const libelle = (a, s) => ecrit($('span:not([data-tel])', a) ?? [...a.childNodes].find(n => n.nodeType === 3 && n.data.trim()) ?? a, s);

function remplisHaut() {
  const { mac, pc } = donnees, h = HAUT[systeme()];
  const partout = (nom, fait) => $$(`[data-tel="${nom}"]`).forEach(fait);
  partout('version', e => ecrit(e, mac.version));
  partout('taille-dmg', e => ecrit(e, mo(mac.dmg.taille)));
  partout('date', e => ecrit(e, jour(mac.date)));
  // Ce que la page dit d'une version pas encore publiée disparaît le jour où elle l'est.
  for (const e of $$('[data-avant]')) e.hidden = !plusAncienne(mac.version, e.dataset.avant);
  partout('note', e => ecrit(e, t('tel.haut.' + h.note, { v: pc.version, m: mac.version, o: mo(mac.dmg.taille) })));
  for (const nom of ['principal', 'second']) {
    const [texte, but] = h[nom], fichier = but.includes('.');
    partout(nom, a => {
      libelle(a, t('tel.haut.' + texte));
      a.href = fichier ? lit(but).url : '#telecharger';
      if (fichier) delete a.dataset.telOuvre; else a.dataset.telOuvre = but;
    });
  }
}

function remplis() {
  const ici = $('#telecharger'), cmd = commandes(donnees);
  for (const e of $$('[data-v]', ici)) ecrit(e, (formes[e.dataset.v.split('.').pop()] ?? String)(lit(e.dataset.v)));
  for (const a of $$('[data-lien]', ici)) { const v = lit(a.dataset.lien); a.href = v.url ?? v; }
  for (const e of $$('[data-cmd]', ici)) ecrit(e, cmd[e.dataset.cmd]);
  for (const b of $$('[data-copie-sha]', ici)) b.dataset.copie = lit(b.dataset.copieSha).sha;
  for (const e of $$('[data-sha]', ici)) {
    const { sha } = lit(e.dataset.sha);
    if (e.textContent !== sha) e.innerHTML = sha.match(/.{8}/g).map(x => `<span>${x}</span>`).join('');
  }
  for (const e of $$('[data-notes]', ici)) e.innerHTML = notes(lit(e.dataset.notes).notes);
  for (const e of $$('[data-source]', ici)) {
    // Chaque famille a sa source : GitHub peut avoir donné la version Mac sans celle des PC.
    const nom = e.dataset.source, direct = donnees[nom] !== SECOURS[nom], texte = $('[data-t]', e);
    e.classList.toggle('direct', direct);
    if (direct) { texte.dataset.t = 'tel.source.direct'; ecrit(texte, t('tel.source.direct')); }
  }
  remplisHaut();
}

/** Ouvre l'onglet d'un système : 'mac', 'code', 'windows' ou 'linux' ('autre' donne le Mac). */
export function ouvre(s) {
  groupe?.choisis('tel-o-' + (s === 'autre' ? 'mac' : s));
}

export function init() {
  const ici = $('#telecharger');
  if (ici) {
    groupe = onglets($('[role=tablist]', ici));
    // Une adresse comme #tel-p-linux passe avant l'ordinateur du visiteur.
    ouvre(/^#tel-[op]-(\w+)$/.exec(location.hash)?.[1] ?? systeme());
    ici.dataset.pret = '';
    // Les dessins ne bougent que lorsqu'on les voit.
    for (const s of $$('.tel-scene', ici)) enVue(s, () => s.classList.add('vit'), () => s.classList.remove('vit'), '-12% 0px');
    document.addEventListener('click', e => { const a = e.target.closest('[data-tel-ouvre]'); if (a) ouvre(a.dataset.telOuvre); });
  }
  const pose = ici ? remplis : remplisHaut;
  pose();
  document.addEventListener('bulle:langue', pose);
  charge().then(d => { donnees = d; pose(); });
}
