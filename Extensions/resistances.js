// « 470 » ou « 4,7k » → couleurs des anneaux d'une résistance à 4 anneaux (±5 %).
bulle.commande({ nom: "Anneaux d'une résistance", mots: "couleurs ohm electronique", symbole: "bolt" }, function (texte) {
  const noms = ["noir", "marron", "rouge", "orange", "jaune", "vert", "bleu", "violet", "gris", "blanc"];
  const m = texte.trim().replace(",", ".").match(/^([\d.]+)\s*([kKM]?)/);
  if (!m) return [{ titre: "Écris une valeur, par exemple 4,7k" }];
  const ohms = parseFloat(m[1]) * ({ k: 1e3, K: 1e3, M: 1e6 }[m[2]] || 1);
  if (!(ohms >= 10)) return [{ titre: "Valeur trop petite : 10 ohms au moins" }];
  let e = Math.floor(Math.log10(ohms)) - 1, v = Math.round(ohms / Math.pow(10, e));
  if (v === 100) { v = 10; e += 1; }
  if (e > 9) return [{ titre: "Valeur trop grande" }];
  const c = [noms[Math.floor(v / 10)], noms[v % 10], noms[e], "or"].join(", ");
  return [{ titre: c, detail: v * Math.pow(10, e) + " ohms, ±5 %", copier: c }];
});
