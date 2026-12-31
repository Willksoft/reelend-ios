# Dibuja el icono de 1024x1024 (el mismo de icon.svg). Uso: python3 icono.py salida.png
import math, struct, sys, zlib

N, FONDO, A, B = 1024, (13, 15, 18), (255, 122, 89), (255, 47, 109)
filas = []
for j in range(N):
    fila = bytearray(b"\0")
    y = (j + .5) * 192 / N
    for i in range(N):
        x = (i + .5) * 192 / N
        if x > 96 and y < 96:  # hueco del anillo: solo las puntas redondas
            d = min(math.hypot(x - 96, y - 48), math.hypot(x - 144, y - 96)) - 10
        else:
            d = abs(math.hypot(x - 96, y - 96) - 48) - 10
        d = min(d, math.hypot(x - 134, y - 58) - 13)
        a = min(1, max(0, .5 - d * N / 192))
        t = min(1, max(0, (x + y - 76) / 232))
        fila += bytes(round(f + a * (p + t * (q - p) - f)) for f, p, q in zip(FONDO, A, B))
    filas.append(bytes(fila))

def bloque(tipo, datos):
    return struct.pack(">I", len(datos)) + tipo + datos + struct.pack(">I", zlib.crc32(tipo + datos))

with open(sys.argv[1], "wb") as f:
    f.write(b"\x89PNG\r\n\x1a\n" + bloque(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0))
            + bloque(b"IDAT", zlib.compress(b"".join(filas), 9)) + bloque(b"IEND", b""))
