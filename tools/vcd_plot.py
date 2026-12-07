#!/usr/bin/env python3
"""
vcd_plot.py: figuras de formas de onda a partir del VCD de perip_i2s_TB.

    python3 tools/vcd_plot.py cores/i2s/rtl/perip_i2s_TB.vcd cores/i2s/rtl/figuras

Genera tres PNG con senales reales de la simulacion (no se dibuja nada a mano):
  trama_i2s.png      una trama completa (A2: muestra 0xFF -> +127 en L y R)
  bit_i2s.png        detalle de dos bits: cnt_div, BCLK y SD (DIV = 18)
  parada_en0.png     A6: EN = 0 a mitad de trama; la trama termina y todo queda en 0
Se pueden revisar las mismas senales en GTKWave con perip_i2s_sim.gtkw.
"""
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ESTADOS = {1: "IDLE", 2: "LOAD", 4: "LOW", 8: "HIGH", 16: "SHIFT"}


# ------------------------------------------------------------------ lector de VCD
def leer_vcd(ruta, nombres):
    """Devuelve {nombre: [(t, valor_int_o_None)]} para las senales pedidas (nombre jerarquico)."""
    ids, alcance, cambios = {}, [], {n: [] for n in nombres}
    t = 0
    with open(ruta) as f:
        for linea in f:
            p = linea.split()
            if not p:
                continue
            if p[0] == "$scope":
                alcance.append(p[2])
            elif p[0] == "$upscope":
                alcance.pop()
            elif p[0] == "$var":
                nombre = p[4] + (p[5] if len(p) > 6 and p[5].startswith("[") else "")
                ref = ".".join(alcance + [nombre])
                if ref in cambios:
                    ids.setdefault(p[3], []).append(ref)
            elif p[0] == "$enddefinitions":
                break
        for linea in f:
            if not linea.strip():
                continue
            c = linea[0]
            if c == "#":
                t = int(linea[1:])
            elif c in "01xzXZ":
                for ref in ids.get(linea[1:].strip(), []):
                    cambios[ref].append((t, int(c) if c in "01" else None))
            elif c in "bB":
                val, cod = linea[1:].split()
                for ref in ids.get(cod, []):
                    cambios[ref].append((t, int(val, 2) if set(val) <= {"0", "1"} else None))
    return cambios


def valor_en(cambios, t):
    v = None
    for tt, vv in cambios:
        if tt > t:
            break
        v = vv
    return v


def tramo(cambios, t0, t1):
    """Cambios dentro de [t0, t1], con el valor inicial en t0."""
    out = [(t0, valor_en(cambios, t0))]
    out += [(t, v) for t, v in cambios if t0 < t <= t1]
    return out


# ------------------------------------------------------------------ dibujo
def figura(filas, t0, t1, titulo, ruta, notas=(), escala=1e-6, unidad="µs"):
    n = len(filas)
    fig, ax = plt.subplots(figsize=(15, 0.62 * n + 1.6))
    y = 0
    etiquetas = []
    for nombre, cambios, tipo, fmt in filas:
        pts = tramo(cambios, t0, t1) + [(t1, None)]
        base = -y * 1.3
        if tipo == "bit":
            xs, ys = [], []
            for (ta, va), (tb, _) in zip(pts[:-1], pts[1:]):
                yy = base + (0.8 if va == 1 else 0.0)
                xs += [ta * escala, tb * escala]
                ys += [yy, yy]
            ax.plot(xs, ys, color="#1b5e9b", lw=1.4, drawstyle="default")
        else:
            for (ta, va), (tb, _) in zip(pts[:-1], pts[1:]):
                xa, xb = ta * escala, tb * escala
                ax.fill([xa, xa + 0.004 * (t1 - t0) * escala, xb - 0.004 * (t1 - t0) * escala, xb,
                         xb - 0.004 * (t1 - t0) * escala, xa + 0.004 * (t1 - t0) * escala],
                        [base + 0.4, base + 0.8, base + 0.8, base + 0.4, base, base],
                        facecolor="#eef3f8", edgecolor="#1b5e9b", lw=1.0)
                if (xb - xa) > 0.012 * (t1 - t0) * escala and va is not None:
                    ax.text((xa + xb) / 2, base + 0.4, fmt(va), ha="center", va="center",
                            fontsize=8, family="DejaVu Sans Mono", color="#1b1b1b")
        etiquetas.append((base + 0.4, nombre))
        y += 1
    for x, texto in notas:
        ax.axvline(x * escala, color="#c0392b", lw=0.8, ls="--")
        derecha = (x - t0) > 0.8 * (t1 - t0)
        ax.text(x * escala + (-1 if derecha else 1) * 0.003 * (t1 - t0) * escala, 0.95, texto,
                color="#c0392b", fontsize=8.5, ha="right" if derecha else "left", va="bottom",
                family="DejaVu Sans")
    ax.set_yticks([e[0] for e in etiquetas])
    ax.set_yticklabels([e[1] for e in etiquetas], family="DejaVu Sans Mono", fontsize=9)
    ax.set_xlim(t0 * escala, t1 * escala)
    ax.set_ylim(-1.3 * n + 0.2, 1.4)
    ax.set_xlabel(f"tiempo [{unidad}]")
    ax.set_title(titulo, loc="left", fontsize=11, family="DejaVu Sans")
    ax.grid(axis="x", color="#dddddd", lw=0.6)
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    fig.tight_layout()
    fig.savefig(ruta, dpi=130)
    plt.close(fig)
    print("  " + ruta)


def main():
    vcd, salida = sys.argv[1], sys.argv[2]
    os.makedirs(salida, exist_ok=True)
    T = "perip_i2s_TB"
    nombres = [f"{T}.{s}" for s in ("clk", "i2s_bclk", "i2s_lrclk", "i2s_sd", "cs", "wr", "rd",
                                    "addr[3:0]", "d_in[31:0]", "rx.nframes[31:0]", "rx.left[15:0]")]
    nombres += [f"{T}.dut.{s}" for s in ("slot[4:0]", "load", "shift", "run", "en", "empty",
                                         "level[10:0]", "bclk", "q31")]
    nombres += [f"{T}.dut.u_ctrl.state[4:0]", f"{T}.dut.u_div.cnt_div[15:0]"]
    s = leer_vcd(vcd, nombres)
    g = lambda n: s[f"{T}.{n}"]
    hexf = lambda w: (lambda v: f"{v:0{w}X}")
    dec = lambda v: str(v)
    est = lambda v: ESTADOS.get(v, "?")

    # Trama con 0xFF (+127): el receptor entrega L = 0x7F00
    t_fin = next(t for t, v in g("rx.left[15:0]") if v == 0x7F00)
    caidas = [t for t, v in g("i2s_lrclk") if v == 0 and t <= t_fin]
    t_ini = caidas[-2]                             # inicio de la trama (LRCLK baja)
    bit = 18 * 40000                               # 1 BCLK = DIV ciclos de 40 ns (en ps)
    t0, t1 = t_ini - 2 * bit, t_ini + 33 * bit
    figura([
        ("i2s_bclk", g("i2s_bclk"), "bit", None),
        ("i2s_lrclk", g("i2s_lrclk"), "bit", None),
        ("i2s_sd", g("i2s_sd"), "bit", None),
        ("slot", g("dut.slot[4:0]"), "bus", dec),
        ("load (pop)", g("dut.load"), "bit", None),
        ("level", g("dut.level[10:0]"), "bus", dec),
    ], t0, t1,
        "A2 · una trama I2S con la muestra 0xFF: SD = 0111 1111 0000 0000 en L y en R (+127); "
        "LRCLK cambia 1 BCLK antes de cada MSB",
        os.path.join(salida, "trama_i2s.png"),
        notas=[(t_ini, "LRCLK = 0: canal L"), (t_ini + 16 * bit, "LRCLK = 1: canal R"),
               (t_ini + 32 * bit, "fin de trama: 32 BCLK = 576 ciclos")])

    # Detalle de dos bits: BCLK baja floor(DIV/2) y sube DIV - floor(DIV/2) ciclos
    t0, t1 = t_ini + 1 * bit - 3 * 40000, t_ini + 3 * bit + 3 * 40000
    figura([
        ("clk", g("clk"), "bit", None),
        ("cnt_div", g("dut.u_div.cnt_div[15:0]"), "bus", dec),
        ("state", g("dut.u_ctrl.state[4:0]"), "bus", est),
        ("bclk (FSM)", g("dut.bclk"), "bit", None),
        ("i2s_bclk", g("i2s_bclk"), "bit", None),
        ("q[31]", g("dut.q31"), "bit", None),
        ("i2s_sd", g("i2s_sd"), "bit", None),
    ], t0, t1,
        "Dos bits con DIV = 18: BCLK en 0 durante 9 ciclos y en 1 durante 9; las salidas pasan por un "
        "flip-flop (1 ciclo); SD cambia 1 ciclo despues de la bajada de BCLK",
        os.path.join(salida, "bit_i2s.png"), escala=1e-3, unidad="ns")

    # A6: EN = 0 a mitad de trama
    escrituras = [t for t, v in g("wr") if v == 1]
    t_en0 = None
    for t in escrituras:
        if valor_en(g("addr[3:0]"), t) == 0 and valor_en(g("d_in[31:0]"), t) == 0 and valor_en(g("cs"), t) == 1 \
                and valor_en(g("dut.run"), t) == 1:
            t_en0 = t
    t0, t1 = t_en0 - 20 * bit, t_en0 + 26 * bit
    figura([
        ("cs & wr", g("wr"), "bit", None),
        ("addr", g("addr[3:0]"), "bus", hexf(1)),
        ("en", g("dut.en"), "bit", None),
        ("run", g("dut.run"), "bit", None),
        ("slot", g("dut.slot[4:0]"), "bus", dec),
        ("i2s_bclk", g("i2s_bclk"), "bit", None),
        ("i2s_lrclk", g("i2s_lrclk"), "bit", None),
        ("i2s_sd", g("i2s_sd"), "bit", None),
    ], t0, t1,
        f"A6 · CONTROL = 0 (EN = 0) en el slot {valor_en(g('dut.slot[4:0]'), t_en0)}: la FSM termina la "
        "trama (slot 31), pasa a IDLE (run = 0) y BCLK, LRCLK y SD quedan en 0",
        os.path.join(salida, "parada_en0.png"),
        notas=[(t_en0, "EN = 0")])


if __name__ == "__main__":
    main()
