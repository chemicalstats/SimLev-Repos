#!/usr/bin/env python3
"""Fingerabdrücke der Einheiten aus einheiten.tsv (Rümpfe, Konstanten, Dateireste).

    fingerabdruck.py erzeugen  --repo <repo> --register <ordner> --aus <fingerabdruck.tsv>
    fingerabdruck.py vergleich <alt.tsv> <neu.tsv> [--check]

erzeugen   je Einheit SHA-256 des normalisierten Texts: C/C++, R, Julia ohne Kommentare und mit vereinheitlichtem
           Leerraum (Zeichenketten bleiben unverändert); Python über ast.dump (ohne Docstrings, ohne Zeilenangaben).
           Dateirest = alle Zeilen der Datei, die keine andere Einheit abdeckt, in Zeilenfolge.
vergleich  meldet je Schlüssel (datei, name, signatur, nr): geändert, neu, entfallen; --check: Ende 1 bei jeder Meldung.
Nur Standardbibliothek; deterministisch.
"""
import argparse, ast, hashlib, os, re, sys

sys.dont_write_bytecode = True


def lese_tsv(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def ohne_kommentar(text, sprache):
    """Kommentare entfernen, Zeichenketten erhalten; sprache: c, r, jl."""
    out = []; i = 0; n = len(text); q = None
    while i < n:
        c = text[i]
        if q:
            out.append(c)
            if c == "\\" and i + 1 < n: out.append(text[i + 1]); i += 2; continue
            if text.startswith(q, i):
                out.append(text[i + 1:i + len(q)]); i += len(q); q = None; continue
            i += 1; continue
        if sprache == "c" and text.startswith("//", i):
            j = text.find("\n", i); i = n if j < 0 else j; continue
        if sprache == "c" and text.startswith("/*", i):
            j = text.find("*/", i + 2); i = n if j < 0 else j + 2; out.append(" "); continue
        if sprache == "jl" and text.startswith("#=", i):
            j = text.find("=#", i + 2); i = n if j < 0 else j + 2; out.append(" "); continue
        if sprache in ("r", "jl") and c == "#":
            j = text.find("\n", i); i = n if j < 0 else j; continue
        if sprache == "c" and c == "'" :
            q = "'"; out.append(c); i += 1; continue
        if c == '"':
            q = '"""' if (sprache == "jl" and text.startswith('"""', i)) else '"'
            out.append(q); i += len(q); continue
        if sprache == "r" and c in "'`":
            q = c; out.append(c); i += 1; continue
        out.append(c); i += 1
    return " ".join("".join(out).split())


def sprache(datei):
    return {".py": "py", ".R": "r", ".jl": "jl"}.get(os.path.splitext(datei)[1], "c")


def py_dump(knoten):
    def ohne_doc(n):
        for k in ast.walk(n):
            b = getattr(k, "body", None)
            if isinstance(b, list) and b and isinstance(b[0], ast.Expr) and isinstance(getattr(b[0], "value", None), ast.Constant) \
                    and isinstance(b[0].value.value, str) and isinstance(k, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Module)):
                k.body = b[1:] or [ast.Pass()]
        return n
    return ast.dump(ohne_doc(knoten), include_attributes=False)


def erzeugen(a):
    reg = lese_tsv(os.path.join(a.register, "einheiten.tsv"))
    je = {}
    for z in reg: je.setdefault(z["datei"], []).append(z)
    zeilen = ["datei\tname\tsignatur\tnr\tart\tsha256"]
    for datei in sorted(je):
        text = open(os.path.join(a.repo, datei), encoding="utf-8", errors="replace").read()
        L = text.split("\n"); sp = sprache(datei); belegt = [False] * (len(L) + 2)
        py = {}
        if sp == "py":
            baum = ast.parse(text)
            def sammeln(knoten, scope):
                for n in knoten:
                    if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)): py[(".".join(scope + [n.name]), n.lineno)] = n
                    elif isinstance(n, ast.ClassDef): sammeln(n.body, scope + [n.name])
                    elif not scope and isinstance(n, (ast.Assign, ast.AnnAssign)): py[("=", n.lineno)] = n
            sammeln(baum.body, [])
        for z in je[datei]:
            if z["art"] == "dateirest": continue
            s, e = int(z["anfang"]), int(z["ende"])
            for i in range(s, e + 1): belegt[i] = True
            if sp == "py":
                n = py.get((z["name"], s)) or py.get(("=", s))
                norm = py_dump(n) if n is not None else ohne_kommentar("\n".join(L[s - 1:e]), "r")
            else:
                norm = ohne_kommentar("\n".join(L[s - 1:e]), sp)
            z["sha"] = hashlib.sha256(norm.encode()).hexdigest()
        rest = "\n".join(l for i, l in enumerate(L, 1) if not belegt[i])
        for z in je[datei]:
            if z["art"] == "dateirest":
                norm = ohne_kommentar(rest, "r" if sp == "py" else sp)
                z["sha"] = hashlib.sha256(norm.encode()).hexdigest()
        for z in je[datei]:
            zeilen.append("\t".join([z["datei"], z["name"], z["signatur"], z["nr"], z["art"], z["sha"]]))
    open(a.aus, "w", encoding="utf-8").write("\n".join(zeilen) + "\n")
    print(len(zeilen) - 1, "Fingerabdrücke")
    return 0


def vergleich(a):
    lade = lambda p: {(z["datei"], z["name"], z["signatur"], z["nr"]): z["sha256"] for z in lese_tsv(p)}
    A, B = lade(a.alt), lade(a.neu); n = 0
    for k in sorted(set(A) | set(B)):
        if k not in B: print("entfallen\t" + "\t".join(k)); n += 1
        elif k not in A: print("neu\t" + "\t".join(k)); n += 1
        elif A[k] != B[k]: print("geändert\t" + "\t".join(k)); n += 1
    print(f"{n} Meldungen")
    return 1 if (a.check and n) else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sp = ap.add_subparsers(dest="cmd", required=True)
    e = sp.add_parser("erzeugen"); e.add_argument("--repo", required=True); e.add_argument("--register", required=True)
    e.add_argument("--aus", required=True)
    v = sp.add_parser("vergleich"); v.add_argument("alt"); v.add_argument("neu"); v.add_argument("--check", action="store_true")
    a = ap.parse_args()
    return erzeugen(a) if a.cmd == "erzeugen" else vergleich(a)


if __name__ == "__main__":
    sys.exit(main())
