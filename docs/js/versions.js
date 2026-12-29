// Versions publiées sur GitHub : lecture, tri, mise en forme. Rien ici ne touche à la page.
import { lang, nombre } from './langue.js';

const DEPOT = 'https://github.com/nathanmourat/Bulle/';
const LISTE = 'https://api.github.com/repos/nathanmourat/Bulle/releases?per_page=30';
const CLE = 'bulle.versions', GARDE = 15 * 60_000, ATTENTE = 6_000;

// Noms des fichiers, tels que les scripts de publication les fabriquent. Une version à qui il en manque un est ignorée.
const NOMS = {
  mac: v => ({ dmg: `Bulle-${v}.dmg`, zip: `Bulle-${v}.zip` }),
  pc: v => ({
    exe: `Bulle-${v}-Windows.exe`, deb: `bulle_${v}_amd64.deb`, rpm: `bulle-${v}.x86_64.rpm`,
    appimage: `Bulle-${v}-x86_64.AppImage`, targz: `bulle-${v}-linux-x86_64.tar.gz`,
  }),
};

/** Valeurs lues sur GitHub le 29 décembre 2026, affichées quand GitHub ne répond pas. */
export const SECOURS = {
  mac: {
    version: '6.0', date: '2026-12-29T07:14:52Z', page: 'https://github.com/nathanmourat/Bulle/releases/tag/v6.0',
    dmg: { nom: 'Bulle-6.0.dmg', taille: 8116179, sha: 'b90b503606298a58a8f8ee1509cc257bcbc32a59c7dfd9bed580e82cdfcb553e',
      url: 'https://github.com/nathanmourat/Bulle/releases/download/v6.0/Bulle-6.0.dmg' },
    zip: { nom: 'Bulle-6.0.zip', taille: 8227405, sha: 'f3814cec093f2bbc629db0833cabb5ccb479bd0ef1aa52af04f16de3f3000242',
      url: 'https://github.com/nathanmourat/Bulle/releases/download/v6.0/Bulle-6.0.zip' },
    notes: `Sept nouveautés, toutes à lancer soi-même, et une Bulle plus rapide et plus légère.

**Nouveau**
- **Texte sélectionné** : ⌃⌥A dans n'importe quelle app ouvre une fenêtre d'actions (calculer, convertir un tableau, typographie, anonymiser, expliquer).
- **Atelier PDF** : tape « Atelier PDF » dans la recherche, ou fais un clic droit sur un PDF. L'original ne change pas.
- **Pont avec mon téléphone** : échange fichiers et textes avec un iPhone ou un Android sur le même Wi-Fi, sans rien installer. L'échange n'est pas chiffré, évite les Wi-Fi publics.
- **Énergie et mesures** : fichiers \`.csv\` tracés et analysés, simulateur solaire, air humide, diagramme de Sankey.
- **Oral** : répéter une soutenance avec le temps de chaque diapo, et notes reliées au son d'un cours.
- **Code et disque** : ports, JSON, expressions régulières, branches Git, carte du disque.
- **Son et fenêtres** : volume par app sur son icône, tiroir, fenêtres remises à leur place quand un écran revient, raccourcis en conflit signalés.

**Recherche**
- Elle trouve les apps sous tous leurs noms, en français et en anglais, même avec une faute : « settings » trouve Réglages Système.
- Elle répond en 2,9 ms par lettre au lieu de 6,5.

**Plus léger**
- Le dock s'affiche en 0,16 s au lieu de 0,46 s.
- Il prend 84 Mo de mémoire au lieu de 113.
- L'app pèse 17 Mo au lieu de 34.

**Corrigé**
- La mémoire grossissait à chaque passage de la souris sur le dock (469 Mo au bout de 34 heures avec la 5.1.1).
- Un défaut rare pouvait faire quitter Bulle toute seule.

**Pas encore essayé en conditions réelles** : le pont avec un vrai téléphone, le micro, un second écran, Keynote, Touch ID et le volume par app.

**Installer** : clic droit sur le dock, « Chercher une mise à jour… ». Sinon, télécharge le fichier DMG ci-dessous.

macOS 26 ou plus récent, Mac Apple Silicon.`,
  },
  pc: {
    version: '1.0.0', date: '2026-12-26T19:55:01Z', page: 'https://github.com/nathanmourat/Bulle/releases/tag/pc-v1.0.0',
    exe: { nom: 'Bulle-1.0.0-Windows.exe', taille: 4320268, sha: '66adb683fcb367fec025cb0af99532afacd33ee546e94b4510f2574497d0a658',
      url: 'https://github.com/nathanmourat/Bulle/releases/download/pc-v1.0.0/Bulle-1.0.0-Windows.exe' },
    deb: { nom: 'bulle_1.0.0_amd64.deb', taille: 5380512, sha: 'db35963bc38781eb6df062949e737d26823ebb99eee7c77a896f2206369831a7',
      url: 'https://github.com/nathanmourat/Bulle/releases/download/pc-v1.0.0/bulle_1.0.0_amd64.deb' },
    rpm: { nom: 'bulle-1.0.0.x86_64.rpm', taille: 7498810, sha: '5a5b1549bf19ce0eec0d4b1b80596a0d4bdfc3215dc6550343e26a15d19e6428',
      url: 'https://github.com/nathanmourat/Bulle/releases/download/pc-v1.0.0/bulle-1.0.0.x86_64.rpm' },
    appimage: { nom: 'Bulle-1.0.0-x86_64.AppImage', taille: 7797240, sha: '633917010f1ba120cb96611f206fc5162958143c3978aed78f2e8f743399cf7b',
      url: 'https://github.com/nathanmourat/Bulle/releases/download/pc-v1.0.0/Bulle-1.0.0-x86_64.AppImage' },
    targz: { nom: 'bulle-1.0.0-linux-x86_64.tar.gz', taille: 7532852, sha: '0068d51df70f2734ca0ed4aaac513493eecc711bcec6541936c26895984106f9',
      url: 'https://github.com/nathanmourat/Bulle/releases/download/pc-v1.0.0/bulle-1.0.0-linux-x86_64.tar.gz' },
    notes: `**Version d'essai** de Bulle pour Windows et Linux. Elle peut avoir des défauts. Sur Mac, prends plutôt [Bulle 5.0](https://github.com/nathanmourat/Bulle/releases/tag/v5.0).

## Quel fichier prendre

| Système | Fichier |
|---|---|
| Windows 10 et 11 | \`Bulle-1.0.0-Windows.exe\` |
| Ubuntu 22.04, Debian 12, Mint 21 et plus récents | \`bulle_1.0.0_amd64.deb\` |
| Fedora | \`bulle-1.0.0.x86_64.rpm\` |
| Autres distributions | \`Bulle-1.0.0-x86_64.AppImage\` ou \`bulle-1.0.0-linux-x86_64.tar.gz\` |

PC Intel et AMD 64 bits seulement. L'installateur Windows n'est pas signé : Windows peut afficher « Windows a protégé votre ordinateur ».

## Ce qui a été essayé

Sur des machines d'essai GitHub, sans personne devant :

- **Windows Server 2025** : installation, dock, loupe, recherche, calcul copié, historique des copies, consommation au repos, fermeture, désinstallation.
- **Ubuntu 22.04, session X11** : installation du \`.deb\`, dock, loupe, recherche, calcul copié, historique des copies, consommation au repos, fermeture.
- **Fedora 45** : installation du \`.rpm\` et démarrage en mode diagnostic seulement, sans afficher de fenêtre.

## Ce qui n'est pas testé

- Un vrai PC, y compris Windows 10 et Windows 11.
- Le son, la luminosité, le Wi-Fi, le Bluetooth, la batterie et la musique en cours.
- La veille, le redémarrage et l'arrêt depuis Bulle.
- Plusieurs écrans, et les écrans avec un affichage agrandi.
- Les sessions Wayland, réglage normal de GNOME et de KDE. Bulle y est limitée : certaines fenêtres et certains raccourcis lui échappent.
- Le lancement de l'AppImage et de l'archive \`.tar.gz\`.
- Le dock affiché sur Fedora, Debian et Mint.
- La mise à jour depuis Bulle.

## À savoir

- Il manque, par rapport au Mac : l'éditeur de règles, les espaces de travail et l'assistant.
- Bulle ne propose que les versions définitives, pas les versions d'essai.
- Un problème ? Décris-le dans les [Issues](https://github.com/nathanmourat/Bulle/issues) avec le résultat de \`bulle --diagnostic\`, qui ne contient aucun nom de fichier, de fenêtre ni de réseau.`,
  },
};

/** 'mac', 'windows', 'linux', ou 'autre' : téléphones, tablettes, et PC à puce ARM, pour qui rien n'est publié. */
export function systeme(n = globalThis.navigator) {
  const s = [n?.userAgentData?.platform, n?.platform, n?.userAgent].join(' ');
  if (/android|iphone|ipad|ipod|\bcros\b/i.test(s)) return 'autre';
  if (/windows|win32|win64/i.test(s)) return 'windows';
  if (/mac/i.test(s)) return n.maxTouchPoints > 1 ? 'autre' : 'mac';      // un iPad se présente comme un Mac, l'écran tactile en plus
  return /linux/i.test(s) && !/aarch64|armv/i.test(s) ? 'linux' : 'autre';
}

// L'adresse est lue comme le navigateur la lira : un « /../ » ne permet pas de sortir du dépôt.
const sure = u => { try { return new URL(u).href.startsWith(DEPOT); } catch { return false; } };

function lis(r, version, noms) {
  const fichiers = {};
  for (const [genre, nom] of Object.entries(noms(version))) {
    const a = Array.isArray(r.assets) ? r.assets.find(x => x?.name === nom) : null;
    const sha = /^sha256:([0-9a-f]{64})$/i.exec(a?.digest)?.[1];
    if (!sha || !(a.size > 0) || !sure(a.browser_download_url)) return null;
    fichiers[genre] = { nom, url: a.browser_download_url, taille: a.size, sha: sha.toLowerCase() };
  }
  return { version, date: r.published_at, ...fichiers, notes: String(r.body ?? ''), page: sure(r.html_url) ? r.html_url : DEPOT + 'releases' };
}

/** Choisit dans la réponse de GitHub la dernière version Mac (« v… », définitive) et la dernière version PC (« pc-v… », essais compris). */
export function trie(liste) {
  const recentes = (Array.isArray(liste) ? liste : [])
    .filter(r => r && !r.draft && Date.parse(r.published_at))
    .sort((a, b) => Date.parse(b.published_at) - Date.parse(a.published_at));
  const premiere = (motif, noms, essais) => {
    for (const r of recentes) {
      const v = motif.exec(r.tag_name)?.[1], lue = v && (essais || !r.prerelease) && lis(r, v, noms);
      if (lue) return lue;
    }
    return null;
  };
  return { mac: premiere(/^v(\d+(?:\.\d+)*)$/, NOMS.mac, false), pc: premiere(/^pc-v(\d+(?:\.\d+)*)$/, NOMS.pc, true) };
}

function memoire() {
  try {
    const m = JSON.parse(sessionStorage.getItem(CLE)), age = Date.now() - m.quand;
    return age >= 0 && age < GARDE ? m.liste : null;
  } catch { return null; }
}

async function demande() {
  const deja = memoire();
  if (deja) return deja;
  const r = await fetch(LISTE, { headers: { Accept: 'application/vnd.github+json' }, signal: AbortSignal.timeout(ATTENTE) });
  if (!r.ok) throw new Error(`GitHub a répondu ${r.status}`);
  const liste = await r.json(), { mac, pc } = trie(liste);
  if (mac) {
    // Seules les deux versions affichées sont gardées. Elles repasseront par trie() : la mémoire n'est pas crue sur parole.
    const utiles = [`v${mac.version}`, pc && `pc-v${pc.version}`];
    try { sessionStorage.setItem(CLE, JSON.stringify({ quand: Date.now(), liste: liste.filter(x => utiles.includes(x?.tag_name)) })); } catch { /* stockage refusé */ }
  }
  return liste;
}

let enCours = null;
/** Les versions à proposer. Ne rejette jamais : sans réponse utile, ce sont les valeurs de SECOURS. */
export function charge() {
  enCours ??= demande().catch(() => null).then(liste => {
    const { mac, pc } = trie(liste);
    return { mac: mac ?? SECOURS.mac, pc: pc ?? SECOURS.pc, direct: Boolean(mac) };
  }).finally(() => { enCours = null; });
  return enCours;
}

/** Taille d'un fichier : « 8,0 Mo » ou « 8.0 MB », comme dans le Finder (un Mo vaut un million d'octets). */
export const mo = octets => nombre(octets / 1e6, { minimumFractionDigits: 1, maximumFractionDigits: 1 }) + (lang() === 'fr' ? '\u00a0Mo' : '\u00a0MB');

/** Commandes à copier. Les noms viennent de NOMS et la version ne contient que des chiffres et des points. */
export const commandes = ({ mac, pc }) => ({
  dmg: `shasum -a 256 ${mac.dmg.nom}`,
  exe: `Get-FileHash ${pc.exe.nom}`,
  sha: `sha256sum ${pc.deb.nom}`,
  deb: `sudo apt install ./${pc.deb.nom}`,
  rpm: `sudo dnf install ./${pc.rpm.nom}`,
  appimage: `chmod +x ${pc.appimage.nom}\n./${pc.appimage.nom}`,
  targz: `tar -xzf ${pc.targz.nom}\n./bulle-${pc.version}/installer.sh`,
});

// Notes de version : le peu de Markdown que Bulle emploie. Tout texte est échappé avant d'entrer dans le HTML.
const propre = s => s.replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`);
const texte = s => propre(s.replace(/ (?=[:;?!%»])/g, '\u00a0').replace(/« /g, '«\u00a0'));

function ligne(s) {
  let html = '', i = 0;
  for (const m of s.matchAll(/`([^`]+)`|\*\*(.+?)\*\*|\[([^\]]+)\]\(([^()\s]+)\)/g)) {
    const [tout, code, gras, nom, lien] = m;
    html += texte(s.slice(i, m.index));
    i = m.index + tout.length;
    if (code) html += `<code>${propre(code)}</code>`;
    else if (gras) html += `<strong>${ligne(gras)}</strong>`;
    else html += lien.startsWith('https://') ? `<a href="${propre(lien)}" rel="noopener">${ligne(nom)}</a>` : ligne(nom);
  }
  return html + texte(s.slice(i));
}

const rendus = {
  h4: b => `<h4>${ligne(b[0])}</h4>`,
  p: b => `<p>${ligne(b.join(' '))}</p>`,
  ul: b => `<ul>${b.map(x => `<li>${ligne(x)}</li>`).join('')}</ul>`,
  ol: b => `<ol>${b.map(x => `<li>${ligne(x)}</li>`).join('')}</ol>`,
  pre: b => `<pre class="code">${propre(b.join('\n'))}</pre>`,
  table: b => {
    const rangs = b.filter(l => !/^[\s|:-]+$/.test(l)).map(l => l.replace(/^\||\|$/g, '').split('|'));
    const rang = (r, c) => `<tr>${r.map(x => `<${c}>${ligne(x.trim())}</${c.slice(0, 2)}>`).join('')}</tr>`;
    return rangs.length ? `<table><thead>${rang(rangs[0], 'th scope="col"')}</thead><tbody>${rangs.slice(1).map(r => rang(r, 'td')).join('')}</tbody></table>` : '';
  },
};

/** HTML sûr d'une note de version : titres, listes, gras, code, tableaux, liens https. */
export function notes(markdown) {
  const blocs = [];
  let dernier = null, code = false;
  const ouvre = genre => { blocs.push(dernier = { genre, lignes: [] }); return dernier; };
  for (const brute of String(markdown ?? '').split(/\r?\n/)) {
    const l = brute.trim();
    if (l.startsWith('```')) { code = !code; dernier = code ? ouvre('pre') : null; continue; }
    if (code) { dernier.lignes.push(brute); continue; }
    if (!l || /^([-*_])\1{2,}$/.test(l)) { dernier = null; continue; }
    const titre = /^#{1,6}\s+(.+)/.exec(l), puce = /^(?:[-*+]|(\d+)[.)])\s+(.+)/.exec(l);
    const genre = titre ? 'h4' : l.startsWith('|') ? 'table' : puce ? (puce[1] ? 'ol' : 'ul') : 'p';
    if (genre === 'p' && /^[ou]l$/.test(dernier?.genre)) { dernier.lignes.push(`${dernier.lignes.pop()} ${l}`); continue; }      // suite d'une puce
    if (dernier?.genre !== genre || titre) ouvre(genre);
    dernier.lignes.push(titre?.[1] ?? puce?.[2] ?? l);
  }
  return blocs.map(b => rendus[b.genre](b.lignes)).join('');
}
