#!/usr/bin/env python3
"""bin2hex.py: imagen binaria del firmware -> firmware.hex para la BRAM del curso.

cores/bram/bram.v carga el archivo con $readmemh en MEM[0:1023] (palabras de
32 bits). Se escribe una palabra little-endian por linea y se rellena con ceros
hasta completar la BRAM; si el programa no cabe, se termina con error.
"""
import struct
import sys

def main():
    if len(sys.argv) != 4:
        sys.exit("uso: bin2hex.py entrada.bin salida.hex palabras")
    data = open(sys.argv[1], "rb").read()
    palabras = int(sys.argv[3])
    if len(data) > 4 * palabras:
        sys.exit(f"bin2hex: el programa ocupa {len(data)} bytes y la BRAM tiene {4 * palabras}")
    data += bytes((-len(data)) % 4) + bytes(4 * palabras - len(data) - (-len(data)) % 4)
    with open(sys.argv[2], "w") as f:
        for (w,) in struct.iter_unpack("<I", data):
            f.write(f"{w:08x}\n")

if __name__ == "__main__":
    main()
