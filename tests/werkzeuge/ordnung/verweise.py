#!/usr/bin/env python3
"""Keine Entwicklungsverweise im Repository (Regel 249) in allen verfolgten Textdateien (ohne .gz):

    Paketkennungen (PK-…), Entscheidungsnummern (das Wort Entscheidung mit dreistelliger Nummer), Nutzerentscheidungen
    mit Datum (Nutzer TT.MM.JJJJ), Pfade der Entwicklungsumgebung (/home/<name>/, /mnt/, /root/, /tmp/<name>),
    Schrittarten (Schrittart S<n>), Sollwertpakete (Prüfkennungen <BER>-P<n>-<n>, Paket SIM-P1), Konzeptverweise
    (Konzept Abschnitt …, Konzept <n>.<n>), Entwicklungsskizzen (p<nnn>/…, Katalog p<nnn>).

Ausgabe je Fundstelle Datei:Zeile und die Art; Ende 1 bei Funden. Dateiliste über git ls-files, ohne git über os.walk
(ohne .git).

    python3 -I -B tests/werkzeuge/ordnung/verweise.py [<repo>]

Nur Standardbibliothek.
"""
import os, re, subprocess, sys

MUSTER = [
    ("Paketkennung", re.compile(r"\bPK-[A-Z]")),
    ("Entscheidungsnummer", re.compile(r"\bEntscheidung(?:en)? [0-9]{3}\b")),
    ("Nutzerentscheidung mit Datum", re.compile(r"\bNutzer(?:s)? [0-9]{1,2}\.[0-9]{1,2}\.(?:[0-9]{4})?")),
    ("Pfad der Entwicklungsumgebung", re.compile(r"(?<![\w.~$])(?:/home/[a-z][\w.-]*/|/mnt/|/root/|/tmp/[\w.-])")),
    ("Schrittart", re.compile(r"\bSchrittart(?:en)? S[0-9]{1,2}\b")),
    ("Sollwertpaket", re.compile(r"\b[A-Z]{3}-P[0-9]-[0-9]+\b|\bSIM-P1\b")),
    ("Konzeptverweis", re.compile(r"\bKonzept(?:s)? (?:Abschnitt|Anhang|[0-9]+\.[0-9])")),
    ("Entwicklungsskizze", re.compile(r"\bp1[0-9]{2}/|\b(?:Analyse|Recherche|Katalog|Skizze) p1[0-9]{2}\b")),
]


def dateien(repo):
    try:
        out = subprocess.run(["git", "-C", repo, "ls-files", "-z"], capture_output=True, text=True, check=True).stdout
        return sorted(d for d in out.split("\0") if d)
    except (OSError, subprocess.CalledProcessError):
        liste = []
        for wurzel, verz, namen in os.walk(repo):
            verz[:] = [v for v in verz if v != ".git"]
            liste += [os.path.relpath(os.path.join(wurzel, n), repo) for n in namen]
        return sorted(liste)


def main():
    repo = sys.argv[1] if len(sys.argv) > 1 else "."
    n = 0
    for d in dateien(repo):
        if d.endswith(".gz") or d == "tests/werkzeuge/ordnung/verweise.py": continue   # nennt die Muster selbst
        try: text = open(os.path.join(repo, d), encoding="utf-8").read()
        except (UnicodeDecodeError, FileNotFoundError, IsADirectoryError): continue
        for i, z in enumerate(text.split("\n"), 1):
            for art, m in MUSTER:
                if m.search(z): print("%s:%d\t%s" % (d, i, art)); n += 1
    print("verweise: %d Fundstellen" % n)
    sys.exit(1 if n else 0)


if __name__ == "__main__":
    main()
