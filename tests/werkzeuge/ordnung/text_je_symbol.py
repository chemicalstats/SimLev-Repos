#!/usr/bin/env python3
"""Maschinencode je Symbol vergleichen (Ersatz der Prüfung maschinencode für Schritte, die Übersetzungseinheiten teilen oder zusammenlegen).

    text_je_symbol.py --vorher <objektordner> --nachher <objektordner> [--umbenennung alt=neu ...] [--aus <tsv>]

Je Objekt (*.o) wird .text mit objdump -d -r zerlegt; je Funktionssymbol entsteht eine normierte Folge der Befehle:
Adressen entfallen, Sprung- und Rufziele zählen nur über ihren Namen (<f>, <f+0x..> relativ zum eigenen Symbol bleibt),
Verweise auf Abschnitte (.rodata+0x40) nur über den Abschnitt, RIP-relative Abstände ohne Zahl, Klone (f.constprop.0, f.part.1, f.isra.0) ohne laufende
Nummer. Verglichen wird die Multimenge (Symbol, Code) über alle Objekte einer Sprache (Präfix r_, py_, pyk_, jl_ des
Objektnamens wie in bau.sh). Ausgabe: je Sprache gleiche, abweichende, entfallene und neue Symbole; mit --aus die Liste.
Nur Standardbibliothek und binutils.
"""
import argparse, collections, hashlib, os, re, subprocess, sys

sys.dont_write_bytecode = True

KLON = re.compile(r"\.(constprop|part|isra|cold|lto_priv)\.\d+")


def norm_sym(s, umb):
    s = KLON.sub(lambda m: "." + m.group(1), s)
    return umb.get(s, s)


PAD = re.compile(r"^(?:(?:cs|ds|ss|es|data16|rex\.?\w*)\s+)+")


def funktionen(obj, umb):
    """Je Funktionssymbol die normierte Befehlsfolge. Füllung des Assemblers (Präfixe cs/ds, nop) entfällt, weil sie
    von der Lage im Abschnitt abhängt (-mbranches-within-32B-boundaries, Ausrichtung); Sprungziele innerhalb der
    Funktion zählen als Befehlsnummer."""
    out = subprocess.run(["objdump", "-d", "-r", "-w", "--no-show-raw-insn", obj], capture_output=True, text=True).stdout
    roh, cur, start = {}, None, 0
    for l in out.split("\n"):
        m = re.match(r"^([0-9a-f]+) <(.+)>:$", l)
        if m:
            cur, start = norm_sym(m.group(2), umb), int(m.group(1), 16)
            roh.setdefault(cur, []).append((start, []))
            continue
        if cur is None or l.startswith("Disassembly of section"):
            cur = None; continue
        s_ = l.strip()
        m = re.match(r"^([0-9a-f]+):\s+(R_\S+)\s+(\S+)$", s_)               # Verschiebung auf eigener Zeile
        if m:
            roh[cur][-1][1].append((None, "R " + m.group(2) + " " + ziel_norm(m.group(3), umb))); continue
        m = re.match(r"^([0-9a-f]+):\s+(.*)$", s_)
        if not m: continue
        adr, b = int(m.group(1), 16), m.group(2)
        rel = ""
        mr = re.search(r"\s+[0-9a-f]+:\s+(R_\S+)\s+(\S+)$", b)            # Verschiebung in derselben Zeile (-w)
        if mr:
            rel = " R " + mr.group(1) + " " + ziel_norm(mr.group(2), umb); b = b[:mr.start()]
        b = re.sub(r"#.*$", "", b).strip()
        b = re.sub(r"-?0x[0-9a-f]+\(%rip\)", "X(%rip)", b)                # gebundene Bibliotheken: Abstand zum Ziel
        b = PAD.sub("", b)
        if re.match(r"^(nop\w*|xchg\s+%ax,%ax)\b", b) and not rel: continue
        roh[cur][-1][1].append((adr, b + rel))
    fn = {}
    for name, teile in roh.items():
        for start, befehle in teile:
            index = {adr: i for i, (adr, _) in enumerate(befehle) if adr is not None}
            adressen = sorted(index)
            def ziel(q):
                x = q.group(1); basis, _, off = x.partition("+")
                if norm_sym(basis, umb) == name:
                    t = start + (int(off, 16) if off else 0)
                    k = next((index[a_] for a_ in adressen if a_ >= t), len(befehle))
                    return "<#%d>" % k
                return "<" + norm_sym(basis, umb) + ">"
            code = [re.sub(r"\b[0-9a-f]+ <([^>]+)>", ziel, b) for _, b in befehle]
            fn.setdefault(name, []).append(code)
    return fn


def ziel_norm(z, umb):
    if z.startswith("."): return re.sub(r"^\.LC\d+", ".LC", re.sub(r"[+-]0x[0-9a-f]+$", "", z))   # Konstanten je Einheit numeriert
    return norm_sym(re.sub(r"[+-]0x[0-9a-f]+$", "", z), umb) + (re.search(r"[+-]0x[0-9a-f]+$", z).group(0) if re.search(r"[+-]0x[0-9a-f]+$", z) else "")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--vorher", required=True); ap.add_argument("--nachher", required=True)
    ap.add_argument("--umbenennung", nargs="*", default=[]); ap.add_argument("--aus")
    ap.add_argument("--auswahl", default="", help="Regex auf Objektnamen (z. B. '^(r_b_|py__ext)')")
    a = ap.parse_args()
    umb = dict(x.split("=") for x in a.umbenennung)
    def sammeln(d, u):
        m = collections.defaultdict(collections.Counter)
        for f in sorted(os.listdir(d)):
            if not f.endswith(".o"): continue
            sp = f.split("_", 1)[0]
            for s, codes in funktionen(os.path.join(d, f), u).items():
                for c in codes: m[sp][(s, hashlib.sha256("\n".join(c).encode()).hexdigest()[:16])] += 1
        return m
    v, n = sammeln(a.vorher, {}), sammeln(a.nachher, {v_: k for k, v_ in umb.items()})
    zeilen = []
    gesamt_ok = True
    for sp in sorted(set(v) | set(n)):
        cv, cn = v[sp], n[sp]
        namen_v = {s for s, _ in cv}; namen_n = {s for s, _ in cn}
        gleich = sum((cv & cn).values())
        anders = sorted({s for s, _ in (cv - cn)} & namen_n | {s for s, _ in (cn - cv)} & namen_v)
        weg = sorted(namen_v - namen_n); neu = sorted(namen_n - namen_v)
        if anders or weg or neu: gesamt_ok = False
        print(f"{sp}: gleich {gleich}, abweichend {len(anders)}, entfallen {len(weg)}, neu {len(neu)}")
        for s in anders: zeilen.append(f"{sp}\tabweichend\t{s}")
        for s in weg: zeilen.append(f"{sp}\tentfallen\t{s}")
        for s in neu: zeilen.append(f"{sp}\tneu\t{s}")
    if a.aus:
        with open(a.aus, "w", encoding="utf-8") as fh: fh.write("sprache\tbefund\tsymbol\n" + "".join(z + "\n" for z in zeilen))
    sys.exit(0 if gesamt_ok else 1)


if __name__ == "__main__":
    main()
