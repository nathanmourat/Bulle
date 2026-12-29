#!/usr/bin/env python3
"""Tient à jour les valeurs de secours du site (docs/js/versions.js), affichées quand GitHub ne répond pas.
  Outils/secours.py            compare avec la dernière version publiée ; sort en erreur si le site est en retard
  Outils/secours.py --ecrire   réécrit la partie Mac : version, date, adresses, tailles, empreintes et notes
"""
import datetime, json, re, subprocess, sys

FICHIER = "docs/js/versions.js"
MOIS = "janvier février mars avril mai juin juillet août septembre octobre novembre décembre".split()


def depot():
    return subprocess.run(["plutil", "-extract", "BulleRepo", "raw", "Info.plist"], capture_output=True, text=True, check=True).stdout.strip()


def derniere():
    r = subprocess.run(["gh", "api", f"repos/{depot()}/releases?per_page=30"], capture_output=True, text=True)
    if r.returncode:
        sys.exit("GitHub n'a pas répondu : " + r.stderr.strip())
    return choisit(json.loads(r.stdout))


def choisit(liste):
    """La version Mac définitive la plus récente, avec ses deux fichiers et leurs empreintes."""
    for r in sorted(liste, key=lambda r: r.get("published_at") or "", reverse=True):
        v = re.fullmatch(r"v(\d+(?:\.\d+)*)", r["tag_name"])
        if not v or r["draft"] or r["prerelease"]:
            continue
        f = {}
        for genre in ("dmg", "zip"):
            a = next((a for a in r["assets"] if a["name"] == f"Bulle-{v[1]}.{genre}"), None)
            if not a or not re.fullmatch(r"sha256:[0-9a-f]{64}", a.get("digest") or ""):
                break
            f[genre] = (a["name"], a["size"], a["digest"][7:], a["browser_download_url"])
        else:
            return v[1], r["published_at"], r["html_url"], f, r["body"] or ""
    sys.exit("Aucune version complète trouvée sur GitHub")


def bloc(version, date, page, fichiers, notes):
    def fichier(genre):
        nom, taille, sha, url = fichiers[genre]
        return f"    {genre}: {{ nom: '{nom}', taille: {taille}, sha: '{sha}',\n      url: '{url}' }},\n"
    # Texte placé entre accents graves : ce qui aurait un sens pour JavaScript est neutralisé.
    sur = notes.replace("\r\n", "\n").strip().replace("\\", "\\\\").replace("`", "\\`").replace("${", "\\${")
    return f"  mac: {{\n    version: '{version}', date: '{date}', page: '{page}',\n{fichier('dmg')}{fichier('zip')}    notes: `{sur}`,\n  }},\n"


def main():
    s = open(FICHIER, encoding="utf8").read()
    m = re.search(r"(?s)  mac: \{\n    version: '([\d.]+)'.*?\n  \},\n(?=  pc: \{)", s)
    if not m:
        sys.exit(f"Partie Mac introuvable dans {FICHIER}")
    d = derniere()
    neuf = bloc(*d)
    if m[0] == neuf:
        print(f"Site à jour : version {d[0]}")
        return
    if "--ecrire" not in sys.argv:
        sys.exit(f"Le site est en retard : il garde la {m[1]}, GitHub a la {d[0]}. Lance Outils/secours.py --ecrire")
    j = datetime.date.today()
    s = s[: m.start()] + neuf + s[m.end():]
    s = re.sub(r"Valeurs lues sur GitHub le [^,]+,", f"Valeurs lues sur GitHub le {j.day} {MOIS[j.month - 1]} {j.year},", s, count=1)
    open(FICHIER, "w", encoding="utf8").write(s)
    print(f"Site mis à jour : version {d[0]}")


if __name__ == "__main__":
    main()
