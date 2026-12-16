#!/usr/bin/env python3
"""Mutationslauf über die Risikodateien des C++-Kerns (Schicht 3 des Prüfnetzes): misst, welcher Anteil künstlich
eingebauter Fehler das Prüfnetz übersteht (Basiswert).

    tests/werkzeuge/mutation/mutation.py vorbereiten --zustand Z [--ref NAME] [--schichten s0 s1 ...] [--rlib LIB]
                                                     [--ohne-bau | --ohne-schichten]
    tests/werkzeuge/mutation/mutation.py erzeugen    --zustand Z [--anzahl 80] [--seed 1] [--verteilung g=n,...]
    tests/werkzeuge/mutation/mutation.py lauf        --zustand Z [--bis 540] [--id ID ...] [--alle-schichten]
                                                     [--neu] [--schichten s1 ...]
    tests/werkzeuge/mutation/mutation.py zeigen      --zustand Z ID ...
    tests/werkzeuge/mutation/mutation.py auswerten   --zustand Z [--aequivalent TSV] [--klassen TSV]
    tests/werkzeuge/mutation/mutation.py wiederherstellen --zustand Z

  vorbereiten  Basisbau der Python-Erweiterung (``python/setup.py -v build_ext --inplace --force -j 2``); liest daraus
               die Übersetzungs- und Bindebefehle, die Abhängigkeiten je Übersetzungseinheit (``-MM``) und sichert
               Objekte, Erweiterung und die Risikodateien (``Z/basis/``). Danach ein Lauf jeder Schicht auf dem
               unveränderten Kern: Dauer, Speicher und Zusammenfassung der Eigenschaften (``Z/basis.json``); jede Schicht
               muss dort bestehen. ``--schichten``: nur diese Schichten (Standard alle außer sr); ``lauf`` nutzt die
               Schichten des Basislaufs, s0 zuerst, sonst schnell zuerst (Basisdauer, bei sr dazu die geschätzte
               R-Bauzeit je Mutant; ``Z/basis.json`` Feld ``reihenfolge``). ``--rlib LIB``: dazu Basisbau des R-Pakets
               (``R CMD INSTALL --preclean -l LIB r``; Objekte bleiben in r/src, Sicherung in ``Z/basis/r/``, Befehle,
               Abhängigkeiten und Übersetzungszeiten je Einheit in ``Z/bau.json``); nötig für sr. ``--ohne-schichten``:
               nur bauen; ``--ohne-bau``: nur die gewählten Schichten auf dem vorhandenen Basisbau (ergänzt
               ``Z/basis.json``), damit ein Aufruf in eine Zeitgrenze passt.
  erzeugen     alle Mutationsstellen der Risikogruppen (``Z/stellen.tsv``) und eine geschichtete Stichprobe
               (``Z/mutanten.tsv``): je Gruppe ``--verteilung`` bzw. nach der Wurzel der Stellenzahl (mindestens 6), in
               der Gruppe reihum über die Operatoren, die Stelle zufällig (``--seed``).
  lauf         rechnet die offenen Mutanten der Reihe nach: Mutation in ``core/``, ``core/sync.py --write``, nur die
               betroffenen Übersetzungseinheiten neu übersetzen, binden, dann das Netz schnell zuerst (Reihenfolge des
               Basislaufs, z. B. s1 sr s2 s3); das R-Paket wird erst vor sr gebaut (nur die Einheiten in r/src, die die
               Datei einbinden, binden, Bibliothek in die R-Bibliothek; Spalte ``bau_r_s``). Der erste Fang beendet den
               Mutanten (``--alle-schichten``: alle Schichten, für die Budgetmessung; ``--schichten``: nur diese).
               Danach Quelle, Kopien, Objekte und Bibliotheken zurück (Prüfsummen). Neue Mutanten nur, solange die
               geschätzte Dauer in ``--bis`` Sekunden
               passt; eine Schicht, die an diese Grenze stößt, bricht den Mutanten ab (er bleibt offen). Ein beim Abbruch
               aktiver Mutant (``Z/aktiv.json``) wird beim nächsten Aufruf zuerst zurückgesetzt. ``--neu``: Ergebnisse
               der gewählten ``--id`` verwerfen und neu rechnen.
  zeigen       Ort und Änderung der Mutanten mit drei Zeilen Umgebung.
  auswerten    Basiswert gesamt, ohne äquivalente (``--aequivalent``, TSV ``kennung grund``; Standard
               ``Z/../aequivalent.tsv``, dazu immer die Liste des Repos ``tests/werkzeuge/mutation/aequivalent.tsv``:
               ein Überlebender ist äquivalent, wenn Datei, Codezeile (Leerraum vereinheitlicht), Vorkommen von alt in
               der Zeile, alt und neu passen; Zeilen ohne Datei gelten über die Kennung), nur echte Lücken (``--klassen``, TSV mit Spalten ``kennung`` und ``klasse``
               aus aequivalent, schutzcode, luecke; Standard ``Z/../ueberlebende.tsv``), je Gruppe und Operator, gefangen
               je Schicht, Laufzeit. Schreibt ``Z/auswertung.txt``.
  wiederherstellen  setzt Quelle, Kopien, Objekte, Erweiterung und R-Bibliothek auf die Sicherung zurück und prüft
               die Prüfsummen.

Schichten (Zeitgrenze je Schicht ``--faktor`` × Basisdauer + 30 s, Speicher aller Prozesse der Schicht höchstens
``--speicher`` MB; Grenze oder Absturz zählt als gefangen):
  s0  ``python3 -m pytest -q tests/fehler/test_schutz.py``: direkte Kerntests (Schutzcode und Fehlerrückgaben, die keine
      Hülle auslöst) über die Python-Erweiterung, über ctypes an ihren C-Funktionen und über die kleine C++-Probe
      ``tests/fehler/schutz_kern.cpp`` (je Lauf gegen core/ übersetzt); immer zuerst. Ende ≠ 0: gefangen
  s1  ``tests/werkzeuge/bilanz/bilanz.py pruefen REF --nur 'gleichlauf/*' 'fehler/*' 'ausgabe/*'``  (Ende 1: gefangen)
  s2  ``tests/eigenschaften/run.py --kurz --still`` (Ende 1 oder andere Zusammenfassung als im Basislauf: gefangen)
  sr  R-Tests gegen das installierte Paket (``R_LIBS`` = ``--rlib``, testthat wie ``tests/run.R``):
      ``tests/methodik/`` (Sollwerte nach Handrechnung und Gesetz) und ``tests/fehler/test-pruefungen.R``, ohne
      ``test-prozess.R`` (Zeitlimit und Signale der R-Hülle, zeitabhängig, keine Risikodatei). Ende ≠ 0 (fehlgeschlagener
      Test oder Absturz): gefangen; nur andere Zahl von Erwartungen: ``ok(zahl)``, nicht gefangen.
  s3  ``tests/werkzeuge/bilanz/bilanz.py pruefen REF --nur 'fuzz/*'``

Operatoren: vergleich (< <= > >= == != gegeneinander), arithmetik (+ - * / und simlev_add/sub/mul/div
gegeneinander), konstante (ganze Zahl ±1, ganzzahlige Gleitkommazahl ±1, sonst ×1,1 bzw. ×0,9, 0.0 -> 1.0),
rueckgabe (true/false getauscht, SL_OK -> SL_EARG, sonst ``return {}``; Fehlerrückgabe: ``throw ...;`` bzw.
``return sl_fail(...);`` entfällt), schleife (Bedingung einer for-Schleife eine Runde enger oder Start eine Runde
später), logik (&& <-> ||, ! entfällt). Kommentare, Texte, Präprozessorzeilen und enum-Blöcke sind ausgenommen.

Ergebnisse: ``Z/ergebnisse.tsv`` (je Mutant Status gefangen/ueberlebt/nicht_uebersetzbar/fehler, Schicht, Art,
Dauern), Ausgaben der Schichten in ``Z/laeufe/``. Nur Standardbibliothek; läuft mit ``nice`` 15.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import random
import re
import shlex
import shutil
import signal
import subprocess
import sys
import time

HIER = os.path.dirname(os.path.abspath(__file__))
WURZEL = os.path.normpath(os.path.join(HIER, "..", "..", ".."))
PY = os.path.join(WURZEL, "python")
RSRC = os.path.join(WURZEL, "r", "src")
CORE = os.path.join(WURZEL, "core")
NICE = 15
# R-Schicht: Methodik (Sollwerte nach Handrechnung und Gesetz) und die R-eigenen Eingabeprüfungen; ohne
# tests/fehler/test-prozess.R (Zeitlimit und Signale der R-Hülle, zeitabhängig unter Last, erreicht keine Risikodatei).
R_TESTS = [("methodik", None), ("fehler", "pruefungen")]

# Risikogruppen: (Name, Datei in core/, Bereiche als Paare (Anfangsmuster, Endmuster) oder None = ganze Datei;
# Endmuster: erste passende Zeile nach dem Anfang, nicht mehr enthalten). "engine" = Engine ohne die Steuerteile.
STEUER = [(r"^\s*// ── FIFO", r"^\s*// ── Signale"),
          (r"^\s*// ── \.perform_trade_sell", r"^\s*// ── \.buy_with_fee"),
          (r"^\s*// ── sell_count", r"^\s*// ── Zahlungen"),
          (r"^\s*// ── Tarifweg", r"^\s*// ── Tagesschritte")]
GRUPPEN = [
    ("engine", "slk_sim_engine.h", "ohne_steuer"),
    ("steuer", "slk_sim_engine.h", STEUER),
    ("prepare", "slk_sim_prepare.h", None),
    ("tarif", "slk_sim_tariff.h", None),
    ("kal", "slc_gka_kal.cpp", None),
    ("kalk", "slc_kon_kal.cpp", None),
    ("mask", "slk_gka_handel.h", [(r"^static void tage_pruefen", r"^}  // namespace")]),
]
OPERATOREN = ("vergleich", "arithmetik", "konstante", "rueckgabe", "schleife", "logik")
SCHICHTEN = ("s0", "s1", "s2", "sr", "s3")
AEQ_REPO = os.path.join(HIER, "aequivalent.tsv")


# ── Hilfen ────────────────────────────────────────────────────────────────

def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        h.update(fh.read())
    return h.hexdigest()


def lies_json(p, standard=None):
    if not os.path.exists(p):
        return standard
    with open(p, encoding="utf-8") as fh:
        return json.load(fh)


def schreib_json(p, obj):
    tmp = p + ".neu"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(obj, fh, ensure_ascii=False, indent=1)
    os.replace(tmp, p)


def lies_tsv(p):
    if not os.path.exists(p):
        return []
    with open(p, encoding="utf-8") as fh:
        zeilen = [z.rstrip("\n") for z in fh if z.strip() and not z.startswith("#")]
    if not zeilen:
        return []
    kopf = zeilen[0].split("\t")
    return [dict(zip(kopf, z.split("\t"))) for z in zeilen[1:]]


def schreib_tsv(p, kopf, zeilen):
    with open(p, "w", encoding="utf-8") as fh:
        fh.write("\t".join(kopf) + "\n")
        for z in zeilen:
            fh.write("\t".join(str(z.get(k, "")).replace("\t", " ").replace("\n", " ") for k in kopf) + "\n")


def umgebung():
    env = dict(os.environ)
    env["LC_ALL"] = "C.UTF-8"
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    return env


def nett():
    try:
        jetzt = os.nice(0)
        if jetzt < NICE:
            os.nice(NICE - jetzt)
    except OSError:
        pass


def _session_rss_mb(sid):
    """Summe der RSS aller Prozesse der Sitzung sid (MB)."""
    tot = 0
    seite = os.sysconf("SC_PAGE_SIZE")
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        try:
            with open("/proc/%s/stat" % d) as fh:
                st = fh.read()
            felder = st[st.rindex(")") + 2:].split()
            if int(felder[3]) != sid:          # Feld 6 (session)
                continue
            tot += int(felder[21]) * seite     # Feld 24 (rss in Seiten)
        except (OSError, ValueError, IndexError):
            continue
    return tot / 1048576.0


def ausfuehren(cmd, cwd, env, grenze_s, speicher_mb, ausgabe, frist=None):
    """Startet cmd in eigener Sitzung; Ausgabe nach Datei ``ausgabe``. Rückgabe dict(rc, dauer, grund, spitze_mb):
    grund None, 'zeit' (grenze_s), 'speicher' oder 'frist' (absolute Frist erreicht)."""
    t0 = time.time()
    with open(ausgabe, "w", encoding="utf-8") as out:
        p = subprocess.Popen(cmd, cwd=cwd, env=env, stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
        grund, spitze, letzte = None, 0.0, 0.0
        while True:
            try:
                p.wait(timeout=0.5)
                break
            except subprocess.TimeoutExpired:
                pass
            jetzt = time.time()
            if jetzt - letzte >= 1.0:
                letzte = jetzt
                mb = _session_rss_mb(p.pid)
                spitze = max(spitze, mb)
                if speicher_mb and mb > speicher_mb:
                    grund = "speicher"
            if grund is None and grenze_s is not None and jetzt - t0 > grenze_s:
                grund = "zeit"
            if grund is None and frist is not None and jetzt > frist:
                grund = "frist"
            if grund is not None:
                try:
                    os.killpg(p.pid, signal.SIGKILL)
                except OSError:
                    pass
                p.wait()
                break
    # übrig gebliebene Prozesse der Sitzung (Arbeiter) beenden
    try:
        os.killpg(p.pid, signal.SIGKILL)
    except OSError:
        pass
    return {"rc": p.returncode, "dauer": round(time.time() - t0, 1), "grund": grund, "spitze_mb": round(spitze)}


# ── Bau ───────────────────────────────────────────────────────────────────

def _bau_lesen(log):
    """Übersetzungs- und Bindebefehle aus der Ausgabe von ``setup.py -v build_ext``."""
    comp, link = {}, None
    for z in log.splitlines():
        z = z.strip()
        if not z or z.startswith(("copying", "running", "building", "creating")):
            continue
        try:
            w = shlex.split(z)
        except ValueError:
            continue
        if len(w) < 4 or "-o" not in w:
            continue
        ziel = w[w.index("-o") + 1]
        if "-c" in w:
            src = w[w.index("-c") + 1]
            if src.startswith("src/"):                # nicht die Proben von BuildExt._accepts
                comp[src] = {"cmd": w, "obj": ziel}
        elif "-shared" in w and ziel.endswith(".so"):
            link = {"cmd": w, "so": ziel}
    return comp, link


def _bau_lesen_r(log):
    """Übersetzungs- und Bindebefehle aus der Ausgabe von ``R CMD INSTALL`` (make, Ordner r/src)."""
    comp, link = {}, None
    for z in log.splitlines():
        z = z.strip()
        try:
            w = shlex.split(z)
        except ValueError:
            continue
        if len(w) < 4 or "-o" not in w or not re.search(r"(^|/)(g\+\+|c\+\+|clang\+\+|gcc|cc)(-[\d.]+)?$", w[0]):
            continue
        ziel = w[w.index("-o") + 1]
        if "-c" in w:
            comp[w[w.index("-c") + 1]] = {"cmd": w, "obj": ziel}
        elif "-shared" in w and ziel.endswith(".so"):
            link = {"cmd": w, "so": ziel}
    return comp, link


def _abhaengigkeiten(comp, cwd=PY, tmp=None):
    """Je Quelle die eingebundenen Dateien (relativ zu cwd), über ``-MM``."""
    deps = {}
    tmp = tmp or os.path.join(PY, "build", "mutation_dep.d")
    for src, c in sorted(comp.items()):
        w = list(c["cmd"])
        w[w.index("-c")] = "-MM"
        w[w.index("-o") + 1] = tmp
        r = subprocess.run(w, cwd=cwd, env=umgebung(), capture_output=True, text=True)
        if r.returncode != 0:
            raise SystemExit("mutation: -MM für %s: %s" % (src, r.stderr[-500:]))
        with open(tmp) as fh:
            txt = fh.read().replace("\\\n", " ")
        os.remove(tmp)
        teile = txt.split(":", 1)[1].split()
        deps[src] = sorted(set(os.path.normpath(t) for t in teile))
    return deps


def bau_info(Z):
    b = lies_json(os.path.join(Z, "bau.json"))
    if b is None:
        raise SystemExit("mutation: erst vorbereiten")
    return b


def einheiten_fuer(bau, datei):
    """Übersetzungseinheiten, die core/<datei> (Kopie src/core/<datei>) einbinden bzw. sind."""
    ziel = os.path.normpath(os.path.join("src", "core", datei))
    return sorted(s for s, d in bau["deps"].items() if ziel in d or os.path.normpath(s) == ziel)


def r_einheiten_fuer(bau, datei):
    """Übersetzungseinheiten des R-Pakets, die r/src/<datei> einbinden bzw. sind (leer ohne R-Bau)."""
    if "r" not in bau:
        return []
    return sorted(s for s, d in bau["r"]["deps"].items() if datei in d or os.path.normpath(s) == datei)


def so_inplace(bau):
    return os.path.join(PY, "simlev", os.path.basename(bau["link"]["so"]))


def so_r_installiert(bau):
    """Die Bibliothek des Pakets in der R-Bibliothek (``LIB/SimLev/libs/SimLev.so``)."""
    return os.path.join(bau["r"]["lib"], "SimLev", "libs", os.path.basename(bau["r"]["link"]["so"]))


def basis_zurueck(Z, bau, einheiten, r_einheiten=()):
    """Objekte der Einheiten und die Erweiterung (gebaut und an Ort und Stelle) aus Z/basis/ zurück; mit R-Bau auch
    die R-Objekte ``r_einheiten`` und die Bibliothek des Pakets (in r/src und in der R-Bibliothek)."""
    bd = os.path.join(Z, "basis")
    for s in einheiten:
        obj = bau["comp"][s]["obj"]
        shutil.copy2(os.path.join(bd, "obj", obj.replace("/", "__")), os.path.join(PY, obj))
    so = os.path.join(bd, os.path.basename(bau["link"]["so"]))
    shutil.copy2(so, os.path.join(PY, bau["link"]["so"]))
    shutil.copy2(so, so_inplace(bau))
    if "r" in bau:
        for s in r_einheiten:
            obj = bau["r"]["comp"][s]["obj"]
            shutil.copy2(os.path.join(bd, "r", "obj", obj), os.path.join(RSRC, obj))
        so = os.path.join(bd, "r", os.path.basename(bau["r"]["link"]["so"]))
        shutil.copy2(so, os.path.join(RSRC, bau["r"]["link"]["so"]))
        shutil.copy2(so, so_r_installiert(bau))


def sync_write():
    r = subprocess.run([sys.executable, "-I", "-B", os.path.join(CORE, "sync.py"), "--write"], cwd=WURZEL, env=umgebung(),
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit("mutation: sync.py --write: " + (r.stdout + r.stderr)[-800:])


def quelle_zurueck(Z, datei):
    bd = os.path.join(Z, "basis", "quellen")
    with open(os.path.join(bd, datei), "rb") as fh:
        orig = fh.read()
    with open(os.path.join(CORE, datei), "wb") as fh:
        fh.write(orig)
    sync_write()


def pruef_quellen(Z):
    """Prüfsummen der Risikodateien (core/ und Python-Kopie) und der Erweiterung gegen die Sicherung."""
    b = lies_json(os.path.join(Z, "basis", "pruefsummen.json"))
    falsch = [p for p, h in b.items() if not os.path.exists(os.path.join(WURZEL, p)) or sha(os.path.join(WURZEL, p)) != h]
    return falsch


# ── Mutationsstellen ──────────────────────────────────────────────────────

def maskieren(txt):
    """Kommentare, Text- und Zeichenliterale, Präprozessorzeilen und enum-Blöcke durch Leerzeichen ersetzen (Länge und
    Zeilenumbrüche bleiben)."""
    out = list(txt)
    i, n = 0, len(txt)
    zeilenanfang = True
    while i < n:
        c = txt[i]
        if zeilenanfang and c in " \t":
            i += 1
            continue
        if zeilenanfang and c == "#":
            while i < n and not (txt[i] == "\n" and txt[i - 1] != "\\"):
                if txt[i] != "\n":
                    out[i] = " "
                i += 1
            continue
        zeilenanfang = False
        if c == "\n":
            zeilenanfang = True
            i += 1
        elif txt.startswith("//", i):
            while i < n and txt[i] != "\n":
                out[i] = " "
                i += 1
        elif txt.startswith("/*", i):
            j = txt.find("*/", i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if txt[k] != "\n":
                    out[k] = " "
            i = j
        elif c in "\"'":
            j = i + 1
            while j < n and txt[j] != c:
                j += 2 if txt[j] == "\\" else 1
            for k in range(i + 1, min(j, n)):
                if txt[k] != "\n":
                    out[k] = " "
            i = j + 1
        else:
            i += 1
    m = "".join(out)
    for e in re.finditer(r"\benum\b[^{;]*\{[^}]*\}", m):
        for k in range(e.start(), e.end()):
            if m[k] != "\n":
                out[k] = " "
    return "".join(out)


def bereiche(txt, spec):
    """Zeilenbereiche (1-basiert, einschließlich) der Gruppe."""
    zeilen = txt.split("\n")
    if spec is None:
        return [(1, len(zeilen))]
    if spec == "ohne_steuer":
        st = bereiche(txt, STEUER)
        out, a = [], 1
        for s, e in sorted(st):
            if s > a:
                out.append((a, s - 1))
            a = e + 1
        out.append((a, len(zeilen)))
        return out
    out = []
    for anf, end in spec:
        s = next(i for i, z in enumerate(zeilen) if re.search(anf, z))
        e = next(i for i in range(s + 1, len(zeilen)) if re.search(end, zeilen[i]))
        out.append((s + 1, e))
    return out


def _klammer_ende(m, i, auf="(", zu=")"):
    """Index nach der zu m[i] (= auf) passenden Klammer."""
    t = 0
    for j in range(i, len(m)):
        if m[j] == auf:
            t += 1
        elif m[j] == zu:
            t -= 1
            if t == 0:
                return j + 1
    return -1


def _anweisung_ende(m, i):
    """Index nach dem ``;`` der Anweisung ab i (Klammertiefe 0)."""
    t = 0
    for j in range(i, len(m)):
        if m[j] in "([{":
            t += 1
        elif m[j] in ")]}":
            t -= 1
        elif m[j] == ";" and t == 0:
            return j + 1
    return -1


VGL = {"<": "<=", "<=": "<", ">": ">=", ">=": ">", "==": "!=", "!=": "=="}
ARI = {"+": "-", "-": "+", "*": "/", "/": "*"}
ARI_F = {"simlev_add": "simlev_sub", "simlev_sub": "simlev_add", "simlev_mul": "simlev_div", "simlev_div": "simlev_mul"}
ZAHL = re.compile(r"(?<![\w.])((?:\d+\.\d*|\.\d+)(?:[eE][-+]?\d+)?|\d+[eE][-+]?\d+|\d+)([uUlLfF]*)(?![\w.])")


def _konst(tok, rnd):
    if re.fullmatch(r"\d+", tok):
        v = int(tok)
        return str(v + 1) if v == 0 or rnd.random() < 0.5 else str(v - 1)
    x = float(tok)
    if x == 0.0:
        return "1.0"
    if x == math.floor(x) and abs(x) < 1e15:
        return repr(x + 1.0) if rnd.random() < 0.5 else repr(x - 1.0)
    y = x * (1.1 if rnd.random() < 0.5 else 0.9)
    s = repr(y)
    return s if ("." in s or "e" in s) else s + ".0"


def stellen(txt, linien, rnd):
    """Alle Mutationsstellen in den Zeilenbereichen: dicts mit op, art, off, alt, neu, zeile."""
    m = maskieren(txt)
    zeilenstart = [0]
    for k, c in enumerate(txt):
        if c == "\n":
            zeilenstart.append(k + 1)

    def zeile(off):
        lo, hi = 0, len(zeilenstart) - 1
        while lo < hi:
            mid = (lo + hi + 1) // 2
            if zeilenstart[mid] <= off:
                lo = mid
            else:
                hi = mid - 1
        return lo + 1

    def drin(off):
        z = zeile(off)
        return any(a <= z <= e for a, e in linien)

    out = []

    def neu(op, art, off, alt, ersatz):
        if drin(off):
            out.append({"op": op, "art": art, "off": off, "alt": alt, "neu": ersatz, "zeile": zeile(off)})

    for x in re.finditer(r"(?<=[\s(])(<=|>=|==|!=|<|>)(?=\s)", m):
        if m[x.start() - 1] in "<>=!" or m[x.end()] in "<>=":
            continue
        neu("vergleich", x.group(1), x.start(), x.group(1), VGL[x.group(1)])
    for x in re.finditer(r"(?<=\s)([+\-*/])(?=\s)", m):
        if m[x.start() - 1] in "+-*/=<>!&|" or m[x.end()] in "=":
            continue
        neu("arithmetik", x.group(1), x.start(), x.group(1), ARI[x.group(1)])
    for x in re.finditer(r"\b(simlev_add|simlev_sub|simlev_mul|simlev_div)(?=\()", m):
        neu("arithmetik", x.group(1), x.start(), x.group(1), ARI_F[x.group(1)])
    for x in ZAHL.finditer(m):
        vor = m[max(0, x.start() - 40):x.start()]
        if re.search(r"\b(?:int|double|int64_t|int32_t|bool|lgl|char)\s+\w+\s*\[\s*$", vor) \
                and re.match(r"\s*\]", m[x.end():]):
            continue                              # Feldgröße einer Deklaration
        neu("konstante", "zahl", x.start(), x.group(1), _konst(x.group(1), rnd))
    for x in re.finditer(r"\breturn\b", m):
        ende = _anweisung_ende(m, x.start())
        if ende < 0:
            continue
        ausdr = m[x.end():ende - 1].strip()
        alt = txt[x.start():ende]
        if not ausdr:
            continue
        if ausdr in ("true", "false"):
            neu("rueckgabe", "wahrheit", x.start(), alt, "return %s;" % ("false" if ausdr == "true" else "true"))
        elif re.match(r"sl_fail\s*\(", ausdr):
            neu("rueckgabe", "fehler", x.start(), alt, "{}")
        elif ausdr == "SL_OK":
            neu("rueckgabe", "status", x.start(), alt, "return SL_EARG;")
        elif re.fullmatch(r"0(\.0*)?", ausdr):
            neu("rueckgabe", "wert", x.start(), alt, "return 1;")
        else:
            neu("rueckgabe", "wert", x.start(), alt, "return {};")
    for x in re.finditer(r"\bthrow\b", m):
        ende = _anweisung_ende(m, x.start())
        if ende > 0:
            neu("rueckgabe", "fehler", x.start(), txt[x.start():ende], "{}")
    for x in re.finditer(r"\bfor\s*\(", m):
        a = x.end() - 1
        e = _klammer_ende(m, a)
        if e < 0:
            continue
        kopf = m[a + 1:e - 1]
        if kopf.count(";") != 2 or ":" in kopf.replace("::", ""):
            continue
        p1 = kopf.index(";")
        p2 = kopf.index(";", p1 + 1)
        bed = kopf[p1 + 1:p2]
        bm = re.fullmatch(r"(\s*[\w.\[\]]+\s*)(<=|<|>=|>|!=)(\s*)(.+?)(\s*)", bed)
        if bm and not re.search(r"&&|\|\||\?", bed):
            runter = bm.group(2) in (">", ">=")
            gr = bm.group(4)
            off = a + 1 + p1 + 1 + bm.start(4)
            neu("schleife", "grenze", off, txt[off:off + len(gr)], "(%s) %s 1" % (gr, "+" if runter else "-"))
        im = re.search(r"=\s*(.+?)\s*$", kopf[:p1])
        if im and bm and "," not in im.group(1):
            runter = bm.group(2) in (">", ">=")
            st = im.group(1)
            off = a + 1 + im.start(1)
            neu("schleife", "start", off, txt[off:off + len(st)], "(%s) %s 1" % (st, "-" if runter else "+"))
    for x in re.finditer(r"(?<=\s)(&&|\|\|)(?=\s)", m):
        neu("logik", x.group(1), x.start(), x.group(1), "||" if x.group(1) == "&&" else "&&")
    for x in re.finditer(r"(?<![\w!=<>)\]])!(?=[\w(])", m):
        neu("logik", "nicht", x.start(), "!", "")
    for s in out:
        assert txt[s["off"]:s["off"] + len(s["alt"])] == s["alt"], s
    return out


# ── Befehle ───────────────────────────────────────────────────────────────

def cmd_vorbereiten(a):
    Z = a.zustand
    os.makedirs(os.path.join(Z, "basis", "obj"), exist_ok=True)
    os.makedirs(os.path.join(Z, "basis", "quellen"), exist_ok=True)
    os.makedirs(os.path.join(Z, "laeufe"), exist_ok=True)
    if os.path.exists(os.path.join(Z, "aktiv.json")):
        raise SystemExit("mutation: aktiver Mutant, erst wiederherstellen")
    gewaehlt = [x for x in SCHICHTEN if (not a.schichten and x != "sr") or x in a.schichten]
    if "sr" in gewaehlt and not a.rlib:
        raise SystemExit("mutation: Schicht sr braucht --rlib")
    if not a.ohne_bau:
        _basisbau(Z, a)
    if a.ohne_schichten:
        return
    bau = bau_info(Z)
    if "sr" in gewaehlt and "r" not in bau:
        raise SystemExit("mutation: Schicht sr ohne R-Bau (vorbereiten mit --rlib)")
    basis = lies_json(os.path.join(Z, "basis.json")) if a.ohne_bau else None
    basis = basis or {"ref": a.ref, "schichten": {}}
    basis["ref"] = a.ref
    for s in gewaehlt:
        res = schicht(s, a.ref, os.path.join(Z, "laeufe", "basis_%s.txt" % s), None, a.speicher, None, bau)
        basis["schichten"][s] = res
        print("Basis %s: Ende %s, %.1f s, Spitze %d MB%s" % (s, res["rc"], res["dauer"], res["spitze_mb"],
                                                             (", " + res["zusammenfassung"]) if res.get("zusammenfassung") else ""))
        if res["rc"] != 0 or res["grund"]:
            raise SystemExit("mutation: Schicht %s besteht auf dem unveränderten Kern nicht" % s)
    basis["reihenfolge"] = reihenfolge(basis, bau)
    print("Reihenfolge: " + " ".join(basis["reihenfolge"]))
    schreib_json(os.path.join(Z, "basis.json"), basis)


def reihenfolge(basis, bau):
    """Schichten schnell zuerst: s0 (direkte Kerntests) immer vorn, dann nach Basisdauer, bei sr dazu die Bauzeit des
    R-Pakets je Mutant (Schätzung aus dem Basisbau: die Einheit mit der längsten Übersetzung plus Binden)."""
    def kosten(s):
        d = basis["schichten"][s]["dauer"]
        if s == "sr":
            d += bau["r"].get("bau_mutant_s", 0)
        return d
    return sorted(basis["schichten"], key=lambda s: (s != "s0", kosten(s), SCHICHTEN.index(s)))


def _basisbau(Z, a):
    r = subprocess.run([sys.executable, "-B", "-s", "setup.py", "-v", "build_ext",
                        "--inplace", "--force", "-j", "2"], cwd=PY, env=umgebung(), capture_output=True, text=True)
    with open(os.path.join(Z, "basisbau.log"), "w", encoding="utf-8") as fh:
        fh.write(r.stdout + r.stderr)
    if r.returncode != 0:
        raise SystemExit("mutation: Basisbau fehlgeschlagen (Z/basisbau.log)")
    comp, link = _bau_lesen(r.stdout + r.stderr)
    if not comp or link is None:
        raise SystemExit("mutation: Befehle nicht gefunden (setuptools -v?)")
    deps = _abhaengigkeiten(comp)
    bau = {"comp": comp, "link": link, "deps": deps}
    schreib_json(os.path.join(Z, "bau.json"), bau)
    for s, c in comp.items():
        shutil.copy2(os.path.join(PY, c["obj"]), os.path.join(Z, "basis", "obj", c["obj"].replace("/", "__")))
    shutil.copy2(os.path.join(PY, link["so"]), os.path.join(Z, "basis", os.path.basename(link["so"])))
    ps = {}
    for _, datei, _ in GRUPPEN:
        shutil.copy2(os.path.join(CORE, datei), os.path.join(Z, "basis", "quellen", datei))
        for p in ("core/" + datei, "python/src/core/" + datei):
            ps[p] = sha(os.path.join(WURZEL, p))
    ps[os.path.relpath(so_inplace(bau), WURZEL)] = sha(so_inplace(bau))
    if a.rlib:
        bau["r"] = _basisbau_r(Z, a.rlib)
        schreib_json(os.path.join(Z, "bau.json"), bau)
        for _, datei, _ in GRUPPEN:
            ps["r/src/" + datei] = sha(os.path.join(RSRC, datei))
        ps[so_r_installiert(bau)] = sha(so_r_installiert(bau))
    schreib_json(os.path.join(Z, "basis", "pruefsummen.json"), ps)
    for g, datei, _ in GRUPPEN:
        print("%-8s %-24s Einheiten: %s%s" % (g, datei, " ".join(einheiten_fuer(bau, datei)),
                                             ("; R: " + " ".join(r_einheiten_fuer(bau, datei))) if a.rlib else ""))


def _basisbau_r(Z, lib):
    """Basisbau des R-Pakets (``R CMD INSTALL --preclean -l LIB r``, Objekte bleiben in r/src); liest Übersetzungs-
    und Bindebefehle und die Abhängigkeiten, misst je Einheit die Übersetzung und das Binden (Schätzung der Bauzeit
    je Mutant) und sichert Objekte und Bibliothek nach ``Z/basis/r/``."""
    os.makedirs(lib, exist_ok=True)
    os.makedirs(os.path.join(Z, "basis", "r", "obj"), exist_ok=True)
    env = umgebung()
    env["MAKEFLAGS"] = "-j2"
    t0 = time.time()
    r = subprocess.run(["R", "CMD", "INSTALL", "--preclean", "--no-test-load", "-l", lib, "r"], cwd=WURZEL, env=env,
                       capture_output=True, text=True)
    with open(os.path.join(Z, "basisbau_r.log"), "w", encoding="utf-8") as fh:
        fh.write(r.stdout + r.stderr)
    if r.returncode != 0:
        raise SystemExit("mutation: R-Basisbau fehlgeschlagen (Z/basisbau_r.log)")
    gesamt = round(time.time() - t0, 1)
    comp, link = _bau_lesen_r(r.stdout + r.stderr)
    if not comp or link is None:
        raise SystemExit("mutation: R-Befehle nicht gefunden (Z/basisbau_r.log)")
    rb = {"lib": os.path.abspath(lib), "comp": comp, "link": link, "basisbau_s": gesamt}
    rb["deps"] = _abhaengigkeiten(comp, RSRC, os.path.join(RSRC, "mutation_dep.d"))
    inst = so_r_installiert({"r": rb})
    if sha(inst) != sha(os.path.join(RSRC, link["so"])):
        raise SystemExit("mutation: installierte Bibliothek ungleich r/src/%s (strip?)" % link["so"])
    for c in comp.values():
        shutil.copy2(os.path.join(RSRC, c["obj"]), os.path.join(Z, "basis", "r", "obj", c["obj"]))
    shutil.copy2(os.path.join(RSRC, link["so"]), os.path.join(Z, "basis", "r", os.path.basename(link["so"])))
    # Bauzeit je Mutant schätzen: längste Einheit einer Risikodatei neu übersetzen, dann binden (Ergebnis gleich)
    ein = sorted({e for _, datei, _ in GRUPPEN for e in r_einheiten_fuer({"r": rb}, datei)})
    zeiten = {}
    for s in ein:
        t = time.time()
        subprocess.run(comp[s]["cmd"], cwd=RSRC, env=umgebung(), check=True, capture_output=True)
        zeiten[s] = round(time.time() - t, 1)
    t = time.time()
    subprocess.run(link["cmd"], cwd=RSRC, env=umgebung(), check=True, capture_output=True)
    rb["binden_s"] = round(time.time() - t, 1)
    rb["einheit_s"] = zeiten
    rb["bau_mutant_s"] = round(max(zeiten.values() or [0]) + rb["binden_s"], 1)
    for c in comp.values():                       # Sicherung zurück (Objekte gleich, Zeitstempel wie gebaut)
        shutil.copy2(os.path.join(Z, "basis", "r", "obj", c["obj"]), os.path.join(RSRC, c["obj"]))
    shutil.copy2(os.path.join(Z, "basis", "r", os.path.basename(link["so"])), os.path.join(RSRC, link["so"]))
    print("R-Basisbau %.0f s; je Einheit %s; Binden %.1f s" % (
        gesamt, ", ".join("%s %.1f s" % kv for kv in sorted(zeiten.items())), rb["binden_s"]))
    return rb


def _r_ausdruck():
    """R-Ausdruck der Schicht sr (testthat wie tests/run.R, Abbruch beim ersten fehlgeschlagenen Test)."""
    teile = ["suppressMessages(library(testthat))"]
    for g, filt in R_TESTS:
        teile.append("r <- as.data.frame(testthat::test_dir(file.path('tests', '%s'), %spackage = 'SimLev', "
                     "load_package = 'installed', stop_on_failure = TRUE))" % (g, "filter = '%s', " % filt if filt else ""))
        teile.append("cat(sprintf('\\nsr-Gruppe %s: Dateien %%d, Tests %%d, FAIL %%d, SKIP %%d, PASS %%d\\n', "
                     "length(unique(r$file)), nrow(r), sum(r$failed), sum(r$skipped), sum(r$passed)))" % g)
    return "; ".join(teile)


def schicht(s, ref, ausgabe, grenze, speicher, frist, bau=None):
    env = umgebung()
    bil = [sys.executable, "-I", "-B", os.path.join(WURZEL, "tests", "werkzeuge", "bilanz", "bilanz.py"), "pruefen", ref, "--nur"]
    if s == "s0":
        cmd = [sys.executable, "-B", "-s", "-m", "pytest", "-q", "-p", "no:cacheprovider",
               os.path.join(WURZEL, "tests", "fehler", "test_schutz.py")]
    elif s == "s1":
        cmd = bil + ["gleichlauf/*", "fehler/*", "ausgabe/*"]
    elif s == "s2":
        cmd = [sys.executable, "-B", "-s", os.path.join(WURZEL, "tests", "eigenschaften", "run.py"), "--kurz", "--still"]
    elif s == "sr":
        env["R_LIBS"] = bau["r"]["lib"]
        env.setdefault("SIMLEV_LOCPATH", os.path.expanduser("~/locale"))
        cmd = ["Rscript", "-e", _r_ausdruck()]
    else:
        cmd = bil + ["fuzz/*"]
    snaps = [os.path.join(WURZEL, "tests", g, "_snaps") for g, _ in R_TESTS] if s == "sr" else []
    vorher = {p for p in snaps if os.path.exists(p)}
    res = ausfuehren(cmd, WURZEL, env, grenze, speicher, ausgabe, frist)
    for p in snaps:                                # leeren Schnappschussordner von testthat (gefiltert) entfernen
        if p not in vorher and os.path.isdir(p) and not os.listdir(p):
            os.rmdir(p)
    if s == "s2":
        with open(ausgabe, encoding="utf-8", errors="replace") as fh:
            zs = [z for z in fh if "Eigenschaften:" in z and z.strip().startswith("gesamt")]
        res["zusammenfassung"] = zs[-1].split("Eigenschaften:", 1)[1].strip() if zs else ""
    if s == "sr":
        with open(ausgabe, encoding="utf-8", errors="replace") as fh:
            zs = re.findall(r"^sr-Gruppe (.*)$", fh.read(), re.M)
        res["zusammenfassung"] = "; ".join(zs)
    return res


def _gruppe_zahl(stellen_je, anzahl, vorgabe):
    if vorgabe:
        out = {}
        for t in vorgabe.split(","):
            k, v = t.split("=")
            out[k.strip()] = int(v)
        return out
    w = {g: math.sqrt(n) for g, n in stellen_je.items() if n}
    gesamt = sum(w.values())
    out = {g: max(6, int(round(anzahl * x / gesamt))) for g, x in w.items()}
    while sum(out.values()) > anzahl:
        g = max(out, key=lambda k: out[k])
        out[g] -= 1
    while sum(out.values()) < anzahl:
        g = max(w, key=lambda k: w[k] / out[k])
        out[g] += 1
    return out


def cmd_erzeugen(a):
    Z = a.zustand
    rnd = random.Random(a.seed)
    alle = []
    for g, datei, spec in GRUPPEN:
        with open(os.path.join(Z, "basis", "quellen", datei), encoding="utf-8") as fh:
            txt = fh.read()
        for s in stellen(txt, bereiche(txt, spec), rnd):
            s.update(gruppe=g, datei=datei)
            alle.append(s)
    kopf = ["gruppe", "datei", "zeile", "op", "art", "off", "alt", "neu"]
    schreib_tsv(os.path.join(Z, "stellen.tsv"), kopf, alle)
    je = {g: sum(1 for s in alle if s["gruppe"] == g) for g, _, _ in GRUPPEN}
    zahl = _gruppe_zahl(je, a.anzahl, a.verteilung)
    muts = []
    for g, _, _ in GRUPPEN:
        pool = {op: [s for s in alle if s["gruppe"] == g and s["op"] == op] for op in OPERATOREN}
        ops = [op for op in OPERATOREN if pool[op]]
        rnd.shuffle(ops)
        for op in ops:
            rnd.shuffle(pool[op])
        k, n = 0, 0
        while n < zahl.get(g, 0) and any(pool[op] for op in ops):
            op = ops[k % len(ops)]
            k += 1
            if pool[op]:
                n += 1
                muts.append(dict(pool[op].pop(), id="%s%02d" % (g, n)))
        print("%-8s Stellen %5d  Mutanten %3d  (%s)" % (
            g, je[g], sum(1 for x in muts if x["gruppe"] == g),
            ", ".join("%s %d" % (op, sum(1 for s in alle if s["gruppe"] == g and s["op"] == op)) for op in OPERATOREN)))
    if os.path.exists(os.path.join(Z, "mutanten.tsv")) and not a.ueberschreiben:
        raise SystemExit("mutation: Z/mutanten.tsv vorhanden (--ueberschreiben)")
    schreib_tsv(os.path.join(Z, "mutanten.tsv"), ["id"] + kopf, muts)
    print("Mutanten: %d (Z/mutanten.tsv), Stellen: %d" % (len(muts), len(alle)))


ERG_KOPF = ["id", "gruppe", "op", "art", "datei", "zeile", "status", "schicht", "grund", "schichten", "bau_s",
            "bau_r_s", "s0_s", "s1_s", "s2_s", "sr_s", "s3_s", "gesamt_s"]


def _anwenden(Z, mu):
    datei = mu["datei"]
    with open(os.path.join(Z, "basis", "quellen", datei), encoding="utf-8") as fh:
        txt = fh.read()
    off = int(mu["off"])
    if txt[off:off + len(mu["alt"])] != mu["alt"]:
        raise SystemExit("mutation: Stelle von %s passt nicht zur Sicherung" % mu["id"])
    neu = txt[:off] + mu["neu"] + txt[off + len(mu["alt"]):]
    with open(os.path.join(CORE, datei), "w", encoding="utf-8") as fh:
        fh.write(neu)
    sync_write()


def _uebersetzen(bau, einheiten, ausgabe, frist, r=False):
    """Übersetzt die Einheiten (zwei gleichzeitig) und bindet; True bei Erfolg. ``r``: das R-Paket (Ordner r/src,
    Bibliothek danach in die R-Bibliothek)."""
    env = umgebung()
    b, cwd = (bau["r"], RSRC) if r else (bau, PY)
    with open(ausgabe, "w", encoding="utf-8") as out:
        offen = list(einheiten)
        laufend = []
        ok = True
        while offen or laufend:
            while offen and len(laufend) < 2:
                s = offen.pop(0)
                laufend.append(subprocess.Popen(b["comp"][s]["cmd"], cwd=cwd, env=env, stdout=out,
                                                stderr=subprocess.STDOUT))
            p = laufend.pop(0)
            p.wait()
            ok = ok and p.returncode == 0
        if not ok:
            return False
        res = subprocess.run(b["link"]["cmd"], cwd=cwd, env=env, stdout=out, stderr=subprocess.STDOUT)
        if res.returncode != 0:
            return False
    if r:
        shutil.copy2(os.path.join(RSRC, b["link"]["so"]), so_r_installiert(bau))
    else:
        shutil.copy2(os.path.join(PY, bau["link"]["so"]), so_inplace(bau))
    return True


def _zuruecksetzen(Z, bau, aktiv):
    quelle_zurueck(Z, aktiv["datei"])
    basis_zurueck(Z, bau, aktiv["einheiten"], aktiv.get("r_einheiten", []))
    os.remove(os.path.join(Z, "aktiv.json"))
    falsch = pruef_quellen(Z)
    if falsch:
        raise SystemExit("mutation: nach dem Zurücksetzen abweichend: " + ", ".join(falsch))


def cmd_lauf(a):
    Z = a.zustand
    t0 = time.time()
    frist = t0 + a.bis
    bau = bau_info(Z)
    basis = lies_json(os.path.join(Z, "basis.json"))
    aktiv = lies_json(os.path.join(Z, "aktiv.json"))
    if aktiv:
        print("zurückgesetzt: %s (abgebrochener Lauf)" % aktiv["id"])
        _zuruecksetzen(Z, bau, aktiv)
    falsch = pruef_quellen(Z)
    if falsch:
        raise SystemExit("mutation: Ausgangsstand abweichend: " + ", ".join(falsch))
    muts = lies_tsv(os.path.join(Z, "mutanten.tsv"))
    ep = os.path.join(Z, "ergebnisse.tsv")
    erg = lies_tsv(ep)
    if a.neu and a.id:
        erg = [e for e in erg if e["id"] not in a.id]
        schreib_tsv(ep, ERG_KOPF, erg)
    fertig = {e["id"] for e in erg}
    offen = [m for m in muts if m["id"] not in fertig and (not a.id or m["id"] in a.id)]
    schichten = [s for s in basis.get("reihenfolge") or SCHICHTEN if s in basis["schichten"]]
    if a.schichten:
        schichten = [s for s in schichten if s in a.schichten]
    grenzen = {s: a.faktor * basis["schichten"][s]["dauer"] + 30 for s in schichten}
    voll = [float(e["gesamt_s"]) for e in erg if e["status"] == "ueberlebt"
            and all(e.get("%s_s" % s) for s in schichten)]
    schaetz = max(voll) if voll else 20 + sum(basis["schichten"][s]["dauer"] for s in schichten) * 1.2 + (
        bau["r"].get("bau_mutant_s", 0) * 1.5 if "sr" in schichten else 0)
    gerechnet = 0
    for mu in offen:
        if time.time() + schaetz > frist:
            break
        tm = time.time()
        einheiten = einheiten_fuer(bau, mu["datei"])
        r_einheiten = r_einheiten_fuer(bau, mu["datei"]) if "sr" in schichten else []
        schreib_json(os.path.join(Z, "aktiv.json"), {"id": mu["id"], "datei": mu["datei"], "einheiten": einheiten,
                                                     "r_einheiten": r_einheiten})
        zeile = {k: mu[k] for k in ("id", "gruppe", "op", "art", "datei", "zeile")}
        abbruch = False
        try:
            _anwenden(Z, mu)
            tb = time.time()
            ok = _uebersetzen(bau, einheiten, os.path.join(Z, "laeufe", "%s_bau.txt" % mu["id"]), frist)
            zeile["bau_s"] = round(time.time() - tb, 1)
            if not ok:
                zeile.update(status="nicht_uebersetzbar")
            else:
                teile = []
                for s in schichten:
                    if s == "sr":                  # R erst bauen, wenn die schnelleren Schichten nichts fanden
                        tb = time.time()
                        ok_r = _uebersetzen(bau, r_einheiten, os.path.join(Z, "laeufe", "%s_bau_r.txt" % mu["id"]),
                                            frist, r=True)
                        zeile["bau_r_s"] = round(time.time() - tb, 1)
                        if not ok_r:
                            teile.append("sr=nicht_uebersetzbar")
                            zeile.setdefault("status", "nicht_uebersetzbar")
                            break
                    res = schicht(s, basis["ref"], os.path.join(Z, "laeufe", "%s_%s.txt" % (mu["id"], s)),
                                  grenzen[s], a.speicher, frist, bau)
                    zeile["%s_s" % s] = res["dauer"]
                    if res["grund"] == "frist":
                        abbruch = True
                        break
                    if res["grund"]:
                        f, art = True, res["grund"]
                    elif s == "sr":
                        f = res["rc"] != 0
                        art = "verstoss" if res["rc"] == 1 else "ende%s" % res["rc"]
                        if not f and res["zusammenfassung"] != basis["schichten"]["sr"]["zusammenfassung"]:
                            art = "ok(zahl)"   # gleiche Tests bestanden, andere Zahl von Erwartungen: nicht gefangen
                    elif s == "s2":
                        f = res["rc"] != 0 or res["zusammenfassung"] != basis["schichten"]["s2"]["zusammenfassung"]
                        art = ("verstoss" if res["rc"] == 1 else "abweichung" if res["rc"] == 0 else "ende%s" % res["rc"])
                    else:
                        f = res["rc"] != 0
                        art = "verstoss" if res["rc"] == 1 else "ende%s" % res["rc"]
                    teile.append("%s=%s" % (s, art if f or art.startswith("ok(") else "ok"))
                    if f and "status" not in zeile:
                        zeile.update(status="gefangen" if (s in ("s2", "sr") or res["rc"] in (1, None) or res["grund"]
                                                          or res["rc"] < 0) else "fehler",
                                     schicht=s, grund=art)
                    if f and not a.alle_schichten:
                        break
                zeile["schichten"] = ",".join(teile)
                zeile.setdefault("status", "ueberlebt")
        finally:
            _zuruecksetzen(Z, bau, lies_json(os.path.join(Z, "aktiv.json")))
        if abbruch:
            print("%s abgebrochen (Frist), bleibt offen" % mu["id"])
            break
        zeile["gesamt_s"] = round(time.time() - tm, 1)
        erg.append(zeile)
        schreib_tsv(ep, ERG_KOPF, erg)
        gerechnet += 1
        print("%-10s %-10s %-10s Z.%-5s %-18s %-4s %-10s %6.1f s" % (
            mu["id"], mu["op"], mu["art"], mu["zeile"], zeile["status"], zeile.get("schicht", ""),
            zeile.get("grund", ""), zeile["gesamt_s"]), flush=True)
        if zeile["status"] == "ueberlebt":
            schaetz = max(schaetz, zeile["gesamt_s"])
    rest = len([m for m in muts if m["id"] not in {e["id"] for e in erg}])
    print("gerechnet %d in %.0f s, offen %d" % (gerechnet, time.time() - t0, rest))


def cmd_zeigen(a):
    Z = a.zustand
    muts = {m["id"]: m for m in lies_tsv(os.path.join(Z, "mutanten.tsv"))}
    for i in a.ids:
        mu = muts[i]
        with open(os.path.join(Z, "basis", "quellen", mu["datei"]), encoding="utf-8") as fh:
            zeilen = fh.read().split("\n")
        z = int(mu["zeile"])
        print("== %s %s %s/%s %s:%d   %r -> %r" % (i, mu["gruppe"], mu["op"], mu["art"], mu["datei"], z, mu["alt"],
                                                   mu["neu"]))
        for k in range(max(1, z - 3), min(len(zeilen), z + 3) + 1):
            print("%s%5d  %s" % (">" if k == z else " ", k, zeilen[k - 1]))


def _rate(u, n):
    return "%3d %% (%d von %d)" % (round(100.0 * u / n), u, n) if n else "–"


def codezeile(Z, mu):
    """(Codezeile mit vereinheitlichtem Leerraum, Vorkommen) des Mutanten in der gesicherten Quelle; Vorkommen =
    Nummer des geänderten Texts ``alt`` in der Zeile (1 = erstes)."""
    with open(os.path.join(Z, "basis", "quellen", mu["datei"]), encoding="utf-8") as fh:
        txt = fh.read()
    off = int(mu["off"])
    a = txt.rfind("\n", 0, off) + 1
    e = txt.find("\n", off)
    return " ".join(txt[a:e if e >= 0 else len(txt)].split()), txt[a:off].count(mu["alt"]) + 1


def aequivalent_im_repo(Z, mu):
    """Grund aus tests/werkzeuge/mutation/aequivalent.tsv, wenn der Mutant dort steht (Kennung oder Ort und
    Änderung), sonst None."""
    zeilen = lies_tsv(AEQ_REPO)
    zl = None
    for r in zeilen:
        if r.get("kennung") == mu["id"] and not r.get("datei"):
            return r.get("grund", "")
        if r.get("datei") != mu["datei"] or r.get("alt") != mu["alt"] or r.get("neu") != mu["neu"]:
            continue
        if zl is None:
            zl = codezeile(Z, mu)
        if r.get("codezeile") == zl[0] and r.get("vorkommen") == str(zl[1]):
            return r.get("grund", "")
    return None


def cmd_auswerten(a):
    Z = a.zustand
    erg = lies_tsv(os.path.join(Z, "ergebnisse.tsv"))
    muts = lies_tsv(os.path.join(Z, "mutanten.tsv"))
    aeq_p = a.aequivalent or os.path.join(os.path.dirname(os.path.abspath(Z)), "aequivalent.tsv")
    kl_p = a.klassen or os.path.join(os.path.dirname(os.path.abspath(Z)), "ueberlebende.tsv")
    aeq = {r["kennung"]: r.get("grund", "") for r in lies_tsv(aeq_p)}
    for mu in muts:
        g = aequivalent_im_repo(Z, mu)
        if g is not None:
            aeq.setdefault(mu["id"], g)
    kl = {r["kennung"]: r.get("klasse", "") for r in lies_tsv(kl_p)}
    for k, v in kl.items():
        if v == "aequivalent":
            aeq.setdefault(k, "")
    z = [e for e in erg if e["status"] in ("gefangen", "ueberlebt", "fehler")]
    ub = [e for e in z if e["status"] == "ueberlebt"]
    falsch = [k for k in aeq if k in {e["id"] for e in z} and k not in {e["id"] for e in ub}]
    L = []
    L.append("Mutanten: %d von %d gerechnet; nicht übersetzbar %d, Werkzeugfehler %d" % (
        len(erg), len(muts), sum(e["status"] == "nicht_uebersetzbar" for e in erg),
        sum(e["status"] == "fehler" for e in erg)))
    na = sum(1 for e in ub if e["id"] in aeq)
    ns = sum(1 for e in ub if kl.get(e["id"]) == "schutzcode" and e["id"] not in aeq)
    nl = sum(1 for e in ub if kl.get(e["id"]) == "luecke" and e["id"] not in aeq)
    ohne = [e for e in z if e["status"] != "fehler"]
    L.append("Basiswert gesamt:          " + _rate(len(ub), len(ohne)))
    L.append("ohne äquivalente:          " + _rate(len(ub) - na, len(ohne) - na))
    if kl:
        L.append("nur echte Lücken:          " + _rate(nl, len(ohne) - na - ns))
        L.append("Überlebende nach Klasse:   äquivalent %d, Schutzcode %d, Lücke %d, ohne Klasse %d" % (
            na, ns, nl, len(ub) - na - ns - nl))
    if falsch:
        L.append("Hinweis: äquivalent markiert, aber nicht überlebt: " + ", ".join(falsch))
    for titel, schl, werte in (("je Gruppe", "gruppe", [g for g, _, _ in GRUPPEN]), ("je Operator", "op", OPERATOREN)):
        L.append(titel + " (überlebt gesamt | ohne äquivalente):")
        for w in werte:
            t = [e for e in ohne if e[schl] == w]
            u = [e for e in t if e["status"] == "ueberlebt"]
            q = sum(1 for e in u if e["id"] in aeq)
            L.append("  %-11s %-22s | %s" % (w, _rate(len(u), len(t)), _rate(len(u) - q, len(t) - q)))
    gf = [e for e in z if e["status"] == "gefangen"]
    L.append("gefangen je Schicht: " + ", ".join("%s %d" % (s, sum(e["schicht"] == s for e in gf)) for s in SCHICHTEN)
             + "; davon Zeitgrenze %d, Speicher %d, Absturz %d" % (
                 sum(e["grund"] == "zeit" for e in gf), sum(e["grund"] == "speicher" for e in gf),
                 sum(e["grund"].startswith("ende") for e in gf)))
    ges = sum(float(e["gesamt_s"]) for e in erg if e.get("gesamt_s"))
    L.append("Laufzeit: %.0f s, im Mittel %.0f s je Mutant (Bau im Mittel %.0f s)" % (
        ges, ges / max(1, len(erg)), sum(float(e["bau_s"] or 0) for e in erg) / max(1, len(erg))))
    br = [float(e["bau_r_s"]) for e in erg if e.get("bau_r_s")]
    if br:
        L.append("R-Bau: %d Mutanten, im Mittel %.1f s (%.1f bis %.1f s)" % (len(br), sum(br) / len(br), min(br),
                                                                          max(br)))
    L.append("Überlebende: " + " ".join(e["id"] for e in ub))
    txt = "\n".join(L) + "\n"
    with open(os.path.join(Z, "auswertung.txt"), "w", encoding="utf-8") as fh:
        fh.write(txt)
    sys.stdout.write(txt)


def cmd_wiederherstellen(a):
    Z = a.zustand
    bau = bau_info(Z)
    for _, datei, _ in GRUPPEN:
        quelle_zurueck(Z, datei)
    basis_zurueck(Z, bau, sorted(bau["comp"]), sorted(bau.get("r", {}).get("comp", {})))
    if os.path.exists(os.path.join(Z, "aktiv.json")):
        os.remove(os.path.join(Z, "aktiv.json"))
    falsch = pruef_quellen(Z)
    print("abweichend: " + ", ".join(falsch) if falsch else "Quellen, Kopien und Erweiterung wie gesichert")
    return 1 if falsch else 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    for n in ("vorbereiten", "erzeugen", "lauf", "zeigen", "auswerten", "wiederherstellen"):
        p = sub.add_parser(n)
        p.add_argument("--zustand", required=True)
        if n == "vorbereiten":
            p.add_argument("--ref", default="stufe1")
            p.add_argument("--speicher", type=float, default=2000)
            p.add_argument("--schichten", nargs="*", default=[], choices=SCHICHTEN)
            p.add_argument("--rlib", default="")
            p.add_argument("--ohne-bau", action="store_true")
            p.add_argument("--ohne-schichten", action="store_true")
        if n == "erzeugen":
            p.add_argument("--anzahl", type=int, default=80)
            p.add_argument("--seed", type=int, default=1)
            p.add_argument("--verteilung", default="")
            p.add_argument("--ueberschreiben", action="store_true")
        if n == "lauf":
            p.add_argument("--bis", type=float, default=540)
            p.add_argument("--id", nargs="*", default=[])
            p.add_argument("--alle-schichten", action="store_true")
            p.add_argument("--neu", action="store_true")
            p.add_argument("--schichten", nargs="*", default=[], choices=SCHICHTEN)
            p.add_argument("--faktor", type=float, default=2.2)
            p.add_argument("--speicher", type=float, default=2000)
        if n == "zeigen":
            p.add_argument("ids", nargs="+")
        if n == "auswerten":
            p.add_argument("--aequivalent", default="")
            p.add_argument("--klassen", default="")
    a = ap.parse_args(argv)
    a.zustand = os.path.abspath(a.zustand)
    nett()
    return {"vorbereiten": cmd_vorbereiten, "erzeugen": cmd_erzeugen, "lauf": cmd_lauf, "zeigen": cmd_zeigen,
            "auswerten": cmd_auswerten, "wiederherstellen": cmd_wiederherstellen}[a.cmd](a) or 0


if __name__ == "__main__":
    sys.exit(main())
