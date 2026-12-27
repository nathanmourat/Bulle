// Confiance : ce qui sort du Mac, les autorisations, et leurs essais sans conséquence.
import { t, ajoute, lang } from './langue.js';
import { $, $$, enVue, annonce } from './outils.js';

ajoute({
  fr: {
    'conf.res.ouvert': 'Les six lectures automatiques sont permises.',
    'conf.res.coupe': "Les six lectures automatiques sont coupées. Quelques accès restent possibles, à ta demande ou avec ton accord, et ce que tu as programmé continue (test de vitesse, recherche de mises à jour par Homebrew).",
    'conf.jou.reseau': 'Réseau', 'conf.jou.maj': 'Mise à jour', 'conf.jou.bloque': 'bloqué\u00a0: {hote} ({pour})', 'conf.jou.passe': '{hote}\u00a0: {pour}',
    'conf.jou.meteo': 'météo', 'conf.jou.vigilance': 'vigilance météo', 'conf.jou.prix': "prix de l'électricité", 'conf.jou.suggere': 'suggestions de recherche',
    'conf.jou.version': "recherche d'une nouvelle version", 'conf.jou.taux': 'taux de change', 'conf.jou.refus': 'Les connexions de Bulle sont coupées dans les réglages.',
    'conf.aut.0': 'Bulle fonctionne sans aucune autorisation',
    'conf.aut.1': 'Une autorisation sur 8 dans cet exemple, et aucune des 7 autres ne bloque Bulle',
    'conf.aut.n': '{n} autorisations sur 8 dans cet exemple, et aucune des {r} autres ne bloque Bulle',
    'conf.aut.7': 'Sept autorisations sur 8 dans cet exemple, et la dernière ne bloque pas Bulle',
    'conf.aut.8': 'Les 8 autorisations sont accordées dans cet exemple',
  },
  en: {
    'conf.res.ouvert': 'The six automatic reads are allowed.',
    'conf.res.coupe': 'The six automatic reads are cut. A few accesses remain possible, at your request or with your agreement, and what you scheduled keeps running (speed test, update check by Homebrew).',
    'conf.jou.reseau': 'Network', 'conf.jou.maj': 'Update', 'conf.jou.bloque': 'blocked: {hote} ({pour})', 'conf.jou.passe': '{hote}: {pour}',
    'conf.jou.meteo': 'weather', 'conf.jou.vigilance': 'weather warnings', 'conf.jou.prix': 'electricity price', 'conf.jou.suggere': 'search suggestions',
    'conf.jou.version': 'looking for a new version', 'conf.jou.taux': 'exchange rates', 'conf.jou.refus': 'The connections of Bulle are cut in the settings.',
    'conf.aut.0': 'Bulle works without any permission',
    'conf.aut.1': 'One permission out of 8 in this example, and none of the other 7 blocks Bulle',
    'conf.aut.n': '{n} permissions out of 8 in this example, and none of the other {r} blocks Bulle',
    'conf.aut.7': 'Seven permissions out of 8 in this example, and the last one does not block Bulle',
    'conf.aut.8': 'All 8 permissions are granted in this example',
  },
});

const allume = b => b.getAttribute('aria-checked') === 'true';
const surLangue = f => { document.addEventListener('bulle:langue', f); f(); };

// MARK: fonctions pures, essayées avec node

// Dans l'ordre où l'app les noterait. GitHub refuse avec sa propre phrase, et la BCE se tait quand tout est coupé.
const ACCES = [
  { hote: 'www.ecb.europa.eu', pour: 'taux', muet: true },
  { qui: 'GitHub', pour: 'version' },
  { hote: 'suggestqueries.google.com', pour: 'suggere' },
  { hote: 'api.energy-charts.info', pour: 'prix' },
  { hote: 'feeds.meteoalarm.org', pour: 'vigilance' },
  { hote: 'api.open-meteo.com', pour: 'meteo' },
];

/** Lignes ajoutées au journal quand le réglage change : [qui, clé du texte, variables]. */
export function lignes(coupe) {
  return ACCES.filter(a => !(coupe && a.muet)).map(a => {
    if (a.qui) return coupe ? { qui: 'conf.jou.maj', cle: 'conf.jou.refus' } : { nom: a.qui, cle: `conf.jou.${a.pour}` };
    return { qui: 'conf.jou.reseau', cle: coupe ? 'conf.jou.bloque' : 'conf.jou.passe', hote: a.hote, pour: `conf.jou.${a.pour}`, coupe };
  });
}

/** Clé de la phrase affichée selon le nombre d'autorisations allumées. */
export const phrase = n => `conf.aut.${[0, 1, 7, 8].includes(n) ? n : 'n'}`;

export const commande = service => `tccutil reset ${service} local.bulle.dock`;

// MARK: réseau et journal

function reseau() {
  const boite = $('#conf-reseau'), bouton = $('#conf-coupe'), liste = $('#conf-journal'), dit = $('#conf-res-dit');
  const garde = 9, minuteurs = [];
  let notes = [];
  const heure = d => d.toLocaleTimeString(lang() === 'fr' ? 'fr-FR' : 'en-GB');
  const ligne = l => {
    const li = document.createElement('li');
    const morceau = (balise, s) => li.append(Object.assign(document.createElement(balise), { textContent: s }), ' ');
    morceau('time', heure(l.quand));
    morceau('b', l.nom ?? t(l.qui));
    morceau('span', t(l.cle, { hote: l.hote, pour: l.pour && t(l.pour) }));
    li.classList.toggle('refus', !!l.coupe || l.cle === 'conf.jou.refus');
    return li;
  };
  const note = l => {                                    // la plus récente en haut, comme dans l'app
    l = { ...l, quand: new Date() };
    notes = [l, ...notes].slice(0, garde);
    const li = ligne(l);
    li.classList.add('neuve');
    liste.prepend(li);
    while (liste.children.length > garde) liste.lastChild.remove();
  };
  const ecris = () => {
    dit.textContent = t(allume(bouton) ? 'conf.res.coupe' : 'conf.res.ouvert');
    liste.replaceChildren(...notes.map(ligne));
  };
  const pose = coupe => {
    bouton.setAttribute('aria-checked', coupe);
    boite.classList.toggle('coupe', coupe);
    ecris();
    minuteurs.splice(0).forEach(clearTimeout);
    lignes(coupe).forEach((l, i) => minuteurs.push(setTimeout(note, 260 + i * 170, l)));
  };
  bouton.addEventListener('click', () => { pose(!allume(bouton)); annonce(dit.textContent); });
  // Le journal part rempli, comme si Bulle venait de s'ouvrir.
  const debut = Date.now();
  notes = lignes(false).reverse().map((l, i) => ({ ...l, quand: new Date(debut - 2000 - i * 7000) }));
  enVue(boite, () => boite.classList.add('joue'), () => boite.classList.remove('joue'));
  surLangue(ecris);
}

// MARK: autorisations

function autorisations() {
  const boite = $('#conf-aut'), dit = $('#conf-aut-dit'), zero = $('#conf-aut-zero'), boutons = $$('.inter', boite);
  const ecris = () => {
    const n = boutons.filter(allume).length, s = t(phrase(n), { n, r: 8 - n });
    if (dit.textContent !== s) dit.textContent = s;
    zero.hidden = n === 0;
  };
  const pose = (b, v) => { b.setAttribute('aria-checked', v); b.closest('tr').classList.toggle('oui', v); };
  boite.addEventListener('click', e => {
    const b = e.target.closest('.inter');
    if (b) { pose(b, !allume(b)); ecris(); }
  });
  zero.addEventListener('click', () => { for (const b of boutons) pose(b, false); ecris(); boutons[0].focus(); });
  surLangue(ecris);

  $('#conf-tcc-choix').addEventListener('change', e => { $('#conf-tcc').textContent = commande(e.target.value); });
  $('#conf-tcc').textContent = commande($('#conf-tcc-choix :checked').value);   // le navigateur peut avoir gardé un autre choix
}

export function init() {
  if (!$('#confiance')) return;
  // Sur un petit écran, les lignes sont empilées par le CSS : ces rôles gardent un vrai tableau pour VoiceOver.
  const roles = { table: '.tab', rowgroup: '.tab thead, .tab tbody', row: '.tab tr', columnheader: '.tab thead th', rowheader: '.tab tbody th', cell: '.tab td' };
  for (const r in roles) for (const e of $$(roles[r], $('#confiance'))) e.setAttribute('role', r);
  reseau(); autorisations();
}
