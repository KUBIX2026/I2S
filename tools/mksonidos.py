#!/usr/bin/env python3
"""mksonidos.py: carpeta de WAV -> sonidos para hal_sonido.c (KUBIX, Equipo I)

    python3 tools/mksonidos.py [--div 49] [--fclk 25000000] -o sonidos.c ENTRADAS...
    python3 tools/mksonidos.py -o build/sonidos.c ~/software_juegos/snake/assets
    python3 tools/mksonidos.py -o /tmp/s.c --escuchar /tmp/oir I2S_Sonidos_8bits/Colision_Derrota
    python3 tools/mksonidos.py --flash -o musica.bin ~/musica        (a Fs/2: 7 971.9 Hz)

Dos salidas:
  sonidos.c (por defecto)  tabla en C que queda en la RAM del firmware.
  --flash                  imagen binaria "KSND" para grabar en la flash desde
                           0x100000 (formato en cores/i2s/firmware/hal_sonido.h):
                           tabla de nombres + muestras u8. Por defecto a Fs/2
                           (--paso 2): hal_sonido la interpola x2 al tocarla.

ENTRADAS son archivos .wav o carpetas (se toman todos sus .wav, en orden
alfabetico). Para cada WAV:

  1. Lo lee (PCM de 8, 16, 24 o 32 bits, mono o estereo, cualquier frecuencia)
     y lo pasa a mono promediando los canales, en [-1, 1).
  2. Lo remuestrea a la frecuencia real del I2S

         Fs = fclk / (32 * DIV)        DIV = 49 -> 15 943.88 Hz

     El MAX98357A solo acepta LRCLK de 8, 16, 32, 44.1, 48, 88.2 y 96 kHz
     (rangos de la tabla de caracteristicas electricas; 11.025, 12, 22.05 y
     24 kHz no estan soportados). 15 943.88 Hz cae en el rango de 16 kHz.
  3. Lo cuantiza a u8: u = round(128 * x) + 128, recortado a [0, 255]
     (128 = silencio). SNR de un seno a escala completa: 6.02*8 + 1.76 = 49.9 dB.
  4. Escribe un archivo C con un arreglo por sonido y la tabla
     {nombre, muestras, n} que initSound() recorre buscando el nombre del
     archivo sin carpeta ni extension ("../assets/snake_comer.wav" -> "snake_comer").

Remuestreo (interpolacion de banda limitada, J. O. Smith, "Digital Audio
Resampling", CCRMA). La salida m esta en el instante t = m / Fs, que en
muestras de entrada es c = m * Fe / Fs. Con el corte fc = 0.9 * min(Fe, Fs) / 2
y rho = 2 fc / Fe:

    y[m] = rho * sum_n x[n] * sinc(rho (c - n)) * w(rho (c - n) / Z)

w es la ventana de Kaiser (beta = 6, unos 63 dB de rechazo, por debajo del
piso de 8 bits) sobre Z = 12 cruces por cero a cada lado. sinc(u) = sin(pi u)/(pi u).
La suma de los coeficientes es ~1, asi que la ganancia en DC es 1. El nucleo
se tabula con 256 puntos por cruce y se interpola linealmente.

Sin dependencias: solo Python 3 (mismo criterio que TOOLS/generar_sonidos.py
de software_juegos). Si numpy esta instalado, lo usa para los archivos largos
(canciones), que en Python puro tardarian minutos.
"""
import argparse
import math
import os
import re
import struct
import sys
import wave

try:
    import numpy as np
except ImportError:
    np = None

LARGO_NP = 500_000   # con numpy, los archivos de mas muestras que esto van por el camino rapido

KSND_CAB, KSND_ENTRADA, KSND_NOMBRE, KSND_MAX = 16, 48, 36, 64

Z = 12            # cruces por cero a cada lado del nucleo
L = 256           # puntos de la tabla por cruce
BETA = 6.0        # Kaiser
ROLLOFF = 0.90    # fc = ROLLOFF * Nyquist menor


def bessel_i0(x):
    s, t, k = 1.0, 1.0, 1
    while t > 1e-12 * s:
        t *= (x / (2 * k)) ** 2
        s += t
        k += 1
    return s


def tabla_nucleo():
    i0b = bessel_i0(BETA)
    tab = []
    for j in range(Z * L + 2):
        u = j / L
        if u >= Z:
            tab.append(0.0)
            continue
        sinc = 1.0 if j == 0 else math.sin(math.pi * u) / (math.pi * u)
        w = bessel_i0(BETA * math.sqrt(1.0 - (u / Z) ** 2)) / i0b
        tab.append(sinc * w)
    return tab


def leer_wav(ruta):
    """Devuelve (muestras mono en [-1, 1), frecuencia)."""
    try:
        with wave.open(ruta, "rb") as w:
            ch, ancho, fe, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
            datos = w.readframes(n)
    except (wave.Error, EOFError) as e:
        sys.exit(f"mksonidos: {ruta}: no es un WAV PCM legible ({e})")
    n = len(datos) // (ch * ancho)
    if np is not None and ancho == 2 and n > LARGO_NP:
        v = np.frombuffer(datos[:n * ch * 2], dtype="<i2").astype(np.float64) / 32768.0
        return v.reshape(n, ch).mean(axis=1), fe
    if ancho == 1:
        vals = [(b - 128) / 128.0 for b in datos]
    elif ancho == 2:
        vals = [v / 32768.0 for (v,) in struct.iter_unpack("<h", datos[:n * ch * 2])]
    elif ancho == 3:
        vals = []
        for i in range(0, n * ch * 3, 3):
            v = datos[i] | (datos[i + 1] << 8) | (datos[i + 2] << 16)
            vals.append((v - (1 << 24) if v & 0x800000 else v) / 8388608.0)
    elif ancho == 4:
        vals = [v / 2147483648.0 for (v,) in struct.iter_unpack("<i", datos[:n * ch * 4])]
    else:
        sys.exit(f"mksonidos: {ruta}: {8 * ancho} bits por muestra no soportado")
    if ch > 1:
        vals = [sum(vals[i:i + ch]) / ch for i in range(0, n * ch, ch)]
    return vals, fe


def remuestrear_np(x, fe, fs, tab):
    """La misma suma que remuestrear(), vectorizada con numpy (canciones)."""
    x = np.asarray(x, dtype=np.float64)
    tabn = np.asarray(tab)
    rho = ROLLOFF * min(fe, fs) / fe
    m_total = int(math.ceil(len(x) * fs / fe))
    c = np.arange(m_total) * (fe / fs)
    n0 = np.floor(c).astype(np.int64)
    k_max = int(math.ceil(Z / rho)) + 1
    y = np.zeros(m_total)
    for k in range(-k_max, k_max + 1):
        n = n0 + k
        p = np.abs(c - n) * (rho * L)
        ok = (n >= 0) & (n < len(x)) & (p < Z * L)
        j = np.minimum(np.floor(p).astype(np.int64), Z * L)
        w = tabn[j] + (p - j) * (tabn[j + 1] - tabn[j])
        y += np.where(ok, x[np.clip(n, 0, len(x) - 1)] * w, 0.0)
    return rho * y


def remuestrear(x, fe, fs, tab):
    if np is not None and len(x) > LARGO_NP:
        return remuestrear_np(x, fe, fs, tab)
    x = list(x)
    if not x:
        return []
    rho = ROLLOFF * min(fe, fs) / fe          # = 2 fc / Fe
    paso = fe / fs                            # avance en muestras de entrada
    mitad = Z / rho                           # medio ancho del nucleo [muestras de entrada]
    n_x = len(x)
    m_total = int(math.ceil(n_x * fs / fe))
    y = [0.0] * m_total
    escala = rho * L
    for m in range(m_total):
        c = m * paso
        n0 = max(0, int(math.ceil(c - mitad)))
        n1 = min(n_x - 1, int(math.floor(c + mitad)))
        acc = 0.0
        for n in range(n0, n1 + 1):
            p = abs(c - n) * escala
            j = int(p)
            if j >= Z * L:
                continue
            f = p - j
            acc += x[n] * (tab[j] + f * (tab[j + 1] - tab[j]))
        y[m] = rho * acc
    return y


def cuantizar_u8(y, ganancia):
    if np is not None and isinstance(y, np.ndarray):
        q = np.floor(y * ganancia * 128.0 + 0.5)
        return (np.clip(q, -128, 127) + 128).astype(np.uint8).tobytes()
    out = bytearray(len(y))
    for i, v in enumerate(y):
        q = int(math.floor(v * ganancia * 128.0 + 0.5))
        out[i] = min(255, max(0, q + 128))
    return bytes(out)


def ident_c(nombre):
    s = re.sub(r"[^0-9A-Za-z_]", "_", nombre)
    return "s_" + s


def juntar_entradas(entradas):
    archivos = []
    for e in entradas:
        e = os.path.expanduser(e)
        if os.path.isdir(e):
            archivos += sorted(os.path.join(e, f) for f in os.listdir(e) if f.lower().endswith(".wav"))
        elif os.path.isfile(e):
            archivos.append(e)
        else:
            sys.exit(f"mksonidos: {e}: no existe")
    if not archivos:
        sys.exit("mksonidos: no hay archivos .wav en las entradas")
    vistos = {}
    for a in archivos:
        nombre = os.path.splitext(os.path.basename(a))[0]
        if nombre in vistos:
            sys.exit(f"mksonidos: dos archivos con el mismo nombre '{nombre}': {vistos[nombre]} y {a}")
        vistos[nombre] = a
    return archivos


def escribir_c(ruta, div, fclk, fs, sonidos):
    lineas = [
        "/* Generado por tools/mksonidos.py: no editar a mano (se regenera con make).",
        f" * Fs = {fclk} / (32 * {div}) = {fs:.2f} Hz, u8 mono (128 = silencio).",
        " * Fuentes:",
    ]
    for s in sonidos:
        lineas.append(f" *   {s['ruta']}  ({s['fe']} Hz, {s['dur']:.3f} s)")
    lineas += [
        " */",
        '#include "hal_sonido.h"',
        "",
        f"#if DIV_SONIDO != {div}",
        f'#error "sonidos.c se genero para DIV = {div}: regenerelo con el DIV_SONIDO del programa"',
        "#endif",
        "",
    ]
    for s in sonidos:
        datos = s["u8"]
        lineas.append(f"static const uint8_t {s['id']}[{len(datos)}] = {{")
        for i in range(0, len(datos), 16):
            lineas.append("    " + ", ".join(f"0x{b:02x}" for b in datos[i:i + 16]) + ",")
        lineas.append("};")
        lineas.append("")
    lineas.append("const SonidoDato sonidos_tabla[] = {")
    for s in sonidos:
        lineas.append(f'    {{ "{s["nombre"]}", {s["id"]}, {len(s["u8"])}u }},')
    lineas.append("};")
    lineas.append(f"const int sonidos_cantidad = {len(sonidos)};")
    lineas.append("")
    with open(ruta, "w") as f:
        f.write("\n".join(lineas))


def escribir_ksnd(ruta, div, sonidos, tam, ruta_hex=None):
    """Imagen KSND: cabecera, tabla de nombres y muestras (ver hal_sonido.h)."""
    if len(sonidos) > KSND_MAX:
        sys.exit(f"mksonidos: {len(sonidos)} sonidos; la flash admite hasta {KSND_MAX}")
    off = KSND_CAB + KSND_ENTRADA * len(sonidos)
    tabla, datos = b"", bytearray()
    for s in sonidos:
        nb = s["nombre"].encode("utf-8")
        if len(nb) >= KSND_NOMBRE:
            sys.exit(f"mksonidos: el nombre '{s['nombre']}' tiene {len(nb)} bytes; maximo {KSND_NOMBRE - 1}")
        tabla += struct.pack("<36sIIB3x", nb, off + len(datos), len(s["u8"]), s["paso"])
        datos += s["u8"]
    img = struct.pack("<4sIII", b"KSND", 1, len(sonidos), div) + tabla + bytes(datos)
    if len(img) > tam:
        sys.exit(f"mksonidos: la imagen ocupa {len(img)} bytes y la region de la flash tiene {tam}: "
                 f"sobran {len(img) - tam} (quite o recorte canciones)")
    with open(ruta, "wb") as f:
        f.write(img)
    if ruta_hex:
        with open(ruta_hex, "w") as f:
            f.write("\n".join(f"{b:02x}" for b in img) + "\n")
    return len(img)


def main():
    ap = argparse.ArgumentParser(description="carpeta de WAV -> sonidos.c (u8 a Fs = fclk/(32*DIV))")
    ap.add_argument("entradas", nargs="+", help="archivos .wav o carpetas con .wav")
    ap.add_argument("-o", "--salida", required=True, help="archivo a escribir (.c, o .bin con --flash)")
    ap.add_argument("--flash", action="store_true", help="imagen KSND para la flash en vez de sonidos.c")
    ap.add_argument("--paso", type=int, choices=(1, 2),
                    help="1 = a Fs, 2 = a Fs/2 (por defecto 2 con --flash y 1 sin el)")
    ap.add_argument("--tam", type=lambda v: int(v, 0), default=0x300000,
                    help="tamano de la region de la flash (por defecto 0x300000 = 3 MiB)")
    ap.add_argument("--hex", help="con --flash: copia en hex, un byte por linea (simulacion)")
    ap.add_argument("--div", type=int, default=49, help="DIV del I2S (49 -> 15 943.88 Hz)")
    ap.add_argument("--fclk", type=int, default=25_000_000, help="reloj de la FPGA [Hz]")
    ap.add_argument("--ganancia", type=float, default=1.0, help="factor de volumen antes de cuantizar")
    ap.add_argument("--escuchar", metavar="CARPETA",
                    help="ademas escribe cada sonido convertido como WAV de 8 bits para oirlo en el PC")
    a = ap.parse_args()

    if a.div < 4:
        sys.exit("mksonidos: DIV debe ser >= 4 (DIV_MIN de perip_i2s)")
    paso = a.paso if a.paso else (2 if a.flash else 1)
    if paso != 1 and not a.flash:
        sys.exit("mksonidos: --paso 2 solo con --flash (sonidos.c va siempre a Fs)")
    fs = a.fclk / (32.0 * a.div)
    fs_dato = fs / paso                       # frecuencia a la que se guardan las muestras
    archivos = juntar_entradas(a.entradas)
    tab = tabla_nucleo()

    sonidos = []
    for ruta in archivos:
        x, fe = leer_wav(ruta)
        y = remuestrear(x, fe, fs_dato, tab)
        u8 = cuantizar_u8(y, a.ganancia)
        recortes = u8.count(0) + u8.count(255)
        nombre = os.path.splitext(os.path.basename(ruta))[0]
        sonidos.append({"ruta": ruta, "nombre": nombre, "id": ident_c(nombre), "fe": fe,
                        "dur": len(x) / fe, "u8": u8, "recortes": recortes, "paso": paso})

    ids = [s["id"] for s in sonidos]
    if len(set(ids)) != len(ids):
        sys.exit("mksonidos: dos nombres dan el mismo identificador de C; renombre los archivos")

    os.makedirs(os.path.dirname(os.path.abspath(a.salida)), exist_ok=True)
    if a.flash:
        ocupa = escribir_ksnd(a.salida, a.div, sonidos, a.tam, a.hex)
    else:
        escribir_c(a.salida, a.div, a.fclk, fs, sonidos)

    if a.escuchar:
        os.makedirs(a.escuchar, exist_ok=True)
        for s in sonidos:
            with wave.open(os.path.join(a.escuchar, s["nombre"] + "_fpga.wav"), "wb") as w:
                w.setnchannels(1)
                w.setsampwidth(1)
                w.setframerate(round(fs_dato))
                w.writeframes(s["u8"])

    total = sum(len(s["u8"]) for s in sonidos)
    print(f"mksonidos: Fs = {a.fclk}/(32*{a.div}) = {fs:.2f} Hz, muestras a {fs_dato:.2f} Hz -> {a.salida}")
    for s in sonidos:
        aviso = f"  ({s['recortes']} muestras recortadas)" if s["recortes"] else ""
        print(f"  {s['nombre']:<28} {len(s['u8']) / fs_dato:7.3f} s {len(s['u8']):8d} B{aviso}")
    print(f"  {'total':<28} {total / fs_dato:7.3f} s {total:8d} B")
    if a.flash:
        libre = a.tam - ocupa
        print(f"  imagen KSND: {ocupa} de {a.tam} bytes ({100.0 * ocupa / a.tam:.1f} %); "
              f"quedan {libre} = {libre / fs_dato / 60.0:.1f} min a {fs_dato:.0f} Hz")


if __name__ == "__main__":
    main()
