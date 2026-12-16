#!/usr/bin/env python3
"""tests/werkzeuge/kernkarte/kernkarte_ir.py – eine Übersetzungseinheit mit clang zu LLVM-IR übersetzen und sofort zu
Definitionen und Kanten verdichten (Hilfsprogramm von kernkarte.py).

    python3 -I -B kernkarte_ir.py <clang++> <repo> <arbeitsordner> <quelle> [Schalter …]

Ruft ``<clang++> -S -emit-llvm -O0 -Xclang -disable-llvm-passes -femit-all-decls -g -w [Schalter …] <quelle> -o -`` im
Arbeitsordner auf und liest die IR zeilenweise aus der Pipe (keine Datei, nie die ganze IR im Speicher). Behalten werden
nur die Metadaten, die für Definitionen und Aufrufstellen nötig sind (DISubprogram, DIFile, DILexicalBlock*,
DICompositeType, DINamespace, DILocation). Ausgabe auf stdout (JSON):

  dateien   Liste der Quelldateien (absolut); Indizes darauf in defs und aufrufe
  defs      mangled -> [name, datei, zeile, umschließende Funktion (mangled) oder null, intern 0/1, künstlich 0/1]
            (name aus DISubprogram, mit Vorlagenargumenten; künstlich = vom Compiler erzeugt, DIFlagArtificial);
            nur Definitionen in Dateien unter <repo>
  aufrufe   [rufer, ziel, art, datei, zeile, spalte]; art: direkt (call/invoke), zeiger (Adresse einer Funktion im
            Rumpf benutzt), global (Bezug auf eine globale Variable), std (Durchreichung: der Rufer ruft eine
            Funktion außerhalb von <repo>, etwa eine Instanz einer Vorlage der Standardbibliothek, die ihrerseits –
            direkt oder über weitere solche Funktionen – eine Funktion unter <repo> ruft oder deren Adresse nimmt);
            datei/zeile/spalte der Aufrufstelle im Rufer (bei Makros die Stelle der Expansion), datei -1 ohne Ort.
            Nur Rufer unter <repo>; Ziele, die außerhalb von <repo> definiert sind, entfallen (nach Durchreichung)
  indirekt  [rufer, zeile]: Aufrufe über Zeigerwerte (Ziel nicht statisch bekannt)
  decls     deklarierte, nicht definierte Funktionen
  aliase    alias -> Ziel (z. B. Konstruktor C1 -> C2)
  globale   name -> [funktionen im Initialisierer, globale im Initialisierer, intern 0/1]
  eintraege name -> [strukturtyp, [[zeichenkette, funktion], …]] je Element eines Feldes von Strukturen
            (Registrierungstabellen R_CallMethodDef, PyMethodDef)
Ende 0; bei einem Übersetzungsfehler Ende 1 mit der Meldung von clang auf stderr.
"""
import json
import os
import re
import subprocess
import sys

RX_META = re.compile(r"^!(\d+) = (?:distinct )?!(DISubprogram|DIFile|DILexicalBlock|DILexicalBlockFile|"
                     r"DICompositeType|DINamespace|DILocation)\((.*)\)\s*$")
RX_FIELD = re.compile(r'(\w+): ("(?:[^"\\]|\\.)*"|![0-9]+|[\w.|-]+)')
RX_NAME = r'@("(?:[^"\\]|\\.)+"|[-\w.$]+)'
RX_DEF = re.compile(r"^define\b([^@]*)" + RX_NAME + r"\(")
RX_DECL = re.compile(r"^declare\b[^@]*" + RX_NAME + r"\(")
RX_GLOB = re.compile(r"^" + RX_NAME + r" = ([^\n]*)$")
RX_REF = re.compile(RX_NAME)
RX_DBG_DEF = re.compile(r"!dbg !(\d+)\s*\{?\s*$")
RX_LOC = re.compile(r"!dbg !(\d+)")
RX_CALL = re.compile(r"^(?:%\S+ = )?(?:tail |musttail |notail )?(?:call|invoke|callbr)\b")
RX_CALLEE = re.compile(r"(@(\"(?:[^\"\\]|\\.)+\"|[-\w.$]+)|%[-\w.$\"]+)\(")
RX_INVOKE = re.compile(r"(?:%\S+ = )?invoke\b")
RX_STR = re.compile(r'c"((?:[^"\\]|\\[0-9A-Fa-f]{2}|\\\\)*)"')


def nm(s):
    return s[1:-1] if s.startswith('"') else s


def cstr(s):
    """Inhalt einer LLVM-Zeichenkette c"…" (\\XX-Escapes) bis zum ersten Nullbyte."""
    out = bytearray()
    i = 0
    while i < len(s):
        if s[i] == "\\" and re.fullmatch(r"[0-9A-Fa-f]{2}", s[i + 1:i + 3]):
            out.append(int(s[i + 1:i + 3], 16))
            i += 3
        elif s[i] == "\\" and s[i + 1:i + 2] == "\\":
            out.append(92)
            i += 2
        else:
            out += s[i].encode("utf-8")
            i += 1
    return out.split(b"\0")[0].decode("utf-8", "replace")


def main(argv):
    clang, root, cwd, quelle, schalter = argv[0], os.path.normpath(argv[1]), argv[2], argv[3], argv[4:]
    cmd = [clang, "-S", "-emit-llvm", "-O0", "-Xclang", "-disable-llvm-passes", "-femit-all-decls", "-g", "-w"] + \
        schalter + [quelle, "-o", "-"]
    p = subprocess.Popen(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                         encoding="utf-8", errors="replace", bufsize=1 << 20)
    meta = {}            # id -> (art, felder) nur für die benötigten Arten; DILocation kompakt (zeile, spalte, scope)
    defs_raw = {}        # mangled -> (dbg-id, intern)
    decls, aliase, glob_lines = set(), {}, {}
    roh_aufrufe = []     # (rufer, ziel, art, loc-id)
    indirekt = []        # (rufer, loc-id)
    cur, pend = None, None
    for line in p.stdout:
        c0 = line[:1]
        if c0 == "!":
            m = RX_META.match(line)
            if m:
                art = m.group(2)
                felder = dict(RX_FIELD.findall(m.group(3)))
                if art == "DILocation":
                    meta[int(m.group(1))] = ("L", int(felder.get("line", "0")), int(felder.get("column", "0")),
                                             felder.get("scope"))
                else:
                    if art == "DISubprogram":         # flags: A | B | … (Wert mit Leerzeichen)
                        felder["flags"] = "DIFlagArtificial" if "DIFlagArtificial" in m.group(3) else ""
                    meta[int(m.group(1))] = (art, felder)
            continue
        if cur is not None:
            if c0 == "}":
                cur = None
                pend = None
                continue
            s = line.strip()
            if not s or s.startswith(";"):
                continue
            if pend is not None and s.startswith(("to label", "unwind label")):
                loc = RX_LOC.search(s)
                if loc:
                    for i in pend:
                        roh_aufrufe[i] = roh_aufrufe[i][:3] + (int(loc.group(1)),)
                pend = None
                continue
            pend = None
            loc = RX_LOC.search(s)
            lid = int(loc.group(1)) if loc else None
            m = RX_CALL.match(s)
            neu = []
            if m:
                rest = s[m.end():]
                mm = RX_CALLEE.search(rest)
                if mm and mm.group(1).startswith("@"):
                    ziel = nm(mm.group(2))
                    if not ziel.startswith("llvm."):
                        neu.append(len(roh_aufrufe))
                        roh_aufrufe.append((cur, ziel, "direkt", lid))
                elif mm:
                    indirekt.append((cur, lid))
                rest_refs = rest[mm.end():] if mm else rest
            else:
                rest_refs = s
            for r in RX_REF.findall(rest_refs):
                r = nm(r)
                if r.startswith("llvm."):
                    continue
                neu.append(len(roh_aufrufe))
                roh_aufrufe.append((cur, r, "ref", lid))
            if lid is None and m and RX_INVOKE.match(s):      # Ort steht in der Folgezeile (to label … unwind …)
                pend = neu
            continue
        if c0 == "d":
            if line.startswith("define"):
                m = RX_DEF.match(line)
                if m:
                    name = nm(m.group(2))
                    d = RX_DBG_DEF.search(line.rstrip())
                    pref = m.group(1)
                    defs_raw[name] = (int(d.group(1)) if d else None,
                                      1 if re.search(r"\b(internal|private)\b", pref) else 0)
                    cur = name
                continue
            if line.startswith("declare"):
                m = RX_DECL.match(line)
                if m:
                    decls.add(nm(m.group(1)))
                continue
        if c0 == "@":
            m = RX_GLOB.match(line.rstrip("\n"))
            if m:
                g, rest = nm(m.group(1)), m.group(2)
                ma = re.match(r"(?:[\w()]+\s+)*?alias\b[^@]*" + RX_NAME, rest)
                if ma and re.search(r"\balias\b", rest.split("@")[0]):
                    aliase[g] = nm(ma.group(1))
                else:
                    glob_lines[g] = rest
    err = p.stderr.read()
    rc = p.wait()
    if rc != 0:
        sys.stderr.write("clang-Fehler (%d) bei %s:\n%s\n" % (rc, quelle, err[-4000:]))
        return 1

    funcs = set(defs_raw) | decls | set(aliase)
    strings = {}
    globale, eintraege = {}, {}
    for g, rest in glob_lines.items():
        if g.startswith(".str") or "c\"" in rest.split(",")[0]:
            ms = RX_STR.search(rest)
            if ms:
                strings[g] = cstr(ms.group(1))
    for g, rest in glob_lines.items():
        if g in strings:
            continue
        refs = [nm(x) for x in RX_REF.findall(rest)]
        fr = sorted({aliase.get(r, r) for r in refs if r in funcs})
        gr = sorted({r for r in refs if r in glob_lines and r != g and r not in strings})
        intern = 1 if re.match(r"(?:\w+\s+)*?(internal|private)\b", rest) else 0
        if fr or gr:
            globale[g] = [fr, gr, intern]
        if fr and "{" in rest:
            paare = []
            for grp in re.finditer(r"\{([^{}]*)\}", rest):
                rr = [nm(x) for x in RX_REF.findall(grp.group(1))]
                s_ = next((strings[x] for x in rr if x in strings), None)
                f_ = next((aliase.get(x, x) for x in rr if x in funcs), None)
                if s_ is not None and f_ is not None:
                    paare.append([s_, f_])
            if paare:
                mt = re.search(r"%(?:struct|class)\.([\w.]+) \{", rest)
                eintraege[g] = [mt.group(1) if mt else "", paare]

    dateien, dindex = [], {}

    def datei_idx(fid):
        e = meta.get(fid)
        if not e or e[0] != "DIFile":
            return -1
        fn = nm(e[1].get("filename", '""'))
        dr = nm(e[1].get("directory", '""'))
        pth = os.path.normpath(fn if os.path.isabs(fn) else os.path.join(dr, fn))
        if pth not in dindex:
            dindex[pth] = len(dateien)
            dateien.append(pth)
        return dindex[pth]

    def ref(v):
        return int(v[1:]) if v and v.startswith("!") and v[1:].isdigit() else None

    def scope_datei(sid, tiefe=0):
        e = meta.get(sid)
        if e is None or tiefe > 50:
            return -1
        if e[0] == "DIFile":
            return datei_idx(sid)
        f = ref(e[1].get("file"))
        if f is not None:
            return datei_idx(f)
        return scope_datei(ref(e[1].get("scope")), tiefe + 1)

    def umschliessend(sp):
        s, seen = ref(meta[sp][1].get("scope")), set()
        while s is not None and s not in seen:
            seen.add(s)
            e = meta.get(s)
            if e is None or e[0] == "DIFile":
                return None
            if e[0] == "DISubprogram":
                return nm(e[1].get("linkageName") or e[1].get("name") or '""')
            s = ref(e[1].get("scope"))
        return None

    # Definitionen: umschließende Funktion über den Namen der Definition (Deklaration in der Klasse ist kein Rumpf)
    sp_def = {}
    for name, (sp, intern) in defs_raw.items():
        if sp is not None and sp in meta and meta[sp][0] == "DISubprogram":
            sp_def[name] = sp
    defs = {}
    for name, (sp, intern) in defs_raw.items():
        if name not in sp_def:
            defs[name] = [None, -1, 0, None, intern, 1]
            continue
        f = meta[sp][1]
        enc = umschliessend(sp)
        if enc is not None and enc not in defs_raw:      # umschließende Funktion ohne Rumpf in dieser Einheit
            enc = None
        defs[name] = [nm(f.get("name", '""')), datei_idx(ref(f.get("file"))), int(f.get("line", "0")), enc, intern,
                      1 if f.get("flags") else 0]

    def im_repo(pth):
        return pth == root or pth.startswith(root + os.sep)
    repo_def = {m for m, v in defs.items() if v[1] >= 0 and im_repo(dateien[v[1]])}
    fremd_def = set(defs) - repo_def
    aus = {}                                  # Funktion außerhalb von <repo> -> ihre Ziele (direkt, zeiger)
    for rufer, ziel, art, lid in roh_aufrufe:
        if rufer in fremd_def and (art == "direkt" or ziel in funcs):
            aus.setdefault(rufer, set()).add(aliase.get(ziel, ziel))
    durch_memo = {}

    def durch(f):
        """Funktionen unter <repo>, die f (außerhalb) direkt oder über weitere Funktionen außerhalb erreicht."""
        if f in durch_memo:
            return durch_memo[f]
        seen, st, out = {f}, [f], set()
        while st:
            x = st.pop()
            for y in aus.get(x, ()):
                if y in repo_def:
                    out.add(y)
                elif y in fremd_def and y not in seen:
                    seen.add(y)
                    st.append(y)
        durch_memo[f] = out
        return out

    aufrufe = []
    for rufer, ziel, art, lid in roh_aufrufe:
        if rufer not in repo_def:
            continue
        ziel = aliase.get(ziel, ziel)
        if art == "ref":
            if ziel in funcs:
                art = "zeiger"
            elif ziel in globale:
                art = "global"
            else:
                continue
        e = meta.get(lid) if lid is not None else None
        ort = [scope_datei(ref(e[3])), e[1], e[2]] if e and e[0] == "L" else [-1, 0, 0]
        if ziel in fremd_def:
            if art == "global":
                continue
            for y in sorted(durch(ziel)):
                aufrufe.append([rufer, y, "std"] + ort)
            continue
        aufrufe.append([rufer, ziel, art] + ort)
    ind = []
    for rufer, lid in indirekt:
        if rufer not in repo_def:
            continue
        e = meta.get(lid) if lid is not None else None
        ind.append([rufer, e[1] if e and e[0] == "L" else 0])
    defs = {m: v for m, v in defs.items() if m in repo_def}
    json.dump({"quelle": os.path.normpath(os.path.join(cwd, quelle)), "dateien": dateien, "defs": defs,
               "aufrufe": aufrufe, "indirekt": ind, "decls": sorted(decls - set(defs_raw)), "aliase": aliase,
               "globale": globale, "eintraege": eintraege}, sys.stdout, separators=(",", ":"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
