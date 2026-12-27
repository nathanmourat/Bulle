// Les 10 thèmes de Partage/themes.json, avec les mêmes valeurs. Ce qui manque prend la valeur d'origine de Bulle.
export const origine = { taille: 50, loupe: .62, verre: .2, ecart: 8, arrondi: 28, ombre: 0, mode: 0 };

// page : couleurs du site quand on choisit « Thème du dock ».
export const themes = [
  { nom: 'Minuit', en: 'Midnight', arrondi: 28, mode: 0, ombre: .4, verre: .55, options: { 'look.rim': true }, page: ['#a9b8ff', '#5b6ee0', '#1b2350'] },
  { nom: 'Givre', en: 'Frost', arrondi: 24, mode: 1, verre: .35, options: { 'look.dots': 1, 'look.glass': 1 }, page: ['#1b6590', '#7cc4e8', '#b9d8ee'] },
  { nom: 'Lagon', en: 'Lagoon', arrondi: 32, mode: 0, verre: .15, options: { 'look.dotColor': '2ED3A2', 'look.dotTint': true, 'look.gradient': true, 'look.gradientA': '1FA2C8', 'look.gradientB': '2ED3A2' }, page: ['#2ed3a2', '#1fa2c8', '#0b3a4d'] },
  { nom: 'Coucher de soleil', en: 'Sunset', arrondi: 30, mode: 0, verre: .12, options: { 'look.gradient': true, 'look.gradientA': 'FF7A45', 'look.gradientB': 'C53E8C', 'look.rimColor': 'FFB37A', 'look.rimTint': true }, page: ['#ffb37a', '#ff7a45', '#7a1f5c'] },
  { nom: 'Néon', en: 'Neon', arrondi: 20, mode: 0, verre: .6, options: { 'look.bar': 5, 'look.dotColor': 'FF4FD8', 'look.dotTint': true, 'look.dots': 2, 'look.rimColor': '35F0FF', 'look.rimTint': true }, page: ['#35f0ff', '#ff4fd8', '#12204a'] },
  { nom: 'Papier', en: 'Paper', arrondi: 12, loupe: .3, mode: 1, options: { 'look.bar': 7, 'look.dots': 1, 'look.rim': false }, page: ['#8a4b24', '#e6cfa6', '#d8c7a4'] },
  { nom: 'Rétro', en: 'Retro', arrondi: 0, ecart: 4, loupe: 0, mode: 0, options: { 'look.bar': 6, 'look.dots': 1, 'look.iconShape': 2, 'look.labelFont': 3 }, page: ['#e8e8e8', '#7d7d7d', '#2b2b2b'] },
  { nom: 'Forêt', en: 'Forest', arrondi: 26, couleur: '1F4D36', mode: 2, verre: .6, options: { 'look.dotColor': '9BD17A', 'look.dotTint': true }, page: ['#9bd17a', '#3f8f5f', '#123524'] },
  { nom: 'Encre', en: 'Ink', arrondi: 18, loupe: .4, mode: 0, verre: .7, options: { 'look.closed': 60, 'look.dots': 1, 'look.gray': true }, page: ['#d9d9de', '#77777f', '#1e1e22'] },
  { nom: 'Minimal', en: 'Minimal', ecart: 6, loupe: .5, mode: 0, taille: 44, options: { 'look.bar': 4, 'look.dots': 0 }, page: ['#f2efe9', '#9c948a', '#2a2724'] },
];

/** Thème complet : valeurs d'origine, puis celles du thème. */
export const complet = t => ({ ...origine, ...t, options: t?.options ?? {} });
