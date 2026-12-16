#!/usr/bin/env python3
"""Laufzähler des C/C++-Kerns: welche Zeilen und Funktionen von R, Python und Julia ausgeführt werden.

    laufzaehler.py bauen    --sprache R|Python|Julia --repo <repo> --kopie <ordner>
    laufzaehler.py auswerten --repo <repo> --aus <ordner> SPRACHE=OBJEKTORDNER [...] [--check]

bauen      Zählbau in einer frischen Kopie (git archive HEAD des Repos nach <kopie>; ohne git: zaehllauf.py --baum): alle Quellen mit
           -O0 -g --coverage -fprofile-update=atomic -pthread (atomare Zähler, damit Thread-Code vollständig zählt)
           -DSLC_ZAEHLBAU (Fork-Kinder setzen die geerbten Zähler auf null und schreiben ihre eigenen über
           sl_zaehl_sichern, gerufen von huellenzaehler.R bzw. huellenzaehler.py am Ende des Kinds).
           R über R_MAKEVARS_USER und R CMD INSTALL in <kopie>/rlib, Python über CC/CXX/LDSHARED und
           python3 -I -B setup.py build_ext --inplace, Julia eigener Bau der Bibliothek mit bleibenden Objekten in <kopie>/jlobj.
auswerten  liest alle .gcda unter den Objektordnern (gcov --json-format --stdout), bildet die Kopien der Kerndateien
           (r/src, python/src/core, julia/deps/core) über den Dateinamen auf core/ ab, eigene Bindungsdateien auf r/src bzw. python/src und schreibt nach <aus>:
             funktionen.tsv  datei, anfang, ende, name, je Sprache höchster Zähler der Definition
                             (Template-Instanzen und Mehrfach-Übersetzungen: Maximum; -1 = in der Sprache nicht übersetzt)
             zeilen.tsv      datei, ausführbare Zeilen (Vereinigung), nie ausgeführte Zeilen (in keiner Sprache > 0)
           --check: Ende 1, wenn eine Datei aus core/ mit ausführbarem Code in keinem Objektordner vorkommt.
Nur Standardbibliothek; deterministisch sortierte Ausgabe.
"""
import argparse, collections, glob, json, os, subprocess, sys

sys.dont_write_bytecode = True
FLAGS = "-O0 -g --coverage -fprofile-update=atomic -pthread -DSLC_ZAEHLBAU"   # SLC_ZAEHLBAU: Kinder schreiben ihre Zähler
SPRACHEN = ("R", "Python", "Julia")


def kern_dateien(repo):
    return sorted(os.path.basename(p) for p in glob.glob(os.path.join(repo, "core", "*"))
                  if p.endswith((".cpp", ".h", ".c")))


def gcov_json(gcda):
    p = subprocess.run(["gcov", "--json-format", "--stdout", "-o", os.path.dirname(gcda), gcda],
                       capture_output=True, text=True, check=True)
    for blk in p.stdout.splitlines():
        if blk.strip():
            yield json.loads(blk)


def auswerten(a):
    kern = set(kern_dateien(a.repo))
    funk = collections.defaultdict(dict)          # (datei, anfang, ende) -> {"namen": set, sprache: max}
    zeil = collections.defaultdict(dict)          # datei -> {zeile: max über Sprachen}
    gesehen = set()
    for arg in a.objekte:
        spr, od = arg.split("=", 1)
        if spr not in SPRACHEN:
            sys.exit(f"unbekannte Sprache {spr}")
        for gcda in sorted(glob.glob(os.path.join(os.path.abspath(od), "**", "*.gcda"), recursive=True)):
            for j in gcov_json(gcda):
                for f in j["files"]:
                    b = os.path.basename(f["file"])
                    if b in kern:
                        gesehen.add(b); ziel = "core/" + b
                    elif spr == "R" and os.path.exists(os.path.join(a.repo, "r", "src", b)):
                        ziel = "r/src/" + b
                    elif spr == "Python" and os.path.exists(os.path.join(a.repo, "python", "src", b)):
                        ziel = "python/src/" + b
                    else:
                        continue
                    b = ziel
                    for fn in f["functions"]:
                        k = (b, fn["start_line"], fn["end_line"])
                        e = funk[k]
                        e.setdefault("namen", set()).add(fn["demangled_name"])
                        e[spr] = max(e.get(spr, 0), fn["execution_count"])
                    z = zeil[b]
                    for l in f["lines"]:
                        n = l["line_number"]
                        z[n] = max(z.get(n, 0), l["count"])
    os.makedirs(a.aus, exist_ok=True)
    with open(os.path.join(a.aus, "funktionen.tsv"), "w", encoding="utf-8") as fh:
        fh.write("datei\tanfang\tende\tname\t" + "\t".join(SPRACHEN) + "\n")
        for (b, s, e), v in sorted(funk.items()):
            name = min(v["namen"], key=lambda x: (len(x), x))
            fh.write(f"{b}\t{s}\t{e}\t{name}\t" + "\t".join(str(v.get(x, -1)) for x in SPRACHEN) + "\n")
    tz = tn = 0
    with open(os.path.join(a.aus, "zeilen.tsv"), "w", encoding="utf-8") as fh:
        fh.write("datei\tausfuehrbar\tnie_ausgefuehrt\n")
        for b in sorted(zeil):
            z = zeil[b]; n0 = sum(1 for c in z.values() if c == 0)
            tz += len(z); tn += n0
            fh.write(f"{b}\t{len(z)}\t{n0}\n")
    print(f"{len(funk)} Definitionen, {tz} ausführbare Zeilen, davon nie ausgeführt {tn} ({100 * tn / max(tz, 1):.2f} %)")
    fehlt = sorted(b for b in kern - gesehen if b.endswith((".cpp", ".c")))
    for b in fehlt:
        print("ohne Zählerdaten: core/" + b)
    return 1 if (a.check and fehlt) else 0


def bauen(a):
    k = os.path.abspath(a.kopie)
    os.makedirs(k, exist_ok=True)
    tar = subprocess.run(["git", "-C", a.repo, "archive", "HEAD"], check=True, capture_output=True).stdout
    subprocess.run(["tar", "-x", "-C", k], input=tar, check=True)
    return bau_im_baum(a.sprache, k)


def bau_im_baum(sprache, k):
    """Zählbau einer Sprache in der vorhandenen Kopie k (auch von zaehllauf.py benutzt)."""
    env = dict(os.environ, LC_ALL="C.UTF-8", TMPDIR=os.path.join(k, "tmp"))
    os.makedirs(env["TMPDIR"], exist_ok=True)
    if sprache == "R":
        mv = os.path.join(k, "Makevars.zaehl")
        open(mv, "w").write(f"CXX17FLAGS = {FLAGS}\nCXXFLAGS = {FLAGS}\nCFLAGS = {FLAGS}\nLDFLAGS = --coverage -pthread\n")
        os.makedirs(os.path.join(k, "rlib"), exist_ok=True)
        cmd = ["R", "CMD", "INSTALL", "--no-test-load", f"--library={k}/rlib", f"{k}/r"]
        env["R_MAKEVARS_USER"] = mv
    elif sprache == "Python":
        # setup.py hängt -O2 an; der Umschlag setzt die Zählschalter ans Ende, damit -O0 gilt
        for n, c in (("cc", "gcc"), ("cxx", "g++")):
            w = os.path.join(k, f"zaehl_{n}.sh")
            open(w, "w").write(f'#!/bin/sh\nexec {c} "$@" {FLAGS}\n'); os.chmod(w, 0o755)
        env.update(CC=os.path.join(k, "zaehl_cc.sh"), CXX=os.path.join(k, "zaehl_cxx.sh"), LDSHARED="g++ -shared --coverage -pthread")
        cmd = [sys.executable, "-I", "-B", "setup.py", "build_ext", "--inplace"]
    else:
        d = os.path.join(k, "julia", "deps"); o = os.path.join(k, "jlobj"); os.makedirs(o, exist_ok=True)
        cf = ("-std=gnu++17 " + FLAGS + " -fPIC -ffp-contract=off -fno-fast-math -DSIMLEV_FP_CONTRACT_BY_FLAG=1 -DSLC_THREADS").split()
        srcs = sorted(glob.glob(os.path.join(d, "core", "slc*.cpp"))) + sorted(glob.glob(os.path.join(d, "core", "cabi_*.cpp")))
        for s in srcs:
            subprocess.run(["g++", *cf, "-c", s, "-o", os.path.join(o, os.path.basename(s)[:-4] + ".o")], check=True, env=env)
        os.makedirs(os.path.join(d, "usr", "lib"), exist_ok=True)
        lib = os.path.join(d, "usr", "lib", "libslc.so")
        subprocess.run(["g++", "-shared", "--coverage", "-pthread", *sorted(glob.glob(os.path.join(o, "*.o"))), "-lm", "-o", lib],
                       check=True, env=env)
        open(os.path.join(d, "deps.jl"), "w").write(f'# erzeugt von deps/build.jl – nicht von Hand ändern\nconst LIBSLC = "{lib}"\n')
        print("Julia-Zählbau:", lib)
        return 0
    cwd = os.path.join(k, "python") if sprache == "Python" else k
    with open(os.path.join(k, f"bau_{sprache}.log"), "w") as log:
        r = subprocess.run(cmd, cwd=cwd, env=env, stdout=log, stderr=subprocess.STDOUT)
    print(f"{sprache}-Zählbau Ende {r.returncode}")
    return r.returncode


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sp = ap.add_subparsers(dest="cmd", required=True)
    b = sp.add_parser("bauen"); b.add_argument("--sprache", required=True, choices=SPRACHEN)
    b.add_argument("--repo", required=True); b.add_argument("--kopie", required=True)
    w = sp.add_parser("auswerten"); w.add_argument("--repo", required=True); w.add_argument("--aus", required=True)
    w.add_argument("--check", action="store_true"); w.add_argument("objekte", nargs="+")
    a = ap.parse_args()
    return bauen(a) if a.cmd == "bauen" else auswerten(a)


if __name__ == "__main__":
    sys.exit(main())
