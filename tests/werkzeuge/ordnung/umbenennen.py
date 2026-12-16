#!/usr/bin/env python3
"""Umbenennungsschritt von Kerndateien (Schrittart datei_umbenennen, mit umschluesseln für Kommentare und Register).

    umbenennen.py --repo <repo> --liste <alt TAB neu je Zeile> --schritt <Bezeichnung> [--probe]

Je Zeile: git mv der Kerndatei; die alten Kopien in r/src, python/src/core und julia/deps/core entfallen (core/sync.py
--write legt die neuen an); in core/dateien.tsv wird die Zeile umbenannt. Danach in allen Textdateien des Repositorys
(git ls-files, ohne NEWS-Dateien und register/umbenennung.tsv) jeder alte Dateiname durch den neuen ersetzt, in einem
Durchgang und nur als ganzes Wort (Einbindungen, Kommentare, Register, Tests, Dokumentation). register/umbenennung.tsv
erhält je Datei eine Zeile alt, neu, schritt. --probe zeigt nur die Zahl der Ersetzungen je Datei.
Nur Standardbibliothek.
"""
import argparse, collections, os, re, subprocess, sys

sys.dont_write_bytecode = True


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", required=True); ap.add_argument("--liste", required=True)
    ap.add_argument("--schritt", required=True); ap.add_argument("--probe", action="store_true")
    a = ap.parse_args(); repo = os.path.abspath(a.repo)
    paare = [z.split("\t") for z in open(a.liste, encoding="utf-8").read().split("\n") if z.strip()]
    for alt, neu in paare:
        if not os.path.isfile(os.path.join(repo, alt)): sys.exit(f"fehlt: {alt}")
        if os.path.exists(os.path.join(repo, neu)): sys.exit(f"vorhanden: {neu}")
    namen = {os.path.basename(x): os.path.basename(y) for x, y in paare}
    rx = re.compile(r"(?<![\w])(" + "|".join(re.escape(n) for n in sorted(namen, key=len, reverse=True)) + r")(?![\w])")
    dateien = subprocess.run(["git", "-C", repo, "ls-files"], capture_output=True, text=True, check=True).stdout.split("\n")
    treffer = collections.Counter()
    for f in dateien:
        if not f or re.search(r"(^|/)NEWS[^/]*\.md$", f) or f == "register/umbenennung.tsv": continue
        p = os.path.join(repo, f)
        if not os.path.isfile(p): continue
        b = open(p, "rb").read()
        if b"\0" in b: continue
        try: t = b.decode("utf-8")
        except UnicodeDecodeError: continue
        n = len(rx.findall(t))
        if not n: continue
        treffer[f] = n
        if not a.probe: open(p, "w", encoding="utf-8", newline="").write(rx.sub(lambda m: namen[m.group(1)], t))
    if a.probe:
        for f, n in treffer.most_common(): print(n, f)
        return 0
    for alt, neu in paare:
        subprocess.run(["git", "-C", repo, "mv", alt, neu], check=True)
        for d in ("r/src", "python/src/core", "julia/deps/core"):
            q = os.path.join(repo, d, os.path.basename(alt))
            if os.path.isfile(q): os.remove(q)
    tab = os.path.join(repo, "core", "dateien.tsv"); t = open(tab, encoding="utf-8").read().split("\n")
    k = t[0]; zs = [z for z in t[1:] if z]
    um = dict(paare)
    zs = [(um.get(z.split("\t")[0], z.split("\t")[0]) + "\t" + z.split("\t", 1)[1]) for z in zs]
    zs.sort(key=lambda z: z.split("\t")[0])
    open(tab, "w", encoding="utf-8").write(k + "\n" + "\n".join(zs) + "\n")
    up = os.path.join(repo, "register", "umbenennung.tsv")
    with open(up, "a", encoding="utf-8") as fh:
        for alt, neu in paare: fh.write(f"{alt}\t{neu}\t{a.schritt}\n")
    print(f"{len(paare)} Dateien umbenannt, {sum(treffer.values())} Nennungen in {len(treffer)} Dateien ersetzt")
    return 0


if __name__ == "__main__":
    sys.exit(main())
