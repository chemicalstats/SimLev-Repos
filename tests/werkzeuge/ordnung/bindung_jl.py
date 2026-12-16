#!/usr/bin/env python3
"""Julia-Bindungen je Bereich (Schrittart jl_bindung): ccall-Stellen der Hülle in julia/src/b_<ber>.jl verlegen und prüfen.

    bindung_jl.py verlegen --repo <repo> [--schreiben]
    bindung_jl.py pruefen  --repo <repo> --basis <commit>

verlegen  sucht die ccall-Stellen auf libslc in julia/src/*.jl (ohne r/, die Dateien von SLib, Vorkompilieren und
          bestehende b_*.jl) und legt je C-Symbol eine Bindungsfunktion gleichen Namens in julia/src/b_<ber>.jl an
          (Modul SLib; Bereich der gerufenen C-Funktion aus register/einheiten.tsv). Die Aufrufstelle wird
          SLib.<symbol>(…) im Modul SimLev bzw. SimLev.SLib.<symbol>(…) mit den Argumenttexten wie vorher. Prüft vor dem
          Schreiben je Stelle, dass Einsetzen der Bindungsfunktion den alten ccall-Text ergibt. Einbindung in slib.jl,
          Bau-Tabelle und Importe der Aufrufer führt der Schritt von Hand nach.
pruefen   Prüfung E gegen <basis>: je geänderte Hüllendatei die alten ccall-Texte und die neuen Aufrufe der
          Bindungsfunktionen in gleicher Reihenfolge; Einsetzen (Parameter x1…xn durch die Argumenttexte) ergibt den
          alten Text (Leerraum vereinheitlicht; wechselt eine Einheit die Datei, gilt die Multimenge aller Stellen);
          keine ccall-Stelle auf libslc mehr außerhalb von SLib und b_*.jl.
Parser: jl_ccall.jl (gleicher Ordner), Julia aus SIMLEV_JULIA (sonst julia), unter der Sperre SIMLEV_JULIA_SPERRE, wenn gesetzt. Nur Standardbibliothek.
"""
import argparse, collections, csv, os, re, subprocess, sys

sys.dont_write_bytecode = True
HIER = os.path.dirname(os.path.abspath(__file__))
JULIA = os.environ.get("SIMLEV_JULIA", "julia")
SPERRE_JL = ["flock", os.environ["SIMLEV_JULIA_SPERRE"]] if os.environ.get("SIMLEV_JULIA_SPERRE") else []   # Julia-Sperre (wahlweise)
SRC = "julia/src"
ohne = lambda s: re.sub(r"\s+", "", s)
norm = lambda s: re.sub(r"\s+", " ", s).strip()


def parser(dateien):
    """Ausgabe von jl_ccall.jl: Zeilen CCALL und BAUFRUF als Feldlisten."""
    r = subprocess.run([*SPERRE_JL, JULIA, "--startup-file=no", os.path.join(HIER, "jl_ccall.jl"),
                        *dateien], capture_output=True, text=True, env=dict(os.environ, LC_ALL="C.UTF-8", JULIA_PKG_OFFLINE="true"))
    if r.returncode: sys.exit("Abbruch: Julia-Parser: " + r.stderr[-1500:])
    return [z.split("\t") for z in r.stdout.split("\n") if z]


def stuecke(b, a, e): return b[a - 1:e].decode("utf-8")


def module(repo):
    """Datei -> Modul (eigenes module X oder das der einbindenden Datei), Einbindebaum ab SimLev.jl."""
    m = {}
    def besuche(rel, mod):
        p = os.path.join(repo, rel)
        if rel in m or not os.path.exists(p): return
        s = open(p, encoding="utf-8").read(); x = re.search(r"^\s*module\s+(\w+)", s, re.M)
        m[rel] = x.group(1) if x else mod
        for y in re.findall(r'^\s*include\("([^"]+)"\)', s, re.M): besuche(os.path.normpath(os.path.join(os.path.dirname(rel), y)), m[rel])
    besuche(os.path.join(SRC, "SimLev.jl"), "SimLev")
    return m


def umbrechen(z, breite=120, einzug="          "):
    if len(z) <= breite: return [z]
    out, cur = [], ""
    for tok in re.split(r"(?<=,) ", z):
        if cur and len(cur) + 1 + len(tok) > breite: out.append(cur); cur = einzug + tok
        else: cur = (cur + " " + tok) if cur else tok
    out.append(cur); return out


def verlegen(a):
    os.chdir(a.repo)
    dateien = sorted(f for f in os.listdir(SRC) if f.endswith(".jl") and not re.search(r"(^|_)slib(_|\.)", f)
                     and not f.startswith(("precompile", "b_")))
    stellen = collections.defaultdict(list)
    for f in parser([os.path.join(SRC, d) for d in dateien]):
        if f[0] != "CCALL": continue
        d, s, e, sym, bib, rta, rte, tya, tye, args = f[1:]
        stellen[d].append(dict(a=int(s), e=int(e), sym=sym.lstrip(":"), bib=bib, rt=(int(rta), int(rte)), ty=(int(tya), int(tye)),
                               args=[tuple(map(int, x.split(":"))) for x in args.split(",") if x]))
    bereich = collections.defaultdict(set); cdatei = collections.defaultdict(set)
    for z in csv.DictReader(open("register/einheiten.tsv", encoding="utf-8"), delimiter="\t"):
        if z["datei"].startswith("core/") and z["art"] == "rumpf": bereich[z["name"]].add(z["bereich"]); cdatei[z["name"]].add(z["datei"])
    mod = module(".")
    fn, bind, neu, n = {}, collections.defaultdict(list), {}, 0
    for d in sorted(stellen):
        b = open(d, "rb").read(); t = lambda x, y: stuecke(b, x, y); teile, pos = [], 1
        for s in sorted(stellen[d], key=lambda s: s["a"]):
            if s["bib"] != "LIBSLC": continue
            sym, rt, ty = s["sym"], norm(t(*s["rt"])), norm(t(*s["ty"])); args = [t(*x) for x in s["args"]]
            if not (ty.startswith("(") and ty.endswith(")")) or any(x.rstrip().endswith("...") for x in args):
                sys.exit("Abbruch: Form der Stelle %s %s" % (d, sym))
            vor1 = t(s["ty"][1] + 1, s["args"][0][0] - 1) if args else ""
            sep = [t(s["args"][i][1] + 1, s["args"][i + 1][0] - 1) for i in range(len(args) - 1)]
            schluss = t(s["args"][-1][1] + 1, s["e"]) if args else ")"
            if not (re.fullmatch(r",\s*", vor1) or not args) or not all(re.fullmatch(r"\s*,\s*(#[^\n]*\n\s*)*", x) for x in sep) \
                    or not re.fullmatch(r"\s*\)", schluss):
                sys.exit("Abbruch: Trenner der Stelle %s %s" % (d, sym))
            if len(bereich[sym]) != 1: sys.exit("Abbruch: Bereich von %s: %s" % (sym, sorted(bereich[sym])))
            g = next(iter(bereich[sym])); k = (sym, rt, ty)
            if k not in fn:
                fn[k] = sym if not any(x[0] == sym for x in fn) else sym + "_%d" % (1 + sum(x[0] == sym for x in fn))
                bind[g].append((fn[k], rt, ty, len(args), sym))
            q = "SLib." if mod[d] in ("SimLev", "CAbi") else "SimLev.SLib."
            aufruf = q + fn[k] + "(" + (vor1[1:] if "\n" in vor1 else "") + \
                "".join(args[i] + (sep[i] if i < len(sep) else "") for i in range(len(args))) + schluss.strip()
            if ohne("ccall((:%s, LIBSLC), %s, %s%s)" % (sym, rt, ty, "".join(", " + x for x in args))) != ohne(t(s["a"], s["e"])):
                sys.exit("Abbruch: Einsetzen ergibt nicht den alten Text: %s %s" % (d, sym))
            teile.append(t(pos, s["a"] - 1) + aufruf); pos = s["e"] + 1; n += 1
        teile.append(b[pos - 1:].decode("utf-8")); neu[d] = "".join(teile)
    print("Stellen %d, Bindungsfunktionen %d, Dateien %s" % (n, len(fn), {g: len(v) for g, v in sorted(bind.items())}))
    if not a.schreiben: return 0
    for d, s in neu.items(): open(d, "w", encoding="utf-8").write(s)
    for g, fs in bind.items():
        gl = g.lower(); cs = sorted(set().union(*[cdatei[f[4]] for f in fs]))
        gg = [x for x, ok in (("r/src/b_%s.cpp (R)" % gl, os.path.exists("r/src/b_%s.cpp" % gl)),
                              ("python/src/_ext_%s.cpp (Python)" % gl, os.path.exists("python/src/_ext_%s.cpp" % gl))) if ok]
        L = ["# b_%s.jl – Bindung %s der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (%s)." % (gl, g, ", ".join(cs)),
             "# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.",
             "# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,",
             "# Kontext) bleiben beim Aufrufer."] + (["# Gegenstücke: " + ", ".join(gg) + "."] if gg else []) + [""]
        for name, rt, ty, k, sym in sorted(fs):
            ps = ["x%d" % (i + 1) for i in range(k)]
            L += umbrechen("function %s(%s)" % (name, ", ".join(ps)), einzug=" " * (len(name) + 10))
            L += umbrechen("    ccall((:%s, LIBSLC), %s, %s%s)" % (sym, rt, ty, "".join(", " + p for p in ps))) + ["end", ""]
        open(os.path.join(SRC, "b_%s.jl" % gl), "w", encoding="utf-8").write("\n".join(L).rstrip("\n") + "\n")
    return 0


def pruefen(a):
    os.chdir(a.repo)
    alle = sorted(os.path.join(SRC, f) for f in os.listdir(SRC) if f.endswith(".jl"))
    geaendert = subprocess.run(["git", "diff", "--no-renames", "--name-only", a.basis, "--", SRC], capture_output=True, text=True).stdout.split()
    tmp = os.path.join(a.repo, ".bindung_alt"); os.makedirs(tmp, exist_ok=True); alt_d = []
    try:
        for d in geaendert:
            s = subprocess.run(["git", "show", "%s:%s" % (a.basis, d)], capture_output=True)
            if s.returncode == 0:
                p = os.path.join(tmp, os.path.basename(d)); open(p, "wb").write(s.stdout); alt_d.append(p)
        alt = collections.defaultdict(list)
        for f in parser(alt_d):
            if f[0] == "CCALL" and f[5] == "LIBSLC": alt[os.path.basename(f[1])].append(stuecke(open(f[1], "rb").read(), int(f[2]), int(f[3])))
    finally:
        for p in alt_d: os.remove(p)
        os.rmdir(tmp)
    bind = {}
    for f in parser([d for d in alle if os.path.basename(d).startswith("b_")]):
        if f[0] != "CCALL": continue
        b = open(f[1], "rb").read(); a0 = int(f[2]); args = [tuple(map(int, x.split(":"))) for x in f[10].split(",") if x]
        if [stuecke(b, *x) for x in args] != ["x%d" % (i + 1) for i in range(len(args))]: sys.exit("Abbruch: Parameter in " + f[1])
        name = re.findall(r"function (\w+)\(", b[:a0].decode("utf-8"))[-1]
        bind[name] = (stuecke(b, a0, int(f[3])), [(x - a0, y - a0) for x, y in args])
    neu, rest = collections.defaultdict(list), []
    for f in parser([d for d in alle if not os.path.basename(d).startswith("b_")]):
        dn = os.path.basename(f[1])
        if f[0] == "CCALL" and f[5] == "LIBSLC" and not re.search(r"(^|_)slib(_|\.)", dn): rest.append((dn, f[4]))
        if f[0] != "BAUFRUF" or f[4].split(".")[-1] not in bind: continue
        b = open(f[1], "rb").read(); text, pos = bind[f[4].split(".")[-1]]
        for (x, y), arg in sorted(zip(pos, [stuecke(b, *map(int, z.split(":"))) for z in f[5].split(",") if z]), reverse=True):
            text = text[:x] + arg + text[y + 1:]
        neu[dn].append(text)
    # je Datei in Zeilenfolge; Einheiten, die seit <basis> die Datei gewechselt haben, über die Multimenge aller Stellen
    abw = [d for d in sorted(set(alt) | set(neu)) if len(alt[d]) != len(neu[d]) or any(ohne(x) != ohne(y) for x, y in zip(alt[d], neu[d]))]
    ma = collections.Counter(ohne(x) for v in alt.values() for x in v); mn = collections.Counter(ohne(x) for v in neu.values() for x in v)
    print("E: %d Stellen in %d Dateien, %d Bindungsfunktionen; Multimenge %s; je Datei abweichend: %s; ccall außerhalb der "
          "Bindungen: %s" % (sum(map(len, neu.values())), len(neu), len(bind), "gleich" if ma == mn else "VERSCHIEDEN",
                             ", ".join(abw) or "keine", rest or "keine"))
    abw = [] if ma == mn else abw or ["Multimenge"]
    return 1 if abw or rest else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0]); sp = ap.add_subparsers(dest="cmd", required=True)
    x = sp.add_parser("verlegen"); x.add_argument("--repo", required=True); x.add_argument("--schreiben", action="store_true")
    x = sp.add_parser("pruefen"); x.add_argument("--repo", required=True); x.add_argument("--basis", required=True)
    a = ap.parse_args(); a.repo = os.path.abspath(a.repo)
    return verlegen(a) if a.cmd == "verlegen" else pruefen(a)


if __name__ == "__main__":
    sys.exit(main())
