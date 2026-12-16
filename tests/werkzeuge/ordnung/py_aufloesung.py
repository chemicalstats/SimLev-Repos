#!/usr/bin/env python3
"""Namensauflösung der Python-Hülle vor und nach einem Umbauschritt (Prüfung namensaufloesung für Python; Schrittart huelle_zerlegen).

    py_aufloesung.py <python-ordner> <aus.tsv> [<modulnamen-datei>]     Tabelle eines Stands schreiben
    py_aufloesung.py vergleich <vorher.tsv> <nachher.tsv>               Unterschiede je Funktion (ohne Folgeänderungen)

Tabelle: je Funktion des Pakets simlev (Modulebene und Methoden, auch eingehüllt durch quiet_fp) qualname, Hash der
Befehlsfolge (Argumente aufgelöst: Namen von Paketmodulen und an Paketmodule gebundene lokale Namen vereinheitlicht,
Sprungziele als Befehlsnummer, Doppelbefehle einzeln, ohne Zeilennummern) mit und ohne Importgruppen, ob eingehüllt
(über alle Bindungen) und je globalem Namen, den der Code lädt, das aufgelöste Ziel (Funktion: qualname, Hash, eingehüllt;
Klasse: qualname; Modul: „Modul“; sonst Typ und Hash der Darstellung), dazu Modul.attr-Zugriffe mit ihrem Ziel.
Modulnamen (für die Vereinheitlichung): alle geladenen Module, register/umbenennung.tsv des Repos und die Datei.
Vergleich: CODE (Befehle geändert), IMPORT (nur Importgruppen), Q (Einhüllung) und geänderte Ziele; Ausgabe leer = gleich.
Nur Standardbibliothek.
"""
import sys

if len(sys.argv) > 1 and sys.argv[1] == "vergleich":
    sys.argv = sys.argv[1:]
    import sys, collections
    def lies(p):
        d = collections.defaultdict(list)
        for l in open(p, encoding="utf-8"):
            f = l.rstrip("\n").split("\t")
            if len(f) < 4: f += [""] * (4 - len(f))
            d[f[0]].append((f[1], f[2], f[3]))
        return d
    a, b = lies(sys.argv[1]), lies(sys.argv[2])
    geaendert = {q for q in set(a) | set(b) if sorted(a.get(q, [])) != sorted(b.get(q, []))}
    def kern(z):  # Ziel ohne Hash: Folgeänderungen ausblenden
        return ";".join(sorted(x.rsplit(":", 1)[0] if x.split("=", 1)[1].startswith("F:") and not x.endswith(":q") else x for x in z.split(";") if x))
    for q in sorted(geaendert):
        va, vb = a.get(q, []), b.get(q, [])
        if len(va) != len(vb): print("ANZAHL", q, len(va), len(vb)); continue
        for (ha, qa, za), (hb, qb, zb) in zip(sorted(va), sorted(vb)):
            sa = {x.split("=", 1)[0]: x.split("=", 1)[1] for x in za.split(";") if x}
            sb = {x.split("=", 1)[0]: x.split("=", 1)[1] for x in zb.split(";") if x}
            ziel = [k for k in set(sa) | set(sb) if (sa.get(k, "").rsplit(":", 1)[0] if sa.get(k, "").startswith("F:") else sa.get(k)) != (sb.get(k, "").rsplit(":", 1)[0] if sb.get(k, "").startswith("F:") else sb.get(k))]
            ziel = [k for k in ziel if not (sa.get(k, "").startswith("F:") and sb.get(k, "").startswith("F:") and sa[k].split(":")[1] == sb[k].split(":")[1] and sa[k].endswith(":q") == sb[k].endswith(":q"))]
            art = "" if ha == hb else ("IMPORT" if ha.split("/")[-1] == hb.split("/")[-1] else "CODE")
            if ha != hb or qa != qb or ziel: print(q, art, "Q" if qa != qb else "", {k: (sa.get(k), sb.get(k)) for k in ziel})
    sys.exit(0)

import bisect, dis, hashlib, importlib, re, inspect, os, pkgutil, sys, types

sys.dont_write_bytecode = True
ordner, aus = sys.argv[1], sys.argv[2]
sys.path.insert(0, ordner)
import simlev  # noqa: E402

mods = {"simlev": simlev}
for m in pkgutil.walk_packages(simlev.__path__, "simlev."):
    try: mods[m.name] = importlib.import_module(m.name)
    except Exception as e: print("Import fehlgeschlagen:", m.name, e); raise
ORDNER = os.path.abspath(ordner)
MODNAMEN = {n.split(".")[-1] for n in mods} | {n for n in mods}
_um = os.path.join(os.path.dirname(ORDNER), "register", "umbenennung.tsv")
if os.path.exists(_um):
    for _z in open(_um, encoding="utf-8").read().split("\n")[1:]:
        for _p in _z.split("\t")[:2]:
            if _p.startswith("python/simlev/") and _p.endswith(".py"): MODNAMEN.add(os.path.basename(_p)[:-3])
if len(sys.argv) > 3: MODNAMEN |= {z.strip() for z in open(sys.argv[3], encoding="utf-8") if z.strip()}


def norm(c):
    if isinstance(c, str) and (c in MODNAMEN or c.lstrip(".") in MODNAMEN or c.split(".")[-1] in MODNAMEN): return "<MOD>"
    return c


def ist_mod(g, n):
    m = g.get(n) if g is not None else None
    return isinstance(m, types.ModuleType) and (m.__name__ or "").startswith("simlev")


def ohne_importe(ins):
    """Befehle ohne Importgruppen (LOAD_CONST Stufe/Liste, IMPORT_NAME, IMPORT_FROM, folgendes STORE_*/POP_TOP)."""
    weg = set()
    for i, x in enumerate(ins):
        if x.opname == "IMPORT_NAME":
            weg |= {i, i - 1, i - 2}
            j = i + 1
            while j < len(ins) and (ins[j].opname in ("IMPORT_FROM", "POP_TOP") or ins[j].opname.startswith("STORE_")):
                weg.add(j)
                if ins[j].opname == "POP_TOP": break
                if ins[j].opname.startswith("STORE_") and ins[j - 1].opname == "IMPORT_NAME": break
                j += 1
    return [x for i, x in enumerate(ins) if i not in weg]


def modul_lokale(ins):
    """Lokale Namen, an die eine Importgruppe ein Paketmodul bindet (from . import _x as y)."""
    out = set()
    for i, x in enumerate(ins[:-1]):
        if x.opname == "IMPORT_FROM" and norm(x.argval) == "<MOD>" and ins[i + 1].opname.startswith("STORE_"):
            out.add(ins[i + 1].argval)
        if x.opname == "IMPORT_NAME" and norm(x.argval) == "<MOD>" and ins[i + 1].opname.startswith("STORE_"):
            out.add(ins[i + 1].argval)
    return out


DOPPEL = {"LOAD_FAST_LOAD_FAST": ("LOAD_FAST", "LOAD_FAST"), "STORE_FAST_STORE_FAST": ("STORE_FAST", "STORE_FAST"),
          "STORE_FAST_LOAD_FAST": ("STORE_FAST", "LOAD_FAST")}


def codehash(co, g=None, imp=True, aussen=frozenset()):
    """Befehlsfolge mit aufgelösten Argumenten (Namen von Paketmodulen vereinheitlicht, Sprungziele als Befehlsnummer,
    Doppelbefehle einzeln, LOAD_FAST_CHECK wie LOAD_FAST); imp=False: ohne Importgruppen, an Paketmodule gebundene
    lokale Namen vereinheitlicht."""
    h = hashlib.sha256()
    ins = alle_ins = list(dis.get_instructions(co))
    lok = set(aussen)
    if not imp: lok |= modul_lokale(ins); ins = ohne_importe(ins)
    # Klassenrumpf (3.13): __firstlineno__ ist eine Zeilennummer
    ins = [x for i, x in enumerate(ins) if not (x.opname == "LOAD_CONST" and i + 1 < len(ins)
                                                and ins[i + 1].argval == "__firstlineno__")]
    nr, k = {}, 0
    for x in ins:
        nr[x.offset] = k; k += 2 if x.opname in DOPPEL else 1
    alle_off = [y.offset for y in alle_ins]
    def name(v):
        return "<MOD>" if ist_mod(g, v) or v in lok else norm(v)
    for x in ins:
        a = x.argval
        if isinstance(a, types.CodeType): a = codehash(a, g, imp, frozenset(lok))
        elif getattr(x, "jump_target", None) is not None:
            k_ = bisect.bisect_left(alle_off, x.jump_target)       # Ziel auch zwischen Befehlen: nächster Befehl
            while k_ < len(alle_ins) and alle_ins[k_].offset not in nr: k_ += 1
            a = "J%s" % (nr[alle_ins[k_].offset] if k_ < len(alle_ins) else "E")
        if x.opname in DOPPEL:
            for op, v in zip(DOPPEL[x.opname], a): h.update(f"{op}|{name(v)!r};".encode())
            continue
        if isinstance(a, str) and not a.startswith("J") or (isinstance(a, str) and x.argval == a): a = name(a)
        elif isinstance(a, (tuple, frozenset)): a = repr(tuple(name(v) if isinstance(v, str) else v
                                                         for v in (sorted(a, key=repr) if isinstance(a, frozenset) else a)))
        op = "LOAD_FAST" if x.opname == "LOAD_FAST_CHECK" else x.opname     # Prüfvariante: gleiche Wirkung
        h.update(f"{op}|{a!r};".encode())
    return h.hexdigest()[:16]


def alle_namen(co):
    """Globale Namen, die der Code lädt oder setzt (LOAD/STORE/DELETE_GLOBAL, LOAD_NAME; auch eingeschachtelt)."""
    s = {x.argval for x in dis.get_instructions(co)
         if x.opname in ("LOAD_GLOBAL", "STORE_GLOBAL", "DELETE_GLOBAL", "LOAD_NAME", "LOAD_FROM_DICT_OR_GLOBALS")}
    for c in co.co_consts:
        if isinstance(c, types.CodeType): s |= alle_namen(c)
    return s


def modattr(co, g):
    """Modul.attr: LOAD_GLOBAL eines Moduls, gefolgt von LOAD_ATTR; Ziel des Attributs."""
    out = set(); ins = list(dis.get_instructions(co))
    for a, b in zip(ins, ins[1:]):
        if a.opname == "LOAD_GLOBAL" and b.opname in ("LOAD_ATTR", "LOAD_METHOD"):
            m = g.get(a.argval)
            if isinstance(m, types.ModuleType) and (m.__name__ or "").startswith("simlev"):
                out.add(f"<MOD>.{b.argval}=" + (desc(getattr(m, b.argval)) if hasattr(m, b.argval) else "FEHLT"))
    for c in co.co_consts:
        if isinstance(c, types.CodeType): out |= modattr(c, g)
    return out


def unwrap(f):
    while hasattr(f, "__wrapped__"): f = f.__wrapped__
    return f


def desc(o):
    if isinstance(o, types.ModuleType): return "Modul"
    if callable(o) and not isinstance(o, type):
        u = unwrap(o)
        if isinstance(u, types.FunctionType):
            return "F:" + u.__qualname__ + ":" + codehash(u.__code__, u.__globals__) + (":q" if getattr(o, "_simlev_quiet_fp", False) else "")
        return "A:" + type(o).__name__ + ":" + getattr(o, "__qualname__", getattr(o, "__name__", "?"))
    if isinstance(o, type): return "C:" + o.__qualname__
    def kan(x):                        # Behälter mit vereinheitlichten Modulnamen, Mengen sortiert
        if isinstance(x, dict): return "{" + ",".join(f"{kan(k)}:{kan(v)}" for k, v in x.items()) + "}"
        if isinstance(x, (set, frozenset)): return "set(" + ",".join(sorted(kan(v) for v in x)) + ")"
        if isinstance(x, (list, tuple)): return "[" + ",".join(kan(v) for v in x) + "]"
        if isinstance(x, str): return repr(norm(x.replace(ORDNER, "<ORDNER>")))
        try: return re.sub(r" at 0x[0-9a-f]+", "", repr(x))
        except Exception: return type(x).__name__
    r = kan(o) if isinstance(o, (dict, tuple, frozenset, str, int, float, bool, type(None))) else type(o).__name__
    return "O:" + type(o).__name__ + ":" + hashlib.sha256(r.encode(errors="replace")).hexdigest()[:12]


zeilen = []
gesehen = set()
qflag = {}                             # je Funktion: eingehüllt (q) bzw. roh (r) gebunden, über alle Bindungen
def nimm(f, wo):
    u = unwrap(f)
    if not isinstance(u, types.FunctionType): return
    if not (u.__module__ or "").startswith("simlev"): return
    qflag.setdefault(id(u), set()).add("q" if getattr(f, "_simlev_quiet_fp", False) else "r")
    if id(u) in gesehen: return
    gesehen.add(id(u))
    g = u.__globals__
    ziele = sorted(f"{n}={desc(g[n])}" for n in alle_namen(u.__code__) if n in g and norm(n) != "<MOD>" and not ist_mod(g, n))
    ziele += sorted(modattr(u.__code__, g))
    zeilen.append([u.__qualname__, codehash(u.__code__, g) + "/" + codehash(u.__code__, g, False), id(u), ";".join(ziele)])


for name, m in sorted(mods.items()):
    for k, v in sorted(vars(m).items()):
        if isinstance(v, type) and (v.__module__ or "").startswith("simlev"):
            for mk, mv in sorted(vars(v).items()):
                if isinstance(mv, (staticmethod, classmethod)): mv = mv.__func__
                if isinstance(mv, property):
                    for x in (mv.fget, mv.fset, mv.fdel):
                        if x: nimm(x, name)
                elif callable(mv): nimm(mv, name)
        elif callable(v): nimm(v, name)
zeilen = sorted("\t".join([q, h, "".join(sorted(qflag[i])), z]) for q, h, i, z in zeilen)
open(aus, "w", encoding="utf-8").write("\n".join(zeilen) + "\n")
print(len(zeilen), "Funktionen", len(mods), "Module")
