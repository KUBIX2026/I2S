#!/usr/bin/env python3
"""
mkaudio.py: arma audio.bin (directorio KAUD + archivos WAV) para la flash.

Formato (cores/i2s/diagramas/mapa_audio_flash), todos los enteros de 32 bits
little-endian y OFF relativo a AUDIO_BASE:

    AUDIO_BASE + 0x00   "KAUD"
    AUDIO_BASE + 0x04   NCLIPS
    AUDIO_BASE + 0x08   OFF_0, TAM_0      (8 bytes por clip)
    ...
    AUDIO_BASE + OFF_i  WAV i completo (TAM_i bytes)

El firmware (audio_play) valida que cada WAV sea PCM, mono, 8 bits y
FS_AUDIO = 44 100 Hz. mkaudio.py revisa lo mismo antes de escribir la imagen;
con --convertir usa ffmpeg para llevar cualquier audio a ese formato.

Usos:
  mkaudio.py -o audio.bin --header clips.h --mus musica.wav --sfx disparo.wav choque.wav
  mkaudio.py --prueba -o prueba.bin                 imagen de 15 clips de audio_test
  mkaudio.py --sintetico -o demo.bin --header clips.h   clips cortos para simular audio_demo
Opciones: --base, --tam (region de la flash), --hex (un byte por linea, para el
modelo de flash de la simulacion), --convertir.
"""
import argparse
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

FS_AUDIO = 44100
NCLIPS_MAX = 64


# ------------------------------------------------------------------ WAV
def wav_bytes(muestras, fs=FS_AUDIO, canales=1, bits=8, extra_chunks=b"", data_antes=False,
              riff=b"RIFF", sin_data=False, d_declarado=None, formato=1):
    """Arma un WAV en memoria. Los parametros permiten crear casos con defectos."""
    datos = bytes(muestras)
    ba = canales * bits // 8
    fmt = struct.pack("<HHIIHH", formato, canales, fs, fs * ba, ba, bits)
    ch_fmt = b"fmt " + struct.pack("<I", len(fmt)) + fmt
    d = len(datos) if d_declarado is None else d_declarado
    ch_data = b"data" + struct.pack("<I", d) + datos + (b"\x00" if len(datos) % 2 else b"")
    if sin_data:
        cuerpo = ch_fmt + extra_chunks
    elif data_antes:
        cuerpo = ch_data + ch_fmt
    else:
        cuerpo = ch_fmt + extra_chunks + ch_data
    return riff + struct.pack("<I", 4 + len(cuerpo)) + b"WAVE" + cuerpo


def revisar_wav(b, nombre):
    """Misma validacion que audio_play (Hoja 2 b). Devuelve (N, p_datos) o termina."""
    if len(b) < 44 or b[0:4] != b"RIFF" or b[8:12] != b"WAVE":
        sys.exit(f"mkaudio: {nombre}: no es un archivo RIFF/WAVE")
    p, fin, fmt_ok = 12, len(b), False
    while True:
        if p + 8 > fin:
            sys.exit(f"mkaudio: {nombre}: no tiene chunk 'data'")
        cid, sz = b[p:p + 4], struct.unpack("<I", b[p + 4:p + 8])[0]
        if cid == b"data":
            break
        if sz > fin - (p + 8):
            sys.exit(f"mkaudio: {nombre}: chunk '{cid.decode(errors='replace')}' truncado")
        if cid == b"fmt ":
            formato, canales, fs, _, _, bits = struct.unpack("<HHIIHH", b[p + 8:p + 24])
            if sz < 16 or formato != 1 or canales != 1 or bits != 8 or fs != FS_AUDIO:
                sys.exit(f"mkaudio: {nombre}: formato {formato}, {canales} canal(es), {bits} bits, "
                         f"{fs} Hz; se necesita PCM mono de 8 bits a {FS_AUDIO} Hz "
                         f"(use --convertir o ffmpeg -ac 1 -ar {FS_AUDIO} -acodec pcm_u8)")
            fmt_ok = True
        p = p + 8 + sz + (sz & 1)
    if not fmt_ok:
        sys.exit(f"mkaudio: {nombre}: 'data' antes de 'fmt '")
    n = min(sz, fin - (p + 8))
    if n == 0:
        sys.exit(f"mkaudio: {nombre}: no tiene muestras")
    return n, p + 8


def convertir(ruta):
    """Convierte cualquier audio a WAV PCM mono u8 a FS_AUDIO con ffmpeg."""
    if not shutil.which("ffmpeg"):
        sys.exit("mkaudio: --convertir necesita ffmpeg")
    with tempfile.TemporaryDirectory() as tmp:
        salida = os.path.join(tmp, "x.wav")
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", ruta, "-ac", "1", "-ar", str(FS_AUDIO),
                        "-acodec", "pcm_u8", "-map_metadata", "-1", salida], check=True)
        return open(salida, "rb").read()


# ------------------------------------------------------------------ imagen
def armar(clips, tam_region, entradas_forzadas=None):
    """clips: lista de bytes (WAV). Devuelve la imagen KAUD."""
    n = len(clips)
    if not 1 <= n <= NCLIPS_MAX:
        sys.exit(f"mkaudio: {n} clips; deben ser entre 1 y {NCLIPS_MAX}")
    off = 8 + 8 * n
    directorio, cuerpo = [], b""
    for c in clips:
        directorio.append((off, len(c)))
        cuerpo += c
        off += len(c)
    if entradas_forzadas:
        for i, (o, t) in entradas_forzadas.items():
            directorio[i] = (o, t)
    img = b"KAUD" + struct.pack("<I", n)
    for o, t in directorio:
        img += struct.pack("<II", o, t)
    img += cuerpo
    if len(img) > tam_region:
        sys.exit(f"mkaudio: la imagen ocupa {len(img)} bytes y la region tiene {tam_region} "
                 f"({len(img) / 2**20:.2f} MiB > {tam_region / 2**20:.2f} MiB): quite clips")
    return img, directorio


def nombre_c(ruta):
    base = os.path.splitext(os.path.basename(ruta))[0]
    base = re.sub(r"_8bit_mono$", "", base)
    return "CLIP_" + re.sub(r"[^A-Za-z0-9]+", "_", base).strip("_").upper()


def escribir_header(ruta, nombres, n_mus):
    n = len(nombres)
    with open(ruta, "w") as f:
        f.write("/* clips.h: generado por tools/mkaudio.py, no editar a mano */\n")
        f.write("#ifndef CLIPS_H\n#define CLIPS_H\n")
        f.write(f"#define CLIPS_N            {n}u\n")
        f.write(f"#define CLIPS_MUS_PRIMERO  0u\n#define CLIPS_MUS_N        {max(n_mus, 1)}u\n")
        f.write(f"#define CLIPS_SFX_PRIMERO  {n_mus if n_mus < n else 0}u\n")
        f.write(f"#define CLIPS_SFX_N        {n - n_mus if n_mus < n else n}u\n")
        usados = set()
        for i, nom in enumerate(nombres):
            while nom in usados:
                nom += "_B"
            usados.add(nom)
            f.write(f"#define {nom:<32} {i}u\n")
        f.write("#endif\n")


# ------------------------------------------------------------------ imagenes de prueba
def rampa(n, lo, hi):
    """n muestras que recorren lo..hi en diente de sierra (nunca 0x80)."""
    span = hi - lo + 1
    return [lo + (i % span) for i in range(n)]


def imagen_prueba(tam_region):
    """15 clips para firmware/audio_test (la tabla esta en su main.c)."""
    lista = "LIST" .encode() + struct.pack("<I", 5) + b"abcde" + b"\x00"   # tamano impar + relleno
    largo = b"LIST" + struct.pack("<I", 100000) + b"xx"                    # mas largo que el archivo
    clips = [
        wav_bytes(rampa(300, 0x10, 0x1F)),                       # 0 OK
        wav_bytes(rampa(100, 0x10, 0x1F) * 2, canales=2),        # 1 estereo
        wav_bytes(rampa(200, 0x10, 0x1F), bits=16),              # 2 16 bits
        wav_bytes(rampa(100, 0x10, 0x1F), fs=22050),             # 3 22 050 Hz
        wav_bytes(rampa(100, 0x10, 0x1F), data_antes=True),      # 4 data antes de fmt
        wav_bytes([], sin_data=True, extra_chunks=lista + lista),  # 5 sin data
        wav_bytes(rampa(100, 0x10, 0x1F), riff=b"RIFX"),         # 6 no es RIFF
        wav_bytes(rampa(100, 0x10, 0x1F), extra_chunks=largo),   # 7 chunk truncado
        wav_bytes([]),                                           # 8 data vacio
        wav_bytes(rampa(250, 0x20, 0x2F), extra_chunks=lista),   # 9 LIST impar: OK
        wav_bytes(rampa(100, 0x10, 0x1F)),                       # 10 (TAM < 44 en el directorio)
        wav_bytes(rampa(100, 0x10, 0x1F)),                       # 11 (OFF + TAM > AUDIO_TAM)
        wav_bytes(rampa(180, 0x30, 0x3F), d_declarado=5000),     # 12 D mas grande que el archivo
        wav_bytes(rampa(700, 0x40, 0x7F)),                       # 13 musica
        wav_bytes(rampa(200, 0x90, 0xCF)),                       # 14 efecto
    ]
    off10 = 8 + 8 * len(clips) + sum(len(c) for c in clips[:10])
    forz = {10: (off10, 40), 11: (tam_region - 10, 100)}
    return armar(clips, tam_region, forz)


def imagen_sintetica(tam_region):
    """Clips cortos y faciles de reconocer para simular audio_demo:
    musica en 0x40..0x7F, efectos en 0x90..0xBF y 0xC0..0xEF."""
    clips = [wav_bytes(rampa(1500, 0x40, 0x7F)),
             wav_bytes(rampa(400, 0x90, 0xBF)),
             wav_bytes(rampa(250, 0xC0, 0xEF))]
    img, d = armar(clips, tam_region)
    return img, d, ["CLIP_MUSICA_SIM", "CLIP_EFECTO_SIM_1", "CLIP_EFECTO_SIM_2"], 1


# ------------------------------------------------------------------ main
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-o", "--salida", required=True, help="imagen de salida (audio.bin)")
    ap.add_argument("--header", help="genera clips.h con los ids")
    ap.add_argument("--hex", help="copia de la imagen en hex, un byte por linea (simulacion)")
    ap.add_argument("--base", type=lambda x: int(x, 0), default=0x100000, help="AUDIO_BASE")
    ap.add_argument("--tam", type=lambda x: int(x, 0), default=0x300000, help="AUDIO_TAM")
    ap.add_argument("--mus", nargs="*", default=[], help="WAV de musica (canal MUS)")
    ap.add_argument("--sfx", nargs="*", default=[], help="WAV de efectos (canal SFX)")
    ap.add_argument("--convertir", action="store_true", help="convierte con ffmpeg a PCM mono u8 44.1 kHz")
    ap.add_argument("--prueba", action="store_true", help="imagen de prueba de audio_test")
    ap.add_argument("--sintetico", action="store_true", help="imagen corta para simular audio_demo")
    a = ap.parse_args()

    if a.base + a.tam > 0x400000:
        print(f"mkaudio: aviso: la region termina en 0x{a.base + a.tam:X}, despues de los 4 MiB de la W25Q32")

    if a.prueba:
        img, directorio = imagen_prueba(a.tam)
        nombres, n_mus = [f"CLIP_PRUEBA_{i}" for i in range(len(directorio))], 0
    elif a.sintetico:
        img, directorio, nombres, n_mus = imagen_sintetica(a.tam)
    else:
        rutas = a.mus + a.sfx
        if not rutas:
            sys.exit("mkaudio: no hay archivos (use --mus y --sfx)")
        clips = []
        for r in rutas:
            b = convertir(r) if a.convertir else open(r, "rb").read()
            revisar_wav(b, r)
            clips.append(b)
        img, directorio = armar(clips, a.tam)
        nombres, n_mus = [nombre_c(r) for r in rutas], len(a.mus)
        print(f"{'id':>3} {'canal':5} {'OFF':>9} {'TAM':>9} {'dur [s]':>8}  archivo")
        for i, (r, (o, t)) in enumerate(zip(rutas, directorio)):
            n, _ = revisar_wav(clips[i], r)
            print(f"{i:3d} {'MUS' if i < n_mus else 'SFX':5} 0x{o:07X} {t:9d} {n / FS_AUDIO:8.2f}  {os.path.basename(r)}")

    with open(a.salida, "wb") as f:
        f.write(img)
    if a.hex:
        with open(a.hex, "w") as f:
            f.write("".join(f"{x:02x}\n" for x in img))
    if a.header:
        escribir_header(a.header, nombres, n_mus)
    print(f"mkaudio: {a.salida}: {len(directorio)} clips, {len(img)} bytes "
          f"({100 * len(img) / a.tam:.1f} % de la region 0x{a.base:06X}..0x{a.base + a.tam - 1:06X})")


if __name__ == "__main__":
    main()
