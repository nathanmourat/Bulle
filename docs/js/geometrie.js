// Géométrie du dock, traduite mot à mot de Sources/Dock.swift (DockLayout et LiquidBar).
// Rien ici ne touche à la page : tout se calcule et se teste à part, comme dans l'app.

const borne = (v, a, b) => Math.min(Math.max(v, a), b);

export class DockLayout {
  static padH = 14;
  static padV = 9;
  static bottom = 8;

  /**
   * @param units largeur relative de chaque case (1 pour une icône, 0,3 pour un séparateur)
   * @param p     { mouse, amp, status, length, size, magnify, gap, reach, room }
   */
  constructor(units, p) {
    this.units = units;
    this.status = p.status;
    this.reach = p.reach ?? 2.6;
    this.gap = borne(p.gap, 0, 24);
    this.boost = borne(p.magnify, 0, 1);
    this.mouse = p.mouse;
    this.amp = p.amp;
    // La loupe élargit la barre d'environ 1,6 icône de chaque côté : on garde cette place jusqu'aux bords.
    const place = p.length - 2 * DockLayout.padH - this.status - 24 - units.length * this.gap;
    const somme = units.reduce((a, b) => a + b, 0);
    this.icon = Math.min(borne(p.size, 30, 72), Math.max(22, place / (somme + (p.room ?? 3.2) * this.boost)));
    this.starts = [DockLayout.padH];
    for (const u of units) this.starts.push(this.starts.at(-1) + u * this.icon + this.gap);
  }

  get count() { return this.units.length; }
  get height() { return this.icon + 2 * DockLayout.padV; }
  get baseLength() { return this.starts[this.count] + this.status + DockLayout.padH; }

  /** Agrandissement de la case i : un cosinus carré autour du curseur. */
  scale(i) {
    if (this.units[i] < 1 || this.amp <= 0) return 1;
    const d = Math.abs(this.mouse - this.middle(i)) / (this.icon + this.gap);
    if (d >= this.reach) return 1;
    const c = Math.cos(d / this.reach * Math.PI / 2);
    return 1 + this.boost * this.amp * c * c;
  }

  /** Centre de la case i au repos. */
  middle(i) { return (this.starts[i] + this.starts[i + 1]) / 2; }
  size(i) { return this.units[i] * this.icon * this.scale(i); }
  width(i) { return this.size(i) + this.gap; }
  get length() { return this.units.reduce((s, _, i) => s + this.width(i), 2 * DockLayout.padH + this.status); }

  /** Décalage pour que l'icône survolée reste exactement sous le curseur. */
  get offset() {
    let x = DockLayout.padH, base = DockLayout.padH;
    for (let i = 0; i < this.count; i++) {
      const cell = this.starts[i + 1] - this.starts[i];
      if (this.mouse < base + cell) {
        x += Math.max(0, this.mouse - base) / cell * this.width(i);
        base = Math.max(this.mouse, base);
        break;
      }
      x += this.width(i);
      base += cell;
    }
    const shift = this.mouse < DockLayout.padH ? 0 : base - x;
    return shift + (this.length - this.baseLength) / 2;
  }

  /** Hauteur dont l'icône survolée dépasse de la barre. */
  get overflow() { return Math.max(0, this.icon * this.boost - DockLayout.padV); }

  index(x) {
    if (x < this.starts[0] || x >= this.starts[this.count]) return -1;
    return this.starts.findLastIndex(s => s <= x);
  }

  /** Centre de l'icône i, loupe comprise, depuis le début de la barre. */
  center(i) {
    let x = DockLayout.padH;
    for (let k = 0; k < i; k++) x += this.width(k);
    return x + this.width(i) / 2;
  }
}

const n = v => Math.round(v * 100) / 100;

/**
 * Barre arrondie dont l'arête supérieure se soulève autour de x (LiquidBar).
 * `tete` est la place gardée au-dessus de la barre. Rend le tracé SVG.
 */
export function liquidBar(largeur, hauteur, x, bump, corner = 28, tete = 40, demi = 140) {
  const minY = tete, maxY = tete + hauteur;
  const radius = Math.min(hauteur / 2, corner);
  const lo = radius, hi = largeur - radius;
  const cx = borne(x, lo, hi);
  // Près d'un bout, il n'y a plus la place de redescendre : c'est le coin lui-même qui monte avec la bosse.
  const rise = d => bump > .5 && d < demi ? bump * (1 + Math.cos(d / demi * Math.PI)) / 2 : 0;
  const yl = minY - rise(cx - lo), yr = minY - rise(hi - cx);
  const left = Math.max(lo, cx - demi), right = Math.min(hi, cx + demi);
  let d = `M${n(lo)} ${n(yl)}`;
  if (bump > .5) {
    const top = minY - bump;
    d += `L${n(left)} ${n(yl)}`
      + `C${n(left + (cx - left) * .45)} ${n(yl)} ${n(cx - (cx - left) * .5)} ${n(top)} ${n(cx)} ${n(top)}`
      + `C${n(cx + (right - cx) * .5)} ${n(top)} ${n(right - (right - cx) * .45)} ${n(yr)} ${n(right)} ${n(yr)}`;
  }
  const a = (px, py) => `A${n(radius)} ${n(radius)} 0 0 1 ${n(px)} ${n(py)}`;
  return d + `L${n(hi)} ${n(yr)}` + a(largeur, yr + radius) + `L${n(largeur)} ${n(maxY - radius)}` + a(hi, maxY)
    + `L${n(lo)} ${n(maxY)}` + a(0, maxY - radius) + `L0 ${n(yl + radius)}` + a(lo, yl) + 'Z';
}

/** Ressort sans rebond de SwiftUI (.spring(duration:bounce:)), avancé de dt secondes. */
export class Ressort {
  constructor(v = 0) { this.v = v; this.cible = v; this.vitesse = 0; }
  vers(cible) { this.cible = cible; }
  pose(v) { this.v = this.cible = v; this.vitesse = 0; }
  avance(dt, duree, amorti = 1) {
    const w = 2 * Math.PI / duree, pas = Math.min(.004, dt);
    for (let r = dt; r > 0; r -= pas) {
      const h = Math.min(pas, r);
      this.vitesse += (w * w * (this.cible - this.v) - 2 * amorti * w * this.vitesse) * h;
      this.v += this.vitesse * h;
    }
    return this.v;
  }
  calme(seuil = .001) { return Math.abs(this.cible - this.v) < seuil && Math.abs(this.vitesse) < seuil * 12; }
}
