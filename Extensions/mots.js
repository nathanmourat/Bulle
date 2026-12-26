// Compte les mots et estime le temps de lecture.
bulle.commande({ nom: "Compter les mots", mots: "texte longueur lecture", symbole: "textformat.123" }, function (texte) {
  const n = texte.split(/\s+/).filter(Boolean).length;
  return [
    { titre: n + " mots", detail: texte.length + " caractères", copier: String(n) },
    { titre: "Lecture : " + Math.max(1, Math.round(n / 230)) + " min", detail: "à 230 mots par minute" }
  ];
});
