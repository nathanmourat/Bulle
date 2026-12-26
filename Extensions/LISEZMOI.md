# Écrire une extension pour Bulle

Une extension est un seul fichier JavaScript. Elle ajoute des commandes à la recherche de Bulle.

```js
bulle.commande(
  { nom: "Compter les mots", mots: "texte longueur", symbole: "textformat.123" },
  function (texte) {
    const n = texte.split(/\s+/).filter(Boolean).length;
    return [{ titre: n + " mots", detail: texte.length + " caractères", copier: String(n) }];
  }
);
```

- `nom` : ce qui s'affiche dans la recherche. `mots` : d'autres mots pour la trouver. `symbole` : un nom de SF Symbols.
- La fonction reçoit le texte tapé et renvoie une liste de lignes : `titre`, et si besoin `detail`, `copier` (bouton Copier) ou `ouvrir` (adresse http ou https, ouverte seulement si l'utilisateur clique).

## Limites voulues

L'extension tourne dans un programme séparé, enfermé par macOS : pas de réseau, pas d'écriture, pas d'accès aux fichiers de l'utilisateur, pas de presse-papiers. Elle ne voit que le texte qu'on lui donne et doit répondre en moins de 5 secondes. Ces limites sont essayées par les tests de Bulle.

## Installer

Réglages de Bulle > Mesures et essais > Ajouter une extension. Des exemples sont à côté de ce fichier.
