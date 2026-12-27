// La recherche de Bulle, à essayer dans la page. Les réponses viennent de calcul.js ; ici, on les montre et on les valide.
import { lang, t, ajoute } from './langue.js';
import { $, $$, anime, regleAnim, annonce, enVue, echappe } from './outils.js';
import { apps as dessins, symbole } from './icones.js';
import { interprete, suite, cherche, commandes, ecris, horloge, pomodoro, adresse, sites, web } from './calcul.js';

// MARK: Textes

/** Espaces insécables du français : « … », deux-points, point d'interrogation. */
const typo = o => Object.fromEntries(Object.entries(o).map(([k, s]) => [k, s.replace(/ (?=[:;?%»])/g, '\u00a0').replace(/« /g, '«\u00a0')]));
ajoute({
  fr: typo({
    'rech.copier': 'Entrée pour copier le résultat', 'rech.copie': 'Résultat copié : {n}', 'rech.copieAns': '{n} copié. Tape ans/2 pour repartir de ce résultat.', 'rech.refus': 'Le navigateur a refusé la copie.',
    'rech.unites': 'Unités incompatibles', 'rech.unitesDetail': 'Le résultat est en {u}', 'rech.ecrire': "Dans l'app, écris : {s}",
    'rech.taux': '{n} {de} en {vers}', 'rech.tauxDetail': "Taux du jour de la BCE, lu par l'app",
    'rech.tauxDit': "Dans l'app, Bulle télécharge le taux du jour publié par la Banque centrale européenne, puis elle calcule le montant sur ton Mac. Cette page ne va pas chercher ce taux, donc elle ne donne aucun chiffre.",
    'rech.minuteur': 'Minuteur de {d}', 'rech.minuteurNom': 'Minuteur de {d} : {nom}', 'rech.demarrer': 'Entrée pour démarrer', 'rech.lance': 'Minuteur lancé : {nom}, {d}', 'rech.fini': 'Minuteur terminé : {nom}',
    'rech.sansNom': 'Minuteur', 'rech.arreter': 'Arrêter', 'rech.arreterNom': 'Arrêter {nom}', 'rech.arrete': 'Minuteur arrêté : {nom}', 'rech.trop': "Cette page s'arrête à trois minuteurs. Arrêtes-en un pour lancer celui-ci.",
    'rech.travail': 'Travail {n}/4', 'rech.pause': 'Pause', 'rech.longue': 'Longue pause',
    'rech.site': '{site} : {q}', 'rech.navigateur': 'Ouvrir dans le navigateur', 'rech.web': 'Rechercher « {q} » sur le web',
    'rech.commande': 'Commande', 'rech.commandeDit': "Dans l'app, « {nom} » agit sur le Mac. Ici, rien n'est lancé.", 'rech.appDit': "Dans l'app, Entrée ouvre {nom}. Une page web ne peut pas le faire.",
    'rech.anime': 'Animations de la page reprises', 'rech.fige': 'Animations de la page figées',
    'rech.tache': 'Ajouter aux tâches', 'rech.pour': 'pour le {d}', 'rech.tacheMot': "Dans l'app, commence par « tâche »", 'rech.tacheDit': "Dans l'app, « {nom} » rejoint tes tâches. Cette page ne garde rien.",
    'rech.niveau0': 'Normale', 'rech.niveau1': 'Haute', 'rech.niveau2': 'Urgente', 'rech.absent': 'aucun', 'rech.absente': 'aucune', 'rech.duree': '1\u00a0h par défaut',
    'rech.suiteLancer': 'Entrée pour lancer la suite', 'rech.suiteCopier': '{l} · Entrée pour copier, ou continue avec « > »', 'rech.puis': ', puis ', 'rech.depart': 'départ',
    'rech.suiteStop': "L'étape « {nom} » demande l'app : cette page s'arrête là.", 'rech.auMac': "faite par l'app", 'rech.auPresse': 'dans le presse-papiers', 'rech.auWeb': 'dans le navigateur',
    'rech.v.copier': 'Copier', 'rech.v.coller': "Coller dans l'app", 'rech.v.majuscules': 'En majuscules', 'rech.v.minuscules': 'En minuscules', 'rech.v.titre': 'Casse de titre', 'rech.v.compter': 'Compter les mots',
    'rech.v.recoller': 'Recoller les lignes coupées', 'rech.v.trier': 'Trier les lignes', 'rech.v.uniques': 'Retirer les lignes en double', 'rech.v.nettoyer': "Retirer le suivi d'une adresse", 'rech.v.calculer': 'Calculer',
    'rech.v.traduire': 'Traduire', 'rech.v.corriger': "Corriger l'orthographe", 'rech.v.resumer': 'Résumer', 'rech.v.chercher': 'Chercher sur le web, ou sur un site : chercher w', 'rech.v.qr': 'Montrer en code QR', 'rech.v.epingler': 'Ranger dans mes textes',
    'rech.x.pdf': "Dans l'app, ce filtre ne garde que les PDF de ton Mac.", 'rech.x.images': "Dans l'app, ce filtre ne garde que les images de ton Mac.", 'rech.x.dossiers': "Dans l'app, ce filtre ne garde que les dossiers.",
    'rech.x.documents': "Dans l'app, ce filtre ne garde que les documents et les textes.", 'rech.x.semaine': "Dans l'app, ce filtre ne garde que ce qui a été modifié depuis sept jours.", 'rech.x.contenu': "Dans l'app, ce filtre cherche aussi dans le texte des documents, grâce à l'index de macOS.",
    'rech.x.fin': "Cette page n'a pas accès à tes fichiers, donc la liste reste vide. Touche le filtre une seconde fois pour revenir aux résultats.",
    'rech.b.copies': "Dans l'app, ce bouton montre tes dernières copies, avec une recherche dedans.", 'rech.b.wifi': "Dans l'app, ce bouton ouvre les réglages Wi-Fi de macOS.",
    'rech.b.reglages': "Dans l'app, ce bouton ouvre Réglages Système.", 'rech.b.verrou': "Dans l'app, ce bouton verrouille l'écran.", 'rech.un': '1 résultat', 'rech.plusieurs': '{n} résultats',
  }),
  en: {
    'rech.copier': 'Enter to copy the result', 'rech.copie': 'Result copied: {n}', 'rech.copieAns': '{n} copied. Type ans/2 to carry on from this result.', 'rech.refus': 'The browser refused the copy.',
    'rech.unites': 'Incompatible units', 'rech.unitesDetail': 'The result is in {u}', 'rech.ecrire': 'In the app, write: {s}',
    'rech.taux': '{n} {de} in {vers}', 'rech.tauxDetail': 'ECB rate of the day, read by the app',
    'rech.tauxDit': 'In the app, Bulle downloads the daily rate published by the European Central Bank, then works out the amount on your Mac. This page does not fetch that rate, so it gives no figure.',
    'rech.minuteur': '{d} timer', 'rech.minuteurNom': '{d} timer: {nom}', 'rech.demarrer': 'Enter to start', 'rech.lance': 'Timer started: {nom}, {d}', 'rech.fini': 'Timer finished: {nom}',
    'rech.sansNom': 'Timer', 'rech.arreter': 'Stop', 'rech.arreterNom': 'Stop {nom}', 'rech.arrete': 'Timer stopped: {nom}', 'rech.trop': 'This page stops at three timers. Stop one of them to start this one.',
    'rech.travail': 'Work {n}/4', 'rech.pause': 'Break', 'rech.longue': 'Long break',
    'rech.site': '{site}: {q}', 'rech.navigateur': 'Open in the browser', 'rech.web': 'Search the web for “{q}”',
    'rech.commande': 'Command', 'rech.commandeDit': 'In the app, “{nom}” acts on the Mac. Here, nothing is launched.', 'rech.appDit': 'In the app, Enter opens {nom}. A web page cannot do that.',
    'rech.anime': 'Page animations resumed', 'rech.fige': 'Page animations frozen',
    'rech.tache': 'Add to tasks', 'rech.pour': 'due {d}', 'rech.tacheMot': 'In the app, start with “todo”', 'rech.tacheDit': 'In the app, “{nom}” joins your tasks. This page keeps nothing.',
    'rech.niveau0': 'Normal', 'rech.niveau1': 'High', 'rech.niveau2': 'Urgent', 'rech.absent': 'none', 'rech.absente': 'none', 'rech.duree': '1\u00a0h by default',
    'rech.suiteLancer': 'Enter to run the chain', 'rech.suiteCopier': '{l} · Enter to copy, or carry on with “>”', 'rech.puis': ', then ', 'rech.depart': 'start',
    'rech.suiteStop': 'The “{nom}” step needs the app, so this page stops there.', 'rech.auMac': 'done by the app', 'rech.auPresse': 'on the clipboard', 'rech.auWeb': 'in the browser',
    'rech.v.copier': 'Copy', 'rech.v.coller': 'Paste in the app', 'rech.v.majuscules': 'In uppercase letters', 'rech.v.minuscules': 'In lowercase', 'rech.v.titre': 'Title case', 'rech.v.compter': 'Count the words',
    'rech.v.recoller': 'Join broken lines', 'rech.v.trier': 'Sort the lines', 'rech.v.uniques': 'Remove duplicate lines', 'rech.v.nettoyer': 'Remove tracking from an address', 'rech.v.calculer': 'Calculate',
    'rech.v.traduire': 'Translate', 'rech.v.corriger': 'Correct the spelling', 'rech.v.resumer': 'Summarize', 'rech.v.chercher': 'Search the web, or one site: chercher w', 'rech.v.qr': 'Show as a QR code', 'rech.v.epingler': 'Keep in my texts',
    'rech.x.pdf': 'In the app, this filter keeps only the PDFs on your Mac.', 'rech.x.images': 'In the app, this filter keeps only the images on your Mac.', 'rech.x.dossiers': 'In the app, this filter keeps only folders.',
    'rech.x.documents': 'In the app, this filter keeps only documents and text files.', 'rech.x.semaine': 'In the app, this filter keeps only what changed in the last seven days.', 'rech.x.contenu': 'In the app, this filter also searches the text inside documents, using the macOS index.',
    'rech.x.fin': 'This page has no access to your files, so the list stays empty. Press the filter again to return to the results.',
    'rech.b.copies': 'In the app, this button shows your latest copies, with a search inside them.', 'rech.b.wifi': 'In the app, this button opens the macOS Wi-Fi settings.',
    'rech.b.reglages': 'In the app, this button opens System Settings.', 'rech.b.verrou': 'In the app, this button locks the screen.', 'rech.un': '1 result', 'rech.plusieurs': '{n} results',
  },
});

// MARK: Dessins

const traits = {
  egal: '<path d="M6 9.500h12M6 14.500h12"/>', regle: '<rect x="2.500" y="8" width="19" height="8" rx="2"/><path d="M6.500 8v3M10 8v4M13.500 8v3M17 8v4"/>', loupe: '<circle cx="10.500" cy="10.500" r="6"/><path d="m15 15 5 5M10.500 8v5M8 10.500h5"/>',
  globe: '<circle cx="12" cy="12" r="8.500"/><path d="M3.500 12h17M12 3.500c-5.500 5-5.500 12 0 17M12 3.500c5.500 5 5.500 12 0 17"/>', lien: '<rect x="4" y="4" width="16" height="16" rx="4"/><path d="M9 15l6-6M10 9h5v5"/>',
  coche: '<circle cx="12" cy="12" r="8.500"/><path d="m8 12.500 2.800 2.800L16 9.500"/>', euro: '<path d="M17.500 6.500a7 7 0 1 0 0 11M4 10.500h9M4 13.500h8"/>', branche: '<path d="M3 12h6l8-6M9 12l8 6M14 5.500l3.500.3-.5 3.500M17 14.700l.5 3.500-3.500.3"/>',
  copie: '<rect x="8" y="8" width="12" height="12" rx="3"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/>', casse: '<path d="M3 18 7.500 6 12 18M4.500 14h6"/><circle cx="17" cy="15" r="3"/><path d="M20 12v6"/>', image: '<rect x="3.500" y="5" width="17" height="14" rx="3"/><circle cx="8.500" cy="9.500" r="1.500"/><path d="m4 17 5-4 3.500 2.500L16 12l4.500 4"/>',
  courbe: '<path d="M3 13h4l2.500-7 4 12 2.500-7 1 2h4"/>', atome: '<circle cx="12" cy="12" r="1.500" fill="currentColor"/><ellipse cx="12" cy="12" rx="9" ry="3.600"/><ellipse cx="12" cy="12" rx="9" ry="3.600" transform="rotate(60 12 12)"/><ellipse cx="12" cy="12" rx="9" ry="3.600" transform="rotate(120 12 12)"/>',
  goutte: '<path d="M12 3.500c4 5 6 7.500 6 10.500a6 6 0 0 1-12 0c0-3 2-5.500 6-10.500Z"/>', pipette: '<path d="m13 7 4 4M15 9l-8.500 8.500L4 20l.5-3L13 8.500M14.500 7l2.300-2.300a1.800 1.800 0 0 1 2.500 2.500L17 9.500"/>', etincelle: '<path d="M12 3.500 13.800 10l6.700 2-6.700 2L12 20.500 10.200 14l-6.700-2 6.700-2Z"/>',
  barres: '<path d="M5 6h8M8 11h9M12 16h7M4 3v17h17"/>', video: '<circle cx="12" cy="12" r="8.500"/><circle cx="12" cy="12" r="3.500" fill="currentColor"/>', eclair: '<path d="m13 3-7 10.500h5L10.500 21 18 10.500h-5.500Z"/>', trois: '<path d="M4 7h7M15 7h5M4 17h3M11 17h9"/><circle cx="13" cy="7" r="2"/><circle cx="9" cy="17" r="2"/>',
};
const sym = n => traits[n] ? `<svg class="sym" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${traits[n]}</svg>` : symbole(n);
/** Icône d'app dessinée pour la page, au même gabarit que celles du dock. */
const pastille = (nom, haut, bas, dedans) => `<svg viewBox="0 0 100 100" aria-hidden="true"><defs><linearGradient id="ri-${nom}" x1="0" y1="0" x2="0" y2="1"><stop stop-color="${haut}"/><stop offset="1" stop-color="${bas}"/></linearGradient></defs><path d="M50 2C84 2 98 16 98 50S84 98 50 98 2 84 2 50 16 2 50 2Z" fill="url(#ri-${nom})" stroke="#fff" stroke-opacity=".28" stroke-width="1.6"/>${dedans}</svg>`;

// MARK: Ce que la page connaît

/** Apps de macOS : nom français, nom anglais, dessin. */
const listeApps = [
  ['Calendrier', 'Calendar', () => dessins.calendrier(new Date().getDate())], ['Mail', 'Mail', dessins.mail],
  ['Messages', 'Messages', () => pastille('msg', '#7be38b', '#1f9d43', '<path d="M50 24c18 0 31 11 31 25S68 74 50 74q-5 0-9-1l-14 7 3-13c-7-4-11-11-11-18 0-14 13-25 31-25Z" fill="#fff"/>')],
  ['Musique', 'Music', dessins.musique], ['Notes', 'Notes', dessins.notes], ['Photos', 'Photos', dessins.photos],
  ['Plans', 'Maps', () => pastille('plan', '#d9f2c4', '#8fcf9f', '<path d="M12 74 88 34" stroke="#fff" stroke-width="13"/><path d="M34 12 60 90" stroke="#ffd60a" stroke-width="9"/><path d="M62 22c10 0 17 7 17 16 0 12-17 27-17 27S45 50 45 38c0-9 7-16 17-16Z" fill="#d0496f"/><circle cx="62" cy="38" r="6" fill="#fff"/>')],
  ['Raccourcis', 'Shortcuts', () => pastille('rac', '#d0496f', '#3b1e6b', '<g fill="none" stroke="#fff" stroke-width="5.500" stroke-linejoin="round"><path d="m50 24 26 14-26 14-26-14Z"/><path d="m24 52 26 14 26-14"/></g>')],
  ['Rappels', 'Reminders', () => pastille('rap', '#ffffff', '#e9e7ee', '<g stroke-width="5" stroke-linecap="round"><g fill="none"><circle cx="28" cy="32" r="6" stroke="#0a84ff"/><circle cx="28" cy="51" r="6" stroke="#ff453a"/><circle cx="28" cy="70" r="6" stroke="#f0a020"/></g><path d="M44 32h34M44 51h34M44 70h34" stroke="#a7a3b3"/></g>')],
  ['Réglages Système', 'System Settings', dessins.reglages], ['Safari', 'Safari', dessins.web], ['Terminal', 'Terminal', dessins.terminal],
].map(([fr, en, dessin]) => ({ fr, en, dessin }));

/** Commandes de CATALOGUE.md, dans l'ordre de l'app : français, anglais de l'app (vide : nom resté en français), mots clés, symbole. */
const listeCommandes = [
  ['Mettre en veille', 'Put on hold', 'veille dormir sleep', 'lune'], ["Verrouiller l'écran", 'Lock the screen', 'verrouiller lock', 'cadenas'], ['Redémarrer…', 'Restart…', 'redemarrer reboot restart', 'relance'],
  ['Éteindre…', 'Turn off…', 'eteindre arreter shutdown', 'arret'], ["Copier le texte d'une zone de l'écran", 'Copy the text from a section of the screen', 'texte ocr capture', 'texte'], ['Activer ou couper le Wi-Fi', 'Turn on or off Wi-Fi', 'wifi wi-fi', 'wifi'],
  ['Réglages de Bulle', 'Bulle Settings', 'reglages bulle preferences options theme', 'trois'], ['Choisir un réseau Wi-Fi', 'Choose a Wi-Fi network', 'wifi wi-fi reseau internet', 'wifi'], ['Connecter un appareil Bluetooth', 'Connect a Bluetooth device', 'bluetooth casque airpods', 'casque'],
  ['Choisir la sortie du son', 'Choose the sound output', 'son audio sortie enceinte volume', 'son'], ['Note rapide', 'Quick note', 'note memo', 'note'], ['Ajouter une image ou un GIF au bureau…', 'Add an image or GIF to the desktop…', 'widget image gif photo ajouter', 'image'],
  ['Afficher ou masquer les widgets', 'Show or hide widgets', 'widget image gif masquer', 'image'], ['Démarrer un Pomodoro', 'Start a Pomodoro', 'pomodoro travail', 'minuteur', () => lancePomodoro()], ['Concentration', 'Focus', 'concentration focus ne pas deranger', 'lune'],
  ['Galerie de widgets', 'Widget gallery', 'widget tuile ajouter horloge', 'grille'], ['Historique des calculs', 'History of calculations', 'resultats calculatrice', 'egal'], ['Mode sombre ou clair', 'Dark or light mode', 'systeme reglage', 'soleil'],
  ['Garder le Mac éveillé…', 'Keep the Mac awake…', 'systeme reglage', 'soleil'], ['Bilan de la batterie', 'Battery status report', 'energie wh historique cycles sante', 'barres'], ['Diagnostic du réseau', 'Network diagnosis', 'internet panne wifi box dns', 'courbe'],
  ['Signal Wi-Fi en direct', 'Live Wi-Fi signal', 'canal bande norme bruit', 'wifi'], ['Mon adresse IP publique', 'My public IP address', 'pays operateur fournisseur', 'globe'], ['Égaliseur', 'Equalizer', 'graves aigus voix casque', 'trois'],
  ["Sons d'ambiance", 'Ambient sounds', 'pluie bruit blanc concentration', 'nuage'], ['Mode présentation', 'Presentation mode', 'diaporama masquer', 'bureau'], ['Loupe', 'Magnifier', 'agrandir curseur', 'loupe'],
  ["Mesurer à l'écran", 'Measure on the screen', 'pixels distance', 'regle'], ['Où est mon curseur\u00a0?', 'Where is my cursor?', 'retrouver souris', 'souris'], ['Mode examen', 'Exam mode', 'apps autorisees concentration', 'cadenas'],
  ['Tableau périodique', '', 'elements chimie masse molaire', 'atome'], ['Constantes physiques', '', 'planck avogadro', 'atome'], ['Diagramme de Bode', '', 'gain phase transfert', 'courbe'],
  ['Circuit de chauffage', '', 'debit diametre perte de charge', 'goutte'], ['Trouver un créneau libre…', 'Find a free slot…', 'disponibilites agenda', 'agenda'], ['Nouvelle note…', 'New note…', 'ecrire', 'note'],
  ['Chronomètre', 'Stopwatch', 'tours', 'minuteur'], ['Capturer une zone', 'Capture a zone', 'capture ecran annoter', 'capture'], ["Capturer tout l'écran", 'Capture the entire screen', 'capture', 'capture'],
  ['Capturer une longue page', 'Capture a long page', 'capture defilement', 'capture'], ['Filmer une zone', 'Film a zone', 'video enregistrer ecran', 'video'], ["Traduire un texte à l'écran", 'Translate text on the screen', 'ocr traduction', 'texte'],
  ["Règles d'automatisation", 'Automation rules', 'quand alors', 'eclair'], ['Centre de contrôle', 'Control Center', 'reglages rapides', 'trois'], ['Figer ou reprendre les animations', 'Freeze or resume the animations', 'mouvement gif arreter', 'pause', () => { regleAnim(!anime()); dis(t(anime() ? 'rech.anime' : 'rech.fige')); }],
  ['Éditeur de thème', 'Theme editor', 'couleur apparence dock creer apercu', 'pipette'], ['Enchaîner des actions', 'Chain actions', 'pipeline suite recherche resultat', 'branche'], ['Apps qui vident la batterie', 'Apps that drain the battery', 'energie consommation gourmande watts autonomie', 'eclair'],
  ['Tâches et projets', 'Tasks and projects', 'todo liste priorite', 'coche'], ['Diagramme de Gantt', 'Gantt chart', 'projet planning taches', 'barres'], ['Ma journée', 'My day', "agenda rappels rendus aujourd'hui", 'soleil'],
  ['Nouvelle tâche…', 'New task…', 'todo ajouter', 'coche'],
].map(([fr, en, mots, signe, faire]) => ({ fr, en, mots, signe, faire }));

const nomApp = a => a[lang()], nomCommande = c => c[lang()] || c.fr;                 // l'app en anglais garde aussi ces noms en français
const motsCommande = c => `${c.fr} ${lang() === 'fr' ? '' : c.en + ' '}${c.mots}`;

// MARK: État

let champ, liste, zone, fenetre, rangees = [], choix = 0, ans = 0, filtre = null, exemple = null, frappe = null, silence = 0, minuteurs = [], battement = 0, numero = 0, lecture = 0;
const n = (v, o) => ecris(v, { langue: lang(), ...o });
const quand = (d, o) => new Intl.DateTimeFormat(lang() === 'fr' ? 'fr-FR' : 'en-US', o).format(d);
const dureeDite = m => m < 60 ? `${m}\u00a0min` : `${Math.floor(m / 60)}\u00a0h` + (m % 60 ? (lang() === 'fr' ? `\u00a0${String(m % 60).padStart(2, '0')}` : `\u00a0${m % 60}\u00a0min`) : '');
const ouvre = (url, q) => window.open(adresse(url, q), '_blank', 'noopener');

/** Message bref au bas de la fenêtre, lu aussi par VoiceOver. */
function dis(s) {
  const m = $('#rech-message');
  m.textContent = s;
  m.classList.add('la');
  annonce(s);
  clearTimeout(silence);
  silence = setTimeout(() => m.classList.remove('la'), 2600 + 45 * s.length);
}
async function copie(texte, message) {
  let ok = true;
  try { await navigator.clipboard.writeText(texte); } catch { ok = false; }
  dis(ok ? message : t('rech.refus'));
}

// MARK: Réponses

/** Une réponse de calcul.js devient une ligne : dessin, nom, détail, et ce que fait Entrée. */
const lignes = {
  calcul: r => ({ signe: 'egal', nom: n(r.valeur), detail: t('rech.copier'), faire: () => { ans = r.valeur; const s = n(r.valeur, { groupes: false }); copie(s, t('rech.copieAns', { n: s })); } }),
  conversion: r => lignes.grandeur(r),
  grandeur: r => ({
    signe: 'regle', nom: `${n(r.valeur, { chiffres: r.chiffres })}\u00a0${r.unite}`.trim(), detail: r.dit ? t('rech.ecrire', { s: r.dit }) : r.brut && r.brut.unite !== r.unite ? `${n(r.brut.valeur)}\u00a0${r.brut.unite}` : r.texte,
    faire: () => { ans = r.valeur; const s = n(r.valeur, { groupes: false, chiffres: r.chiffres }) + (r.brut ? '\u00a0' + r.unite : ''); copie(s, t('rech.copie', { n: s })); },
  }),
  incompatible: r => ({ signe: 'regle', nom: t('rech.unites'), detail: t('rech.unitesDetail', { u: r.unite || '1' }) }),
  monnaie: r => ({ signe: 'euro', nom: t('rech.taux', { n: n(r.valeur), de: r.de, vers: r.vers }), detail: r.dit ? t('rech.ecrire', { s: r.dit }) : t('rech.tauxDetail'), note: t('rech.tauxDit'), faire: () => dis(t('rech.tauxDit')) }),
  minuteur: r => { const d = horloge(r.minutes * 60); return { signe: 'minuteur', nom: t(r.nom ? 'rech.minuteurNom' : 'rech.minuteur', { d, nom: r.nom }), detail: t('rech.demarrer'), faire: () => demarre({ nom: r.nom, minutes: r.minutes }) }; },
  site: r => ({ signe: 'lien', nom: t('rech.site', { site: r.site.cle === 'maps' ? nomApp(listeApps.find(a => a.fr === 'Plans')) : r.site.nom, q: r.texte }), detail: t('rech.navigateur'), faire: () => ouvre(r.site.url, r.texte) }),
  tache: r => ({
    signe: 'coche', nom: r.titre, tache: r, faire: () => dis(t('rech.tacheDit', { nom: r.titre })),
    detail: r.sansMot ? t('rech.tacheMot') : [t('rech.tache'), dureeDite(r.minutes || 60), r.echeance && t('rech.pour', { d: quand(r.echeance, { day: 'numeric', month: 'short', year: 'numeric' }) }), r.projet].filter(Boolean).join(', '),
  }),
};
const signes = { copier: 'copie', coller: 'copie', chercher: 'loupe', calculer: 'egal', epingler: 'note', compter: 'texte', traduire: 'texte' };
/** Suite d'actions : une ligne quand elle est complète, sinon une ligne par étape possible. */
function lignesSuite(r) {
  const noms = r.etapes.map(e => e.nom + (e.arg ? ' ' + e.arg : ''));
  if (r.propose) return r.propose.map(e => ({
    signe: signes[e.nom] ?? 'casse', nom: t('rech.v.' + e.nom), detail: [r.visible ?? r.depart, ...noms, e.nom].join(' > '), suite: r, faire: () => lance(suite([r.depart, ...noms, e.nom].join(' > '))),
  }));
  return [{
    signe: signes[r.etapes.at(-1).nom] ?? 'casse', nom: r.visible ?? [r.depart, ...noms].join(' > '), detail: r.visible === null ? t('rech.suiteLancer') : t('rech.suiteCopier', { l: noms.join(t('rech.puis')) }), suite: r, faire: () => lance(r),
  }];
}
/** Exécute la suite dans la page : texte, copie et recherche web. Le reste demande l'app. */
function lance(r) {
  let valeur = r.depart;
  for (const e of r.etapes) {
    if (e.vite) valeur = e.vite(valeur, e.arg);
    else if (e.nom === 'chercher') return ouvre(sites.find(s => s.cle === e.arg.toLowerCase())?.url ?? web, valeur);
    else if (e.nom !== 'copier') return dis(t('rech.suiteStop', { nom: e.nom }));
    if (valeur === null) return dis(t('rech.suiteStop', { nom: e.nom }));
  }
  copie(valeur, t('rech.copie', { n: valeur }));
}
const ligneApp = a => ({ dessin: a.dessin(), nom: nomApp(a), faire: () => dis(t('rech.appDit', { nom: nomApp(a) })) });
const ligneCommande = c => ({ signe: c.signe, langue: c[lang()] ? '' : 'fr', nom: nomCommande(c), detail: t('rech.commande'), faire: c.faire ?? (() => dis(t('rech.commandeDit', { nom: nomCommande(c) }))) });

function calcule() {
  const q = champ.value.replace(/\s+/g, ' ').trim();
  if (filtre) return [];
  if (!q) return listeApps.map(ligneApp);
  return [
    ...interprete(champ.value, { ans }).flatMap(r => r.genre === 'suite' ? lignesSuite(r) : lignes[r.genre]({ texte: q, ...r })),
    ...cherche(q, listeApps, nomApp).map(ligneApp), ...commandes(q, listeCommandes, motsCommande).map(ligneCommande),
    { signe: 'globe', nom: t('rech.web', { q }), faire: () => ouvre(web, q) },
  ];
}

// MARK: Affichage

function repond() {
  rangees = calcule();
  choix = 0;
  const vide = !champ.value.trim();
  liste.classList.toggle('grille', vide && !filtre);
  liste.innerHTML = rangees.map((r, i) => `<li role="option" id="rech-o${i}" data-i="${i}" aria-selected="${i === 0}">${r.dessin ? `<span class="dessin">${r.dessin}</span>` : `<span class="tuile dessin">${sym(r.signe)}</span>`}<span class="mots"><span class="nom"${r.langue ? ` lang="${r.langue}"` : ''}>${echappe(r.nom)}</span>${r.detail ? `<span class="detail">${echappe(r.detail)}</span>` : ''}</span></li>`).join('');
  liste.hidden = !rangees.length;
  champ.setAttribute('aria-expanded', rangees.length > 0);
  $('#rech-vider').hidden = !champ.value;
  $('#rech-filtres').hidden = vide && !filtre;
  zone.scrollTop = 0;
  montreTache(rangees.find(r => r.tache)?.tache);
  montreSuite(rangees.find(r => r.suite)?.suite);
  const dit = filtre ? `${t('rech.x.' + filtre)} ${t('rech.x.fin')}` : rangees.find(r => r.note)?.note;
  $('#rech-dit').hidden = !dit;
  $('#rech-dit').textContent = dit ?? '';
  selectionne(0);
}
function selectionne(i) {
  if (!rangees.length) { champ.removeAttribute('aria-activedescendant'); return; }
  liste.children[choix]?.setAttribute('aria-selected', 'false');
  choix = Math.min(Math.max(i, 0), rangees.length - 1);
  const l = liste.children[choix];
  l.setAttribute('aria-selected', 'true');
  champ.setAttribute('aria-activedescendant', l.id);
  const a = l.getBoundingClientRect(), z = zone.getBoundingClientRect();        // seule la liste défile, jamais la page
  if (a.top < z.top) zone.scrollTop -= z.top - a.top; else if (a.bottom > z.bottom) zone.scrollTop += a.bottom - z.bottom;
}
/** Les cinq cases restent en place et s'éclairent quand la phrase arrive à elles. */
function montreTache(r) {
  const bloc = $('#rech-tache');
  bloc.hidden = !r;
  if (!r) return;
  const dits = {
    titre: [r.titre, r.titre, 'rech.absent'], projet: [r.projet, r.lu.projet, 'rech.absent'], priorite: [r.niveau && t('rech.niveau' + r.niveau), r.lu.priorite, 'rech.niveau0'], duree: [r.minutes && dureeDite(r.minutes), r.lu.duree, 'rech.duree'],
    echeance: [r.echeance && quand(r.echeance, r.journee ? { dateStyle: 'full' } : { dateStyle: 'full', timeStyle: 'short' }), r.lu.echeance, 'rech.absente'],
  };
  for (const c of $$('[data-cle]', bloc)) {
    const [valeur, lu, defaut] = dits[c.dataset.cle], [dd, source] = $$('dd', c);
    c.classList.toggle('lue', !!valeur);
    dd.textContent = valeur || t(defaut);
    source.textContent = valeur && lu !== valeur ? lu : '';
  }
}
function montreSuite(r) {
  const bloc = $('#rech-suite'), va = e => e.nom === 'copier' ? t('rech.auPresse') : e.nom === 'chercher' ? t('rech.auWeb') : e.vite && e.valeur !== null ? e.valeur : t('rech.auMac');
  bloc.hidden = !r;
  bloc.innerHTML = r ? [[t('rech.depart'), r.depart], ...r.etapes.map(e => [e.nom, va(e)])].map(([a, b]) => `<li class="tuile"><span class="mono lu">${echappe(a)}</span> <span>${echappe(b)}</span></li>`).join('') : '';
}
/** Première réponse lue une fois la frappe posée. */
function annonceBientot() {
  clearTimeout(lecture);
  lecture = setTimeout(() => { const r = rangees[0]; if (r) annonce([r.nom, r.detail, rangees.length > 1 ? t('rech.plusieurs', { n: rangees.length }) : t('rech.un')].filter(Boolean).join('. ')); else annonce($('#rech-dit').textContent); }, 600);
}

// MARK: Saisie

function pose(texte) { arrete(); champ.value = texte; repond(); }
function arrete() { clearTimeout(frappe?.id); frappe = null; }
/** Tape un exemple lettre à lettre, comme on le ferait. `parle` : le visiteur l'a demandé. */
function tape(texte, parle = true) {
  arrete();
  filtreSur(null);
  let i = anime() ? 0 : texte.length - 1;
  frappe = { texte, id: 0 };
  const lettre = () => {
    champ.value = texte.slice(0, ++i);
    repond();
    if (i < texte.length) { frappe.id = setTimeout(lettre, 25); return; }
    frappe = null;
    if (parle) annonceBientot();
  };
  lettre();
}
/** Texte à taper : la page met des espaces insécables, le clavier non. */
const texteDe = b => b.textContent.replace(/\u00a0/g, ' ');
function essaie(bouton) {
  for (const b of $$('#rech-exemples .puce')) if (b === bouton) b.setAttribute('aria-current', 'true'); else b.removeAttribute('aria-current');
  exemple = bouton;
}
function filtreSur(nom) {
  filtre = nom;
  for (const b of $$('#rech-filtres [data-filtre]')) b.setAttribute('aria-pressed', b.dataset.filtre === nom);
}
/** Amène la fenêtre à l'écran si elle n'y est pas entière. */
function montre() {
  const r = fenetre.getBoundingClientRect();
  if (r.top < 70 || r.bottom > innerHeight) fenetre.scrollIntoView({ block: r.height > innerHeight ? 'start' : 'center', behavior: anime() ? 'smooth' : 'auto' });
}
function valide() {
  if (frappe) pose(frappe.texte);
  rangees[choix]?.faire?.();
}
function touche(e) {
  if (e.isComposing) return;
  const grille = liste.classList.contains('grille'), pas = { ArrowDown: grille ? 4 : 1, ArrowUp: grille ? -4 : -1, ...(grille && { ArrowRight: 1, ArrowLeft: -1 }) }[e.key];
  if (pas && !e.altKey && !e.metaKey && !e.ctrlKey && !e.shiftKey) { e.preventDefault(); if (frappe) pose(frappe.texte); selectionne(choix + pas); }
  else if (e.key === 'Enter') { e.preventDefault(); valide(); }
  else if (e.key === 'Escape' && (champ.value || filtre)) { e.preventDefault(); efface(); }
}
function efface() { essaie(null); filtreSur(null); pose(''); }

// MARK: Minuteurs

const nomMinuteur = m => m.etat ? m.etat.travail ? t('rech.travail', { n: m.etat.tour }) : t(m.minutes === 15 ? 'rech.longue' : 'rech.pause') : m.nom || t('rech.sansNom');
function demarre(m) {
  if (minuteurs.length >= 3) return dis(t('rech.trop'));
  const l = { ...m, id: ++numero, total: m.minutes * 60e3, fin: Date.now() + m.minutes * 60e3 };
  minuteurs.push(l);
  dessine();
  dis(t('rech.lance', { nom: nomMinuteur(l), d: horloge(m.minutes * 60) }));
}
function lancePomodoro() {
  minuteurs = minuteurs.filter(m => !m.etat);                                    // un seul Pomodoro à la fois
  const etat = pomodoro();
  demarre({ etat, minutes: etat.minutes });
}
/** Refait les lignes quand un minuteur arrive ou part ; entre deux, seul le temps change. */
function dessine() {
  const bloc = $('#rech-minuteurs');
  bloc.hidden = !minuteurs.length;
  bloc.innerHTML = minuteurs.map(m => `<div class="tuile" data-id="${m.id}"><i class="reste"></i><span class="nom">${echappe(nomMinuteur(m))}</span><span class="mono temps" role="timer" aria-live="off"></span><button class="bouton petit" type="button" aria-label="${echappe(t('rech.arreterNom', { nom: nomMinuteur(m) }))}">${t('rech.arreter')}</button></div>`).join('');
  clearInterval(battement);
  if (minuteurs.length) { battement = setInterval(bat, 500); bat(); }
}
function bat() {
  const finis = minuteurs.filter(m => m.fin <= Date.now());
  if (finis.length) {
    minuteurs = minuteurs.filter(m => !finis.includes(m));
    for (const m of finis) if (m.etat) { const etat = pomodoro(m.etat); demarre({ etat, minutes: etat.minutes }); }
    dessine();
    return dis(finis.map(m => t('rech.fini', { nom: nomMinuteur(m) })).join('. '));
  }
  for (const m of minuteurs) {
    const l = $(`#rech-minuteurs [data-id="${m.id}"]`), reste = m.fin - Date.now();
    $('.temps', l).textContent = horloge(Math.ceil(reste / 1000));
    $('.reste', l).style.transform = `scaleX(${reste / m.total})`;
  }
}
function stoppe(id) {
  const m = minuteurs.find(x => x.id === id);
  if (!m) return;
  minuteurs = minuteurs.filter(x => x !== m);
  dessine();
  ($('#rech-minuteurs button') ?? fenetre).focus({ preventScroll: true });       // le bouton touché vient de disparaître
  dis(t('rech.arrete', { nom: nomMinuteur(m) }));
}

// MARK: Départ

export function init() {
  champ = $('#rech-champ'); liste = $('#rech-liste'); zone = $('#rech-zone'); fenetre = $('#rech-fenetre');
  if (!champ) return;
  const fine = matchMedia('(hover: hover) and (pointer: fine)');                 // au doigt, donner le focus ouvrirait le clavier
  repond();

  champ.addEventListener('input', () => { arrete(); essaie(null); repond(); annonceBientot(); });
  champ.addEventListener('keydown', touche);
  $('#rech-exemples').addEventListener('click', e => {
    const b = e.target.closest('.puce');
    if (!b) return;
    essaie(b);
    if (fine.matches) champ.focus({ preventScroll: true });
    tape(texteDe(b));
    montre();
  });
  $('#rech-filtres').addEventListener('click', e => {
    const b = e.target.closest('[data-filtre]');
    if (!b) return;
    if (frappe) pose(frappe.texte);
    filtreSur(filtre === b.dataset.filtre ? null : b.dataset.filtre);
    repond();
    annonceBientot();
  });
  liste.addEventListener('mousedown', e => e.preventDefault());                  // le champ garde le focus
  liste.addEventListener('click', e => { const l = e.target.closest('[role=option]'); if (l) { if (frappe) pose(frappe.texte); else selectionne(Number(l.dataset.i)); valide(); } });
  $('#rech-vider').addEventListener('click', () => { efface(); champ.focus({ preventScroll: true }); });
  $('#rech-minuteurs').addEventListener('click', e => { if (e.target.closest('button')) stoppe(Number(e.target.closest('[data-id]').dataset.id)); });
  $('.pied', fenetre).addEventListener('click', e => { const b = e.target.closest('[data-pied]'); if (b) dis(t('rech.b.' + b.dataset.pied)); });

  // Le vrai raccourci de l'app marche aussi dans la page.
  document.addEventListener('keydown', e => {
    if (e.code !== 'Space' || !e.shiftKey || !e.altKey || e.ctrlKey || e.metaKey) return;
    e.preventDefault();
    montre();
    champ.focus({ preventScroll: true });
    champ.select();
  });
  document.addEventListener('bulle:langue', () => { if (exemple) pose(texteDe(exemple)); else repond(); dessine(); });
  document.addEventListener('bulle:anim', () => { if (frappe) pose(frappe.texte); });

  // Premier passage à l'écran : le premier exemple se tape tout seul, sauf si le visiteur a déjà commencé.
  const fin = enVue(fenetre, () => {
    fin();
    if (champ.value || filtre || document.activeElement === champ) return;
    const b = $('#rech-exemples .puce');
    essaie(b);
    tape(texteDe(b), false);
  }, null, '-25% 0px');
}
