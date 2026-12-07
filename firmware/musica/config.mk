# musica: canciones en la flash (make musica + make flash_musica en integracion/)
# y un efecto corto en la RAM: el disparo de I2S_Sonidos_8bits (0.54 s, 8.6 KB
# a 15 943.9 Hz). Como la musica no va en la RAM, alcanza con 16 KiB
# (8 bloques DP16KD).
RAM_KIB    = 16
DIV_SONIDO = 49
SONIDOS   ?= ../I2S_Sonidos_8bits/dispara_8bit_mono.wav
GANANCIA  ?= 1.0
