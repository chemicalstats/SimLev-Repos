#!/usr/bin/env python3
"""tests/werkzeuge/numerik/elem_punkte.py – feste Punktmengen der Elementarfunktionen (Kernvertrag 3.3).

    python3 tests/werkzeuge/numerik/elem_punkte.py NAME [--gross] [--bin DATEI]   # Zahl, SHA-256; --bin: double LE

Die Punkte entstehen nur aus ganzen Zahlen (SplitMix64, Steele, Lea, Flood 2014, mit festem Startwert je Teilmenge),
Bitmustern und Dezimalrechnung (Lage von Vielfachen von pi/64, Zehnerpotenzen); sie sind damit auf jeder Maschine
gleich. Je Funktion gut 10^5 Punkte (Abnahme mit Solldatei, ``elem_abnahme.py``); ``gross`` = dieselben Teilmengen mit
achtfacher Zahl (Abnahme mit Sollwerten aus Rmpfr zur Laufzeit, ``elem_abnahme.py --gross``). Jede Menge enthält:

  - Sonderwerte (±0, ±Inf, NaN, ±1, kleinste normale und subnormale Zahl, größte Zahl, ...);
  - gleichmäßig in den Exponenten über den Definitionsbereich (|x| = 2^e (1 + Bruch); subnormal: ganze Vielfache von
    2^-1074), beide Vorzeichen, wo erklärt;
  - dicht (aufeinanderfolgende Zahlen) um die Grenzen der Rechenwege von ``core/slc_gel_elem.cpp`` und um die Stellen, an
    denen das Ergebnis über- oder unterläuft, 0, 1 oder eine Zweierpotenz wird;
  - Punkte an den Stützstellen der Tabellen und ihren Mitten (Wahl der Stützstelle) und an schwierigen Stellen der
    Bereichsreduktion (exp: nahe k ln(2)/128; sin, cos, tan: nahe k pi/64 auch für große k);
  - gleichmäßig in den typischen Bereichen;
  - die Punkte mit dem größten Fehler der eigenen Umsetzung aus einem Lauf mit der großen Menge (``HART``, Bitmuster).

pow und hypot: Paare (x, y) – zufällige Exponenten, Ergebnisse nahe Über- und Unterlauf und im subnormalen Bereich,
negative Basis mit ganzem Exponenten, exakte Fälle (ganze Zahlen, Zweierpotenzen, y = ±1, 2, 0,5), x nahe 1 mit großem
|y|, alle Paare aus Sonderwerten (C99 Anhang F.10.4.4 bzw. F.10.4.3).
"""
import argparse
import hashlib
import math
import struct
import sys
from decimal import Decimal, localcontext

M64 = (1 << 64) - 1
LN2 = 0.6931471805599453   # nur zum Anlegen der Punkte (Lage der Stellen), nicht als Sollwert
EINS = ["exp", "log", "log1p", "expm1", "sin", "cos", "tan", "atan", "asin", "tanh", "log10", "log2"]
ZWEI = ["pow", "hypot"]


class SplitMix:
    def __init__(self, seed):
        self.s = seed & M64

    def next(self):
        self.s = (self.s + 0x9E3779B97F4A7C15) & M64
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M64
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M64
        return z ^ (z >> 31)

    def below(self, n):
        return self.next() % n

    def unif(self, a, b):
        return a + (b - a) * ((self.next() >> 11) / 2.0 ** 53)


def from_bits(u):
    return struct.unpack("<d", struct.pack("<Q", u & M64))[0]


def to_bits(x):
    return struct.unpack("<Q", struct.pack("<d", x))[0]


def folge(x, n_unten, n_oben):
    """aufeinanderfolgende doubles um x (x eingeschlossen)."""
    out, y = [x], x
    for _ in range(n_oben):
        y = math.nextafter(y, math.inf)
        out.append(y)
    y = x
    for _ in range(n_unten):
        y = math.nextafter(y, -math.inf)
        out.append(y)
    return out


def exponent_punkt(g, e, neg=False):
    """2^e (1 + Bruch) mit zufälligem Bruch; e < -1022: zufälliges ganzes Vielfaches von 2^-1074 in [2^e, 2^(e+1))."""
    if e < -1022:
        k = (1 << (e + 1074)) + g.below(1 << (e + 1074))
        x = from_bits(k)
    else:
        x = from_bits(((e + 1023) << 52) | (g.next() & ((1 << 52) - 1)))
    return -x if neg else x


def exponenten(g, e0, e1, je, vz=(False, True), dicht=None):
    """je Exponent e0 ... e1 und Vorzeichen je(e) Punkte (je: Zahl oder Funktion des Exponenten)."""
    out = []
    for e in range(e0, e1 + 1):
        n = je(e) if callable(je) else je
        for neg in vz:
            out += [exponent_punkt(g, e, neg) for _ in range(n)]
    return out


def gleich(g, a, b, n):
    return [g.unif(a, b) for _ in range(n)]


def beide(xs):
    return xs + [-x for x in xs]


def n_(k, s):
    return max(1, k * s)


SONDER = [0.0, -0.0, math.inf, -math.inf, math.nan, 1.0, -1.0, 2.2250738585072014e-308, -2.2250738585072014e-308,
          5e-324, -5e-324, 1.7976931348623157e308, -1.7976931348623157e308, 0.5, 2.0, 10.0, -10.0]

# Punkte mit dem größten Fehler der eigenen Umsetzung aus einem Lauf mit der großen Menge (Bitmuster, je 16); siehe
# Kopf. Für exp und log zusätzlich die 16 schwersten Punkte der früheren Abnahmemengen mit gut 10^6 Punkten.
HART = {
    # exp: Fehler 0.5067 ... 0.5040 ulp
    "exp": [
        # aus den Abnahmemengen des ersten Laufs (gut 10^6 Punkte)
        0xbf66811a8543d8ba, 0xbf66af5d8159e78b, 0xbfb9a05413f03ebc, 0xbfb1630ea37b3407,
        0xbfc7ebbd7b5267f7, 0x403c59ce433abfdb, 0xbf663fd84b8de105, 0xbf8bbd9947405551,
        0xc0780d5a7cf4fbfa, 0xbf9399541d977ef8, 0xbfc4692a9f38e7da, 0x4024b380a25d7fc4,
        0xbf6545d4a3d55439, 0xbfa4b158a7ca5200, 0xbf64252f310b2227, 0xbf7fd22426399f4c,
        0xc0300ae092eadd18, 0xbf6965d5a24a2b65, 0x3fe403e1b0f6b6a4, 0xbf6672436412316b,
        0xbf80172a55bc2116, 0xbf697713c4376bab, 0xc03dd9f5414cc757, 0xbfc73712f03609f7,
        0xbf67254b229b81de, 0xbf653f9cc3e2e70e, 0x403f0b0c814638b8, 0x3fe59269296d73a1,
        0xbfa7a3bc0927b625, 0xc073e7a049051d5f, 0x400b3a072a16da8b, 0x400070c5c3d4242a,
    ],
    # log: Fehler 0.5011 ... 0.5000 ulp
    "log": [
        # aus den Abnahmemengen des ersten Laufs (gut 10^6 Punkte)
        0x3fe15642adf4cbe0, 0x3fed8b93256c232b, 0x4182f71dd9d123df, 0x4055f0a912026e6c,
        0x42015426aef80430, 0x493d71003fdeb48c, 0x05759fcf13066873, 0x05d399eb4da2c8b5,
        0x0672a1d0f46a2630, 0x0c2d2a1f36d1f18d, 0x16cda745619aa35b, 0x181f02c199f9ea3c,
        0x1952f6f744d567d5, 0x224635f4c6ae5031, 0x2a7b1945c2d0ab07, 0x35ebae2e5f114d2c,
        0x3fe31a777fc33f46, 0x3432b444505bad45, 0x3641f85dc89a4bd0, 0x51848869e773a283,
        0x2bfda582cc5d63f4, 0x3feffffffffffffe, 0x3feffffffffffffe, 0x3feffffffffffffe,
        0x3feffffffffffffe, 0x3feffffffffffffe, 0x3feffffffffffffe, 0x3feffffffffffffe,
        0x3feffffffffffffe, 0x3feffffffffffffe, 0x3feffffffffffffe, 0x3feffffffffffffe,
    ],
    # log1p: Fehler 0.5385 ... 0.5195 ulp
    "log1p": [
        0x3fb92aa3f7183bf0, 0x3fb074249b83bba4, 0x3fb73f951d5f69b0, 0x3fb8df5750b1b100,
        0x3fb76376108a29b0, 0x3fb096c5180503a6, 0xbfb481f365e7d0d8, 0x3fb164711a558db0,
        0x3fb0f8ebd485e6a4, 0xbfb87eca5de2e950, 0xbfb0ae8c79f6abef, 0x3fb060e169dfddfa,
        0xbfb5af1debb2c9a8, 0x3fb09a36601fd4c4, 0x3fb13af0b49172ba, 0x3fb0e843dc3af282,
    ],
    # expm1: Fehler 0.6140 ... 0.5888 ulp
    "expm1": [
        0xbfb000000000043f, 0xbfb00000000004e4, 0xbfb0000000000b46, 0xbfb0000000000547,
        0xbfb0000000000589, 0xbfb0000000000beb, 0xbfb00000000005ec, 0xbfb0000000000c4e,
        0xbfb000000000062e, 0xbfb000000000064f, 0xbfb0000000000c90, 0xbfb000000000002f,
        0xbfb0000000000691, 0xbfb0000000000cf3, 0xbfb0000000000092, 0xbfb00000000006d3,
    ],
    # sin: Fehler 0.5010 ... 0.5001 ulp
    "sin": [
        0xc023e2b7dd6b69ec, 0x439942bebc5f4d3f, 0x401230741db8dfce, 0x609e3a7e054c07e6,
        0x5b2428c15433c8a8, 0x41d60227f715ba64, 0x40106e47406d7368, 0xc0d57f085533d6aa,
        0xc003cee95f413328, 0xfbc461bb4d401a21, 0xc0174790eb15e520, 0xc176d0ca033115b4,
        0xd227382f6afaa8c0, 0xc37e9a4ce1584c32, 0xec9ba924a9f8834d, 0xc074eda63773ef6d,
    ],
    # cos: Fehler 0.5008 ... 0.5002 ulp
    "cos": [
        0xc147c9493b3d55eb, 0x4912712bea726d9a, 0xc022ffc8cc38f9ea, 0x3f990000000003ed,
        0xbf990000000003ed, 0xeaad7c25f441e376, 0xbfe860c273b4bf40, 0x4376ad5404dd107c,
        0xc08fa140f7319f97, 0x40125b439350ec9e, 0xbf9959e43a4883af, 0xea6013014b5658e2,
        0x41214d91e19f1770, 0x73ca04d7c252fc0a, 0x3f98fffffffff9af, 0xbf98fffffffff9af,
    ],
    # tan: Fehler 0.5009 ... 0.5002 ulp
    "tan": [
        0xdf6b708aba9afca9, 0x683a53305a220645, 0xc050ddbe3fc63b15, 0xc18ae1c3d173ba0e,
        0x402c6eeaa6acad13, 0x41903298c7135179, 0x417c7f8d4e878b75, 0xc168c2af96bb37a5,
        0x518de92e45704b6e, 0x412d10f7c4cd7968, 0xf83a56bf35ab7c46, 0x402ccfb9a8ec6f22,
        0xc3a62b0f4b1bc063, 0x4a1c531d9a6fb6a7, 0x425764ffd1fdd051, 0xc155813ea947cd70,
    ],
    # atan: Fehler 0.5113 ... 0.5046 ulp
    "atan": [
        0xbfbe93a77acf6505, 0x3fb9f22c00d8d700, 0x3fc14f76df8d62a6, 0x3fcf4228c0c95480,
        0x3fbf7443fb393992, 0xbfc447f1b62efc90, 0xbff1c05ff2b1c243, 0xbfd543b6cb5dcb00,
        0xbfbfc4e46a4ea622, 0x3ff0baaad9816c68, 0x3fc543679362c92f, 0x3ff2b089dbe7efe0,
        0xbfbb13ccea1dd82e, 0xbfbc94a3f8732920, 0xbfbd01291f3d2704, 0xbfe13ebb729c0c28,
    ],
    # asin: Fehler 0.5006 ... 0.5001 ulp
    "asin": [
        0x3faf155715078700, 0xbfab344125794cfa, 0x3fa925980fd09cd5, 0x3fe84000000004ed,
        0xbfe84000000004ed, 0xbfe973c30cbdd9de, 0x3fabc906de648f00, 0x3f9d615cc216b66f,
        0x3fa0b74ab7372740, 0x3faffffffffffcea, 0xbfaffffffffffcea, 0x3faeb8b190018c60,
        0x3fe8400000000137, 0xbfe8400000000137, 0x3f9cf769f5b6b3f5, 0xbfaca20f08540120,
    ],
    # tanh: Fehler 0.6014 ... 0.5851 ulp
    "tanh": [
        0x3fa0000000000f1f, 0xbfa0000000000f1f, 0x3fa0000000000120, 0xbfa0000000000120,
        0x3fa0000000000b22, 0xbfa0000000000b22, 0x3fa0000000000b23, 0xbfa0000000000b23,
        0x3fa0000000000522, 0xbfa0000000000522, 0x3fa0000000000d26, 0xbfa0000000000d26,
        0x3fa0000000000d27, 0xbfa0000000000d27, 0x3fa0000000000726, 0xbfa0000000000726,
    ],
    # log10: Fehler 0.5052 ... 0.5000 ulp
    "log10": [
        0x3ff50c6c175f0470, 0x3feba69533f0d759, 0x3fee00000000017d, 0x3ff8efe507a6b7ff,
        0x3ff0fffffffffd9a, 0x3ff0fffffffffa5a, 0x3ff0fffffffff71a, 0x3ff0fffffffff3da,
        0x3fee0000000003d7, 0x3f8a55357dcd8306, 0x3aa16e1cc6714de4, 0x3ff9844ace624a58,
        0x3ef511148171cb11, 0x429498efeda32a94, 0x17ac6d11ead70cf9, 0x7aa18ceafee55d9d,
    ],
    # log2: Fehler 0.5133 ... 0.5000 ulp
    "log2": [
        0x3fed8d85fd6ff272, 0x3fe7ac8f49400d5a, 0x3ffc4b4a43bff415, 0x3fee00000000059d,
        0x3fee000000000afa, 0x3fee000000000357, 0x401972c7d4fb1ded, 0x446c28df4772d236,
        0x4f6068f8da23cca1, 0x334c0607677bb09c, 0x4ba870a867c44f07, 0x29ef1bf3127a45b7,
        0x0598511df322b2a5, 0x7a38dcec84d1cac5, 0x3bfb57c053e0ac89, 0x71567eadd4f4cae6,
    ],
    # pow: Fehler 0.5065 ... 0.5050 ulp
    "pow": [
        (0x0c70f09ab5b34081, 0x3fe2b8ab71236726), (0xbf5f581f3d9840e2, 0x4042800000000000),
        (0x4148632d68e844b6, 0x4019860b848bb3db), (0x1b845dcc7c0d65ca, 0x3fd576a7248b76a4),
        (0x39de50a46107fc12, 0x3fce69e700548638), (0x3e577a8edfea0c99, 0xbfd8e7926ed53163),
        (0x3ff7947ee11d75ed, 0x3ff7570104c5a255), (0x406cbecd56e8d4a9, 0xbf838586b2271d00),
        (0x3f60ccea45edbd00, 0x3f73ed1c6762495d), (0x3f2ccc650c71d0b0, 0x3f8c5073994823ea),
        (0x4191c6154fea9fe8, 0xc02238b773430a21), (0x3ff64c4e306531c2, 0xc0713d9b0900e6c6),
        (0xc0889c82d35f38ca, 0x4008000000000000), (0x3e8872ecc72d1417, 0xbfa55806dc0c98ef),
        (0x402f5e4a5b765a18, 0xc0615847ec0a361b), (0x411e935688ff7b73, 0x3fc4346b54535ab3),
    ],
    # hypot: Fehler 0.5000 ... 0.5000 ulp
    "hypot": [
        (0x572d5b0f211d8dd9, 0x572d5b0f211d8dd9), (0x76a9992e3d777ad2, 0x768a72f759960148),
        (0xa723ad6f8e901f0b, 0xa73b890d9938d6b0), (0xc99bcdb12ebfcd2c, 0x49b3e1c7fd80cf1d),
        (0x7bd64de4c4961ed4, 0xfb95d971c92c884e), (0x3a2aa70158d4a1db, 0x3a2aa70158d4a1db),
        (0xda4af5980d888278, 0xda4a44c91ba516a6), (0x5f40f3619f24a4d8, 0x5ed7816e7690ee26),
        (0xe73ec3e9db3887fd, 0x6726db1a93189ea4), (0x20b3b81cfd5b9934, 0x204b619a0c3471bc),
        (0x985ca5019dd35954, 0x987e32f3664b9a2a), (0x5f420c8e0eaea21d, 0x5f063f3b2a4773f4),
        (0x374c986cb0087e18, 0x3758bb2a69db67d9), (0xea835c4ee0bc1173, 0x6aaaf12f31f601ec),
        (0x8e5e936bf3189df9, 0x0e5cce0894f0582c), (0x5f32299acdf3b9f7, 0x5f39f3746a2d4173),
    ],
}


def pi_dez(prec=80):
    with localcontext() as ctx:
        ctx.prec = prec + 10
        x2 = Decimal(1) / 25
        s, t, k = Decimal(0), Decimal(1) / 5, 0
        while t > Decimal(10) ** -(prec + 5):
            s += (t / (2 * k + 1)) * (1 if k % 2 == 0 else -1)
            t *= x2
            k += 1
        a = s
        x2 = Decimal(1) / 239 ** 2
        s, t, k = Decimal(0), Decimal(1) / 239, 0
        while t > Decimal(10) ** -(prec + 5):
            s += (t / (2 * k + 1)) * (1 if k % 2 == 0 else -1)
            t *= x2
            k += 1
        return 16 * a - 4 * s


def p_exp(s):
    out = list(SONDER)
    g = SplitMix(0x5eed0001)
    out += exponenten(g, -1074, 9, lambda e: 2 if e < -60 else n_(600, s))
    out += [from_bits(i) for i in range(1, n_(200, s) + 1)]
    for v in (1.0, -1.0):
        out += folge(v * 2.0 ** -53, n_(500, s), n_(500, s))
        out += folge(v, n_(1000, s), n_(1000, s))
    for x in (709.782712893384, -745.1332191019411, -708.3964185322641):
        out += folge(x, n_(2000, s), n_(2000, s))
    g = SplitMix(0x5eed0002)
    for _ in range(n_(15000, s)):
        k = g.below(268800) - 137600
        x = k * (LN2 / 128)
        out.append(from_bits(to_bits(x) + (g.below(7) - 3)) if x != 0 else 0.0)
    return out


def tabellenpunkte(g, je, faktor_bereich):
    """Stützstellen 1 + j/128 und ihre Mitten mal zufällige Zweierpotenz, je 5 Stellen daneben."""
    out = []
    for j in range(129):
        for mitte in (False, True):
            if mitte and j == 128:
                continue
            y = 1 + j / 128 + (1 / 256 if mitte else 0)
            for _ in range(je):
                out += folge(y * 2.0 ** faktor_bereich(g), 5, 5)
    return out


def p_log(s):
    out = list(SONDER) + [-0.5, -1e300, -5e-324]
    g = SplitMix(0x5eed0003)
    out += exponenten(g, -1074, 1023, n_(40, s), (False,))
    out += folge(1.0, n_(5000, s), n_(5000, s))
    g = SplitMix(0x5eed0004)
    for k in range(4, 53):
        w = 2.0 ** -k
        out += [1.0 + w * g.unif(-1, 1) for _ in range(n_(100, s))]
    out += [from_bits(i) for i in range(1, n_(1000, s) + 1)]
    out += folge(1.7976931348623157e308, n_(1000, s), 0)
    for x in (15 / 16, 17 / 16):
        out += folge(x, n_(400, s), n_(400, s))
    out += tabellenpunkte(SplitMix(0x5eed0005), max(1, s // 2) * 2, lambda g: g.below(2045) - 1022)
    return out


def p_log1p(s):
    out = list(SONDER) + [-0.5, -0.9375, 0.0625, -0.0625, -1e300, math.nextafter(-1.0, 0.0)]
    g = SplitMix(0x5eed0101)
    out += exponenten(g, -1074, 1023, n_(30, s), (False,))
    out += [-x for x in exponenten(g, -1074, -1, n_(15, s), (False,))]
    out += folge(-1.0, 0, n_(2000, s))[1:]
    for x in (0.0625, -0.0625, 2.0 ** -53, -2.0 ** -53):
        out += folge(x, n_(500, s), n_(500, s))
    g = SplitMix(0x5eed0102)
    out += gleich(g, -0.95, 3.0, n_(20000, s))
    out += gleich(g, -0.07, 0.07, n_(5000, s))
    out += [y - 1 for y in tabellenpunkte(SplitMix(0x5eed0103), max(1, s // 2), lambda g: g.below(12) - 1)]
    return out


def p_expm1(s):
    out = list(SONDER) + [-40.0, 709.782712893384, 710.0, -745.0, 0.0625, -0.0625]
    g = SplitMix(0x5eed0201)
    out += exponenten(g, -1074, 9, lambda e: 2 if e < -60 else n_(500, s))
    for x in (0.0625, -0.0625, 2.0 ** -54, -2.0 ** -54, -40.0, 709.782712893384, -LN2, -2 * LN2, 52.5 * LN2,
              53 * LN2):
        out += folge(x, n_(500, s), n_(500, s))
    g = SplitMix(0x5eed0202)
    for _ in range(n_(15000, s)):
        k = g.below(137600) - 7400
        x = k * (LN2 / 128)
        out.append(from_bits(to_bits(x) + (g.below(7) - 3)) if x != 0 else 0.0)
    out += gleich(g, -40.0, 40.0, n_(20000, s))
    return out


def p_tanh(s):
    out = list(SONDER) + [22.0, -22.0, 19.0, 2.0 ** -28]
    g = SplitMix(0x5eed0301)
    out += exponenten(g, -1074, 5, lambda e: 2 if e < -60 else n_(500, s))
    for x in (2.0 ** -28, 1 / 32, 22.0, 19.06, 18.5124):
        out += beide(folge(x, n_(500, s), n_(500, s)))
    g = SplitMix(0x5eed0302)
    out += gleich(g, -20.0, 20.0, n_(30000, s))
    return out


def p_logb(s, b):
    out = list(SONDER) + [-0.5, -1e300]
    g = SplitMix(0x5eed0400 + b)
    out += exponenten(g, -1074, 1023, n_(40, s), (False,))
    out += folge(1.0, n_(2500, s), n_(2500, s))
    for x in (15 / 16, 17 / 16):
        out += folge(x, n_(400, s), n_(400, s))
    out += tabellenpunkte(SplitMix(0x5eed0410 + b), max(1, s // 2) * 2, lambda g: g.below(2045) - 1022)
    if b == 2:
        out += [x for k in range(-1074, 1024) for x in folge(2.0 ** k, 1, 1)]
    else:
        with localcontext() as ctx:
            ctx.prec = 40
            p10 = [float(Decimal(10) ** k) for k in range(-323, 309)]
        out += [x for p in p10 for x in folge(p, 2, 2)]
    return out


def trig_stellen(g, n, kmax_bits):
    """doubles nahe k pi/64 (nächste Zahl zu k pi/64 und bis 3 Stellen daneben), |k| < 2^kmax_bits, beide Vorzeichen."""
    pi = pi_dez(60 + kmax_bits)
    out = []
    with localcontext() as ctx:
        ctx.prec = 60 + kmax_bits
        for _ in range(n):
            bits = 1 + g.below(kmax_bits)
            k = g.below(1 << bits) + 1
            x = float(Decimal(k) * pi / 64)
            if not math.isfinite(x):
                continue
            x = from_bits(to_bits(x) + (g.below(7) - 3))
            out.append(-x if g.below(2) else x)
    return out


def p_trig(s, name):
    out = list(SONDER) + [1e22, 1e300, 2.0 ** 1023, 0.0244140625, 2.0 ** -27, 2.0 ** 15]
    g = SplitMix(0x5eed0500 + EINS.index(name))
    out += exponenten(g, -1074, 1023, lambda e: n_(330, s) if -30 <= e <= 30 else n_(12, s))
    for x in (0.0244140625, 2.0 ** -27, 2.0 ** 15, math.pi / 4, math.pi / 2, math.pi):
        out += beide(folge(x, n_(250, s), n_(250, s)))
    out += trig_stellen(SplitMix(0x5eed0510 + EINS.index(name)), n_(10000, s), 21)
    out += trig_stellen(SplitMix(0x5eed0520 + EINS.index(name)), n_(4000, s), 1000)
    g = SplitMix(0x5eed0530 + EINS.index(name))
    out += gleich(g, -10.0, 10.0, n_(10000, s)) + gleich(g, -1e6, 1e6, n_(5000, s))
    return out


def p_atan(s):
    out = list(SONDER) + [256.0, 0.125, 2.0 ** -28, 2.0 ** 60, 2.0 ** 54]
    g = SplitMix(0x5eed0601)
    out += exponenten(g, -1074, 1023, lambda e: n_(400, s) if -10 <= e <= 10 else n_(16, s))
    for x in (0.125, 256.0, 2.0 ** -28, 1.0):
        out += beide(folge(x, n_(250, s), n_(250, s)))
    g = SplitMix(0x5eed0602)
    b0 = to_bits(0.125) >> 47
    for _ in range(n_(1000, s)):                                    # Mitten zwischen 6-Bit-Stützstellen
        c = from_bits(((b0 + g.below(352)) << 47) + (1 << 46))
        out += folge(c, 1, 1)
    out += gleich(g, -5.0, 5.0, n_(10000, s))
    return out


def p_asin(s):
    out = list(SONDER) + [math.nextafter(1.0, 0.0), 0.0625, 0.7578125, 0.5, 1.0 + 2.0 ** -52]
    g = SplitMix(0x5eed0701)
    out += exponenten(g, -1074, -1, lambda e: n_(1200, s) if e >= -30 else n_(4, s))
    out += beide(folge(1.0, n_(2000, s), 0)[1:])
    for x in (0.0625, 0.7578125, 0.5, 2.0 ** -28):
        out += beide(folge(x, n_(500, s), n_(500, s)))
    for j in range(4, 49):
        out += beide(folge((j + 0.5) / 64, n_(5, s), n_(5, s)))
    g = SplitMix(0x5eed0702)
    out += gleich(g, -1.0, 1.0, n_(10000, s))
    return out


def p_pow(s):
    sw = [0.0, -0.0, 1.0, -1.0, 0.5, -0.5, 2.0, -2.0, 3.0, -3.0, math.inf, -math.inf, math.nan, 5e-324, 1e300, 2.5,
          -2.5]
    out = [(a, b) for a in sw for b in sw]
    g = SplitMix(0x5eed1000)
    for _ in range(n_(50000, s)):
        out.append((exponent_punkt(g, g.below(80) - 40), exponent_punkt(g, g.below(16) - 8, g.below(2) == 1)))
    for _ in range(n_(15000, s)):
        out.append((g.unif(0.5, 2.0), g.unif(-1000.0, 1000.0)))
    for _ in range(n_(15000, s)):
        out.append((exponent_punkt(g, g.below(2098) - 1074), g.unif(-1.0, 1.0)))
    for grenze in (709.782712893384, -745.1332191019411, -708.3964185322641):   # Über-, Unterlauf, subnormal
        for _ in range(n_(4000, s)):
            x = g.unif(0.01, 1e10) if g.below(2) else exponent_punkt(g, g.below(200) - 100)
            lx = math.log(x)
            if abs(lx) < 1e-3:
                continue
            y = grenze / lx * (1 + g.unif(-1, 1) * 2.0 ** -(20 + g.below(30)))
            out.append((x, y))
    for _ in range(n_(5000, s)):                                    # negative Basis, ganzer Exponent
        out.append((-exponent_punkt(g, g.below(20) - 10), float(g.below(81) - 40)))
    for a in range(2, 21):                                         # exakte Fälle
        for b in range(-30, 31):
            out.append((float(a), float(b)))
    for k in range(-60, 61):
        for b in (0.5, 1.5, 2.5, -0.5, -1.5, 3.0, -3.0, 0.25):
            out.append((2.0 ** k, b))
    for yv in (0.5, -0.5, 1.0, -1.0, 2.0, -2.0, 3.0, 1 / 3):
        out += [(exponent_punkt(g, g.below(2098) - 1074), yv) for _ in range(n_(1000, s))]
    for _ in range(n_(3000, s)):                                    # x nahe 1, großes |y|
        x = from_bits(to_bits(1.0) + g.below(2001) - 1000)
        out.append((x, (1 if g.below(2) else -1) * 2.0 ** g.unif(10, 62)))
    return out


def p_hypot(s):
    sw = [0.0, -0.0, 1.0, -1.0, math.inf, -math.inf, math.nan, 5e-324, 1.7976931348623157e308, 2.2250738585072014e-308,
          3.0, 4.0]
    out = [(a, b) for a in sw for b in sw]
    g = SplitMix(0x5eed1001)
    for _ in range(n_(60000, s)):
        out.append((exponent_punkt(g, g.below(2098) - 1074, g.below(2) == 1),
                    exponent_punkt(g, g.below(2098) - 1074, g.below(2) == 1)))
    for _ in range(n_(20000, s)):
        e = g.below(2090) - 1070
        out.append((exponent_punkt(g, e, g.below(2) == 1), exponent_punkt(g, e + g.below(5) - 2, g.below(2) == 1)))
    for _ in range(n_(4000, s)):                                    # Verhältnis nahe 2^-30
        x = exponent_punkt(g, g.below(1000) - 500)
        out.append((x, x * 2.0 ** -30 * g.unif(0.9, 1.1)))
    for e in (500, 501, -500, -501, -1022, -1030, -1060):          # Skalierung, subnormales Ergebnis
        for _ in range(n_(800, s)):
            out.append((exponent_punkt(g, e), exponent_punkt(g, e - g.below(10))))
    for _ in range(n_(2000, s)):
        x = exponent_punkt(g, g.below(2098) - 1074)
        out.append((x, x))
    return out


def punkte(name, gross=False):
    s = 8 if gross else 1
    if name in ZWEI:
        out = p_pow(s) if name == "pow" else p_hypot(s)
        return out + [tuple(from_bits(b) for b in h) for h in HART.get(name, [])]
    f = {"exp": p_exp, "log": p_log, "log1p": p_log1p, "expm1": p_expm1, "tanh": p_tanh, "atan": p_atan,
         "asin": p_asin, "log2": lambda s: p_logb(s, 2), "log10": lambda s: p_logb(s, 10),
         "sin": lambda s: p_trig(s, "sin"), "cos": lambda s: p_trig(s, "cos"), "tan": lambda s: p_trig(s, "tan")}
    if name not in f:
        raise SystemExit("elem_punkte: unbekannte Funktion %s" % name)
    return f[name](s) + [from_bits(b) for b in HART.get(name, [])]


def sha(xs):
    h = hashlib.sha256()
    for x in xs:
        if isinstance(x, tuple):
            h.update(struct.pack("<dd", *x))
        else:
            h.update(struct.pack("<d", x))
    return h.hexdigest()


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("name")
    ap.add_argument("--gross", action="store_true")
    ap.add_argument("--bin", default=None)
    a = ap.parse_args(argv)
    xs = punkte(a.name, a.gross)
    if a.bin:
        with open(a.bin, "wb") as fh:
            for x in xs:
                fh.write(struct.pack("<dd", *x) if isinstance(x, tuple) else struct.pack("<d", x))
    print("%s: %d Punkte, sha256 %s" % (a.name, len(xs), sha(xs)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
