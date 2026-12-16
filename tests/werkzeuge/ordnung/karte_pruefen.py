#!/usr/bin/env python3
"""Aufrufkarte aus dem Einheitenregister und Prüfung der Ordnungsregeln.

    karte_pruefen.py --repo <repo> --register <ordner> [--check]
    karte_pruefen.py --repo <repo> --register <ordner> --stufen --aus <kanten.tsv> [--verstoesse <tsv>] [--paare <tsv>]
                     [--erlaubt <tsv>] [--check]

Kanten: C/C++ aus kanten_kern.tsv (register.py: Referenzen im Rumpf, Gerufener über Name und Signatur aufgelöst, bei
mehreren Kandidaten bevorzugt dieselbe Datei); R: Namen mit "(" gegen R-Einheiten, C_<name> gegen r/src; Python: Namen
mit "(" ohne Empfänger (bzw. self.) gegen Python-Einheiten, nur eindeutig aufgelöst (gleiche Datei, sonst ein Kandidat), _ext.<name> über die Methodentabellen in python/src; Julia: Namen mit
"(" gegen Julia-Einheiten, ccall((:<name> gegen Kern und Bindung; aus Hüllen-Einheiten zusätzlich Bezugskanten (art bezug:
Name einer Hüllenfunktion als Wert ohne Aufruf, z. B. Rückruf oder Import, ohne Felder, Symbole, Schlüsselwörter, lokale Namen;
Auflösung wie bei Aufrufen, nur eindeutig). Schreibt <register>/kanten.tsv
(von_datei, von_name, nach_datei, nach_name, art, kandidaten), kanten_grob.tsv (jeder gleichnamige Kandidat, für Erreichbarkeit) und <register>/kanten_befunde.tsv.
Grobe Karte: jeder Name im Rumpf ohne Kommentare (R und Python #, Julia # und #= =#; Zeichenketten und Docstrings
zählen als Nennung, ein # in einer Zeichenkette ist kein Kommentar), dazu Kanten über Tabellen (tabellen_kanten:
Einträge von Tabellen auf Modulebene und von Registrierungsaufrufen, Kante von jedem Nutzer der Tabelle).
kanten_kern.tsv muss im Registerordner liegen, sobald einheiten.tsv C/C++-Rümpfe hat, und zu einheiten.tsv passen
(jeder Rufer ein C/C++-Rumpf); sonst Abbruch (Ende 1) statt einer Karte ohne Kernkanten.
Prüfungen, sobald die Spalte bereich gefüllt ist: bereich_schicht (je Datei ein Paar Bereich/Schicht), Schichtregel H -> B -> K
(Kern ruft nie Bindung oder Hülle, Bindung nie Hülle; Ziel im Bereich IHO erlaubt), eingefrorene Einheit ruft nicht eingefrorene (frost.tsv).
--check: schreibt nichts (weder kanten.tsv noch kanten_grob.tsv noch kanten_befunde.tsv) und vergleicht die Befunde
mit dem abgelegten <register>/kanten_befunde.tsv; Ende 1, wenn ein Befund neu ist oder entfallen ist (der Bestand wird
ohne --check neu geschrieben). Nur Standardbibliothek; deterministisch.

--stufen (Stufenrichtung; schreibt nichts in den Registerordner, nur die Dateien unter --aus, --verstoesse, --paare):
Ein Bereich benutzt nur Bereiche derselben oder einer inneren Stufe. Die Stufe je Bereich kommt aus zuordnen.py (STUFE,
FOLGE: IHO, GKX -1; GEL, GPA, GNU, GFE, GSP, GLA, GOP, GKA, GRE, GZU, GFM 0; GMO, GRX 0,5; KON, IDX, IND 1; SIM 2;
AUS 3; Fachbereiche 4; Infrastruktur IPR, IAU, ILS, IGE, IBA, IRN, PRN 5). Bereich einer Einheit: Spalte bereich in
einheiten.tsv, sonst der des Dateirests, sonst der Bau-Tabelle core/dateien.tsv (ein Bereich), sonst der Dateiname
(slc_<ber>_, b_<ber>, _ext_<ber>, <ber>_ …; so auch die Verteilerrümpfe in slk_iba_verteiler.h: IBA). Kanten: die
Karte dieses Werkzeugs (Arten c, call, ext, ccall, r, py, jl, bezug) und zusätzlich include (C/C++ #include; Kopien
in r/src, python/src/core gelten als die Datei in core/), kontext (Kopf nutzt einen Namen, den erst eine einbindende
Datei mitbringt; Name mit _, Großbuchstabe oder Ziffer, nicht lokal deklariert), einbettung (Kopf übersetzt nur hinter
der einbindenden Datei; nicht, wenn nur der Wirtsrahmen IHO/GKX fehlt), import (Python from/import, Ziel die
definierende Einheit), include, using, import (Julia), verteiler (Hüllen-Einheit ruft research_vec mit fester op ->
Rumpf des Zweigs, Bereich je Zweig); using/import ..SimLev ohne Namensliste zählt nicht (Namensraum; die Aufrufe
SimLev.f sind Kanten). Befunde: stufe (innere zu äußerer Stufe, keine Ausnahme), bereich_unbekannt; ohne_bereich (ein
Ende ohne Bereich), mehrdeutig (gegen die Richtung, aber mehrere gleichnamige Kandidaten) und erlaubt (Ausnahme) nur
in --aus. Ausnahmen: stufenrichtung_erlaubt.tsv
(quelle_bereich, ziel_bereich, muster, grund; fnmatch, muster gegen "<datei>:<name> -> <datei>:<name>").
--check mit --stufen: Ende 1 bei Befunden.
"""
import argparse, ast, collections, fnmatch, glob, os, re, sys

sys.dont_write_bytecode = True
RANG = {"K": 0, "B": 1, "H": 2}



def jl_exportmodule(repo):
    """Julia: Exportname -> Modul aus julia/src/exports.jl (Tabelle _MODULE_EXPORTS und `const f = M.f`)."""
    p = os.path.join(repo, "julia", "src", "exports.jl")
    if not os.path.exists(p): return {}
    s = open(p, encoding="utf-8").read(); m = {}
    for mod, namen in re.findall(r"\(:(\w+),\s*\(([^()]*)\)\)", s):
        for f in re.findall(r":(\w+)", namen): m[f] = mod
    for f, mod in re.findall(r"^\s*const\s+(\w+)\s*=\s*(\w+)\.\1\s*$", s, re.M): m[f] = mod
    return m

def jl_modulgruppen(repo):
    """Julia: Datei -> Dateien desselben Moduls (Einbindebaum ab julia/src/SimLev.jl; eine Datei mit `module X` öffnet
    ein eigenes Modul, eingebundene Dateien ohne eigenes Modul gehören zum Modul der einbindenden Datei). using, import
    und Aliase (const SL = SimLev, _D() = SimLev.M) gelten im ganzen Modul, auch wenn es auf mehrere Dateien verteilt ist."""
    wurzel = os.path.join("julia", "src", "SimLev.jl"); gruppe = {}; mitglieder = collections.defaultdict(list)
    def besuche(datei, modul):
        p = os.path.join(repo, datei)
        if datei in gruppe or not os.path.exists(p): return
        s = open(p, encoding="utf-8").read()
        if re.search(r"^module\s+\w+", s, re.M): modul = datei
        gruppe[datei] = modul; mitglieder[modul].append(datei)
        for x in re.findall(r'^\s*include\("([^"]+)"\)', s, re.M):
            besuche(os.path.normpath(os.path.join(os.path.dirname(datei), x)), modul)
    besuche(wurzel, wurzel)
    return {d: mitglieder[m] for d, m in gruppe.items()}


def lese(p):
    if not os.path.exists(p): return []
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def kurz(n, datei=""):
    """letzter Namensteil; in R gehört der Punkt zum Namen (S3-Methoden, .hilfen)"""
    if datei.endswith(".R"): return n
    return re.split(r"::|\.", n)[-1]


def norm_sig(s): return " ".join(s.replace(" *", "*").replace("* ", "*").split())


_ANFANG = {"py": re.compile(r"[#\"']"), "r": re.compile(r"[#\"'`rR]"), "jl": re.compile(r"[#\"'`]"), "c": re.compile(r"[/\"']")}
_JL_ZEICHEN = re.compile(r"'(?:\\(?:u[0-9A-Fa-f]{1,4}|U[0-9A-Fa-f]{1,8}|x[0-9A-Fa-f]{1,2}|[0-7]{1,3}|.)|[^\\'\n])'")


def zerlege(s, sp):
    """Art je Zeichen: c Code, s Zeichenkette (auch Zeichen, Julia-Befehl `…`), k Kommentar. Kommentare: R, Python `#`;
    Julia `#` und `#= =#` (geschachtelt); C/C++ `//` und `/* */`. Ein Kommentarzeichen in einer Zeichenkette ist keins.
    Zeichenketten: Python '…', "…", dreifach; R '…', "…", r"(…)"; Julia "…", dreifach, Zeichen '…' (nicht die
    Transposition x'), Befehl `…`, Interpolation $(…) bis zur schließenden Klammer; C/C++ "…", '…', R"x(…)x"."""
    n = len(s); art = bytearray(b"c" * n); i = 0
    wort = lambda j: j >= 0 and (s[j].isalnum() or s[j] == "_")

    def markiere(a, b, x): art[a:b] = x * (b - a)

    def jl_text(j, q, interp):          # Ende einer Julia-Zeichenkette ab j (nach dem Anführungszeichen)
        while j < n:
            if s[j] == "\\": j += 2; continue
            if s.startswith(q, j): return j + len(q)
            if interp and s.startswith("$(", j): j = jl_code(j + 2); continue
            j += 1
        return n

    def jl_code(j):                     # Ende von Code bis zur schließenden Klammer (Interpolation)
        tiefe = 1
        while j < n and tiefe:
            c = s[j]
            if c == "(": tiefe += 1
            elif c == ")": tiefe -= 1
            elif c == '"' or c == "`":
                q = '"""' if s.startswith('"""', j) else c
                j = jl_text(j + len(q), q, True); continue
            elif c == "'" and not (wort(j - 1) or (j and s[j - 1] in ")]}'.")):
                m = _JL_ZEICHEN.match(s, j)
                if m: j = m.end(); continue
            j += 1
        return j

    naechst = _ANFANG[sp]
    while i < n:
        m = naechst.search(s, i)                   # nächstes Zeichen, das einen Kommentar oder eine Zeichenkette beginnen kann
        if not m: break
        i = m.start(); c = s[i]
        if sp in ("py", "r", "jl") and c == "#":
            if sp == "jl" and s.startswith("#=", i):
                j = i + 2; tiefe = 1
                while j < n and tiefe:
                    if s.startswith("#=", j): tiefe += 1; j += 2
                    elif s.startswith("=#", j): tiefe -= 1; j += 2
                    else: j += 1
            else:
                j = s.find("\n", i); j = n if j < 0 else j
            markiere(i, j, b"k"); i = j; continue
        if sp == "c" and (s.startswith("//", i) or s.startswith("/*", i)):
            if s[i + 1] == "/": j = s.find("\n", i); j = n if j < 0 else j
            else: j = s.find("*/", i + 2); j = n if j < 0 else j + 2
            markiere(i, j, b"k"); i = j; continue
        if sp == "py" and c in "\"'":
            q = s[i:i + 3] if s.startswith(c * 3, i) else c; j = i + len(q)
            while j < n:
                if s[j] == "\\": j += 2; continue
                if s.startswith(q, j): j += len(q); break
                if len(q) == 1 and s[j] == "\n": break
                j += 1
            markiere(i, min(j, n), b"s"); i = j; continue
        if sp == "r":
            m = re.match(r"""[rR](["'])(-*)([(\[{])""", s[i:i + 64]) if c in "rR" and not (wort(i - 1) or (i and s[i - 1] == ".")) else None
            if m:
                zu = {"(": ")", "[": "]", "{": "}"}[m.group(3)] + m.group(2) + m.group(1)
                j = s.find(zu, i + m.end()); j = n if j < 0 else j + len(zu)
                markiere(i, j, b"s"); i = j; continue
            if c in "\"'":
                j = i + 1
                while j < n and s[j] != c: j += 2 if s[j] == "\\" else 1
                j = min(j + 1, n); markiere(i, j, b"s"); i = j; continue
            if c == "`":
                j = s.find("`", i + 1); i = n if j < 0 else j + 1; continue
        if sp == "jl":
            if c == '"' or c == "`":
                q = '"""' if s.startswith('"""', i) else c
                j = jl_text(i + len(q), q, not wort(i - 1)); markiere(i, j, b"s"); i = j; continue
            if c == "'" and not (wort(i - 1) or (i and s[i - 1] in ")]}'.")):
                m = _JL_ZEICHEN.match(s, i)
                if m: markiere(i, m.end(), b"s"); i = m.end(); continue
        if sp == "c" and c == '"':
            m = re.search(r"(?<![\w])(?:u8|u|U|L)?R$", s[max(0, i - 3):i])
            if m:
                k = s.find("(", i)
                zu = ")" + s[i + 1:k] + '"'
                j = s.find(zu, k); j = n if j < 0 else j + len(zu)
                markiere(i - len(m.group(0)), j, b"s"); i = j; continue
            j = i + 1
            while j < n and s[j] not in '"\n': j += 2 if s[j] == "\\" else 1
            j = min(j + 1, n); markiere(i, j, b"s"); i = j; continue
        if sp == "c" and c == "'":
            vor = re.search(r"[\w]+$", s[max(0, i - 32):i])
            if not vor or vor.group(0) in ("u8", "u", "U", "L"):
                j = i + 1
                while j < n and s[j] not in "'\n": j += 2 if s[j] == "\\" else 1
                j = min(j + 1, n); markiere(i, j, b"s"); i = j; continue
        i += 1
    return art


def ersetze_art(s, art, arten):
    """Zeichen der Arten in arten (z. B. b"k") durch Leerzeichen; Zeilenenden bleiben (Zeilennummern unverändert)."""
    teile = []; a = 0
    for m in re.finditer(b"[" + arten + b"]+", art):
        teile.append(s[a:m.start()]); teile.append(re.sub(r"[^\n]", " ", s[m.start():m.end()])); a = m.end()
    teile.append(s[a:])
    return "".join(teile)


def ohne_kommentare(s, sp): return ersetze_art(s, zerlege(s, sp), b"k")


# Bezeichner je Sprache (R mit Punkt im Namen; Julia mit !) und Klammerpaare
_BEZ = {"r": r"[A-Za-z_.][A-Za-z0-9_.]*", "py": r"[A-Za-z_][A-Za-z0-9_]*", "jl": r"[A-Za-z_][A-Za-z0-9_!]*"}
_AUF, _ZU = "([{", ")]}"


def _ausdruck_ende(code, j, sp):
    """Ende des Ausdrucks ab j: Zeilenende oder ; bei Klammertiefe 0, außer die Zeile endet mit Komma, Operator oder \\."""
    tiefe = 0; n = len(code)
    while j < n:
        c = code[j]
        if c in _AUF: tiefe += 1
        elif c in _ZU: tiefe -= 1
        elif tiefe <= 0 and c == ";": return j
        elif tiefe <= 0 and c == "\n":
            zeile = code[:j].rstrip(" \t")
            if not zeile or zeile[-1] not in ",+-*/=&|\\<>(~": return j
        j += 1
    return n


def _tiefen(code):
    """Klammertiefe vor jedem Zeichen."""
    t = 0; aus = [0] * (len(code) + 1)
    for j, c in enumerate(code):
        aus[j] = t
        if c in _AUF: t += 1
        elif c in _ZU: t = max(0, t - 1)
    aus[len(code)] = t
    return aus


def _klammer_inhalt(code, j):
    """Text zwischen der Klammer an Stelle j-1 (geöffnet) und ihrer schließenden Klammer."""
    tiefe = 1; k = j
    while k < len(code) and tiefe:
        if code[k] in _AUF: tiefe += 1
        elif code[k] in _ZU: tiefe -= 1
        k += 1
    return code[j:k - 1]


def tabellen_kanten(repo, alle, nach_kurz, text_von):
    """Kanten über Tabellen (nur grobe Karte): Namen von Einheiten in Tabellen auf Modulebene (Zuweisung NAME = …,
    NAME <- …, const NAME = … außerhalb jedes Rumpfs; Einträge NAME[…] = …, push!(NAME, …), NAME.append(…) u. a.
    auf Modulebene) und in Registrierungsaufrufen (Aufruf einer Einheit g, die einen ihrer Parameter in eine
    Tabelle auf Modulebene schreibt: T[…] = p, T[[…]] <- p, T$x <- p, push!(T, p), T.append(p), T.add(p),
    T.setdefault(…, p); jeder Name einer Einheit in den Argumenten des Aufrufs, überall) sind Einträge der Tabelle.
    Nutzer einer Tabelle: jede Einheit derselben Sprache, deren Text ohne Kommentare den Tabellennamen als Bezeichner
    nennt, außer den Einheiten, die nur hineinschreiben. Kante je Nutzer und Eintrag (Auflösung wie die grobe Karte:
    jeder gleichnamige Kandidat). Liefert {(von_datei, von_name, nach_datei, nach_name)}."""
    rumpf = collections.defaultdict(list)
    for z in alle:
        if z["art"] == "rumpf" and sprache(z["datei"]) != "c": rumpf[z["datei"]].append(z)
    dateien = sorted({z["datei"] for z in alle if sprache(z["datei"]) != "c" and os.path.exists(os.path.join(repo, z["datei"]))})
    eintraege = collections.defaultdict(set)    # (sprache, Tabelle) -> Namen
    modnamen = collections.defaultdict(set)     # sprache -> Namen auf Modulebene
    code_je = {}                                # Datei -> Code ohne Kommentare und Zeichenketten (Zeilenliste)
    kom_je = {}                                 # Datei -> Text ohne Kommentare (Zeilenliste)
    for d in dateien:
        sp = sprache(d); s = "\n".join(text_von(d)); art = zerlege(s, sp)
        code_je[d] = ersetze_art(s, art, b"ks").split("\n"); kom_je[d] = ersetze_art(s, art, b"k").split("\n")
        drin = set()
        for z in rumpf[d]: drin.update(range(int(z["anfang"]), int(z["ende"]) + 1))
        mc = "\n".join("" if i in drin else x for i, x in enumerate(code_je[d], 1))   # Code außerhalb der Rümpfe
        bez = _BEZ[sp]; tiefe = _tiefen(mc)
        zuw = {"py": r"^[ \t]*(" + bez + r")[ \t]*(?::[^=\n]+)?(?:[-+|*/])?=(?!=)",
               "jl": r"^[ \t]*(?:const[ \t]+|global[ \t]+)?(" + bez + r")[ \t]*(?:::[^=\n]+)?(?:[-+|*/])?=(?![=>])",
               "r": r"^[ \t]*(" + bez + r")[ \t]*(?:<<?-|=(?!=))"}[sp]
        for m in re.finditer(zuw, mc, re.M):
            if tiefe[m.start(1)]: continue                                  # nur Anweisungen, keine Argumente
            modnamen[sp].add(m.group(1)); ende = _ausdruck_ende(mc, m.end(), sp)
            eintraege[(sp, kurz(m.group(1), d))] |= set(re.findall(bez, mc[m.end():ende]))
        eintrag = {"py": r"^[ \t]*(" + bez + r")[ \t]*(?:\[|\.(?:append|extend|update|add|setdefault|insert)[ \t]*\()",
                   "jl": r"^[ \t]*(?:push!|append!|setindex!|get!)\([ \t]*(" + bez + r")[ \t]*,|^[ \t]*(" + bez + r")[ \t]*\[",
                   "r": r"^[ \t]*(" + bez + r")[ \t]*(?:\[\[|\$|\[)"}[sp]
        for m in re.finditer(eintrag, mc, re.M):
            if tiefe[m.start()]: continue
            t = m.group(1) or m.group(2); ende = _ausdruck_ende(mc, m.end(), sp)
            eintraege[(sp, kurz(t, d))] |= set(re.findall(bez, mc[m.end():ende])) - {t}
    # Registrierfunktionen: Einheit schreibt einen Parameter in eine Tabelle auf Modulebene
    schreibt = collections.defaultdict(set)     # (sprache, Kurzname der Einheit) -> Tabellen
    for d in dateien:
        sp = sprache(d); bez = _BEZ[sp]
        for z in rumpf[d]:
            t = "\n".join(code_je[d][int(z["anfang"]) - 1:int(z["ende"])])
            k = t.find("(")
            if k < 0: continue
            params = set()
            for teil in re.split(r"[,;]", _klammer_inhalt(t, k + 1)):
                m = re.match(r"\s*\**\s*(" + bez + ")", teil)
                if m: params.add(m.group(1))
            params -= {"self", "cls"} if sp == "py" else set()
            tabs = modnamen[sp] & set(re.findall(bez, t))
            for p in params:
                P = re.escape(p); W = r"(?![\w!.])" if sp != "py" else r"(?!\w)"
                for T in sorted(tabs):
                    Tq = r"(?<![\w!.])" + re.escape(T) + r"(?![\w!])"
                    muster = [Tq + r"\s*\[(?:[^\[\]]|\[[^\[\]]*\])*\]\s*=(?!=)\s*" + P + W,
                              r"push!\(\s*" + Tq + r"\s*,\s*" + P + W,
                              Tq + r"\.(?:append|add)\(\s*" + P + W, Tq + r"\.setdefault\([^,]+,\s*" + P + W,
                              Tq + r"\s*(?:\[\[(?:[^\[\]]|\[[^\[\]]*\])*\]\]|\$[\w.]+)\s*<<?-\s*" + P + W,
                              r"assign\([^,]+,\s*" + P + r"\s*,\s*(?:envir\s*=\s*)?" + Tq]
                    if any(re.search(x, t) for x in muster): schreibt[(sp, kurz(z["name"], d))].add(T)
    # Registrierungsaufrufe: Namen in den Argumenten sind Einträge der Tabellen der gerufenen Registrierfunktion
    for d in dateien:
        sp = sprache(d); bez = _BEZ[sp]; code = "\n".join(code_je[d])
        for (sp_, g), tabs in schreibt.items():
            if sp_ != sp or g not in code: continue
            for m in re.finditer(r"(?<![\w!])(?:" + bez + r"\.)?" + re.escape(g) + r"\s*\(", code):
                namen = set(re.findall(bez, _klammer_inhalt(code, m.end())))
                for T in tabs: eintraege[(sp, T)] |= namen
    # Nutzer -> Einträge
    kanten = set()
    for d in dateien:
        sp = sprache(d)
        for z in rumpf[d]:
            t = "\n".join(kom_je[d][int(z["anfang"]) - 1:int(z["ende"])])
            for nm in set(re.findall(_BEZ[sp], t)):
                T = kurz(nm, d)
                if (sp, T) not in eintraege or T in schreibt.get((sp, kurz(z["name"], d)), ()): continue
                for e in eintraege[(sp, T)]:
                    for w in nach_kurz[(sp, kurz(e, d))]:
                        if w is not z: kanten.add((z["datei"], z["name"], w["datei"], w["name"]))
    return kanten


def karte(a):
    """Aufrufkarte aus einheiten.tsv und kanten_kern.tsv im Registerordner, ohne zu schreiben: (kanten, grob, Zahl der
    groben Kanten ohne Tabellen, alle Einheiten)."""
    E = [z for z in lese(os.path.join(a.register, "einheiten.tsv")) if z["art"] == "rumpf"]
    nach_kurz = collections.defaultdict(list)
    for z in E: nach_kurz[(sprache(z["datei"]), kurz(z["name"], z["datei"]))].append(z)
    py_def = {(z["datei"], z["name"]) for z in E if z["datei"].endswith(".py")}
    kanten = set()
    # C/C++
    nach_voll = collections.defaultdict(list)
    for z in E:
        if sprache(z["datei"]) == "c": nach_voll[z["name"]].append(z)
    p_kern = os.path.join(a.register, "kanten_kern.tsv")
    if nach_voll and not os.path.exists(p_kern):     # ohne die Datei fehlten alle Kanten des Kerns
        sys.exit(f"karte_pruefen.py: {p_kern} fehlt, einheiten.tsv hat aber {sum(map(len, nach_voll.values()))} C/C++-Rümpfe; "
                 "ohne diese Datei fehlten alle Aufrufkanten des Kerns. Erzeugen mit register.py erzeugen (schreibt "
                 "einheiten.tsv und kanten_kern.tsv aus demselben Lauf) in einen Registerordner.")
    kern_kanten = lese(p_kern)
    c_rumpf = {(z["datei"], z["name"], z["signatur"]) for z in E if sprache(z["datei"]) == "c"}
    fremd = sorted({(k["datei"], k["name"], k["signatur"]) for k in kern_kanten} - c_rumpf)
    if fremd:                                        # Kernkanten aus einem anderen Stand als einheiten.tsv
        sys.exit(f"karte_pruefen.py: {len(fremd)} Rufer in {p_kern} ohne Rumpf in einheiten.tsv (z. B. "
                 f"{':'.join(fremd[0])}); kanten_kern.tsv passt nicht zu einheiten.tsv (anderer Stand), beide in einem Lauf von register.py erzeugen neu schreiben.")
    for k in kern_kanten:
        rn = k["ruft_name"]
        if rn.startswith("?"):   # ohne Deklaration: nur über den Namen
            rn = rn[1:]
            kand = [z for z in nach_kurz[("c", kurz(rn))] if norm_sig(z["signatur"]) == norm_sig(k["ruft_signatur"])] or nach_kurz[("c", kurz(rn))]
        else:                    # qualifizierter Name der Deklaration; Bibliotheksfunktionen (std::) haben keinen Kandidaten
            voll = nach_voll.get(rn, [])
            kand = [z for z in voll if norm_sig(z["signatur"]) == norm_sig(k["ruft_signatur"])] or voll
        if len(kand) > 1:
            gl = [z for z in kand if z["datei"] == k["datei"]]; kand = gl or kand
        for z in kand:
            kanten.add((k["datei"], k["name"], z["datei"], z["name"], "c", str(len(kand))))
    # Methodentabellen Python
    tab = {}
    for p in sorted(glob.glob(os.path.join(a.repo, "python", "src", "_ext*.cpp"))):
        for m in re.finditer(r'\{\s*"(\w+)"\s*,\s*(?:\(\s*PyCFunction\s*\)\s*)?(?:\(\s*void\s*\(\s*\*\s*\)\s*\(\s*void\s*\)\s*\)\s*)?(\w+)\s*,',
                             open(p, encoding="utf-8").read()):
            tab[m.group(1)] = m.group(2)
    texte = {}; grob = set()
    py_ea = {}
    def py_ext_alias(datei):
        if datei not in py_ea:
            s = open(os.path.join(a.repo, datei), encoding="utf-8").read(); al = set()
            for liste in re.findall(r"^\s*from\s+(?:\.+|simlev)\s+import\s+\(?([^#\n)]+)", s, re.M):
                for teil in liste.split(","):
                    w = teil.split()
                    if w[:1] == ["_ext"]: al.add(w[2] if len(w) == 3 and w[1] == "as" else "_ext")
            if datei.startswith("python/simlev/_ext"): al.add("_ext")
            py_ea[datei] = al
        return py_ea[datei]
    py_stern = {}  # datei -> Module aus "from .M import *"
    def py_herkunft(d, nm, tiefe=0):
        """Datei, in der nm definiert ist, wenn d es nur weiterreicht (from .M import nm / from .M import *)."""
        if (d, nm) in py_def or tiefe > 4: return d
        namen, _ = py_importe(d)
        if nm in namen: return py_herkunft(namen[nm][0], namen[nm][1], tiefe + 1)
        for m in py_stern.get(d, []):
            h = py_herkunft(m, nm, tiefe + 1)
            if (h, nm) in py_def: return h
        return d
    py_fa = {}
    def py_fnalias(datei):
        """def g(): from . import m; return m  ->  {g: Datei von m}"""
        if datei not in py_fa:
            erg = {}
            try: baum = ast.parse(open(os.path.join(a.repo, datei), encoding="utf-8").read())
            except Exception: baum = None
            for n in (baum.body if baum else []):
                if isinstance(n, ast.FunctionDef) and not n.args.args:
                    imp = {}; ret = None
                    for b in n.body:
                        if isinstance(b, ast.ImportFrom):
                            for al in b.names:
                                d = py_modul_datei(datei, ((b.module or "") + "." + al.name).lstrip("."), b.level) if b.level else None
                                if d: imp[al.asname or al.name] = d
                        if isinstance(b, ast.Return) and isinstance(b.value, ast.Name): ret = b.value.id
                    if ret in imp: erg[n.name] = imp[ret]
            py_fa[datei] = erg
        return py_fa[datei]
    py_imp = {}   # datei -> (namen: lokal -> (zieldatei, name), aliase: lokal -> zieldatei)
    def py_modul_datei(basis, modul, ebene):
        teile = basis.split("/")[:-1]
        if ebene: teile = teile[:len(teile) - (ebene - 1)]
        else: teile = []
        pfad = "/".join(teile + ([m for m in modul.split(".") if m] if modul else []))
        if not ebene and modul and modul.startswith("simlev"): pfad = "python/" + modul.replace(".", "/")
        for k in (pfad + ".py", pfad + "/__init__.py"):
            if os.path.exists(os.path.join(a.repo, k)): return k
        return None
    def py_importe(datei):
        if datei in py_imp: return py_imp[datei]
        namen, aliase = {}, {}
        try: baum = ast.parse(open(os.path.join(a.repo, datei), encoding="utf-8").read())
        except Exception: baum = None
        for n in (ast.walk(baum) if baum else []):
            if isinstance(n, ast.ImportFrom):
                ziel = py_modul_datei(datei, n.module or "", n.level)
                for al in n.names:
                    sub = py_modul_datei(datei, ((n.module or "") + "." + al.name).lstrip("."), n.level) if n.level else None
                    if al.name == "*":
                        if ziel: py_stern.setdefault(datei, []).append(ziel)
                        continue
                    if sub: aliase[al.asname or al.name] = sub
                    elif ziel: namen[al.asname or al.name] = (ziel, al.name)
            elif isinstance(n, ast.Import):
                for al in n.names:
                    ziel = py_modul_datei(datei, al.name, 0)
                    if ziel: aliase[al.asname or al.name.split(".")[0]] = ziel
        py_imp[datei] = (namen, aliase); return py_imp[datei]
    JLX = jl_exportmodule(a.repo)
    JLG = jl_modulgruppen(a.repo)
    def jl_modultext(datei):
        return "\n".join(open(os.path.join(a.repo, d), encoding="utf-8").read() for d in JLG.get(datei, [datei]))
    jl_al = {}
    def jl_alias(datei):
        if datei not in jl_al:
            s = jl_modultext(datei)
            jl_al[datei] = {m.group(1): m.group(2) for m in re.finditer(r"^\s*(?:const\s+)?(\w+)\s*=\s*(?:SimLev\.)?([A-Z]\w*)\s*(?:#.*)?$", s, re.M)}
            for m in re.finditer(r"^\s*(?:const\s+)?(\w+)\s*=\s*parentmodule\(\s*@__MODULE__\s*\)\s*$", s, re.M): jl_al[datei][m.group(1)] = "SimLev"
        return jl_al[datei]
    jl_fa = {}
    def jl_fnalias(datei):
        """_D() = SimLev.Dependence (auch function _D() … SimLev.M … end in einer Zeile)."""
        if datei not in jl_fa:
            s = jl_modultext(datei)
            jl_fa[datei] = {f: "SimLev." + m for f, m in re.findall(r"^\s*(\w+)\(\)\s*=\s*(?:SimLev\.|parentmodule\(\s*@__MODULE__\s*\)\.)([A-Z]\w*)\s*(?:#.*)?$", s, re.M)}
        return jl_fa[datei]
    jl_un = {}
    def jl_using_namen(datei):
        """using ..SimLev: a, b / import ..SimLev: a  ->  {a, b} (Namen der Paketebene)"""
        if datei not in jl_un:
            s = jl_modultext(datei); m = set()
            for liste in re.findall(r"^\s*(?:using|import)\s+\.+SimLev\s*:\s*([^\n#]+)", s, re.M):
                m |= {x.strip() for x in liste.split(",") if x.strip()}
            jl_un[datei] = m
        return jl_un[datei]
    jl_using = {}
    def jl_module(datei):
        if datei not in jl_using:
            s = jl_modultext(datei); m = set()
            for z in re.findall(r"^\s*(?:using|import)\s+([^\n#]+)", s, re.M):
                for teil in z.split(":")[0].split(","):
                    teil = teil.strip().lstrip(".")
                    if teil: m.add(teil.split(".")[-1])
            jl_using[datei] = m
        return jl_using[datei]
    for z in E:
        sp = sprache(z["datei"])
        if sp == "c": continue
        if z["datei"] not in texte: texte[z["datei"]] = open(os.path.join(a.repo, z["datei"]), encoding="utf-8").read().split("\n")
        t = "\n".join(texte[z["datei"]][int(z["anfang"]) - 1:int(z["ende"])])
        roh = t   # grobe Karte: auch Namen in Zeichenketten (Text-Dispatch, Docstrings), ohne Kommentare
        grobtext = ohne_kommentare(roh, sp)
        t = re.sub(r'"""[\s\S]*?"""|\'\'\'[\s\S]*?\'\'\'', '""', t)          # Docstrings ohne Aufrufe
        if sp == "jl":   # Zeichenketten weg, Interpolationen $(…) bleiben (Aufrufe darin zählen)
            t = re.sub(r'"(?:\\.|[^"\\\n])*"', lambda m: " ".join(re.findall(r"\$\(((?:[^()]|\([^()]*\))*)\)", m.group(0))) or '""', t)
        else:
            t = re.sub(r'"(?:\\.|[^"\\\n])*"' + (r"|'(?:\\.|[^'\\\n])*'" if sp in ("r", "py") else ""), '""', t)
        t = re.sub(r"#=[\s\S]*?=#", "", t) if sp == "jl" else t
        t = re.sub(r"#[^\n]*", "", t) if sp in ("r", "py", "jl") else t
        if sp == "jl":
            t = re.sub(r"parentmodule\(\s*@__MODULE__\s*\)\.", "SimLev.", t)
            fa = jl_fnalias(z["datei"])                                   # _D() = SimLev.Dependence
            getter = {f for f in fa if re.search(r"(?<![\w.])" + re.escape(f) + r"\(\)", t)}   # der Aufruf der Lieferfunktion bleibt eine Kante
            if fa:
                lokal = {x: fa[f] for x, f in re.findall(r"\b(\w+)\s*=\s*(\w+)\(\)", t) if f in fa}
                t = re.sub(r"\b(\w+)\(\)\.", lambda m: (fa[m.group(1)] + ".") if m.group(1) in fa else m.group(0), t)
                for x, mod in lokal.items(): t = re.sub(r"(?<![\w.])" + re.escape(x) + r"\.", mod + ".", t)
            namen = set(m.group(1) for m in re.finditer(r"([A-Za-z_][\w!]*(?:\.[A-Za-z_][\w!]*)*)\.?\(", t)) | getter
        else:
            namen = set(m.group(1) for m in re.finditer(r"([A-Za-z_.][A-Za-z0-9_.]*)\s*\(", t))
        def waehle(kand, name):
            """Hüllenkanten nur bei eindeutiger Auflösung: gleiche Datei, sonst gleiches Modul/Klasse, sonst genau ein Kandidat"""
            kand = [w for w in kand if w is not z]
            if not kand: return []
            gl = [w for w in kand if w["datei"] == z["datei"]]
            if gl: return gl if len(gl) == 1 else [w for w in gl if w["name"].split(".")[:-1] == z["name"].split(".")[:-1]] or gl[:0]
            return kand if len(kand) == 1 else []
        ziele = []
        if sp == "r":
            namen |= set(re.findall(r"""(?:do\.call|match\.fun)\(\s*["'`]?([A-Za-z_.][A-Za-z0-9_.]*)""", roh))
            for n in sorted(set(re.findall(r"\bC_\w+", t))): ziele += [(w, "call") for w in nach_kurz[("c", n)] if w["schicht"] == "B"]
            for n in sorted(namen): ziele += [(w, "r") for w in nach_kurz[("r", n)] if w is not z]   # R: Namen eindeutig im Namensraum
        elif sp == "py":
            ext_al = py_ext_alias(z["datei"])                # Erweiterungsmodul _ext und seine Aliase (from . import _ext as X)
            for al in sorted(ext_al):
                for n in sorted(set(re.findall(r"(?<![\w.])" + re.escape(al) + r"\.(\w+)", t))):
                    if n in tab: ziele += [(w, "ext") for w in nach_kurz[("c", tab[n])] if w["schicht"] == "B"]
            imp_namen, imp_aliase = py_importe(z["datei"])
            # Text-Dispatch _ext("mod", "name") (python/simlev/_gnu_util.py) und Modulalias X = importlib.import_module("simlev.M")
            if "_ext" not in ext_al:
                for mod, nm in sorted(set(re.findall(r"""(?<![\w.])_ext\(\s*["'](\w+)["']\s*,\s*["'](\w+)["']""", roh))):
                    d = f"python/simlev/{mod}.py"
                    ziele += [(w, "py") for w in nach_kurz[("py", nm)] if w["datei"] == d and w["name"] == nm]
            lok = dict(re.findall(r"""(\w+)\s*=\s*importlib\.import_module\(\s*["']simlev\.(\w+)["']\s*\)""", roh))
            fa = dict(py_fnalias(z["datei"]))                 # Modul-Lieferfunktionen: eigene und importierte (W = _wd())
            for nm_, (d_, orig_) in imp_namen.items():
                g = py_fnalias(d_).get(orig_)
                if g: fa[nm_] = g
            fl = {x: fa[f] for x, f in re.findall(r"\b(\w+)\s*=\s*(\w+)\(\)", t) if f in fa}
            if lok or fl or fa:
                imp_aliase = dict(imp_aliase)
                for x, mod in lok.items():
                    if os.path.exists(os.path.join(a.repo, f"python/simlev/{mod}.py")): imp_aliase[x] = f"python/simlev/{mod}.py"
                imp_aliase.update(fl)
                for f, d_ in fa.items():
                    for nm in set(re.findall(r"(?<![\w.])" + re.escape(f) + r"\(\)\.(\w+)", t)):   # Aufruf oder Funktionswert (fg = _m().f)
                        d2 = py_herkunft(d_, nm)
                        ziele += [(w, "py") for w in nach_kurz[("py", nm)] if w["datei"] == d2 and w["name"] == nm]
            for n in sorted(namen):
                if n.startswith("self."):
                    k = z["name"].rsplit(".", 1)[0] + "." + n[5:]
                    ziele += [(w, "py") for w in nach_kurz[("py", n[5:])] if w["name"] == k and w["datei"] == z["datei"]]
                elif "." in n:                                            # Aufruf über Modul-Alias
                    vor, _, nm = n.rpartition(".")
                    if vor in imp_aliase:
                        d = py_herkunft(imp_aliase[vor], nm)
                        ziele += [(w, "py") for w in nach_kurz[("py", nm)] if w["datei"] == d and w["name"] == nm]
                else:
                    eigen = [w for w in nach_kurz[("py", n)] if w["datei"] == z["datei"] and "." not in w["name"] and w is not z]
                    init = [w for w in nach_kurz[("py", "__init__")] if w["datei"] == z["datei"] and w["name"] == n + ".__init__" and w is not z]
                    if eigen: ziele += [(w, "py") for w in eigen]
                    elif init: ziele += [(w, "py") for w in init]                 # Instanziierung C(...) -> C.__init__
                    elif n in imp_namen:
                        d, orig = imp_namen[n]; d = py_herkunft(d, orig)
                        ziele += [(w, "py") for w in nach_kurz[("py", orig)] if w["datei"] == d and w["name"] == orig]
                        ziele += [(w, "py") for w in nach_kurz[("py", "__init__")] if w["datei"] == d and w["name"] == orig + ".__init__"]
        else:
            for n in sorted(set(re.findall(r"ccall\(\s*\(\s*:(\w+)", t))): ziele += [(w, "ccall") for w in nach_kurz[("c", n)]]
            mod = z["name"].split(".")[0] if "." in z["name"] else ""
            # Methode zu Base.f im Paketmodul: Einheit gehört zum Paketmodul, Base.*-Methoden bleiben Kandidaten
            modk = {mod, ""} if mod in ("Base", "Core") else {mod}
            alias = jl_alias(z["datei"]); eigen_kurz = kurz(z["name"])
            for n in sorted(namen):
                if kurz(n) == eigen_kurz and "." not in n: continue       # Rekursion bzw. eigener Kopf; qualifizierte Aufrufe gelten
                kand = [w for w in nach_kurz[("jl", kurz(n))] if w is not z]
                if "." in n:                                              # qualifiziert: Modul.Name, Alias aufgelöst
                    teile = n.split(".")
                    if alias.get(teile[0], teile[0]) == "SimLev":             # Paketmodul (auch const SL = SimLev): SimLev.f, SimLev.X.f
                        rest = teile[1:]
                        if len(rest) == 1: ziele += [(w, "jl") for w in kand if w["name"] == rest[0]]
                        elif len(rest) == 2: ziele += [(w, "jl") for w in kand if w["name"] == ".".join(rest)]
                        continue
                    vor = n.rsplit(".", 1)[0].split(".")[-1]
                    vor = alias.get(vor, vor)
                    if vor in ("Base", "Core"): continue                  # Base-Funktionen nicht auf Paketmethoden auflösen
                    ziele += [(w, "jl") for w in kand if w["name"].split(".")[0] == vor or w["name"] == n]
                    continue
                if n in jl_using_namen(z["datei"]):                       # using ..SimLev: n
                    ob = [w for w in kand if w["name"] == n]
                    if ob: ziele += [(w, "jl") for w in ob]; continue
                if not mod and n in JLX and z["datei"] != "julia/src/exports.jl":   # Exportalias im Paketmodul: f -> M.f
                    ex = [w for w in kand if w["name"] == JLX[n] + "." + n]
                    if ex: ziele += [(w, "jl") for w in ex]; continue
                eigen = [w for w in kand if w["datei"] == z["datei"]] or \
                        [w for w in kand if (w["name"].split(".")[0] if "." in w["name"] else "") in modk]
                if eigen: ziele += [(w, "jl") for w in eigen]; continue
                ein = [w for w in kand if "." in w["name"] and w["name"].split(".")[0] in jl_module(z["datei"])]
                ziele += [(w, "jl") for w in ein]
        # Bezugskanten (art "bezug"): Name einer Hüllenfunktion als Wert ohne Aufruf (Rückruf, FUN = f, map(f, …),
        # sort(key=f), @cfunction(f, …), assign(":", f)); nicht als Feld (.f, $f, @f), Symbol (:f), Schlüsselwort (f =),
        # Zuweisungsziel, Parameter oder Schleifenvariable der Einheit; Auflösung wie bei Aufrufen, nur eindeutig
        bez_ziele = []
        kopf = t.split("\n", 1)[0]
        lokal = set(re.findall(r"(?<![\w.$@])([A-Za-z_.][\w.!]*)\s*(?:<<?-|(?<![=!<>:])=(?!=)|\bin\b)", t))
        lokal |= set(re.findall(r"[(,]\s*([A-Za-z_.][\w.]*)\s*(?:[=:,)]|::)", kopf))      # Parameter der Kopfzeile
        lokal |= set(re.findall(r"\b(?:for|lambda)\s+([A-Za-z_][\w]*)", t))
        for kl in re.findall(r"(?:function|def\s+\w+)\s*\(([^)]*)\)", t): lokal |= set(re.findall(r"(?:^|,)\s*\*{0,2}([A-Za-z_.][\w.]*)", kl))
        werte = set()
        for m in re.finditer(r"(?<![\w.$@:!])([A-Za-z_.][A-Za-z0-9_.]*)(?![\w.!])(\s*)(.?)", t):
            n, nach = m.group(1), m.group(3)
            if nach == "(" or (sp == "jl" and t[m.end(2):m.end(2) + 2] == ".("): continue   # Aufruf (schon erfasst)
            if nach == "=" and t[m.end(2):m.end(2) + 2] != "==": continue                  # Schlüsselwort oder Zuweisung
            if sp == "r" and nach == "<": continue
            if n in lokal or n == kurz(z["name"], z["datei"]): continue
            werte.add(n)
        for n in sorted(werte if z["schicht"] == "H" else ()):   # nur aus Hüllen-Einheiten
            if sp == "r":
                bez_ziele += [(w, "bezug") for w in nach_kurz[("r", n)] if w is not z and w["schicht"] == "H"]
            elif sp == "py":
                imp_namen, _ = py_importe(z["datei"])
                eigen = [w for w in nach_kurz[("py", n)] if w["datei"] == z["datei"] and "." not in w["name"] and w is not z]
                if eigen: bez_ziele += [(w, "bezug") for w in eigen]
                elif n in imp_namen:
                    d, orig = imp_namen[n]; d = py_herkunft(d, orig)
                    bez_ziele += [(w, "bezug") for w in nach_kurz[("py", orig)] if w["datei"] == d and w["name"] == orig]
            else:
                mod = z["name"].split(".")[0] if "." in z["name"] else ""
                modk = {mod, ""} if mod in ("Base", "Core") else {mod}
                kand = [w for w in nach_kurz[("jl", n)] if w is not z]
                eigen = [w for w in kand if w["datei"] == z["datei"]] or \
                        [w for w in kand if (w["name"].split(".")[0] if "." in w["name"] else "") in modk]
                bez_ziele += [(w, "bezug") for w in eigen if not re.search(r"\.(Base|Core)\.", "." + w["name"])]
        ziele += bez_ziele
        # grobe Kanten (jeder gleichnamige Kandidat) nur für "statisch erreicht" (nie_aufgerufen.py, sichere Seite)
        for n in sorted(set(re.findall(r"[A-Za-z_.][A-Za-z0-9_.!]*" if sp == "jl" else r"[A-Za-z_.][A-Za-z0-9_.]*", grobtext))):
            for w in nach_kurz[(sp, kurz(n, z["datei"]) if sp != "r" else n)]:
                if w is not z: grob.add((z["datei"], z["name"], w["datei"], w["name"]))
        for w, _ in ziele: grob.add((z["datei"], z["name"], w["datei"], w["name"]))
        ziele = list({(w["datei"], w["name"], w.get("signatur", ""), w.get("nr", ""), art): (w, art) for w, art in ziele}.values())   # gleiches Ziel nur einmal
        # Kandidatenzahl: verschiedene Funktionen (Datei, Name) je gesuchtem Namen; Julia-Methoden einer Funktion zählen einmal,
        # Konstruktoren C.__init__ werden je Klasse gezählt
        schl = lambda w: w["name"] if w["name"].endswith(".__init__") else kurz(w["name"], w["datei"])
        zahl = collections.defaultdict(set)
        for w, art in ziele: zahl[(schl(w), art)].add((w["datei"], w["name"]) if sp == "jl" else (w["datei"], w["name"], w.get("signatur", ""), w.get("nr", "")))
        for w, art in ziele:
            kanten.add((z["datei"], z["name"], w["datei"], w["name"], art, str(len(zahl[(schl(w), art)]))))
    alle = lese(os.path.join(a.register, "einheiten.tsv"))
    for k in kanten: grob.add(k[:4])
    tab = tabellen_kanten(a.repo, alle, nach_kurz,
                          lambda d: texte[d] if d in texte else texte.setdefault(d, open(os.path.join(a.repo, d), encoding="utf-8").read().split("\n")))
    n_ohne = len(grob); grob |= tab
    return kanten, grob, n_ohne, alle


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", required=True); ap.add_argument("--register", required=True); ap.add_argument("--check", action="store_true")
    ap.add_argument("--stufen", action="store_true", help="Stufenrichtung prüfen (schreibt nur --aus, --verstoesse, --paare)")
    ap.add_argument("--aus", help="mit --stufen: Kanten zwischen verschiedenen Bereichen als TSV")
    ap.add_argument("--verstoesse", help="mit --stufen: Befunde der Stufenrichtung als TSV")
    ap.add_argument("--paare", help="mit --stufen: Zahl der Kanten je Bereichspaar als TSV")
    ap.add_argument("--erlaubt", help="mit --stufen: Ausnahmetabelle (Vorgabe stufenrichtung_erlaubt.tsv neben dem Werkzeug)")
    a = ap.parse_args()
    if a.stufen: return stufen(a)
    if a.aus or a.verstoesse or a.paare or a.erlaubt: ap.error("--aus, --verstoesse, --paare und --erlaubt nur mit --stufen")
    kanten, grob, n_ohne, alle = karte(a)
    befunde = []
    if not a.check:   # --check schreibt nichts
        with open(os.path.join(a.register, "kanten.tsv"), "w", encoding="utf-8") as fh:
            fh.write("von_datei\tvon_name\tnach_datei\tnach_name\tart\tkandidaten\n")
            for k in sorted(kanten): fh.write("\t".join(k) + "\n")
        with open(os.path.join(a.register, "kanten_grob.tsv"), "w", encoding="utf-8") as fh:
            fh.write("von_datei\tvon_name\tnach_datei\tnach_name\n")
            for k in sorted(grob): fh.write("\t".join(k) + "\n")
    # Prüfungen
    info = {(z["datei"], z["name"]): z for z in alle}
    paare = collections.defaultdict(set)
    for z in alle:
        if z.get("bereich"): paare[z["datei"]].add((z["bereich"], z["schicht"]))
    for d, s in sorted(paare.items()):
        if len(s) > 1: befunde.append(("bereich_schicht", d, ",".join(sorted(f"{b}/{c}" for b, c in s))))
    frost = {(z["datei"], z["name"]) for z in lese(os.path.join(a.register, "frost.tsv")) if z["art"] == "rumpf"}
    for vd, vn, nd, nn, art, _ in sorted(kanten):
        v, n = info.get((vd, vn)), info.get((nd, nn))
        if not v or not n: continue
        if RANG[v["schicht"]] < RANG[n["schicht"]] and n.get("bereich") != "IHO":   # Wirtsanbindung (IHO) darf eingebunden werden
            befunde.append(("Schicht", f"{vd}:{vn}", f"{n['schicht']} {nd}:{nn}"))
        if (vd, vn) in frost and (nd, nn) not in frost: befunde.append(("Frost", f"{vd}:{vn}", f"{nd}:{nn}"))
    pfad = os.path.join(a.register, "kanten_befunde.tsv")
    bestand = {tuple(z.split("\t")) for z in open(pfad, encoding="utf-8").read().splitlines()[1:]} if os.path.exists(pfad) else set()
    if not a.check:
        with open(pfad, "w", encoding="utf-8") as fh:
            fh.write("pruefung\tort\tbefund\n")
            for b in befunde: fh.write("\t".join(b) + "\n")
    c = collections.Counter(k[4] for k in kanten); cb = collections.Counter(b[0] for b in befunde)
    print(f"{len(kanten)} Kanten ({', '.join(f'{k} {v}' for k, v in sorted(c.items()))}); Befunde: {dict(cb) or 0}")
    print(f"grobe Karte: {len(grob)} Kanten, davon {len(grob) - n_ohne} nur über Tabellen")
    if not a.check:
        return 0
    neu, weg = sorted(set(befunde) - bestand), sorted(bestand - set(befunde))   # --check: gegen den abgelegten Bestand
    for b in neu: print("neu\t" + "\t".join(b))
    for b in weg: print("entfallen\t" + "\t".join(b))
    print(f"gegen kanten_befunde.tsv: neu {len(neu)}, entfallen {len(weg)}")
    return 1 if (neu or weg) else 0


# ---------------------------------------------------------------- Stufenrichtung (--stufen)
HIER = os.path.dirname(os.path.abspath(__file__))
REST = "<dateirest>"
# Bereich aus dem Dateinamen, wenn weder die Einheit noch der Dateirest noch die Bau-Tabelle einen Bereich nennen
_NAME_BEREICH = [r"^core/sl[ck]_([a-z]{3})_", r"^core/cabi_([a-z]{3})[._]", r"^r/src/b_([a-z]{3})[._]",
                 r"^python/src/_ext_([a-z]{3})[._]", r"^julia/src/b_([a-z]{3})\.jl$", r"^r/R/(?:pz_)?([a-z]{3})[._]",
                 r"^python/simlev/_(?:pz_)?([a-z]{3})[._]", r"^julia/src/(?:pz_)?([a-z]{3})[._]"]


def stufen_def():
    """Stufen je Bereich aus zuordnen.py (eine Quelle für Zuordnung und Prüfung): Funktion stufe(bereich) und die
    bekannten Bereiche (FOLGE). zuordnen.py wird nur geladen, nicht ausgeführt."""
    import importlib.util
    spec = importlib.util.spec_from_file_location("_zuordnen_stufen", os.path.join(HIER, "zuordnen.py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    return m.stufe, set(m.FOLGE)


def lese_erlaubt(p):
    """Ausnahmen der Stufenrichtung: quelle_bereich, ziel_bereich, muster, grund (fnmatch; muster gegen
    "<quelle_datei>:<quelle_name> -> <ziel_datei>:<ziel_name>"); Zeilen mit # am Anfang sind Kommentare."""
    if not os.path.exists(p): sys.exit(f"karte_pruefen.py: Ausnahmetabelle {p} fehlt")
    t = [z for z in open(p, encoding="utf-8").read().split("\n") if z and not z.startswith("#")]
    k = t[0].split("\t")
    if k[:4] != ["quelle_bereich", "ziel_bereich", "muster", "grund"]: sys.exit(f"karte_pruefen.py: Kopf von {p}: {k}")
    aus = [dict(zip(k, z.split("\t"))) for z in t[1:]]
    for z in aus:
        if not z.get("grund"): sys.exit(f"karte_pruefen.py: Ausnahme ohne Grund in {p}: {z}")
    return aus


def stufen_einbindungen(repo, c_dateien):
    """C/C++: #include "x" außerhalb von Kommentaren; Ziel im Ordner der Datei, sonst die kanonische Datei in core/
    (Kopien in r/src und python/src/core zählen als die Datei in core/). Liefert (von_datei, zeile, nach_datei)."""
    kern = {os.path.basename(d): d for d in c_dateien if d.startswith("core/")}
    aus = []
    for d in sorted(c_dateien):
        p = os.path.join(repo, d)
        if not os.path.exists(p): continue
        s = ohne_kommentare(open(p, encoding="utf-8", errors="replace").read(), "c")
        for m in re.finditer(r'^[ \t]*#[ \t]*include[ \t]*"([^"]+)"', s, re.M):
            x = m.group(1); ziel = os.path.normpath(os.path.join(os.path.dirname(d), x))
            if ziel not in c_dateien: ziel = kern.get(os.path.basename(x))
            if ziel and ziel != d: aus.append((d, s.count("\n", 0, m.start()) + 1, ziel))
    return aus


def stufen_kontext(repo, einb, alle):
    """C/C++-Köpfe, die nur hinter einer einbindenden Datei übersetzen: Bezeichner im Code eines Kopfs (ohne Kommentare und
    Zeichenketten), die eine andere Kerndatei definiert (Makro, struct/class/union/enum, using/typedef, Namensraum,
    Rumpf, Konstante), die weder der Kopf selbst noch seine Einbindungen (mittelbar) liefern, wohl aber eine einbindende
    Datei mit ihren Einbindungen. Liefert (kopf, einbindende_datei, liefernde_datei, bezeichner)."""
    c = sorted({d for d in {z["datei"] for z in alle} if sprache(d) == "c"})
    code = {}
    for d in c:
        p = os.path.join(repo, d)
        if os.path.exists(p):
            s = open(p, encoding="utf-8", errors="replace").read(); code[d] = ersetze_art(s, zerlege(s, "c"), b"ks")
    definiert = collections.defaultdict(set)   # Datei -> Bezeichner
    for d, s in code.items():
        for mu in (r"^[ \t]*#[ \t]*define[ \t]+(\w+)", r"\b(?:struct|class|union|enum(?:[ \t]+class)?)[ \t]+(\w+)[ \t\n]*[{:]",
                   r"\busing[ \t]+(\w+)[ \t]*=", r"\btypedef\b[^;{}]*?\b(\w+)[ \t]*;", r"\bnamespace[ \t]+(\w+)[ \t\n]*\{"):
            definiert[d] |= set(re.findall(mu, s, re.M))
    for z in alle:
        if sprache(z["datei"]) == "c" and z["art"] in ("rumpf", "konstante"): definiert[z["datei"]].add(kurz(z["name"]))
    wo = collections.defaultdict(set)
    for d, ns in definiert.items():
        for n in ns: wo[n].add(d)
    direkt = collections.defaultdict(set); von = collections.defaultdict(set)
    for vd, _, nd in einb: direkt[vd].add(nd); von[nd].add(vd)
    huelle = {}
    def schluss(d):
        if d not in huelle:
            huelle[d] = {d}; stapel = [d]
            while stapel:
                for x in direkt[stapel.pop()]:
                    if x not in huelle[d]: huelle[d].add(x); stapel.append(x)
        return huelle[d]
    aus = set()
    for h in c:
        if not h.endswith(".h") or h not in code or not von[h]: continue
        eigen = set().union(*(definiert[x] for x in schluss(h)))
        # frei genutzt: nicht nach . -> ::, nicht als lokale Variable oder Parameter deklariert, mindestens 4 Zeichen, mit
        # Unterstrich, Großbuchstabe oder Ziffer (globale Namen des Kerns; Wörter wie value sind meist Felder)
        frei = set(re.findall(r"(?<![\w.>:])(?<!->)([A-Za-z_]\w{3,})\b", code[h]))
        lokal = set(re.findall(r"\b(?:int|unsigned|long|double|float|bool|char|auto|size_t|u?int(?:8|16|32|64)_t|const)\b[ \t*&]+([A-Za-z_]\w*)", code[h]))
        fehlt = {n for n in frei - eigen - lokal if wo.get(n) and re.search(r"[_A-Z0-9]", n)}   # Namen wie sl_x, SIMLEV_X
        for p in sorted(von[h]):
            liefer = {x for x in schluss(p) - schluss(h) if x.endswith(".h")}   # liefern können nur Köpfe
            for n in sorted(fehlt):
                for f in sorted(wo[n] & liefer): aus.add((h, p, f, n))
    return sorted(aus)


def stufen_py_importe(repo, py_dateien, py_namen):
    """Python: from … import / import innerhalb von python/simlev (ast, auch in Funktionen). Ziel ist die Einheit, die
    den Namen definiert (Weiterreichen über from .m import n bis Tiefe 4 verfolgt), sonst das Modul (Name leer).
    Liefert (von_datei, zeile, nach_datei, nach_name)."""
    def modul_datei(basis, modul, ebene):
        teile = basis.split("/")[:-1]
        teile = teile[:len(teile) - (ebene - 1)] if ebene else []
        pfad = "/".join(teile + ([m for m in modul.split(".") if m] if modul else []))
        if not ebene and modul and modul.split(".")[0] == "simlev": pfad = "python/" + modul.replace(".", "/")
        for k in (pfad + ".py", pfad + "/__init__.py"):
            if k in py_dateien: return k
        return None
    baeume = {}
    def baum(d):
        if d not in baeume:
            try: baeume[d] = ast.parse(open(os.path.join(repo, d), encoding="utf-8").read())
            except (SyntaxError, OSError): baeume[d] = None
        return baeume[d]
    def herkunft(d, n, tiefe=0):
        if (d, n) in py_namen or tiefe > 4: return d
        b = baum(d)
        for k in (b.body if b else []):
            if isinstance(k, ast.ImportFrom):
                for al in k.names:
                    if (al.asname or al.name) == n and al.name != "*":
                        z = modul_datei(d, k.module or "", k.level)
                        if z: return herkunft(z, al.name, tiefe + 1)
        return d
    aus = []
    for d in sorted(py_dateien):
        b = baum(d)
        for k in (ast.walk(b) if b else []):
            if isinstance(k, ast.ImportFrom):
                ziel = modul_datei(d, k.module or "", k.level)
                for al in k.names:
                    sub = modul_datei(d, ((k.module or "") + "." + al.name).lstrip("."), k.level) if k.level or (k.module or "").startswith("simlev") else None
                    if sub: aus.append((d, k.lineno, sub, ""))
                    elif ziel and al.name == "*": aus.append((d, k.lineno, ziel, ""))
                    elif ziel: h = herkunft(ziel, al.name); aus.append((d, k.lineno, h, al.name if (h, al.name) in py_namen else ""))
            elif isinstance(k, ast.Import):
                for al in k.names:
                    ziel = modul_datei(d, al.name, 0)
                    if ziel: aus.append((d, k.lineno, ziel, ""))
    return aus


def stufen_jl(repo, jl_dateien, jl_einheiten):
    """Julia: include("…") und using/import von Paketmodulen (..SimLev, ..SimLev.M, ..M, .M); mit Namensliste je Name
    die Einheiten M.name (bzw. name im Paketmodul SimLev), sonst die Moduldatei. Fremde Pakete zählen nicht.
    Liefert (von_datei, zeile, nach_datei, nach_name, art)."""
    modul = {"SimLev": os.path.join("julia", "src", "SimLev.jl")}
    texte = {}
    for d in sorted(jl_dateien):
        p = os.path.join(repo, d)
        if not os.path.exists(p): continue
        roh = open(p, encoding="utf-8").read()
        texte[d] = ersetze_art(roh, zerlege(roh, "jl"), b"ks")            # ohne Kommentare und Zeichenketten
        for m in re.finditer(r"^module\s+(\w+)", texte[d], re.M): modul.setdefault(m.group(1), d)
    je_name = collections.defaultdict(list)
    for z in jl_einheiten: je_name[z["name"]].append(z)
    aus = []
    for d, s in sorted(texte.items()):
        roh = ohne_kommentare(open(os.path.join(repo, d), encoding="utf-8").read(), "jl")
        for m in re.finditer(r'^[ \t]*include\(\s*"([^"]+)"\s*\)', roh, re.M):
            ziel = os.path.normpath(os.path.join(os.path.dirname(d), m.group(1)))
            if ziel in jl_dateien: aus.append((d, roh.count("\n", 0, m.start()) + 1, ziel, "", "include"))
        for m in re.finditer(r"^[ \t]*(using|import)[ \t]+([^\n]+)", s, re.M):
            zeile = s.count("\n", 0, m.start()) + 1
            kopf, _, namen = m.group(2).partition(":")
            for teil in kopf.split(","):
                pfad = teil.strip().split()[0] if teil.strip() else ""
                if not pfad.startswith(".") and pfad.split(".")[0] != "SimLev": continue   # fremdes Paket
                M = [x for x in pfad.lstrip(".").split(".") if x][-1:] or [""]
                M = M[0]
                if M not in modul or (M == "SimLev" and not namen): continue   # Paketmodul als Namensraum: Aufrufe zählen
                getroffen = False
                for n in [x.strip().split()[0] for x in namen.split(",") if x.strip()] if namen else []:
                    voll = n if M == "SimLev" else M + "." + n
                    for w in je_name.get(voll, []): aus.append((d, zeile, w["datei"], w["name"], m.group(1))); getroffen = True
                if not getroffen: aus.append((d, zeile, modul[M], "", m.group(1)))
    return aus


def stufen_verteiler(repo):
    """Zweige des Verteilers research_vec (core/slk_iba_verteiler.h): op -> Rumpf (simlev::rv_op_<n>)."""
    p = os.path.join(repo, "core", "slk_iba_verteiler.h")
    if not os.path.exists(p): return {}
    s = ohne_kommentare(open(p, encoding="utf-8").read(), "c"); zw = {}
    k = s.find("static bool research_vec(")
    for m in re.finditer(r"((?:case\s+\d+\s*:\s*)+)return\s+(rv_op_\d+)\s*\(", s[k:] if k >= 0 else ""):
        for op in re.findall(r"\d+", m.group(1)): zw[int(op)] = "simlev::" + m.group(2)
    return zw


def stufen_kanten(a):
    """Kanten der Stufenprüfung: (roh, ende, stufe, bekannt, erlaubt); roh: (von_datei, von_name, nach_datei, nach_name,
    art) -> kandidaten, auch innerhalb eines Bereichs; ende(datei, name) -> (bereich, schicht)."""
    stufe, bekannt = stufen_def()
    erlaubt = lese_erlaubt(a.erlaubt or os.path.join(HIER, "stufenrichtung_erlaubt.tsv"))
    kanten, _, _, alle = karte(a)
    # Bereich je Datei: Dateirest, sonst Bau-Tabelle (ein Bereich), sonst Dateiname
    tab = {z["datei"]: z.get("bereich", "") for z in lese(os.path.join(a.repo, "core", "dateien.tsv"))}
    rest = {z["datei"]: z for z in alle if z["art"] == "dateirest"}
    def datei_bereich(d):
        b = rest[d]["bereich"] if d in rest and rest[d]["bereich"] else ""
        if not b and re.fullmatch(r"[A-Z]{3}", tab.get(d, "")): b = tab[d]
        if not b:
            for mu in _NAME_BEREICH:
                m = re.match(mu, d)
                if m and m.group(1).upper() in bekannt: b = m.group(1).upper(); break
        return b
    db = {d: datei_bereich(d) for d in {z["datei"] for z in alle}}
    # Bereich und Schicht je Einheit (Datei, Name); Überladungen mit verschiedenem Bereich: der erste in Zeilenfolge
    info = {}
    for z in alle:
        k = (z["datei"], REST if z["art"] == "dateirest" else z["name"])
        if k not in info or (not info[k][0] and z["bereich"]): info[k] = (z["bereich"] or db[z["datei"]], z["schicht"])
    def ende(d, n):
        if (d, n) in info: return info[(d, n)]
        return (db.get(d, ""), rest[d]["schicht"] if d in rest else "")
    rumpf = collections.defaultdict(list)
    for z in alle:
        if z["art"] == "rumpf": rumpf[z["datei"]].append((int(z["anfang"]), int(z["ende"]), z["name"]))
    def einheit_an(d, zeile):
        """innerster Rumpf um die Zeile, sonst der Dateirest"""
        drin = [(e - s, n) for s, e, n in rumpf.get(d, []) if s <= zeile <= e]
        return min(drin)[1] if drin else REST
    roh = {}   # (vd, vn, nd, nn, art) -> kandidaten
    for vd, vn, nd, nn, art, kand in kanten: roh[(vd, vn, nd, nn, art)] = kand
    dateien = {z["datei"] for z in alle}
    einb = stufen_einbindungen(a.repo, {d for d in dateien if sprache(d) == "c"})
    for vd, zl, nd in einb:
        roh.setdefault((vd, einheit_an(vd, zl), nd, REST, "include"), "1")
    for h, p, f, n in stufen_kontext(a.repo, einb, alle):   # Kopf übersetzt nur hinter p, braucht n aus f
        roh.setdefault((h, REST, f, n if (f, n) in info else REST, "kontext"), "1")
        if not (db.get(f) in bekannt and stufe(db[f]) < 0):   # Wirtsrahmen (IHO, GKX) setzt die einbindende Datei mit Absicht
            roh.setdefault((h, REST, p, REST, "einbettung"), "1")
    py_namen = {(z["datei"], z["name"]) for z in alle if z["datei"].endswith(".py") and z["art"] in ("rumpf", "konstante")}
    py_namen |= {(z["datei"], z["name"].split(".")[0]) for z in alle if z["datei"].endswith(".py") and z["art"] == "rumpf"}
    for vd, zl, nd, nn in stufen_py_importe(a.repo, {d for d in dateien if d.endswith(".py")}, py_namen):
        ziel = nn if (nd, nn) in info else REST
        if ziel == REST and nn:   # Klasse: Bereich der Methoden
            m = sorted(z["name"] for z in alle if z["datei"] == nd and z["name"].startswith(nn + "."))
            ziel = m[0] if m else REST
        roh.setdefault((vd, einheit_an(vd, zl), nd, ziel, "import"), "1")
    jl_e = [z for z in alle if z["datei"].endswith(".jl") and z["art"] in ("rumpf", "konstante")]
    for vd, zl, nd, nn, art in stufen_jl(a.repo, {d for d in dateien if d.endswith(".jl")}, jl_e):
        roh.setdefault((vd, einheit_an(vd, zl), nd, nn or REST, art), "1")
    # Verteiler: Aufruf von research_vec mit fester op in einer Hüllen-Einheit -> Rumpf des Zweigs (Bereich je Zweig)
    zw = stufen_verteiler(a.repo); kern_datei = {z["name"]: z["datei"] for z in alle if z["art"] == "rumpf" and sprache(z["datei"]) == "c"}
    texte = {}
    for z in alle:
        if z["art"] != "rumpf" or z["schicht"] != "H": continue
        d = z["datei"]
        if d not in texte: texte[d] = ohne_kommentare(open(os.path.join(a.repo, d), encoding="utf-8").read(), sprache(d)).split("\n")
        t = "\n".join(texte[d][int(z["anfang"]) - 1:int(z["ende"])])
        for op in sorted({int(x) for x in re.findall(r"research_vec\s*\(\s*(\d+)", t)}):
            n = zw.get(op)
            if n and n in kern_datei: roh.setdefault((d, z["name"], kern_datei[n], n, "verteiler"), "1")
    return roh, ende, stufe, bekannt, erlaubt


def stufen(a):
    """--stufen: alle Kanten zwischen Bereichen (Aufrufe und Bezüge aller Sprachen aus der Karte, C/C++-Einbindungen,
    Python-Importe, Julia include/using/import, Verteilerzweige von research_vec) mit Bereich, Stufe und Schicht beider
    Enden; Befund, wenn die Kante von einer inneren zu einer äußeren Stufe zeigt und keine Ausnahme sie erlaubt.
    Schreibt nur --aus, --verstoesse und --paare; Ende 1 nur mit --check bei Befunden."""
    roh, ende, stufe, bekannt, erlaubt = stufen_kanten(a)
    # Zeilen zwischen verschiedenen Bereichen
    def fmt(x): return "" if x is None else ("%g" % x)
    zeilen = []
    for (vd, vn, nd, nn, art), kand in roh.items():
        if (vd, vn) == (nd, nn): continue
        qb, qs = ende(vd, vn); zb, zs = ende(nd, nn)
        if qb and qb == zb: continue
        qst = stufe(qb) if qb in bekannt else None; zst = stufe(zb) if zb in bekannt else None
        befund = grund = ""
        if not qb or not zb: befund = "ohne_bereich"
        elif qst is None or zst is None: befund = "bereich_unbekannt"
        elif qst < zst:
            ort = f"{vd}:{vn} -> {nd}:{nn}"
            e = next((r for r in erlaubt if fnmatch.fnmatch(qb, r["quelle_bereich"]) and fnmatch.fnmatch(zb, r["ziel_bereich"])
                      and fnmatch.fnmatch(ort, r["muster"])), None)
            befund, grund = ("erlaubt", e["grund"]) if e else ("mehrdeutig", "") if kand not in ("", "1") else ("stufe", "")
        zeilen.append([vd, vn, qb, fmt(qst), qs, nd, nn, zb, fmt(zst), zs, art, sprache(vd), kand, befund, grund])
    zeilen.sort()
    paar = collections.Counter((z[2], z[7]) for z in zeilen)
    kopf = ["quelle_datei", "quelle_name", "quelle_bereich", "quelle_stufe", "quelle_schicht", "ziel_datei", "ziel_name",
            "ziel_bereich", "ziel_stufe", "ziel_schicht", "art", "sprache", "kandidaten", "befund", "grund", "kanten_paar"]
    def schreibe(p, reihen):
        with open(p, "w", encoding="utf-8") as fh:
            fh.write("\t".join(kopf) + "\n")
            for z in reihen: fh.write("\t".join(z + [str(paar[(z[2], z[7])])]) + "\n")
    verst = [z for z in zeilen if z[13] in ("stufe", "bereich_unbekannt")]
    if a.aus: schreibe(a.aus, zeilen)
    if a.verstoesse: schreibe(a.verstoesse, verst)
    if a.paare:
        vp = collections.Counter((z[2], z[7]) for z in verst)
        with open(a.paare, "w", encoding="utf-8") as fh:
            fh.write("quelle_bereich\tquelle_stufe\tziel_bereich\tziel_stufe\tkanten\tverstoesse\n")
            for (q, ziel), n in sorted(paar.items()):
                fh.write(f"{q}\t{fmt(stufe(q)) if q in bekannt else ''}\t{ziel}\t{fmt(stufe(ziel)) if ziel in bekannt else ''}\t{n}\t{vp[(q, ziel)]}\n")
    cb = collections.Counter(z[13] or "in_ordnung" for z in zeilen)
    print(f"{len(zeilen)} Kanten zwischen Bereichen in {len(paar)} Bereichspaaren; "
          f"Arten: {', '.join(f'{k} {v}' for k, v in sorted(collections.Counter(z[10] for z in zeilen).items()))}")
    print(f"Befunde: {', '.join(f'{k} {v}' for k, v in sorted(cb.items()))}")
    vs = collections.Counter((z[4], z[11]) for z in verst)
    print(f"Verstöße je Schicht/Sprache: {', '.join(f'{s}/{l} {v}' for (s, l), v in sorted(vs.items())) or 0}; "
          f"Bereichspaare mit Verstoß: {len({(z[2], z[7]) for z in verst})}")
    return 1 if (a.check and verst) else 0


def sprache(datei):
    return {".py": "py", ".R": "r", ".jl": "jl"}.get(os.path.splitext(datei)[1], "c")


if __name__ == "__main__":
    sys.exit(main())
