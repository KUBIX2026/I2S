/* sonidos_vacio.c: tabla de RAM vacia, para un programa que solo usa sonidos
 * de la flash (sin SONIDOS en su config.mk). firmware/Makefile lo enlaza solo
 * en ese caso; si hay SONIDOS, la tabla sale de sonidos.c (mksonidos.py). */
#include "hal_sonido.h"

const SonidoDato sonidos_tabla[1] = { { "", 0, 0u } };
const int        sonidos_cantidad = 0;
