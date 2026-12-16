#!/usr/bin/env python3
"""Aufrufstellen der Bindungen (Julia, R, Python) gegen die C-Deklarationen der gerufenen Kernfunktionen prüfen.

    bindung_pruefen.py --repo <repo> [--check] [--aus <tsv>]

Deklarationen  sl_* aus core/slc.h und core/slc_*.h, simlev_c_* (extern "C") aus core/cabi_*.cpp und core/cabi_iho.h;
               je Funktion Rückgabetyp und Parameter (Name, C-Typ), Funktionszeiger-Parameter, variadische Enden.
Julia          jede ccall-Stelle auf LIBSLC in julia/src/**/*.jl (Parser jl_ccall.jl): Symbol deklariert, Zahl der
               Typen = Zahl der Parameter = Zahl der Argumente, Typ je Position und Rückgabetyp nach der Typtabelle
               (unbekannte Typen sind ein eigener Befund); Symbole aus Schleifen `for (…, c) in ((…, :sl_x), …)` mit
               `$(QuoteNode(c))` je Symbol. Dazu jeder Aufruf SLib.<f>(…) gegen die Parameterzahl der
               Bindungsfunktion <f> in julia/src/b_*.jl.
R              jede .Call-Funktion SEXP C_x(SEXP …) in r/src/b_*.cpp gegen Deklaration und Registrierung in
               r/src/init.cpp und gegen jede Stelle .Call(C_x, …) in r/R/*.R; jeder Aufruf einer sl_*-Funktion in
               r/src/b_*.cpp und r/src/huelle_r.h gegen die Parameterzahl.
Python         jeder Aufruf einer sl_*-Funktion in python/src/_ext*.cpp und _ext*.h gegen die Parameterzahl; jede
               Funktion der Methodentabellen (PyMethodDef) gegen ihre Aufrufe _ext.<name>(…) in python/simlev/**/*.py
               (Einheiten des Formats von PyArg_ParseTuple, optionaler Teil nach |; METH_NOARGS 0, METH_O 1).
C-ABI          simlev_c_* ohne ccall-Stelle werden als Hinweis gelistet (kein Befund).
Was sich nicht sicher zählen lässt (Makro mit Komma oder __VA_ARGS__ im Argument, *args, .Call(fun, …), Verweis
ohne Aufruf), steht als „nicht geprüft“ mit Stelle in der Ausgabe. Ausnahmen: bindung_pruefen_erlaubt.tsv (Spalten
datei, symbol, grund) im Ordner des Werkzeugs; ein Befund mit gleicher Datei und gleichem Symbol gilt als erlaubt.
Ausgabe: Zusammenfassung je Sprache und Art, Befunde einzeln; --aus: TSV aller Stellen (sprache, datei, zeile,
symbol, art, ergebnis, einzelheit); --check: Ende 1 bei Befunden. Julia aus SIMLEV_JULIA (sonst julia), unter der
Sperre SIMLEV_JULIA_SPERRE, wenn gesetzt. Nur Standardbibliothek.
"""
import argparse, ast, collections, csv, glob, os, re, subprocess, sys, time

sys.dont_write_bytecode = True
HIER = os.path.dirname(os.path.abspath(__file__))
JULIA = os.environ.get("SIMLEV_JULIA", "julia")
SPERRE_JL = ["flock", os.environ["SIMLEV_JULIA_SPERRE"]] if os.environ.get("SIMLEV_JULIA_SPERRE") else []
ERLAUBT = os.path.join(HIER, "bindung_pruefen_erlaubt.tsv")
OK, BEFUND, OFFEN, HINWEIS, ERL = "ok", "befund", "nicht geprüft", "hinweis", "erlaubt"
KLAMMER = {"(": ")", "[": "]", "{": "}"}

# ── Text: Kommentare und Zeichenketten ausblenden (gleiche Länge, Zeilenumbrüche bleiben) ──────────────────────────


def blenden(s, art):
    """Kommentare und den Inhalt von Zeichenketten durch Leerzeichen ersetzen; art 'c' oder 'r'. Die Anführungszeichen
    bleiben stehen, Positionen und Zeilen bleiben gleich."""
    out, i, n = list(s), 0, len(s)
    def leer(a, e):
        for k in range(a, e):
            if out[k] != "\n": out[k] = " "
    while i < n:
        c = s[i]
        if art == "c" and s.startswith("//", i):
            e = s.find("\n", i); e = n if e < 0 else e; leer(i, e); i = e
        elif art == "c" and s.startswith("/*", i):
            e = s.find("*/", i + 2); e = n if e < 0 else e + 2; leer(i, e); i = e
        elif art == "r" and c == "#":
            e = s.find("\n", i); e = n if e < 0 else e; leer(i, e); i = e
        elif c in "\"'" or (art == "r" and c == "`"):
            if art == "c" and c == "'" and i > 0 and s[i - 1].isalnum():   # Zifferntrenner 1'000
                i += 1; continue
            k = i + 1
            while k < n and s[k] != c:
                k += 2 if s[k] == "\\" else 1
            leer(i + 1, min(k, n)); i = k + 1
        else:
            i += 1
    return "".join(out)


def klammer(t, i):
    """t[i] ist eine öffnende Klammer: (Ende, [(a, e) der Teile zwischen Kommas auf erster Ebene]); None, wenn offen."""
    tiefe, teile, a, k = 0, [], i + 1, i
    while k < len(t):
        c = t[k]
        if c in KLAMMER: tiefe += 1
        elif c in ")]}":
            tiefe -= 1
            if tiefe == 0:
                teile.append((a, k)); return k, teile
        elif c == "," and tiefe == 1:
            teile.append((a, k)); a = k + 1
        k += 1
    return None


def zeile(t, i): return t.count("\n", 0, i) + 1


def lesen(p): return open(p, encoding="utf-8").read()


# ── C-Deklarationen ─────────────────────────────────────────────────────────────────────────────────────────────────

ATTR = re.compile(r"\b(SL_NOTHROW|SIMLEV_C_EXPORT|static|inline|extern|__attribute__\s*\(\(.*?\)\))\s*|\"\s*\"\s*")


def c_typ(t):
    """C-Typ vereinheitlicht: ohne const/volatile/restrict/struct, Sterne angehängt ('const double *' -> 'double*')."""
    t = re.sub(r"\b(const|volatile|restrict|__restrict__|__restrict|struct|enum)\b", " ", t)
    sterne = t.count("*") + t.count("[]")
    t = re.sub(r"[*&]|\[\s*\w*\s*\]", " ", t)
    return " ".join(t.split()) + "*" * sterne


TYPWORT = {"void", "char", "short", "int", "long", "float", "double", "signed", "unsigned", "bool", "_Bool", "const",
           "sl_ctx", "sl_rng"}
FNTYP = set()   # Typnamen von Funktionszeigern (typedef … (*name)(…)), gefüllt von c_kern


def c_param(p):
    """Ein Parameter: (Name, C-Typ). Funktionszeiger als ('f', 'fnptr'), '...' als ('...', '...')."""
    p = " ".join(p.split()); p = re.sub(r"\s*=.*$", "", p)
    if p == "...": return ("...", "...")
    m = re.match(r"^(.*?)\(\s*\*\s*(\w*)\s*\)\s*\((.*)\)$", p)
    if m: return (m.group(2), "fnptr")
    m = re.match(r"^(.*?[\s*&])(\w+)\s*((\[\s*\w*\s*\])*)$", p)
    if m and c_typ(m.group(1)) and m.group(2) not in TYPWORT | FNTYP and \
            not re.fullmatch(r"u?int\d+_t|size_t|ptrdiff_t|ssize_t", m.group(2)):
        return (m.group(2), c_typ(m.group(1) + "*" * m.group(3).count("[")))
    return ("", c_typ(p))


def deklarationen_lesen(text, datei, muster, decl):
    """Oberste Anweisungen einer Datei durchgehen; Funktionsdeklarationen und -definitionen mit Namen nach muster."""
    t = blenden(text, "c")
    t = re.sub(r"(?m)^[ \t]*#(?:[^\n]*\\\n)*[^\n]*", lambda m: re.sub(r"[^\n]", " ", m.group(0)), t)
    i, a, n = 0, 0, len(t)
    def anweisung(a, e):
        s = t[a:e]
        if re.match(r"\s*(typedef|template|using|namespace|class|struct\s+\w*\s*\{)\b", s): return
        m = re.search(r"\b(" + muster + r")\s*\(", s)
        if not m: return
        k = klammer(s, m.end() - 1)
        if k is None: return
        vor = ATTR.sub(" ", s[:m.start()]).strip()
        if not vor or re.search(r"[=(]", vor): return
        nach = ATTR.sub(" ", s[k[0] + 1:]).strip()
        if nach not in ("", ";", "noexcept", "noexcept;"): return
        ps = [s[x:y].strip() for x, y in k[1]]
        ps = [] if ps in ([""], ["void"]) else [c_param(p) for p in ps]
        decl.setdefault(m.group(1), dict(name=m.group(1), rt=c_typ(vor), par=ps, datei=datei,
                                          zeile=zeile(t, a + m.start())))
    while i < n:
        c = t[i]
        if c == ";":
            anweisung(a, i + 1); a = i + 1
        elif c == "{":
            kopf = t[a:i]
            if re.search(r"(\bextern\s+\"\s*\"\s*|\bnamespace\b[\w\s:]*)$", kopf):   # durchlässig
                a = i + 1
            elif re.search(r"\)\s*(const|noexcept|SL_NOTHROW|override|\s)*$", kopf):  # Funktionsrumpf
                k = klammer(t, i); e = k[0] if k else n - 1
                anweisung(a, i); a = i = e + 1; continue
            else:
                k = klammer(t, i); i = k[0] if k else n - 1   # struct, enum, Feldwert: bis zum ';'
        elif c == "}":
            a = i + 1
        i += 1


def c_kern(repo):
    decl = {}
    for p in [os.path.join(repo, "core/slc.h")] + sorted(glob.glob(os.path.join(repo, "core/slc_*.h"))):
        FNTYP.update(re.findall(r"\btypedef\s+[\w\s*]+\(\s*\*\s*(\w+)\s*\)\s*\(", blenden(lesen(p), "c")))
    for p in [os.path.join(repo, "core/slc.h")] + sorted(glob.glob(os.path.join(repo, "core/slc_*.h"))):
        deklarationen_lesen(lesen(p), os.path.relpath(p, repo), r"sl_\w+", decl)
    for p in sorted(glob.glob(os.path.join(repo, "core/cabi_*.cpp"))) + [os.path.join(repo, "core/cabi_iho.h")]:
        if os.path.exists(p): deklarationen_lesen(lesen(p), os.path.relpath(p, repo), r"simlev_c_\w+", decl)
    return decl


def spanne(d):
    """(kleinste, größte) Argumentzahl; größte None bei variadischen Funktionen."""
    ps = d["par"]
    return (len(ps) - 1, None) if ps and ps[-1][1] == "..." else (len(ps), len(ps))


def passt_zahl(k, sp): return k >= sp[0] and (sp[1] is None or k <= sp[1])


def zahl_text(sp):
    return str(sp[0]) if sp[0] == sp[1] else ("mindestens %d" % sp[0] if sp[1] is None else "%d bis %d" % sp)


# ── Aufrufe von C-Funktionen in C/C++-Quellen (R und Python) ────────────────────────────────────────────────────────


def makros(texte):
    """Funktionsartige Makros: Name -> (Parameter, Ersetzung); die letzte Definition gilt."""
    m = {}
    for t in texte:
        t = blenden(t, "c")
        for x in re.finditer(r"(?m)^[ \t]*#\s*define\s+(\w+)\(([^)]*)\)((?:[^\n]*\\\n)*[^\n]*)", t):
            m[x.group(1)] = ([y.strip() for y in x.group(2).split(",")],
                             " ".join(x.group(3).replace("\\\n", " ").split()))
    return m


def makro_zahl(x, mk):
    """Zahl der Argumente, die ein Argument x ergibt: 1, die Zahl nach Ersetzen eines Makros, None wenn unsicher."""
    if "__VA_ARGS__" in x: return None
    m = re.fullmatch(r"(\w+)\s*\((.*)\)", x, re.S)
    if not m or m.group(1) not in mk: return 1
    ps, rumpf = mk[m.group(1)]
    if "__VA_ARGS__" in rumpf or "..." in ps or "#" in rumpf: return None
    kl = klammer("(" + m.group(2) + ")", 0); werte = [m.group(2)[a - 1:e - 1].strip() for a, e in kl[1]]
    if len(werte) != len(ps): return None
    for p_, w in zip(ps, werte): rumpf = re.sub(r"\b%s\b" % re.escape(p_), lambda _: w, rumpf)
    kl = klammer("(" + rumpf + ")", 0)
    return sum(makro_zahl(rumpf[a - 1:e - 1].strip(), {}) or 0 for a, e in kl[1]) if kl else None


def c_aufrufe(repo, sprache, art, dateien, decl, erg, koepfe):
    """Jeder Aufruf name(…) einer deklarierten sl_*-Funktion: Zahl der Argumente gegen die Deklaration (Makros der
    Datei und der Köpfe koepfe ersetzt)."""
    allg = makros(lesen(p) for p in koepfe)
    for p in dateien:
        roh = lesen(p); t = blenden(roh, "c"); rel = os.path.relpath(p, repo); mk = dict(allg, **makros([roh]))
        for m in re.finditer(r"(?<![\w.>:])(sl_\w+)\b", t):
            name = m.group(1)
            if name not in decl: continue
            k = m.end()
            while k < len(t) and t[k] in " \t\n": k += 1
            z = zeile(t, m.start())
            if k >= len(t) or t[k] != "(":
                erg.append((sprache, rel, z, name, art, OFFEN, "Verweis ohne Aufruf (Zeiger)")); continue
            vor = re.search(r"(\w+)\s*[*&]*\s*$", t[max(0, m.start() - 80):m.start()])
            if vor and vor.group(1) not in ("return", "else", "do", "case") and \
                    not re.search(r"[=(,;{}!&|?:<>+\-/%]\s*$", t[max(0, m.start() - 80):m.start()]):
                continue   # Deklaration in der Hülle
            kl = klammer(t, k)
            if kl is None:
                erg.append((sprache, rel, z, name, art, OFFEN, "Klammer nicht geschlossen")); continue
            args = [t[a:e].strip() for a, e in kl[1]]
            args = [] if args == [""] else args
            zahlen = [makro_zahl(x, mk) for x in args]
            sp = spanne(decl[name]); n = sum(x or 0 for x in zahlen)
            mak = " (Makro ersetzt)" if any(x != 1 for x in zahlen) else ""
            if None in zahlen:
                x = args[zahlen.index(None)]
                erg.append((sprache, rel, z, name, art, OFFEN, "Argument aus Makro: " + " ".join(x.split())[:60]))
            elif passt_zahl(n, sp):
                erg.append((sprache, rel, z, name, art, OK, "%d Argumente%s" % (n, mak)))
            else:
                erg.append((sprache, rel, z, name, art, BEFUND, "%d Argumente%s, Deklaration %s (%s:%d)" %
                            (n, mak, zahl_text(sp), decl[name]["datei"], decl[name]["zeile"])))


# ── Julia ───────────────────────────────────────────────────────────────────────────────────────────────────────────

JL_SKALAR = {"Cint": "i32", "Int32": "i32", "Cuint": "u32", "UInt32": "u32", "Int64": "i64", "Clonglong": "i64",
             "UInt64": "u64", "Culonglong": "u64", "Csize_t": "size", "Cssize_t": "ssize", "Cptrdiff_t": "ssize",
             "Cdouble": "f64", "Float64": "f64", "Cfloat": "f32", "Float32": "f32", "UInt8": "u8", "Cuchar": "u8",
             "Cchar": "char", "Int8": "i8", "Cvoid": "void", "Cstring": "char*", "Clong": "long",
             # Julia-Strukturen mit dem Speicherbild einer C-Struktur
             "Stream": "sl_rng", "NTuple{4,UInt64}": "sl_rng", "Letf": "sl_letf", "OptCtrl": "sl_opt_ctrl"}
C_SKALAR = {"int": "i32", "int32_t": "i32", "signed": "i32", "signed int": "i32", "unsigned": "u32",
            "unsigned int": "u32", "uint32_t": "u32", "int64_t": "i64", "long long": "i64", "long long int": "i64",
            "uint64_t": "u64", "unsigned long long": "u64", "size_t": "size", "ptrdiff_t": "ssize", "ssize_t": "ssize",
            "double": "f64", "float": "f32", "char": "char", "unsigned char": "u8", "uint8_t": "u8",
            "signed char": "i8", "int8_t": "i8", "void": "void", "long": "long", "sl_rng": "sl_rng",
            "sl_letf": "sl_letf",
            "sl_opt_ctrl": "sl_opt_ctrl"}
STRUKTUR = {"sl_rng", "sl_letf", "sl_opt_ctrl"}   # Zeiger darauf auch als Ptr{Cvoid} (C_NULL, Handle)


def jl_typ(t):
    """Julia-Typ -> kanonische Form ('f64', 'f64*', 'void*') oder None (unbekannt)."""
    t = re.sub(r"\s+", "", t); t = re.sub(r"\b(?:\w+\.)+(\w+)", r"\1", t)
    m = re.fullmatch(r"(Ptr|Ref)\{(.+)\}", t)
    if m:
        x = jl_typ(m.group(2))
        return None if x is None else x + "*"
    return JL_SKALAR.get(t)


def c_kanon(t):
    """C-Typ (vereinheitlicht) -> kanonische Form; Funktionszeiger 'fnptr'; opake Strukturen 'opak*'; sonst None."""
    if t == "fnptr" or t in FNTYP: return "fnptr"
    s = len(t) - len(t.rstrip("*")); b = t.rstrip("*").strip()
    if b in C_SKALAR: return C_SKALAR[b] + "*" * s
    if s and re.fullmatch(r"\w+", b): return "opak" + "*" * s   # sl_ctx, Handles: nur über Zeiger
    return None


def jl_passt(j, c):
    """Julia-Typ j zum C-Typ c: (ok, Grund)."""
    kj, kc = jl_typ(j), c_kanon(c)
    if kj is None: return False, "Typ unbekannt: %s" % j
    if kc is None: return False, "Typ unbekannt (C): %s" % c
    if kj == kc: return True, ""
    if kj == "void*" and (kc in ("fnptr", "opak*", "void*") or kc.rstrip("*") in STRUKTUR and kc.count("*") == 1):
        return True, ""
    zeichen = lambda k: k.rstrip("*") in ("u8", "char", "i8")   # char, unsigned char, UInt8, Cstring je Stufe
    if zeichen(kj) and zeichen(kc) and kj.count("*") == kc.count("*") > 0: return True, ""
    return False, "%s statt %s" % (j, c)


def jl_parser(dateien):
    r = subprocess.run([*SPERRE_JL, JULIA, "--startup-file=no", os.path.join(HIER, "jl_ccall.jl"), *dateien],
                       capture_output=True, text=True, env=dict(os.environ, LC_ALL="C.UTF-8", JULIA_PKG_OFFLINE="true"))
    if r.returncode: sys.exit("Abbruch: Julia-Parser: " + r.stderr[-1500:])
    return [z.split("\t") for z in r.stdout.split("\n") if z]


def schleifen_symbole(text, pos, var):
    """Symbole einer umgebenden Schleife `for (…, var) in ((…, :sym), …)` vor Byteposition pos; None, wenn keine."""
    vor = text[:pos]
    for m in reversed(list(re.finditer(rb"for\s*\(([^)]*)\)\s*in\s*\(", vor))):
        namen = [x.strip() for x in m.group(1).decode().split(",")]
        if var not in namen: continue
        k = klammer(vor.decode("utf-8", "replace"), len(vor[:m.end() - 1].decode("utf-8", "replace")))
        if k is None: return None
        s = vor.decode("utf-8", "replace")
        tup = [s[a:e].strip() for a, e in k[1]]
        syms = []
        for x in tup:
            teile = [y.strip() for y in x.strip("() ").split(",")]
            if len(teile) != len(namen) or not teile[namen.index(var)].startswith(":"): return None
            syms.append(teile[namen.index(var)][1:])
        return syms
    return None


def julia(repo, decl, erg):
    dateien = sorted(glob.glob(os.path.join(repo, "julia/src/**/*.jl"), recursive=True))
    zeilen = jl_parser(dateien)
    roh = {p: open(p, "rb").read() for p in dateien}
    stueck = lambda p, a, e: roh[p][int(a) - 1:int(e)].decode("utf-8")
    jz = lambda p, a: roh[p].count(b"\n", 0, int(a) - 1) + 1
    bindung, gerufen = {}, collections.Counter()
    for f in zeilen:
        if f[0] != "CCALL" or not f[5].endswith("LIBSLC"): continue
        p, a, sym = f[1], f[2], f[4]; rel = os.path.relpath(p, repo); z = jz(p, a)
        rt = " ".join(stueck(p, f[6], f[7]).split()); ty = stueck(p, f[8], f[9]).strip()
        args = [x for x in f[10].split(",") if x]
        if os.path.basename(p).startswith("b_"):   # Bindungsfunktion: Zahl der Parameter für SLib.<f>(…)
            k = re.findall(r"function\s+(\w+)\s*\(([^)]*)\)", roh[p][:int(a)].decode("utf-8"))[-1]
            bindung[k[0]] = (len([x for x in k[1].split(",") if x.strip()]), sym.lstrip(":"))
        m = re.fullmatch(r"\$\(QuoteNode\((\w+)\)\)", sym)
        syms = schleifen_symbole(roh[p], int(a) - 1, m.group(1)) if m else [sym.lstrip(":")] if sym.startswith(":") \
            else None
        if not syms:
            erg.append(("julia", rel, z, sym, "ccall", OFFEN, "Symbol nicht auflösbar")); continue
        if not (ty.startswith("(") and ty.endswith(")")):
            erg.append(("julia", rel, z, sym, "ccall", OFFEN, "Typliste kein Tupel: " + ty[:40])); continue
        kl = klammer(ty, 0); typen = [ty[x:y].strip() for x, y in kl[1]]
        typen = [x for x in typen if x]
        splat = any(stueck(p, *x.split(":")).rstrip().endswith("...") for x in args)
        for s in syms:
            gerufen[s] += 1
            art = "ccall" if len(syms) == 1 else "ccall-schleife"
            if s not in decl:
                erg.append(("julia", rel, z, s, art, BEFUND, "keine C-Deklaration")); continue
            d = decl[s]; mangel = []
            if len(typen) != len(d["par"]):
                mangel.append("%d Typen, Deklaration %d Parameter (%s:%d)" % (len(typen), len(d["par"]), d["datei"],
                                                                            d["zeile"]))
            if not splat and len(args) != len(typen):
                mangel.append("%d Argumente zu %d Typen" % (len(args), len(typen)))
            if len(typen) == len(d["par"]):
                for i, (j, (pn, c)) in enumerate(zip(typen, d["par"])):
                    ok, grund = jl_passt(j, c)
                    if not ok: mangel.append("Position %d (%s): %s" % (i + 1, pn or "?", grund))
            ok, grund = jl_passt(rt, d["rt"])
            if not ok: mangel.append("Rückgabe: " + grund)
            if mangel: erg.append(("julia", rel, z, s, art, BEFUND, "; ".join(mangel)))
            elif splat: erg.append(("julia", rel, z, s, art, OFFEN, "Typen passen; Argumente mit ... nicht gezählt"))
            else: erg.append(("julia", rel, z, s, art, OK, "%d Parameter" % len(typen)))
    for f in zeilen:
        if f[0] != "BAUFRUF": continue
        name = f[4].split(".")[-1]
        if name not in bindung: continue
        p = f[1]; rel = os.path.relpath(p, repo); z = jz(p, f[2]); args = [x for x in f[5].split(",") if x]
        k, sym = bindung[name]
        if any(stueck(p, *x.split(":")).rstrip().endswith("...") for x in args):
            erg.append(("julia", rel, z, sym, "slib-aufruf", OFFEN, "Argumente mit ...")); continue
        erg.append(("julia", rel, z, sym, "slib-aufruf", OK if len(args) == k else BEFUND, "%d Argumente" % len(args)
                    + ("" if len(args) == k else ", Bindungsfunktion %s hat %d" % (name, k))))
    return gerufen


# ── R ───────────────────────────────────────────────────────────────────────────────────────────────────────────────


def r(repo, decl, erg):
    src = os.path.join(repo, "r/src")
    defs = {}
    for p in sorted(glob.glob(os.path.join(src, "b_*.cpp"))):
        t = blenden(lesen(p), "c"); rel = os.path.relpath(p, repo)
        for m in re.finditer(r"(?m)^\s*(?:extern\s+\"\s*\"\s*)?SEXP\s+(C_\w+)\s*\(", t):
            k = klammer(t, m.end() - 1)
            if k is None or not re.match(r"\s*\{", t[k[0] + 1:]): continue
            ps = [t[a:e].strip() for a, e in k[1]]
            defs[m.group(1)] = (0 if ps in ([""], ["void"]) else len(ps), rel, zeile(t, m.start(1)))
    init = os.path.join(src, "init.cpp"); ti = blenden(lesen(init), "c"); ri = lesen(init)
    ext, reg = {}, {}
    for m in re.finditer(r"\bextern\s+SEXP\s+(C_\w+)\s*\(", ti):
        k = klammer(ti, m.end() - 1); ps = [ti[a:e].strip() for a, e in k[1]]
        ext[m.group(1)] = (0 if ps in ([""], ["void"]) else len(ps), zeile(ti, m.start()))
    for m in re.finditer(r"\{\s*\"(\w*)\"\s*,\s*(?:AUS\(\s*(C_\w+)\s*\)|\(DL_FUNC\)\s*&?\s*(C_\w+))\s*,\s*(-?\d+)\s*\}",
                         ri):
        cn = m.group(2) or m.group(3); z = zeile(ri, m.start())
        if ti[m.start():m.start() + 1] != "{": continue   # im Kommentar
        reg.setdefault(m.group(1), (cn, int(m.group(4)), z))
        mangel = []
        if cn != "C_" + m.group(1): mangel.append("Name %s zu Funktion %s" % (m.group(1), cn))
        if cn not in defs: mangel.append("keine Definition in r/src/b_*.cpp")
        elif defs[cn][0] != int(m.group(4)): mangel.append("registriert %s, Definition %d (%s:%d)" % (
            m.group(4), *defs[cn]))
        if cn not in ext: mangel.append("keine Deklaration extern SEXP in init.cpp")
        elif ext[cn][0] != int(m.group(4)):
            mangel.append("registriert %s, Deklaration %d (Zeile %d)" % (m.group(4), *ext[cn]))
        erg.append(("r", "r/src/init.cpp", z, cn, "registrierung", BEFUND if mangel else OK,
                    "; ".join(mangel) or "%s Argumente" % m.group(4)))
    for cn, (k, rel, z) in sorted(defs.items()):
        if not any(v[0] == cn for v in reg.values()):
            erg.append(("r", rel, z, cn, "registrierung", BEFUND, "Definition ohne Registrierung in init.cpp"))
    for p in sorted(glob.glob(os.path.join(repo, "r/R/*.R"))):
        t = blenden(lesen(p), "r"); rel = os.path.relpath(p, repo)
        for m in re.finditer(r"(?<![\w.])\.Call\s*\(", t):
            z = zeile(t, m.start()); k = klammer(t, m.end() - 1)
            args = [t[a:e].strip() for a, e in k[1]] if k else []
            f = args[0] if args else ""
            if not re.fullmatch(r"C_\w+", f):
                erg.append(("r", rel, z, f or "?", ".Call", OFFEN, "Ziel kein Name C_*: " + f[:40])); continue
            n = len(args) - 1
            if any(x == "..." or x.startswith("...") for x in args[1:]):
                erg.append(("r", rel, z, f, ".Call", OFFEN, "Argumente mit ...")); continue
            if f[2:] not in reg:
                erg.append(("r", rel, z, f, ".Call", BEFUND, "nicht registriert")); continue
            soll = reg[f[2:]][1]
            erg.append(("r", rel, z, f, ".Call", OK if n == soll else BEFUND, "%d Argumente" % n
                        + ("" if n == soll else ", registriert %d (init.cpp:%d)" % (soll, reg[f[2:]][2]))))
    dateien = sorted(glob.glob(os.path.join(src, "b_*.cpp"))) + [os.path.join(src, "huelle_r.h")]
    dateien = [p for p in dateien if os.path.exists(p)]
    c_aufrufe(repo, "r", "sl-aufruf", dateien, decl, erg, [p for p in dateien if p.endswith(".h")])


# ── Python ──────────────────────────────────────────────────────────────────────────────────────────────────────────


def format_einheiten(f):
    """Einheiten eines Formats von PyArg_ParseTuple: (Pflicht, gesamt)."""
    f = re.split(r"[:;]", f)[0]
    pflicht, n, tiefe, opt = None, 0, 0, False
    i = 0
    while i < len(f):
        c = f[i]
        if c == "|": pflicht = n if pflicht is None else pflicht; opt = True
        elif c == "$": pflicht = n if pflicht is None else pflicht
        elif c == "(":
            if tiefe == 0: n += 1
            tiefe += 1
        elif c == ")": tiefe -= 1
        elif c in "#*!&": pass
        elif c == "e" and i + 1 < len(f) and f[i + 1] in "st":
            if tiefe == 0: n += 1
            i += 1
        elif c.isalpha():
            if tiefe == 0: n += 1
        i += 1
    return (n if pflicht is None else pflicht), n


PP = re.compile(r"(?m)^[ \t]*#(?:[^\n]*\\\n)*[^\n]*")
KEIN_NAME = {"if", "for", "while", "switch", "return", "sizeof", "catch"}


def py_formate(fn, argname, rumpf, tiefe=0):
    """Spannen (min, max) der Argumentzahl, die fn aus seinem Tupel argname liest: PyArg_ParseTuple(AndKeywords),
    PyArg_UnpackTuple, oder eine Hilfe, der fn das Tupel weiterreicht (zwei Stufen). Leere Menge: nicht gefunden."""
    if fn not in rumpf or tiefe > 2: return set()
    roh, t, a, e, ps = rumpf[fn]; spannen = set()
    for m in re.finditer(r"\bPyArg_(ParseTuple|ParseTupleAndKeywords|UnpackTuple)\s*\(", t[a:e]):
        kl = klammer(t, a + m.end() - 1)
        if not kl or len(kl[1]) < 2 or t[kl[1][0][0]:kl[1][0][1]].strip() != argname: continue
        x = roh[kl[1][1][0]:kl[1][1][1]].strip()
        if m.group(1) == "UnpackTuple":
            z = [t[u:v].strip() for u, v in kl[1][2:4]]
            spannen.add(tuple(map(int, z)) if all(re.fullmatch(r"\d+", y) for y in z) else None)
        else:
            spannen.add(format_einheiten(x[1:-1]) if re.fullmatch(r'"[^"]*"', x) else None)
    if spannen: return spannen
    for m in re.finditer(r"\b(\w+)\s*\(", t[a:e]):
        if m.group(1) in KEIN_NAME or m.group(1) not in rumpf or m.group(1) == fn: continue
        kl = klammer(t, a + m.end() - 1)
        werte = [t[u:v].strip() for u, v in kl[1]] if kl else []
        if argname in werte and len(rumpf[m.group(1)][4]) == len(werte):
            spannen |= py_formate(m.group(1), rumpf[m.group(1)][4][werte.index(argname)], rumpf, tiefe + 1)
    return spannen


def py_tabellen(repo):
    """Name -> (min, max, Datei, Zeile, Einzelheit) aus den Methodentabellen und den Formaten der Funktionen."""
    rumpf, tab = {}, {}
    dateien = sorted(glob.glob(os.path.join(repo, "python/src/_ext*.cpp")))
    for p in dateien:
        roh = lesen(p); t = PP.sub(lambda m: re.sub(r"[^\n]", " ", m.group(0)), blenden(roh, "c"))
        for m in re.finditer(r"\b(\w+)\s*\(([^;{}()]*)\)\s*\{", t):
            if m.group(1) in KEIN_NAME: continue
            k = klammer(t, m.end() - 1)
            ps = [c_param(x)[0] for x in m.group(2).split(",")] if m.group(2).strip() not in ("", "void") else []
            if k: rumpf.setdefault(m.group(1), (roh, t, m.end() - 1, k[0], ps))
    for p in dateien:
        roh = lesen(p); t = PP.sub(lambda m: re.sub(r"[^\n]", " ", m.group(0)), blenden(roh, "c"))
        rel = os.path.relpath(p, repo)
        for m in re.finditer(r"\bPyMethodDef\s+\w+\s*\[\s*\]\s*=\s*\{", t):
            k = klammer(t, m.end() - 1)
            for a, e in k[1]:
                if not t[a:e].strip().startswith("{"): continue
                kk = klammer(t, t.index("{", a)); teile = [t[x:y].strip() for x, y in kk[1]]
                name = roh[kk[1][0][0]:kk[1][0][1]].strip().strip('"')
                if len(teile) < 3 or teile[0] in ("NULL", "nullptr", "0"): continue
                fn = re.findall(r"\w+", re.sub(r"\([^()]*\(\s*\*\s*\)\s*\([^()]*\)\s*\)|\(\s*\w+\s*\)", "", teile[1]))
                fn = fn[-1] if fn else ""; fl = teile[2]; z = zeile(t, a)
                if "METH_NOARGS" in fl: tab[name] = (0, 0, rel, z, "METH_NOARGS"); continue
                if re.search(r"\bMETH_O\b", fl): tab[name] = (1, 1, rel, z, "METH_O"); continue
                if fn not in rumpf or len(rumpf[fn][4]) < 2:
                    tab[name] = (None, None, rel, z, "Funktion %s nicht gefunden" % fn); continue
                spannen = py_formate(fn, rumpf[fn][4][1], rumpf)
                if not spannen or None in spannen:
                    tab[name] = (None, None, rel, z, "Format nicht lesbar (%s)" % fn); continue
                lo, hi = min(x[0] for x in spannen), max(x[1] for x in spannen)
                tab[name] = (lo, hi, rel, z, "Format" + (" (%d Formate)" % len(spannen) if len(spannen) > 1 else ""))
    return tab


def python(repo, decl, erg):
    tab = py_tabellen(repo)
    for p in sorted(glob.glob(os.path.join(repo, "python/simlev/**/*.py"), recursive=True)):
        rel = os.path.relpath(p, repo)
        try: baum = ast.parse(lesen(p), filename=p)
        except SyntaxError as e:
            erg.append(("python", rel, e.lineno or 0, "-", "_ext", OFFEN, "nicht lesbar")); continue
        namen = {al.asname or al.name for n in ast.walk(baum) if isinstance(n, (ast.ImportFrom, ast.Import))
                 for al in n.names if al.name.split(".")[-1] == "_ext"}
        if not namen: continue
        gerufen = set()
        for n in ast.walk(baum):
            if isinstance(n, ast.Call) and isinstance(n.func, ast.Attribute) and isinstance(n.func.value, ast.Name) \
                    and n.func.value.id in namen:
                gerufen.add(id(n.func)); name = n.func.attr
                if name.startswith("__"): continue
                if name not in tab:
                    erg.append(("python", rel, n.lineno, name, "_ext", BEFUND, "nicht in einer Methodentabelle"))
                    continue
                lo, hi, dt, dz, wie = tab[name]
                k = len(n.args) + len(n.keywords)
                if any(isinstance(a, ast.Starred) for a in n.args) or any(kw.arg is None for kw in n.keywords):
                    erg.append(("python", rel, n.lineno, name, "_ext", OFFEN, "Aufruf mit *args/**kwargs")); continue
                if lo is None:
                    erg.append(("python", rel, n.lineno, name, "_ext", OFFEN, wie)); continue
                sp = (lo, hi)
                erg.append(("python", rel, n.lineno, name, "_ext", OK if passt_zahl(k, sp) else BEFUND,
                            "%d Argumente" % k + ("" if passt_zahl(k, sp) else ", %s erwartet %s (%s:%d)" %
                                                  (wie, zahl_text(sp), dt, dz))))
        for n in ast.walk(baum):
            if isinstance(n, ast.Attribute) and isinstance(n.value, ast.Name) and n.value.id in namen \
                    and id(n) not in gerufen and not n.attr.startswith("__"):
                erg.append(("python", rel, n.lineno, n.attr, "_ext", OFFEN, "Verweis ohne Aufruf"))
    dateien = sorted(glob.glob(os.path.join(repo, "python/src/_ext*.cpp"))
                     + glob.glob(os.path.join(repo, "python/src/_ext*.h")))
    c_aufrufe(repo, "python", "sl-aufruf", dateien, decl, erg, [p for p in dateien if p.endswith(".h")])


# ── Hauptteil ───────────────────────────────────────────────────────────────────────────────────────────────────────


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", required=True); ap.add_argument("--check", action="store_true"); ap.add_argument("--aus")
    a = ap.parse_args(); repo = os.path.abspath(a.repo); t0 = time.time()
    decl = c_kern(repo)
    erg = []
    gerufen = julia(repo, decl, erg)
    r(repo, decl, erg)
    python(repo, decl, erg)
    for s, d in sorted(decl.items()):
        if s.startswith("simlev_c_") and not gerufen[s]:
            erg.append(("c-abi", d["datei"], d["zeile"], s, "aufrufer", HINWEIS, "ohne Aufrufer (keine ccall-Stelle)"))
    erlaubt = set()
    if os.path.exists(ERLAUBT):
        for z in csv.DictReader(open(ERLAUBT, encoding="utf-8"), delimiter="\t"):
            if z.get("datei") and not z["datei"].startswith("#"): erlaubt.add((z["datei"], z["symbol"]))
    erg = [(x[:5] + (ERL, x[6]) if x[5] == BEFUND and (x[1], x[3]) in erlaubt else x) for x in erg]
    erg.sort(key=lambda x: (x[0], x[1], x[2], x[3], x[4]))
    if a.aus:
        with open(a.aus, "w", encoding="utf-8", newline="") as f:
            w = csv.writer(f, delimiter="\t", lineterminator="\n")
            w.writerow(["sprache", "datei", "zeile", "symbol", "art", "ergebnis", "einzelheit"]); w.writerows(erg)
    zahl = collections.Counter((x[0], x[4], x[5]) for x in erg)
    print("Deklarationen: %d sl_*, %d simlev_c_*" % (sum(s.startswith("sl_") for s in decl),
                                                     sum(s.startswith("simlev_c_") for s in decl)))
    print("%-8s %-16s %7s %7s %13s %7s %7s" % ("sprache", "art", "ok", "befund", "nicht geprüft", "erlaubt", "hinweis"))
    for sp, art in sorted({(x[0], x[4]) for x in erg}):
        print("%-8s %-16s %7d %7d %13d %7d %7d" % (sp, art, *(zahl[(sp, art, e)]
                                                           for e in (OK, BEFUND, OFFEN, ERL, HINWEIS))))
    bef = [x for x in erg if x[5] == BEFUND]
    print("Stellen %d, Befunde %d, nicht geprüft %d, erlaubt %d, Hinweise %d (%.1f s)" % (
        len(erg), len(bef), sum(x[5] == OFFEN for x in erg), sum(x[5] == ERL for x in erg),
        sum(x[5] == HINWEIS for x in erg), time.time() - t0))
    for x in bef: print("BEFUND %s %s:%d %s [%s] %s" % (x[0], x[1], x[2], x[3], x[4], x[6]))
    return 1 if a.check and bef else 0


if __name__ == "__main__":
    sys.exit(main())
