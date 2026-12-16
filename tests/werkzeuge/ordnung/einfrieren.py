#!/usr/bin/env python3
"""Frostregister: Einfrieren je Bereich und Einheit, Prüfen, Ergänzen ohne Auftauen, Auftauen.

    einfrieren.py frieren   --register <ordner> --finger <fingerabdruck.tsv> --bereich BER --umfang bedarf|voll
                            --entscheidung N --version V [--datum JJJJ-MM-TT]
    einfrieren.py check     --register <ordner> --finger <fingerabdruck.tsv>
    einfrieren.py ergaenzen --register <ordner> --finger <fingerabdruck.tsv>
    einfrieren.py auftauen  --register <ordner> --bereich BER --entscheidung N --grund TEXT

frieren    schreibt je Einheit des Bereichs (Spalte bereich in einheiten.tsv; bei bedarf nur bedarf_1 = 1) eine Zeile in
           <register>/frost.tsv: Schlüssel, art, sha256, bereich, umfang, entscheidung, version, datum; dazu eine Zeile
           art = datei je Datei, deren Einheiten alle eingefroren sind (sha256 des Dateiinhalts).
check      jede Frostzeile hat einen gleichen Fingerabdruck (bzw. gleichen Dateiinhalt); Ende 1 bei Abweichung
           (Meldung geaendert).
ergaenzen  zusätzlich zu check: Schlüssel (Name, Signatur) eingefrorener Einheiten vorhanden (Meldung fehlt); keine neue
           Einheit mit einem Namen (letzter Teil), den eine eingefrorene Einheit trägt (Meldung neuer_name); neue
           Kern-Einheiten nicht in Dateien mit eingefrorenen Einheiten. Objektvergleich, Ergebnis-Fingerabdruck, messen.py und Tore prüfen andere Werkzeuge;
           die Ausgabe nennt sie als offen.
auftauen   entfernt alle Frostzeilen des Bereichs und protokolliert in <register>/auftauen.tsv.
"""
import argparse, datetime, hashlib, os, sys

sys.dont_write_bytecode = True
FKOPF = ("datei", "name", "signatur", "nr", "art", "sha256", "bereich", "umfang", "entscheidung", "version", "datum")


def lese(p):
    if not os.path.exists(p): return []
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def schreibe(p, kopf, zeilen):
    with open(p, "w", encoding="utf-8") as fh:
        fh.write("\t".join(kopf) + "\n")
        for z in zeilen: fh.write("\t".join(z.get(k, "") for k in kopf) + "\n")


key = lambda z: (z["datei"], z["name"], z["signatur"], z["nr"])


def repo_von(reg):
    return os.path.dirname(os.path.abspath(reg))


def frieren(a):
    reg = lese(os.path.join(a.register, "einheiten.tsv")); fa = {key(z): z["sha256"] for z in lese(a.finger)}
    frost = lese(os.path.join(a.register, "frost.tsv")); vorhanden = {key(z) for z in frost}
    datum = a.datum or datetime.date.today().isoformat(); neu = 0
    for z in reg:
        if z["bereich"] != a.bereich or (a.umfang == "bedarf" and z["bedarf_1"] != "1"): continue
        if key(z) in vorhanden: continue
        if key(z) not in fa: sys.exit(f"kein Fingerabdruck für {key(z)}")
        frost.append(dict(zip(FKOPF[:5], key(z) + (z["art"],)), sha256=fa[key(z)], bereich=a.bereich, umfang=a.umfang,
                          entscheidung=a.entscheidung, version=a.version, datum=datum)); neu += 1
    fr = {key(z) for z in frost if z["art"] != "datei"}
    je = {}
    for z in reg: je.setdefault(z["datei"], []).append(key(z) in fr)
    for d, alle in sorted(je.items()):
        if all(alle) and not any(z["datei"] == d and z["art"] == "datei" for z in frost):
            sha = hashlib.sha256(open(os.path.join(a.repo, d), "rb").read()).hexdigest()
            frost.append(dict(datei=d, name="<datei>", signatur="", nr="1", art="datei", sha256=sha, bereich=a.bereich,
                              umfang=a.umfang, entscheidung=a.entscheidung, version=a.version, datum=datum))
    schreibe(os.path.join(a.register, "frost.tsv"), FKOPF, sorted(frost, key=lambda z: key(z)))
    schreibe(os.path.join(a.register, "einheiten_frostbasis.tsv"), ("datei", "name", "signatur", "nr"), reg)
    print(f"{neu} Einheiten eingefroren ({a.bereich}, {a.umfang}, Entscheidung {a.entscheidung})")
    return 0


def pruefen(a, ergaenzen=False):
    reg = lese(os.path.join(a.register, "einheiten.tsv")); fa = {key(z): z["sha256"] for z in lese(a.finger)}
    frost = lese(os.path.join(a.register, "frost.tsv")); n = 0
    for z in frost:
        if z["art"] == "datei":
            ist = hashlib.sha256(open(os.path.join(a.repo, z["datei"]), "rb").read()).hexdigest() \
                if os.path.exists(os.path.join(a.repo, z["datei"])) else "fehlt"
            if ist != z["sha256"]: print("geaendert: Datei geändert:", z["datei"]); n += 1
        elif key(z) not in fa: print("fehlt: eingefrorene Einheit fehlt:", "\t".join(key(z))); n += 1
        elif fa[key(z)] != z["sha256"]: print("geaendert: eingefrorene Einheit geändert:", "\t".join(key(z))); n += 1
    if ergaenzen:
        fr = {key(z) for z in frost if z["art"] != "datei"}
        namen = {z["name"].split("::")[-1].split(".")[-1] for z in frost if z["art"] == "rumpf"}
        dateien_fr = {z["datei"] for z in frost}
        bekannt = set(lese(os.path.join(a.register, "einheiten_frostbasis.tsv")) and
                      [key(z) for z in lese(os.path.join(a.register, "einheiten_frostbasis.tsv"))])
        for z in reg:
            if key(z) in fr or (bekannt and key(z) in bekannt) or z["art"] != "rumpf": continue
            kurz = z["name"].split("::")[-1].split(".")[-1]
            if bekannt and kurz in namen: print("neuer_name: neue Einheit mit Namen einer eingefrorenen:", "\t".join(key(z))); n += 1
            if bekannt and z["schicht"] == "K" and z["datei"] in dateien_fr:
                print("neue Kern-Einheit in Datei mit eingefrorenen Einheiten:", "\t".join(key(z))); n += 1
        print("offen (andere Werkzeuge): .text-Vergleich, Ergebnis-Fingerabdruck, messen.py, Tore")
    print(f"{len(frost)} Frostzeilen, {n} Befunde")
    return 1 if n else 0


def auftauen(a):
    p = os.path.join(a.register, "frost.tsv"); frost = lese(p)
    bleib = [z for z in frost if z["bereich"] != a.bereich]
    schreibe(p, FKOPF, bleib)
    q = os.path.join(a.register, "auftauen.tsv"); alt = lese(q)
    alt.append(dict(bereich=a.bereich, entscheidung=a.entscheidung, grund=a.grund, zeilen=str(len(frost) - len(bleib)),
                    datum=datetime.date.today().isoformat()))
    schreibe(q, ("bereich", "entscheidung", "grund", "zeilen", "datum"), alt)
    print(f"{len(frost) - len(bleib)} Frostzeilen von {a.bereich} entfernt")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sp = ap.add_subparsers(dest="cmd", required=True)
    for n in ("frieren", "check", "ergaenzen", "auftauen"):
        p = sp.add_parser(n); p.add_argument("--register", required=True); p.add_argument("--repo")
        if n != "auftauen": p.add_argument("--finger", required=True)
        if n in ("frieren", "auftauen"): p.add_argument("--bereich", required=True); p.add_argument("--entscheidung", required=True)
        if n == "frieren":
            p.add_argument("--umfang", required=True, choices=("bedarf", "voll")); p.add_argument("--version", required=True)
            p.add_argument("--datum")
        if n == "auftauen": p.add_argument("--grund", required=True)
    a = ap.parse_args()
    a.repo = a.repo or repo_von(a.register)
    return {"frieren": frieren, "check": lambda x: pruefen(x), "ergaenzen": lambda x: pruefen(x, True), "auftauen": auftauen}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
