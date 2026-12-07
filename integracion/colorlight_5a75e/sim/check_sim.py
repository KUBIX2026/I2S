#!/usr/bin/env python3
"""
check_sim.py: revisa la simulacion del SoC (SOC_TB) para un programa.

    check_sim.py <programa> <directorio de la simulacion>

En el directorio estan uart.txt, push.txt (muestras escritas en DATA) y
salida.txt (muestras que salieron por I2S, 128 = silencio). Criterios:

  todos       las muestras que salen por I2S son, en orden, las que la CPU
              escribio en DATA (la FIFO no pierde, no repite ni cambia nada);
              solo se permite silencio antes, despues o entre clips, y que
              falte el final si audio_stop vacio la FIFO (FLUSH).
  i2s_test    la UART dice "RESULTADO: PASA" y el tono mide 440 Hz +- 1 Hz.
  audio_test  la UART dice "AUDIO_TEST: PASA"; los clips validos salen
              completos y en orden; la musica sale continua (bucle) y el
              efecto 14 sale una vez, completo, en medio de la musica.
  audio_demo  la musica (0x40..0x7F) sale continua en bucle y reanuda donde
              iba; cada efecto (0x90..0xBF y 0xC0..0xEF) sale completo y se
              alternan en orden.
  dds_demo    la UART no reporta UNDERFLOW.
  musica      las canciones de la flash (flash.bin, imagen KSND de mksonidos.py
              --flash, a Fs/2) salen interpoladas x2 exactas, con el efecto de
              la RAM (EFECTO_RAM, el de musica/main.c) sumado (saturado) cada
              EFECTO_MS, en orden y con la pausa entre ellas; la vuelta vuelve
              a empezar; ninguna trama sin dato.
Tambien escribe salida.wav (u8 mono a la Fs del programa) para escucharla.
"""
import os
import re
import struct
import sys
import wave

FS_REAL = 25_000_000 / (32 * 18)
SILENCIO = 128
# Efecto de RAM de firmware/musica (config.mk y main.c): el nombre que le da
# mksonidos.py, el del WAV sin carpeta ni extension
EFECTO_RAM = "dispara_8bit_mono"


def leer(ruta):
    with open(ruta) as f:
        return [int(x) for x in f if x.strip()]


def rampa(n, lo, hi):
    span = hi - lo + 1
    return [lo + (i % span) for i in range(n)]


class Revision:
    def __init__(self):
        self.fallas = 0

    def ok(self, cond, texto):
        print(("  PASS  " if cond else "  FAIL  ") + texto)
        if not cond:
            self.fallas += 1


def sin_silencio(x):
    return [v for v in x if v != SILENCIO]


def revisar_fifo(rv, push, salida, se_permite_cola):
    s = sin_silencio(salida)
    p = sin_silencio(push)
    if se_permite_cola:
        ok = len(s) <= len(p) and s == p[:len(s)]
        rv.ok(ok, f"I2S = escrito en DATA, en orden ({len(s)} de {len(p)} muestras; la cola la vacio FLUSH)")
    else:
        ok = s == p[:len(s)] and len(p) - len(s) <= 1024
        rv.ok(ok, f"I2S = escrito en DATA, en orden ({len(s)} de {len(p)}; el resto sigue en la FIFO)")
    if not ok:
        for i, (a, b) in enumerate(zip(s, p)):
            if a != b:
                print(f"        primera diferencia en la muestra {i}: salio {a}, se escribio {b}")
                break


def segmentos(x, rangos):
    """Agrupa las muestras en tramos seguidos del mismo rango."""
    out = []
    for v in x:
        nombre = next((n for n, (lo, hi) in rangos.items() if lo <= v <= hi), "?")
        if out and out[-1][0] == nombre:
            out[-1][1].append(v)
        else:
            out.append([nombre, [v]])
    return out


def revisar_bucle(rv, valores, clip, texto):
    """valores debe ser clip repetido (bucle) desde el inicio, sin saltos."""
    esperado = (clip * (len(valores) // len(clip) + 2))[:len(valores)]
    rv.ok(valores == esperado and len(valores) > 0,
          f"{texto}: {len(valores)} muestras = {len(valores) / len(clip):.2f} vueltas sin saltos")


def tono_hz(x):
    y = [v - 128 for v in x]
    cruces = [i for i in range(1, len(y)) if y[i - 1] < 0 <= y[i]]
    if len(cruces) < 3:
        return 0.0
    return (len(cruces) - 1) * FS_REAL / (cruces[-1] - cruces[0])


def leer_sonidos_c(ruta):
    """(DIV, {nombre: muestras u8}) de un sonidos.c escrito por tools/mksonidos.py"""
    txt = open(ruta).read()
    div = int(re.search(r"#if DIV_SONIDO != (\d+)", txt).group(1))
    arreglos = {}
    for m in re.finditer(r"static const uint8_t (\w+)\[(\d+)\] = \{(.*?)\};", txt, re.S):
        datos = bytes(int(v, 16) for v in re.findall(r"0x[0-9a-f]{2}", m.group(3)))
        if len(datos) != int(m.group(2)):
            sys.exit(f"check_sim: {ruta}: {m.group(1)} declara {m.group(2)} y tiene {len(datos)}")
        arreglos[m.group(1)] = datos
    tabla = re.findall(r'\{ "([^"]+)", (\w+), (\d+)u \}', txt)
    return div, {nombre: arreglos[ident] for nombre, ident, _ in tabla}


def leer_ksnd(ruta):
    """(DIV, [(nombre, paso, muestras)]) de una imagen KSND (mksonidos.py --flash)"""
    d = open(ruta, "rb").read()
    mag, ver, n, div = struct.unpack("<4sIII", d[:16])
    if mag != b"KSND" or ver != 1:
        sys.exit(f"check_sim: {ruta}: no es una imagen KSND v1")
    clips = []
    for i in range(n):
        nb, off, cnt, paso = struct.unpack("<36sIIB3x", d[16 + 48 * i:64 + 48 * i])
        clips.append((nb.rstrip(b"\0").decode(), paso, d[off:off + cnt]))
    return div, clips


def interpolar_x2(x):
    """Lo que hace hal_sonido con paso 2: (x[k-1] + x[k]) >> 1 y x[k], con x[-1] = 128."""
    out, ant = bytearray(), SILENCIO
    for v in x:
        out.append((ant + v) >> 1)
        out.append(v)
        ant = v
    return bytes(out)


def sat8(v):
    return max(-128, min(127, v)) + 128


def revisar_musica(rv, salida, efecto, clips, fs, efecto_ms, pausa_ms, nivel=512, cuadro=255):
    out = bytes(salida)
    n_ef = round(efecto_ms * fs / 1000.0)
    n_pausa = round(pausa_ms * fs / 1000.0)
    pos, fin_previo, fin_cancion_previa = 0, None, None
    for k, (nombre, paso, x) in enumerate(clips + clips[:1]):
        vuelta = "2a vuelta: " if k == len(clips) else ""
        u = interpolar_x2(x) if paso == 2 else x
        u0 = out.find(u[:max(1, min(len(u), n_ef - 300))], pos)
        if u0 < 0:
            rv.ok(False, f"{vuelta}{nombre}: el comienzo interpolado x2 sale despues de la muestra {pos}")
            return
        if fin_previo is not None:
            hueco = out[fin_previo:u0]
            dist = u0 - fin_cancion_previa
            ok = all(v == SILENCIO for v in hueco) and n_pausa <= dist <= n_pausa + nivel + cuadro
            rv.ok(ok, f"{vuelta}pausa antes de {nombre}: {dist} muestras desde el fin de la cancion anterior "
                      f"= {1000.0 * dist / fs:.1f} ms (pausa de {pausa_ms} ms), solo silencio despues del efecto")
        if vuelta:
            rv.ok(True, f"{vuelta}{nombre} vuelve a empezar en la muestra {u0}")
            return
        # efectos: el j-esimo empieza entre u0 + j*n_ef y un cuadro + un lote despues
        esperado = {}
        for i, v in enumerate(u):
            esperado[u0 + i] = v - 128
        inicios, j = [], 1
        while j * n_ef < len(u):
            t, hallado = u0 + j * n_ef, None
            for e in range(t, t + cuadro + nivel + 1):
                if all(out[e + i] == sat8(esperado.get(e + i, 0) + efecto[i] - 128) for i in range(len(efecto))):
                    hallado = e
                    break
            if hallado is None:
                rv.ok(False, f"{vuelta}{nombre}: el efecto {j} (cerca de la muestra {t}) se suma a la cancion")
                return
            inicios.append(hallado)
            for i, v in enumerate(efecto):
                esperado[hallado + i] = esperado.get(hallado + i, 0) + v - 128
            j += 1
        fin = max(esperado) + 1
        exacto = all(out[i] == sat8(esperado.get(i, 0)) for i in range(u0, fin))
        rv.ok(exacto, f"{vuelta}{nombre} ({len(x)} muestras guardadas a Fs/{paso} -> {len(u)} = {1000.0 * len(u) / fs:.1f} ms): "
                      f"exacta, con {len(inicios)} efectos sumados en "
                      + ", ".join(f"+{(e - u0) / fs * 1000:.0f} ms" for e in inicios))
        pos, fin_previo, fin_cancion_previa = fin, fin, u0 + len(u)


def unf_de(d):
    ruta = os.path.join(d, "unf.txt")
    if not os.path.exists(ruta) or not open(ruta).read().split():
        return -1
    return int(open(ruta).read().split()[0])


def main():
    prog, d = sys.argv[1], sys.argv[2]
    uart = open(os.path.join(d, "uart.txt"), errors="replace").read()
    push = leer(os.path.join(d, "push.txt"))
    salida = leer(os.path.join(d, "salida.txt"))
    rv = Revision()
    print(f"check_sim: {prog}: {len(push)} muestras escritas, {len(salida)} tramas I2S")

    fs, sonidos = FS_REAL, None
    if os.path.exists(os.path.join(d, "sonidos.c")):
        div, sonidos = leer_sonidos_c(os.path.join(d, "sonidos.c"))
        fs = 25_000_000 / (32 * div)

    with wave.open(os.path.join(d, "salida.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(round(fs))
        w.writeframes(bytes(salida))

    if prog == "i2s_test":
        rv.ok("RESULTADO: PASA" in uart, "autoprueba en la CPU: RESULTADO: PASA")
        revisar_fifo(rv, push, salida, False)
        tono = salida[-int(0.02 * FS_REAL):]
        f = tono_hz(tono)
        rv.ok(abs(f - 440.0) <= 1.0, f"frecuencia del tono = {f:.2f} Hz (esperado 440 +- 1)")

    elif prog == "audio_test":
        rv.ok("AUDIO_TEST: PASA" in uart, "casos de audio_test en la CPU: AUDIO_TEST: PASA")
        revisar_fifo(rv, push, salida, True)
        rangos = {"c0": (0x10, 0x1F), "c9": (0x20, 0x2F), "c12": (0x30, 0x3F),
                  "mus": (0x40, 0x7F), "sfx": (0x90, 0xCF)}
        seg = segmentos(sin_silencio(push), rangos)
        orden = [s[0] for s in seg]
        rv.ok(orden == ["c0", "c9", "c12", "mus", "sfx", "mus"],
              f"orden de los tramos escritos: {orden}")
        if orden == ["c0", "c9", "c12", "mus", "sfx", "mus"]:
            rv.ok(seg[0][1] == rampa(300, 0x10, 0x1F), "clip 0 completo (300 muestras)")
            rv.ok(seg[1][1] == rampa(250, 0x20, 0x2F), "clip 9 completo (LIST impar saltado)")
            rv.ok(seg[2][1] == rampa(180, 0x30, 0x3F), "clip 12 con N = 180 (D declarado 5000)")
            rv.ok(seg[4][1] == rampa(200, 0x90, 0xCF), "efecto 14 completo, una vez")
            revisar_bucle(rv, seg[3][1] + seg[5][1], rampa(700, 0x40, 0x7F),
                          "musica antes y despues del efecto")

    elif prog == "audio_demo":
        revisar_fifo(rv, push, salida, False)
        rangos = {"mus": (0x40, 0x7F), "sfx1": (0x90, 0xBF), "sfx2": (0xC0, 0xEF)}
        seg = segmentos(sin_silencio(push), rangos)
        mus = [v for s in seg if s[0] == "mus" for v in s[1]]
        revisar_bucle(rv, mus, rampa(1500, 0x40, 0x7F), "musica (sin contar los efectos)")
        efectos = [s for s in seg if s[0] != "mus"]
        completos = [s for s in efectos if s[1] == (rampa(400, 0x90, 0xBF) if s[0] == "sfx1"
                                                    else rampa(250, 0xC0, 0xEF))]
        # el ultimo efecto puede estar sonando cuando termina la simulacion
        rv.ok(len(efectos) >= 3 and len(completos) >= len(efectos) - 1,
              f"efectos completos: {len(completos)} de {len(efectos)}")
        alternan = all(efectos[i][0] == ("sfx1" if i % 2 == 0 else "sfx2") for i in range(len(efectos)))
        rv.ok(alternan, "los efectos se alternan en orden (1, 2, 1, ...)")
        rv.ok("ERR" not in uart, "la UART no reporta errores")

    elif prog == "dds_demo":
        revisar_fifo(rv, push, salida, False)
        rv.ok("UNDERFLOW" not in uart, "la CPU no reporta UNDERFLOW")
        unf = int(open(os.path.join(d, "unf.txt")).read().split()[0]) if os.path.exists(os.path.join(d, "unf.txt")) else -1
        rv.ok(unf == 0, f"ninguna trama sin dato en toda la simulacion ({unf}): la CPU alcanza a FS_REAL con la mezcla")
        rv.ok(len(salida) > 0.9 * 2.3 * FS_REAL, f"{len(salida) / FS_REAL:.2f} s de audio (incluye usar(3) en t = 2 s)")

    elif prog == "musica":
        revisar_fifo(rv, push, salida, False)
        ksnd = os.path.join(d, "flash.bin")
        rv.ok(sonidos is not None and os.path.exists(ksnd), "sonidos.c y la imagen KSND de la flash estan en la simulacion")
        if sonidos is not None and os.path.exists(ksnd):
            div_f, clips = leer_ksnd(ksnd)
            rv.ok(div_f == div and len(clips) >= 1, f"imagen KSND: {len(clips)} canciones para DIV = {div_f}")
            cf = os.environ.get("SIM_CFLAGS", "")
            m_ef = re.search(r"-DEFECTO_MS=(\d+)", cf)
            m_pa = re.search(r"-DPAUSA_MS=(\d+)", cf)
            ef_ms = int(m_ef.group(1)) if m_ef else 2000      # valores por defecto de musica/main.c
            pa_ms = int(m_pa.group(1)) if m_pa else 1000
            efecto = sonidos.get(EFECTO_RAM)
            rv.ok(efecto is not None, f"sonidos.c tiene el efecto {EFECTO_RAM} de musica/main.c")
            if efecto is not None:
                revisar_musica(rv, salida, efecto, clips, fs, ef_ms, pa_ms)
        unf = unf_de(d)
        rv.ok(unf == 0, f"ninguna trama sin dato (UNDERFLOW) en toda la simulacion ({unf})")

    print(f"check_sim: {prog}: " + ("PASS" if rv.fallas == 0 else f"FAIL ({rv.fallas})"))
    sys.exit(1 if rv.fallas else 0)


if __name__ == "__main__":
    main()
