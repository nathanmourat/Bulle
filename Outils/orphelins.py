#!/usr/bin/env python3
"""Fonctions écrites mais jamais appelées, et réglages que rien ne lit. Sort en erreur s'il y en a."""
import re, glob, sys
F = {f: open(f).read() for f in sorted(glob.glob("Sources/*.swift")) if not re.search("Tests|Album|Bench", f)}
code, mal = "\n".join(F.values()), []
SYSTEME = {"dismantleNSView", "tools", "fit", "escape"}     # appelées par macOS, depuis un autre fichier ou par les tests
LUS_PAR_MORCEAUX = ("folder.", "msg.off.")       # clé composée dans le code : "folder." + nom
for f, v in F.items():
    types = [(m.start(), m[1]) for m in re.finditer(r"(?m)^(?:private |final |fileprivate )*(?:enum|struct|class|extension) (\w+)", v)]
    for m in re.finditer(r"static (?:private )?(?:func|var|let) (\w+)", v):
        n, t = m[1], [x[1] for x in types if x[0] < m.start()]
        if not t or n in SYSTEME: continue
        if not (re.search(r"\b" + t[-1] + r"(?:\.shared)?\." + n + r"\b", code) or re.search(r"\bSelf\." + n + r"\b", v)
                or len(re.findall(r"(?<![\w.])" + n + r"\b", v)) > 1 or re.search(r"(?<![\w)\]])\." + n + r"\b", code)):
            mal.append(f"jamais appelé : {t[-1]}.{n} ({f})")
for i in sorted(set(re.findall(r'\b(?:tog|num|pick|field|rows|hue)\("([a-zA-Z]+\.[a-zA-Z.]+)"', code))):
    if code.count(f'"{i}"') < 2 and not i.startswith(LUS_PAR_MORCEAUX): mal.append(f"réglage sans effet : {i}")
print("\n".join(mal)); sys.exit(bool(mal))
