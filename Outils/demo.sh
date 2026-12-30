#!/bin/zsh
# La démo de recherche du site répond-elle comme Bulle ? Compare des grandeurs avec unités, après ./build.sh vite. Rien n'est envoyé.
cd "${0:A:h}/.."
cat > "${TMPDIR:-/tmp}/bulle-demo.mjs" <<'J'
import { execFileSync } from 'node:child_process';
const { interprete, ecris } = await import(process.argv[2]);
const l = ['450 W * 6 h', '450 W * 30 min', '1200 W * 2 h', '60 W * 10 min', '3 W * 1 min', '2 MW * 3 h', '1,5 GW * 24 h', '9 kW * 45 min', '100 Wh * 3', '400 Wh * 5', '5 kWh * 2', '5 kWh + 300 Wh', '3 MWh / 2', '2 kW * 8 h/j * 30 j',
  '450 W * 6 h en MJ', '450 W * 6 h en kWh', '450 W * 3600 s', '1 kW * 2 j', '500 J * 3', '2 MJ + 1 kWh', '230 VA * 2 h', '10 kvar * 1 h', '230 V * 16 A', '230 V * 16 A en kW', '230 V * 16 A * 2 h', '12 V * 100 Ah', '-450 W * 6 h', '0 W * 3 h',
  '5 kW / 2', '1000 Wh * 1', '999 Wh * 1', '1 Wh * 1', '0,5 Wh * 1', '2 kWh / 4 h', '100 W * 1 h + 2 kWh', '100 W * 1 h + 360 kJ', '1 kWc * 5 h', '3 ch * 2 h', '20 kg * 4186 J/kg/K * 30 K', '50 km / 2 h', '10 N * 5 m', '1 bar * 1 m3', '20 kWh / 100 km * 50 km', '15 kWh/j * 30 j',
  '1 h * 2 W', '(300 W + 150 W) * 6 h', '450 W * (2 h + 4 h)', '0,45 kW * 6 h', '450W*6h', '1 TW * 1 h', '5 mW * 24 h', '100 W * 1 an', '3 kWh * 0,2', '2 h * 3', '4 kWh en Wh', '1 tep * 2', '7 kW * 90 min'];
const app = execFileSync('build/Bulle.app/Contents/MacOS/Bulle', ['--reponses'], { input: l.join('\n') + '\n', encoding: 'utf8', stdio: ['pipe', 'pipe', 'ignore'] }).trimEnd().split('\n').map(x => x.split('\t'));
const net = s => s.replace(/[\u00a0\u202f]/g, ' ').trim(); let ko = 0;
l.forEach((q, i) => {
  const r = interprete(q).find(x => ['grandeur', 'conversion', 'incompatible'].includes(x.genre)), n = (v, c) => ecris(v, { chiffres: c ?? 10 }), site = !r ? '' : r.genre === 'incompatible' ? 'Unités incompatibles' : net(`${n(r.valeur, r.chiffres)} ${r.unite ?? ''}`), vrai = net(app[i][1] ?? ''), sous = r?.brut && r.brut.unite !== r.unite ? net(`${n(r.brut.valeur)} ${r.brut.unite}`) : null;
  if (sous !== null && site === vrai && sous !== net(app[i][2] ?? '')) { ko++; console.log(`ÉCHEC  ${q}, détail : site « ${sous} », Bulle « ${net(app[i][2] ?? '')} »`); }
  else if (site !== vrai) { ko++; console.log(`ÉCHEC  ${q} : site « ${site} », Bulle « ${vrai} »`); } else if (process.argv.includes('--detail')) console.log(`${q} = ${site}`);
});
console.log(`démo du site : ${l.length - ko}/${l.length} réponses identiques à Bulle`); process.exit(ko ? 1 : 0);
J
node "${TMPDIR:-/tmp}/bulle-demo.mjs" "$PWD/${1:-docs/js/calcul.js}" ${@:2}
