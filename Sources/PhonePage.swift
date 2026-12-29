import Foundation

/// La page montrée au téléphone. Tout est là : aucune police, image ou programme venu d'ailleurs.
enum PhonePage {
    private static var words: [String: String] {
        [
            "titre": tr("Pont avec le Mac"), "attente": tr("En attente du Mac"), "accepte": tr("Sur le Mac, clique sur « Accepter » si Bulle affiche ce code."),
            "refus": tr("Le Mac a refusé cet appareil."), "coupe": tr("Le pont est coupé"), "rouvre": tr("Rouvre-le sur le Mac, puis scanne le nouveau code."),
            "recevoir": tr("Recevoir du Mac"), "vide": tr("Rien pour l'instant. Glisse un fichier dans la fenêtre du Mac."),
            "garder": tr("Appui long sur l'image pour la garder dans tes photos."), "telecharger": tr("Télécharger"), "copier": tr("Copier"),
            "copie": tr("Copié"), "envoyer": tr("Envoyer au Mac"), "photo": tr("Prendre une photo"), "fichiers": tr("Choisir des fichiers"),
            "texte": tr("Texte à mettre dans le presse-papiers du Mac"), "envoitexte": tr("Envoyer le texte"), "envoye": tr("Envoyé"),
            "echec": tr("Pas envoyé"), "pascopie": tr("Pas copié : sélectionne le texte à la main"), "gros": tr("Fichier trop gros"), "place": tr("Le Mac n'a plus assez de place"), "tele": tr("Télécommande"),
            "avant": tr("Précédente"), "apres": tr("Suivante"), "lecture": tr("Lecture"), "moins": tr("Moins fort"), "plus": tr("Plus fort"),
            "depart": tr("Départ"), "pause": tr("Pause"), "zero": tr("Remettre à zéro"),
            "palier": tr("Prochain palier : {1}"), "fini": tr("Dernier palier passé"),
        ]
    }
    /// `once` : numéro à usage unique, seul autorisé à porter le style et le programme de la page.
    static func html(_ once: String) -> String {
        let words = words, json = (try? JSONSerialization.data(withJSONObject: words, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        let body = body.replacingOccurrences(of: "{{langue}}", with: PhoneHTTP.escape(Bundle.main.preferredLocalizations.first ?? "fr"))
        var out = body.replacingOccurrences(of: "{{style}}", with: style).replacingOccurrences(of: "{{programme}}", with: script)
        out = out.replacingOccurrences(of: "{{once}}", with: once)
        // Les mots passent par des données, jamais par du programme ; « < » y est écrit autrement pour ne pas fermer le bloc.
        out = out.replacingOccurrences(of: "{{mots}}", with: json.replacingOccurrences(of: "<", with: "\\u003c"))
        for (k, v) in words { out = out.replacingOccurrences(of: "{{\(k)}}", with: PhoneHTTP.escape(v)) }
        return out
    }

    private static let body = #"""
        <!DOCTYPE html>
        <html lang="{{langue}}"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <meta name="color-scheme" content="dark"><meta name="robots" content="noindex">
        <title>Bulle</title>
        <style nonce="{{once}}">
        {{style}}
        </style></head><body>
        <main>
        <h1>{{titre}}</h1>
        <section id="ecran" role="status"><p id="gros">{{attente}}</p><p id="code" hidden></p><p id="petit" class="doux"></p></section>
        <div id="tout" class="pile" hidden>
          <section id="tele" hidden><h2>{{tele}}</h2><div class="pile">
            <div><p id="temps" role="timer">00:00</p><p id="palier" class="doux centre"></p></div>
            <div class="deux">
              <button id="marche" data-t="depart">{{depart}}</button>
              <button data-t="zero">{{zero}}</button>
            </div>
            <div class="deux">
              <button class="geant" data-t="precedente"><span aria-hidden="true">‹</span>{{avant}}</button>
              <button class="geant fort" data-t="suivante"><span aria-hidden="true">›</span>{{apres}}</button>
            </div>
            <div class="trois">
              <button data-t="moins">{{moins}}</button>
              <button data-t="lecture">{{lecture}}</button>
              <button data-t="plus">{{plus}}</button>
            </div>
          </div></section>
          <section><h2>{{recevoir}}</h2><p id="vide" class="doux">{{vide}}</p><div id="liste" class="pile"></div></section>
          <section><h2>{{envoyer}}</h2><div class="pile">
            <label class="bouton fort">{{photo}}<input class="cache" id="photo" type="file" accept="image/*" capture="environment"></label>
            <label class="bouton">{{fichiers}}<input class="cache" id="fichiers" type="file" multiple></label>
            <div id="envois" class="pile" aria-live="polite"></div>
            <textarea id="texte" maxlength="60000" placeholder="{{texte}}" aria-label="{{texte}}"></textarea>
            <button id="envoitexte">{{envoitexte}}</button>
          </div></section>
        </div></main>
        <script type="application/json" id="mots" nonce="{{once}}">{{mots}}</script>
        <script nonce="{{once}}">
        {{programme}}
        </script></body></html>
        """#

    /// Verre sombre, comme Bulle.
    private static let style = #"""
        * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
        html { background: #10141d; }
        body {
          margin: 0; min-height: 100vh; color: #fff; touch-action: manipulation;
          font: 17px/1.4 -apple-system, system-ui, "Segoe UI", Roboto, sans-serif;
          background: radial-gradient(90% 60% at 15% 0, #33507a 0, transparent 70%),
            radial-gradient(90% 60% at 100% 30%, #5a3d6b 0, transparent 70%), #10141d;
          background-attachment: fixed;
          padding: max(18px, env(safe-area-inset-top)) max(14px, env(safe-area-inset-right))
            max(28px, env(safe-area-inset-bottom)) max(14px, env(safe-area-inset-left));
        }
        [hidden] { display: none !important; }
        main { max-width: 560px; margin: 0 auto; display: grid; gap: 14px; }
        h1 { font-size: 22px; margin: 2px 4px; font-weight: 700; }
        h2 { font-size: 15px; margin: 0 0 10px; font-weight: 600; opacity: .8; }
        p { margin: 0; }
        section {
          background: rgba(255,255,255,.1); border: 1px solid rgba(255,255,255,.24); border-radius: 24px; padding: 16px;
          -webkit-backdrop-filter: blur(24px); backdrop-filter: blur(24px); box-shadow: inset 0 1px 0 rgba(255,255,255,.25);
        }
        .centre { text-align: center; }
        .doux { opacity: .72; font-size: 15px; }
        button, .bouton {
          font-family: inherit; font-size: 17px; font-weight: 600; line-height: 1.2; color: #fff;
          background: rgba(255,255,255,.16); border: 1px solid rgba(255,255,255,.26); border-radius: 16px;
          min-height: 54px; padding: 12px 14px; width: 100%; display: flex; align-items: center; justify-content: center;
          text-align: center; text-decoration: none; cursor: pointer; touch-action: manipulation;
          -webkit-user-select: none; user-select: none;
        }
        button:active, .bouton:active { transform: scale(.97); background: rgba(255,255,255,.3); }
        button:focus-visible, .bouton:focus-within, textarea:focus-visible { outline: 3px solid #7db4ff; outline-offset: 2px; }
        .fort { background: #2f6fe4; border-color: #6ea0ff; }
        .fort:active { background: #4b86f5; }
        .pile { display: grid; gap: 10px; }
        .deux { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
        .trois { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 10px; }
        .trois button { padding: 12px 3px; font-size: 16px; }
        .carte { background: rgba(0,0,0,.24); border-radius: 16px; padding: 12px; display: grid; gap: 10px; }
        .nom { overflow-wrap: anywhere; font-weight: 600; }
        .carte img { width: 100%; max-height: 60vh; object-fit: contain; border-radius: 10px; background: #0006; }
        .carte pre {
          margin: 0; white-space: pre-wrap; overflow-wrap: anywhere; font-family: inherit; font-size: 16px; line-height: 1.4;
          max-height: 40vh; overflow: auto;
        }
        textarea {
          width: 100%; min-height: 84px; border-radius: 16px; border: 1px solid rgba(255,255,255,.26); background: rgba(0,0,0,.28);
          color: #fff; font-family: inherit; font-size: 17px; line-height: 1.4; padding: 12px; resize: vertical;
        }
        textarea::placeholder { color: #ffffff99; }
        .barre { height: 6px; border-radius: 3px; background: #fff3; overflow: hidden; }
        .barre i { display: block; height: 100%; width: 0; background: #7db4ff; }
        #envois:empty { display: none; }
        .cache { position: absolute; width: 1px; height: 1px; opacity: 0; pointer-events: none; }
        #temps { font-size: 64px; font-weight: 700; line-height: 1; font-variant-numeric: tabular-nums; text-align: center; margin: 4px 0; }
        .geant { min-height: 150px; font-size: 20px; padding: 12px 4px; flex-direction: column; gap: 8px; }
        .geant span { font-size: 44px; line-height: 1; }
        #ecran { min-height: 60vh; display: grid; place-content: center; text-align: center; gap: 10px; padding: 20px; }
        #ecran p:first-child { font-size: 22px; font-weight: 700; }
        #code { font-size: 64px; font-weight: 700; line-height: 1.1; letter-spacing: .12em; font-variant-numeric: tabular-nums; }
        body.signal { animation: signal .4s 4 alternate; }
        @keyframes signal { to { background-color: #ffb02e; background-image: none; } }
        @media (prefers-reduced-motion: reduce) {
          button:active, .bouton:active { transform: none; }
          body.signal { animation: none; background: #b36b00; }
        }
        """#

    private static let script = #"""
        "use strict";
        const $ = i => document.getElementById(i), M = JSON.parse($("mots").textContent);
        const R = location.pathname.replace(/\/+$/, "") + "/";
        let etat = null, vu = "", rate = 0, base = 0, passes = null, file = [], occupe = false, minuterie = 0;

        function el(n, c, t) {
          const e = document.createElement(n);
          if (c) e.className = c;
          if (t !== undefined) e.textContent = t;
          return e;
        }
        function ecran(g, p, c) {
          $("code").hidden = !c;
          $("code").textContent = c || "";
          $("tout").hidden = true;
          $("ecran").hidden = false;
          $("gros").textContent = g;
          $("petit").textContent = p;
        }

        // Le Mac n'appelle pas le téléphone : la page demande l'état, et seulement quand on la regarde.
        async function lire() {
          clearTimeout(minuterie);
          try {
            const r = await fetch(R + "etat", { cache: "no-store" });
            if (r.status === 403 && revenir()) return;
            if (!r.ok) throw 0;
            etat = await r.json();
            rate = 0;
            montrer();
          } catch (e) { if (++rate > 1) ecran(M.coupe, M.rouvre); }
          clearTimeout(minuterie);
          if (!document.hidden) minuterie = setTimeout(lire, etat && etat.ok && !rate ? 2000 : 1000);
        }
        // Le téléphone a changé d'adresse sur le réseau : le Mac ne le reconnaît plus, il faut redemander l'accord. Une fois, pas en boucle.
        function revenir() {
          try {
            const t = Number(sessionStorage.getItem("retour") || 0);
            if (Date.now() - t < 20000) return false;
            sessionStorage.setItem("retour", Date.now());
          } catch (e) { return false; }
          location.reload();
          return true;
        }
        function montrer() {
          if (!etat.ok) {
            if (etat.non) ecran(M.refus, ""); else ecran(M.attente, M.accepte, etat.code);
            return;
          }
          $("ecran").hidden = true;
          $("tout").hidden = false;
          const c = JSON.stringify(etat.files);
          if (c !== vu) { vu = c; liste(); }
          $("tele").hidden = !etat.remote;
          base = performance.now() - etat.chrono.t * 1000;
          const m = $("marche");
          m.dataset.t = etat.chrono.on ? "pause" : "depart";
          m.textContent = etat.chrono.on ? M.pause : M.depart;
          temps();
        }

        // Tout ce qui vient du Mac est posé comme du texte, jamais comme du HTML.
        function liste() {
          const l = $("liste");
          l.replaceChildren();
          $("vide").hidden = etat.files.length > 0;
          for (const f of etat.files) {
            const c = el("div", "carte");
            if (f.t !== undefined) {
              const b = el("button", "", M.copier);
              const p = el("pre", "", f.t);
              b.onclick = () => copier(f.t, b, p);
              c.append(p, b);
            } else {
              if (f.i) {
                const i = el("img");
                i.src = R + "v/" + f.id;
                i.alt = f.n;
                c.append(i);
              }
              const a = el("a", "bouton", M.telecharger + " (" + f.s + ")");
              a.href = R + "f/" + f.id;
              a.setAttribute("download", f.n);
              c.append(el("p", "nom", f.n), a);
              if (f.i) c.append(el("p", "doux", M.garder));
            }
            l.append(c);
          }
        }
        // Sans HTTPS, la façon moderne de copier est fermée : on passe par un champ choisi en entier.
        async function copier(t, b, p) {
          let ok = false;
          try { if (navigator.clipboard) { await navigator.clipboard.writeText(t); ok = true; } } catch (e) {}
          if (!ok) {
            const z = el("textarea", "cache");
            z.value = t;
            z.readOnly = true;
            document.body.append(z);
            z.select();
            z.setSelectionRange(0, t.length);
            try { ok = document.execCommand("copy"); } catch (e) {}
            z.remove();
          }
          b.textContent = ok ? M.copie : M.pascopie;
          // Le navigateur refuse : le texte est choisi en entier, il reste à toucher « Copier » dans son menu.
          if (!ok) getSelection().selectAllChildren(p);
          setTimeout(() => b.textContent = M.copier, ok ? 1500 : 5000);
        }

        // Un fichier après l'autre, avec son avancement.
        function ajouter(l) {
          for (const f of l) {
            const c = el("div", "carte"), b = el("div", "barre"), i = el("i"), e = el("p", "doux", "0 %");
            b.append(i);
            c.append(el("p", "nom", f.name), b, e);
            $("envois").prepend(c);
            file.push({ f, i, e });
          }
          suivant();
        }
        function suivant() {
          if (occupe || !file.length) return;
          const x = file.shift();
          if (etat && x.f.size > etat.max) { x.e.textContent = M.gros; return suivant(); }
          occupe = true;
          const q = new XMLHttpRequest();
          q.open("POST", R + "envoi");
          q.setRequestHeader("X-Nom", encodeURIComponent(x.f.name).slice(0, 1500));
          q.upload.onprogress = v => {
            if (!v.lengthComputable) return;
            const p = Math.round(100 * v.loaded / v.total);
            x.i.style.width = p + "%";
            x.e.textContent = p + " %";
          };
          q.onloadend = () => {
            occupe = false;
            x.e.textContent = { 204: M.envoye, 413: M.gros, 507: M.place }[q.status] || M.echec;
            if (q.status === 204) x.i.style.width = "100%";
            suivant();
          };
          q.send(x.f);
        }
        for (const n of ["photo", "fichiers"]) $(n).onchange = v => { ajouter([...v.target.files]); v.target.value = ""; };
        $("envoitexte").onclick = async () => {
          const t = $("texte").value, b = $("envoitexte");
          if (!t.trim()) return;
          let ok = false;
          try { ok = (await fetch(R + "texte", { method: "POST", body: t })).ok; } catch (e) {}
          b.textContent = ok ? M.envoye : M.echec;
          if (ok) $("texte").value = "";
          setTimeout(() => b.textContent = M.envoitexte, 1500);
        };

        // Télécommande et chronomètre.
        for (const b of document.querySelectorAll("[data-t]")) b.onclick = async () => {
          const t = b.dataset.t;
          try { await fetch(R + "touche", { method: "POST", body: t }); } catch (e) {}
          if (["depart", "pause", "zero"].includes(t)) lire();
        };
        const deux = n => String(n).padStart(2, "0");
        function ecrire(s) {
          s = Math.max(0, Math.floor(s));
          const h = Math.floor(s / 3600);
          return (h ? h + ":" : "") + deux(Math.floor(s / 60) % 60) + ":" + deux(s % 60);
        }
        function temps() {
          if (!etat || !etat.ok || !etat.remote) return;
          const c = etat.chrono, s = c.on ? (performance.now() - base) / 1000 : c.t;
          const n = c.marks.filter(m => m <= s).length, p = c.marks.find(m => m > s);
          $("temps").textContent = ecrire(s);
          $("palier").textContent = c.marks.length ? (p ? M.palier.replace("{1}", ecrire(p)) : M.fini) : "";
          if (passes !== null && n > passes && c.on) signal();
          passes = n;
        }
        function signal() {
          if (navigator.vibrate) navigator.vibrate([180, 90, 180]);
          const b = document.body;
          b.classList.remove("signal");
          void b.offsetWidth;
          b.classList.add("signal");
          setTimeout(() => b.classList.remove("signal"), 1700);
        }
        setInterval(() => { if (!document.hidden && etat && etat.ok && etat.chrono.on) temps(); }, 250);
        document.addEventListener("visibilitychange", () => { if (!document.hidden) lire(); });
        lire();
        """#
}
