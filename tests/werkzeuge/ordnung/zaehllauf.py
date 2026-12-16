#!/usr/bin/env python3
"""Voller Zähllauf mit einem Befehl: Zählbau in einer Kopie, Gesamtlauf je Sprache, Läufe je Fall-Datei, Auswertung.

    zaehllauf.py --arbeit <ordner> --aus <ordner> (--git <repo> | --baum <ordner>) [--ohne-schalter] [--check]
                 [--sperre <datei>] [--julia-sperre <datei>] [--nur <lauf,…>]

Quelle: --git <repo> legt die Kopie mit git archive HEAD an, --baum <ordner> kopiert einen vorhandenen Baum (ohne git;
ohne __pycache__ und .git). Abgelegte Register zum Vergleich: <repo>/register bzw. <ordner>/register. Mit --baum bricht
ein zweiter Aufruf ab, wenn --arbeit zu einem Stand mit anderem Code gehört (register/ und tests/werkzeuge/ zählen nicht).
Stufen (je Stufe eine Marke <arbeit>/marken/<stufe>.fertig; ein neuer Aufruf mit demselben --arbeit setzt an der ersten
offenen Stufe wieder an, ein begonnener und nicht beendeter Lauf wird nach <arbeit>/abgebrochen/ verschoben und neu
begonnen):
  kopie          <arbeit>/quelle (unverändert) und <arbeit>/baum (Zählbau)
  karte          register.py erzeugen (mit einer Kopie von register/einheiten.tsv; Abbruch, wenn das Ergebnis abweicht) und
                 karte_pruefen.py in <arbeit>/register (kanten_grob.tsv für nie_aufgerufen.py)
  bau_R, bau_Python, bau_Julia   laufzaehler.py (bau_im_baum, Schalter FLAGS mit -DSLC_ZAEHLBAU) im Baum
  Läufe, je Lauf Kernzähler über GCOV_PREFIX nach <arbeit>/gc/<lauf>, Hüllenzähler nach <arbeit>/huelle/<lauf>,
  Julia-Zähler (--code-coverage=user, .cov) nach <arbeit>/jlcov/<lauf>; der Baum bleibt ohne Zählerdateien:
    Gesamtlauf mit SIMLEV_TEST_PARALLEL=2 (paralleler Pfad):
      R_m     alle Gruppen von tests/run.R unter huellenzaehler.R (Nachbildung von run.R, das seinen Ordner über
              --file= findet) in der Folge methodik, ausgabe, schnittstelle, fehler; jede Gruppe läuft ganz, danach
              bricht jeder Fehlschlag den Lauf ab außer den zählbaubedingten (ZAEHLBAU_FEHLSCHLAEGE: Datei, Testname,
              Zeile der Erwartung; Zeitgrenzen, die der Zählbau lastabhängig überschreitet), die mit Grund nach
              <arbeit>/fehl/<lauf>/fehlschlaege.tsv gehen
      Rerz_m  tests/werkzeuge/erzeugen.py in einer frischen Kopie <arbeit>/erz/<lauf>; jeder Generator über einen
              Rscript-Umschlag unter huellenzaehler.R (wertet ihn in globalenv() aus wie Rscript); danach muss
              der Katalog tests/{gleichlauf,fehler,ausgabe}/faelle bytegleich zur Quelle sein
      Py_m    huellenzaehler.py python -- -m pytest tests/gleichlauf tests/fehler tests/ausgabe tests/schnittstelle
      Jl_m    julia --project=julia --code-coverage=user tests/run.jl
    mit --ohne-schalter dieselben vier Läufe ohne Prüfschalter (R_o, Rerz_o, Py_o, Jl_o); das Ergebnis ist dann die
    Vereinigung beider Gesamtläufe
    Fall-Läufe (mit Schalter): je Fall-Datei tests/fehler/*pruefplan_faelle*, *pruefschalter* (R test-<fall>.R über
    testthat-Filter, Python test_<fall>.py über pytest, Julia <fall>.jl über einen Treiber wie tests/run.jl) ein Lauf
    F_<Sprache>_<fall>
    Vor dem ersten Julia-Lauf Jl_vor: Laden von SimLev mit denselben Schaltern (füllt den Cache der Vorkompilierung;
    nicht ausgewertet), damit kein ausgewerteter Lauf die Arbeitslast der Vorkompilierung mitzählt
  auswerten      laufzaehler.py auswerten, huellenzaehler.py zusammen, lauf_einheiten.py, nie_aufgerufen.py
Ausgabe nach --aus: lauf.tsv, nie_aufgerufen.tsv und nie_aufgerufen_sperren.tsv (Gesamtlauf; Kandidaten, die die
Wortsuche von nie_aufgerufen.py in tests/ der Quelle sperrt), faelle.tsv (fall = Pfad der Fall-Datei, sprache,
datei, name, signatur, nr: Rümpfe, die der Lauf der Fall-Datei in ihrer Sprache ausführt, einschließlich Laden), laeufe.tsv
(lauf, befehl, start_utc, ende_utc, dauer_s, speicher_max_mb, ergebnis; Start nach dem Nehmen der Sperren;
speicher_max_mb = größter Höchststand eines einzelnen Prozesses des Laufs), fehlschlaege.txt (zählbaubedingte
Fehlschläge der R-Läufe: lauf, datei, test, zeile, grund, meldung; auch mit --nur in <arbeit>/fehlschlaege.txt).
Zusammenführen mehrerer Läufe wie in den Werkzeugen: Kern je Funktion und Sprache das Maximum über die .gcda-Dateien,
R-Hülle Summe der Aufrufe, Python Vereinigung der Zeilen, Julia Summe je Zeile.
--check: nach dem Lauf (fertige Stufen werden nicht wiederholt) Ende 1, wenn nie_aufgerufen.tsv oder faelle.tsv von
den abgelegten Registern abweichen oder in lauf.tsv ein Rumpf in einer Sprache eine andere Stufe hat (-1 nicht
übersetzt, 0, ausgeführt). Die Zählerwerte selbst wiederholen sich nicht (Tests, die den Kern nach einer Wartezeit mit
Strg-C unterbrechen, wie tests/fehler/test-prozess.R; Abbruchabfragen und Laufzeitstatistik je Zeitspanne); sie werden
nur gezählt. --nur: nur die genannten Läufe und die damit vollständigen
Auswertungen, nichts nach --aus (Probeläufe).
Sperren: --sperre (z. B. bench.lock) umschließt jeden Bau und Lauf, --julia-sperre (Standard SIMLEV_JULIA_SPERRE,
wenn gesetzt) zusätzlich jeden Julia-Lauf (register.py sperrt selbst). Julia: SIMLEV_JULIA (wie register.py); Julia-Depot und
weitere Julia-Variablen aus der Umgebung. Kindprozesse mit python3 -I -B; Kindprozesse der Tests erben
PYTHONDONTWRITEBYTECODE=1. Nur Standardbibliothek.
"""
import argparse, datetime, fcntl, filecmp, glob, os, shlex, shutil, subprocess, sys, time

sys.dont_write_bytecode = True
HIER = os.path.dirname(os.path.abspath(__file__))
SPR = ("R", "Python", "Julia")
KURZ = {"R": "R", "Python": "Py", "Julia": "Jl"}
JULIA = os.environ.get("SIMLEV_JULIA", "julia")
PYTEST = ["tests/gleichlauf", "tests/fehler", "tests/ausgabe", "tests/schnittstelle"]
KATALOG = ("gleichlauf", "fehler", "ausgabe")
WEG = ("SIMLEV_TEST_PARALLEL", "GCOV_PREFIX", "GCOV_PREFIX_STRIP", "R_LIBS", "PYTHONPATH", "SIMLEV_FAELLE_DIR",
       "SIMLEV_GEN_SUBSET", "SIMLEV_GEN_ALLE", "SIMLEV_ERZEUGEN")

# Treiber (in <arbeit>/treiber geschrieben)
# Fehlschläge, die nur der Zählbau (-O0, Zählerschreiben, Last) hervorruft: Zeitgrenzen von Tests. Je Fall Datei,
# Testname, Zeile der Erwartung und Grund; nur ein Fehlschlag genau dieser Erwartung (expectation_failure, nicht Fehler)
# gilt als zählbaubedingt, jeder andere Fehlschlag bricht den Lauf ab.
ZAEHLBAU_FEHLSCHLAEGE = [
    ("tests/fehler/test-prozess.R", "Zeitlimit im Kern (%s) wird ein Fehler" % k, 47,
     "Zeitgrenze 4 s; der Zählbau (-O0, Zähler) verlängert die Laufzeit des Kerns lastabhängig") for k in ("pbo", "slc")] + [
    ("tests/fehler/test-prozess.R", "Strg-C im Kern (%s) bleibt eine Unterbrechung" % k, 54,
     "Zeitgrenze 4 s; der Zählbau (-O0, Zähler) verlängert die Laufzeit des Kerns lastabhängig") for k in ("pbo", "slc")]

# Treiber (in <arbeit>/treiber geschrieben)
R_TREIBER = r'''# Nachbildung von tests/run.R unter huellenzaehler.R (Argumente in HUELLENZAEHLER_ARGS): <art> <tests> <bekannt.tsv>
# <fehlschlaege.tsv> [<gruppe> <filter>]. Je Gruppe test_dir ohne Abbruch, danach die Fehlschläge der Gruppe: bekannte
# (Datei, Testname, Zeile der Erwartung in bekannt.tsv, nur expectation_failure) nach fehlschlaege.tsv, jeder andere
# bricht nach der Gruppe ab (wie stop_on_failure).
invisible(local({
  a <- HUELLENZAEHLER_ARGS
  art <- a[1L]; here <- a[2L]; bek_p <- a[3L]; fs_p <- a[4L]; rest <- a[-(1:4)]
  alle <- c("methodik", "ausgabe", "schnittstelle", "fehler")
  bek <- utils::read.delim(bek_p, quote = "", colClasses = "character", encoding = "UTF-8")
  cat("datei\ttest\tzeile\tgrund\tmeldung\n", file = fs_p)
  suppressMessages(library(testthat))
  gruppe <- function(g, filter = NULL) {
    res <- testthat::test_dir(file.path(here, g), filter = filter, package = "SimLev", load_package = "installed",
                              stop_on_failure = FALSE)
    fremd <- character()
    for (t in res) for (e in t$results) {
      if (!inherits(e, c("expectation_failure", "expectation_error"))) next
      datei <- paste0("tests/", g, "/", t$file)
      zeile <- if (!is.null(e$srcref)) as.character(e$srcref[1L]) else "?"
      m <- gsub("[\t\n]+", " ", conditionMessage(e))
      i <- which(bek$datei == datei & bek$test == t$test & bek$zeile == zeile)
      if (inherits(e, "expectation_failure") && !inherits(e, "expectation_error") && length(i) == 1L) {
        cat(paste(datei, t$test, zeile, bek$grund[i], m, sep = "\t"), "\n", sep = "", file = fs_p, append = TRUE)
        message(sprintf("zählbaubedingter Fehlschlag: %s, \"%s\", Zeile %s", datei, t$test, zeile))
      } else fremd <- c(fremd, sprintf("%s, \"%s\", Zeile %s: %s", datei, t$test, zeile, m))
    }
    if (length(fremd)) stop("Fehlschläge in tests/", g, ":\n", paste(fremd, collapse = "\n"))
  }
  if (art == "gruppen") {
    for (g in alle) {
      cat(sprintf("== %s\n", g))
      gruppe(g)
    }
  } else if (art == "datei") {
    cat(sprintf("== %s/%s\n", rest[1L], rest[2L]))
    gruppe(rest[1L], rest[2L])
  } else stop("unbekannte Art ", art)
}))
'''
JL_TREIBER = r'''# Eine Fall-Datei wie in tests/run.jl: julia --project=<baum>/julia fall.jl <baum> <datei|-grund>
using SimLev
using Test
using Dates
using Logging
if ARGS[2] != "-grund"
    include(joinpath(ARGS[1], "tests", "lib", "faelle.jl"))
    @testset "SimLev" begin
        include(joinpath(ARGS[1], ARGS[2]))
    end
end
'''


def jetzt():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def lese(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


class Lauf:
    def __init__(self, a):
        self.w = os.path.abspath(a.arbeit); self.aus = os.path.abspath(a.aus)
        self.quelle = os.path.join(self.w, "quelle"); self.baum = os.path.join(self.w, "baum")
        self.a = a
        for d in ("marken", "tmp", "logs", "treiber", "gc", "huelle", "jlcov", "erz", "fehl", "abgebrochen"):
            os.makedirs(os.path.join(self.w, d), exist_ok=True)
        os.makedirs(self.aus, exist_ok=True)
        self.env = {k: v for k, v in os.environ.items() if k not in WEG}
        self.env.update(LC_ALL="C.UTF-8", PYTHONDONTWRITEBYTECODE="1", TMPDIR=os.path.join(self.w, "tmp"))
        self.sperre = ["flock", a.sperre] if a.sperre else []
        js = a.julia_sperre if a.julia_sperre is not None else os.environ.get("SIMLEV_JULIA_SPERRE", "")
        self.jsperre = ["flock", js] if js else []
        self.rscript = shutil.which("Rscript") or "Rscript"

    # ------------------------------------------------------------ Marken und Protokoll
    def marke(self, s):
        return os.path.join(self.w, "marken", s + ".fertig")

    def fertig(self, s):
        return os.path.exists(self.marke(s))

    def setze(self, s):
        with open(self.marke(s), "w") as fh:
            fh.write(jetzt() + "\n")

    def ausfuehren(self, name, cmd, cwd, env, log):
        """Befehl mit Messung (Dauer, Spitzen-Speicher über wait4) und Zeile in <arbeit>/laeufe.tsv. Führende
        „flock <datei>“ werden als Sperren im Prozess genommen (fcntl), damit die Messung erst danach beginnt."""
        sperren = []
        while cmd[:1] == ["flock"]:
            sperren.append(cmd[1]); cmd = cmd[2:]
        fds = []
        try:
            for sp in sperren:
                fd = os.open(sp, os.O_RDWR | os.O_CREAT, 0o666); fcntl.flock(fd, fcntl.LOCK_EX); fds.append(fd)
            s = jetzt(); t0 = time.monotonic()
            with open(log, "w", encoding="utf-8") as fh:
                p = subprocess.Popen(cmd, cwd=cwd, env=env, stdout=fh, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
                _, st, ru = os.wait4(p.pid, 0)
        finally:
            for fd in reversed(fds):
                os.close(fd)
        rc = os.waitstatus_to_exitcode(st); p.returncode = rc
        prot = os.path.join(self.w, "laeufe.tsv")
        if not os.path.exists(prot):
            with open(prot, "w", encoding="utf-8") as fh:
                fh.write("lauf\tbefehl\tstart_utc\tende_utc\tdauer_s\tspeicher_max_mb\tergebnis\n")
        with open(prot, "a", encoding="utf-8") as fh:
            vor = "".join("flock %s " % shlex.quote(x) for x in sperren)
            fh.write("\t".join([name, (vor + "cd %s && %s" % (shlex.quote(cwd), shlex.join(cmd))).replace("\t", " "), s, jetzt(),
                                "%.1f" % (time.monotonic() - t0), "%.0f" % (ru.ru_maxrss / 1024), "rc=%d" % rc]) + "\n")
        print("%s: rc=%d, %.0f s" % (name, rc, time.monotonic() - t0), flush=True)
        return rc

    def py(self, *args):
        return [sys.executable, "-I", "-B", *args]

    # ------------------------------------------------------------ Stufen
    def kopie(self):
        if self.fertig("kopie"):
            return
        for d in (self.quelle, self.baum):
            if os.path.exists(d):
                ziel = os.path.join(self.w, "abgebrochen", os.path.basename(d) + "." + jetzt())
                os.replace(d, ziel)
        if self.a.git:
            os.makedirs(self.quelle)
            tar = subprocess.run(["git", "-C", self.a.git, "archive", "HEAD"], check=True, capture_output=True).stdout
            subprocess.run(["tar", "-x", "-C", self.quelle], input=tar, check=True)
        else:
            shutil.copytree(self.a.baum, self.quelle, symlinks=True, ignore=shutil.ignore_patterns("__pycache__", ".git"))
        shutil.copytree(self.quelle, self.baum, symlinks=True)
        self.setze("kopie")

    def treiber(self):
        """Treiber, Liste der zählbaubedingten Fehlschläge und Rscript-Umschlag für die Generatoren nach <arbeit>/treiber
        (bei jedem Aufruf neu, damit sie zum Werkzeug passen)."""
        for n, t in (("lauf.R", R_TREIBER), ("fall.jl", JL_TREIBER)):
            with open(os.path.join(self.w, "treiber", n), "w", encoding="utf-8") as fh:
                fh.write(t)
        with open(os.path.join(self.w, "treiber", "bekannt.tsv"), "w", encoding="utf-8") as fh:
            fh.write("datei\ttest\tzeile\tgrund\n")
            for d, t, z, g in ZAEHLBAU_FEHLSCHLAEGE:
                fh.write("%s\t%s\t%d\t%s\n" % (d, t, z, g))
        shim = os.path.join(self.w, "treiber", "shim"); os.makedirs(shim, exist_ok=True)
        with open(os.path.join(shim, "Rscript"), "w") as fh:
            fh.write('#!/bin/sh\nexec %s "$HUELLE_HZ" "$HUELLE_AUS" "$@"\n' % shlex.quote(self.rscript))
        os.chmod(os.path.join(shim, "Rscript"), 0o755)

    def bauen(self, s):
        st = "bau_" + s
        if self.fertig(st):
            return
        lz = os.path.join(HIER, "laufzaehler.py")
        code = "import importlib.util,sys;sp=importlib.util.spec_from_file_location('lz',%r);m=importlib.util.module_from_spec(sp);" \
               "sp.loader.exec_module(m);sys.exit(m.bau_im_baum(%r,%r))" % (lz, s, self.baum)
        rc = self.ausfuehren(st, self.sperre + self.py("-c", code), self.baum, self.env, os.path.join(self.w, "logs", st + ".log"))
        if rc:
            sys.exit("%s: Ende %d (%s)" % (st, rc, os.path.join(self.w, "logs", st + ".log")))
        self.setze(st)

    def karte(self):
        reg = os.path.join(self.w, "register")
        if self.fertig("karte"):
            return reg
        os.makedirs(reg, exist_ok=True)
        for f in glob.glob(os.path.join(self.quelle, "register", "*.tsv")):
            shutil.copy2(f, reg)
        env = dict(self.env)
        for cmd, n in ((self.py(os.path.join(HIER, "register.py"), "erzeugen", "--repo", self.quelle, "--aus", reg,
                                               "--zwischen", os.path.join(self.w, "tmp", "register_zw")), "register"),
                       (self.py(os.path.join(HIER, "karte_pruefen.py"), "--repo", self.quelle, "--register", reg), "karte_pruefen")):
            if self.ausfuehren(n, cmd, self.quelle, env, os.path.join(self.w, "logs", n + ".log")):
                sys.exit("%s fehlgeschlagen (%s)" % (n, os.path.join(self.w, "logs", n + ".log")))
        if not filecmp.cmp(os.path.join(reg, "einheiten.tsv"), os.path.join(self.quelle, "register", "einheiten.tsv"), shallow=False):
            sys.exit("register/einheiten.tsv passt nicht zum Code (register.py erzeugen weicht ab)")
        self.setze("karte")
        return reg

    def zaehler_im_baum(self):
        n_gcda = n_cov = 0
        for wurzel, _, dateien in os.walk(self.baum):
            for f in dateien:
                n_gcda += f.endswith(".gcda"); n_cov += f.endswith(".cov") and ".jl." in f
        return n_gcda, n_cov

    def cov_sammeln(self, ziel):
        n = 0
        for wurzel, name in ((self.baum, "baum"), (os.path.join(self.w, "treiber"), "treiber")):
            for p in sorted(glob.glob(os.path.join(wurzel, "**", "*.jl.*.cov"), recursive=True)):
                q = os.path.join(ziel, name, os.path.relpath(p, wurzel))
                os.makedirs(os.path.dirname(q), exist_ok=True); os.replace(p, q); n += 1
        return n

    def lauf(self, name, schalter, art, *args):
        st = "lauf_" + name
        if self.fertig(st):
            return
        teile = [os.path.join(self.w, d, name) for d in ("gc", "huelle", "jlcov", "erz", "fehl")]
        beg = os.path.join(self.w, "marken", st + ".begonnen")
        if os.path.exists(beg) or any(os.path.exists(t) for t in teile):
            dst = os.path.join(self.w, "abgebrochen", name + "." + jetzt()); os.makedirs(dst)
            for t in teile:
                if os.path.exists(t):
                    os.replace(t, os.path.join(dst, os.path.basename(os.path.dirname(t))))
            self.cov_sammeln(os.path.join(dst, "cov_im_baum"))
            if os.path.exists(beg):
                os.replace(beg, os.path.join(dst, "marke.begonnen"))
            print("%s: abgebrochener Lauf nach %s verschoben" % (name, dst))
        g, c = self.zaehler_im_baum()
        if g or c:
            sys.exit("%s: %d .gcda und %d .cov im Baum" % (name, g, c))
        env = dict(self.env, GCOV_PREFIX=os.path.join(self.w, "gc", name), R_LIBS=os.path.join(self.baum, "rlib"))
        if schalter:
            env["SIMLEV_TEST_PARALLEL"] = "2"
        hz_r = os.path.join(HIER, "huellenzaehler.R"); hz_py = os.path.join(HIER, "huellenzaehler.py")
        hz = os.path.join(self.w, "huelle", name); tr = os.path.join(self.w, "treiber")
        cwd = self.baum; sperre = list(self.sperre)
        if art in ("R", "Rdatei"):
            x = "gruppen" if art == "R" else "datei"
            fl = os.path.join(self.w, "fehl", name); os.makedirs(fl, exist_ok=True)
            cmd = [self.rscript, hz_r, hz, os.path.join(tr, "lauf.R"), x, os.path.join(self.baum, "tests"),
                   os.path.join(tr, "bekannt.tsv"), os.path.join(fl, "fehlschlaege.tsv"), *args]
        elif art == "Rerz":
            cwd = os.path.join(self.w, "erz", name)
            shutil.copytree(self.quelle, cwd, symlinks=True)
            env.update(PATH=os.path.join(tr, "shim") + os.pathsep + env.get("PATH", ""), HUELLE_HZ=hz_r, HUELLE_AUS=hz)
            cmd = self.py("tests/werkzeuge/erzeugen.py")
        elif art == "Py":
            cmd = self.py(hz_py, "python", "--aus", hz, "--", "-m", "pytest", *args)
        elif art == "Jl":
            sperre += self.jsperre; cmd = [JULIA, "--project=julia", "--code-coverage=user", "tests/run.jl"]
        elif art == "Jldatei":
            sperre += self.jsperre
            cmd = [JULIA, "--project=" + os.path.join(self.baum, "julia"), "--code-coverage=user", os.path.join(tr, "fall.jl"), self.baum, *args]
        else:
            raise ValueError(art)
        os.makedirs(os.path.join(self.w, "gc", name), exist_ok=True); os.makedirs(hz, exist_ok=True)
        with open(beg, "w") as fh:
            fh.write(jetzt() + "\n")
        rc = self.ausfuehren(name, sperre + cmd, cwd, env, os.path.join(self.w, "logs", name + ".log"))
        if art in ("Jl", "Jldatei"):
            self.cov_sammeln(os.path.join(self.w, "jlcov", name))
        if rc == 0 and art == "Rerz":
            for k in KATALOG:
                a_, b_ = os.path.join(self.quelle, "tests", k, "faelle"), os.path.join(cwd, "tests", k, "faelle")
                fa, fb = sorted(os.listdir(a_)), sorted(os.listdir(b_))
                anders = [f for f in fa if f not in fb or not filecmp.cmp(os.path.join(a_, f), os.path.join(b_, f), shallow=False)]
                if fa != fb or anders:
                    print("%s: Katalog tests/%s/faelle weicht ab: %s" % (name, k, " ".join(anders) or "Dateiliste")); rc = 1
        if rc:
            sys.exit("%s: Ende %d (%s)" % (name, rc, os.path.join(self.w, "logs", name + ".log")))
        os.remove(beg)
        self.setze(st)

    def fehlschlaege(self, ziel=None):
        """Zählbaubedingte Fehlschläge aller fertigen Läufe nach <arbeit>/fehlschlaege.txt (und ziel): lauf, datei, test,
        zeile, grund, meldung."""
        zeilen = []
        for p in sorted(glob.glob(os.path.join(self.w, "fehl", "*", "fehlschlaege.tsv"))):
            lauf = os.path.basename(os.path.dirname(p))
            if self.fertig("lauf_" + lauf):
                zeilen += [lauf + "\t" + z for z in open(p, encoding="utf-8").read().split("\n")[1:] if z]
        for q in (os.path.join(self.w, "fehlschlaege.txt"), ziel):
            if q:
                with open(q, "w", encoding="utf-8") as fh:
                    fh.write("lauf\tdatei\ttest\tzeile\tgrund\tmeldung\n" + "".join(z + "\n" for z in zeilen))
        print("zaehllauf: %d zählbaubedingte Fehlschläge (fehlschlaege.txt)" % len(zeilen))

    def faelle_dateien(self):
        """(sprache, fall, art, argumente) je Fall-Datei in tests/fehler; fall = Pfad der Testdatei."""
        f = os.path.join(self.quelle, "tests", "fehler"); out = []
        for muster in ("*pruefplan_faelle*", "*pruefplan-faelle*", "*pruefschalter*"):
            for p in sorted(glob.glob(os.path.join(f, muster))):
                b = os.path.basename(p); fall = "tests/fehler/" + b
                if b.endswith(".R") and b.startswith("test-"):
                    out.append(("R", fall, "Rdatei", ["fehler", "^%s$" % b[5:-2]]))
                elif b.endswith(".py") and b.startswith("test_"):
                    out.append(("Python", fall, "Py", [fall]))
                elif b.endswith(".jl"):
                    out.append(("Julia", fall, "Jldatei", [fall]))
        return sorted(set((s, f, a, tuple(x)) for s, f, a, x in out))

    @staticmethod
    def lauf_name(s, fall):
        b = os.path.basename(fall)
        stamm = b[5:-2].replace("-", "_") if b.startswith("test-") else b[5:-3] if b.startswith("test_") else b[:-3]
        return "F_%s_%s" % (KURZ[s], stamm)

    # ------------------------------------------------------------ Auswertung
    def auswerten(self, satz, laeufe, reg, nie):
        """laeufe: [(lauf, sprache)] -> <arbeit>/auswertung/<satz>/lauf.tsv (und nie_aufgerufen.tsv)."""
        aus = os.path.join(self.w, "auswertung", satz); st = "auswertung_" + satz
        if self.fertig(st):
            return aus
        if os.path.exists(aus):
            os.replace(aus, os.path.join(self.w, "abgebrochen", "auswertung_%s.%s" % (satz, jetzt())))
        os.makedirs(aus)
        W = lambda n: os.path.join(HIER, n)
        for lauf, _ in laeufe:                        # .gcno neben jede .gcda (gcov braucht beide im selben Ordner)
            g = os.path.join(self.w, "gc", lauf)
            for gcda in glob.glob(os.path.join(g, "**", "*.gcda"), recursive=True):
                gcno = "/" + os.path.relpath(gcda, g)[:-5] + ".gcno"
                if not os.path.exists(gcda[:-5] + ".gcno"):
                    shutil.copy2(gcno, gcda[:-5] + ".gcno")
        h = os.path.join(aus, "huelle"); j = os.path.join(aus, "jl", "julia", "src"); os.makedirs(h); os.makedirs(j)
        for lauf, s in laeufe:
            for p in sorted(glob.glob(os.path.join(self.w, "huelle", lauf, "*_huelle.*"))):
                k, pid, end = os.path.basename(p).split(".")
                shutil.copy2(p, os.path.join(h, "%s.%s_%s.%s" % (k, lauf, pid, end)))
            if s == "Julia":
                src = os.path.join(self.w, "jlcov", lauf, "baum", "julia", "src")
                for p in sorted(glob.glob(os.path.join(src, "**", "*.jl.*.cov"), recursive=True)):
                    d, b = os.path.split(os.path.relpath(p, src)); stamm, pid = b[:-4].rsplit(".jl.", 1)
                    q = os.path.join(j, d, "%s.jl.%s_%s.cov" % (stamm, lauf, pid))
                    os.makedirs(os.path.dirname(q), exist_ok=True); shutil.copy2(p, q)
        schritte = [
            ("laufzaehler", self.py(W("laufzaehler.py"), "auswerten", "--repo", self.quelle, "--aus", aus)
             + (["--check"] if {s for _, s in laeufe} == set(SPR) else [])
             + ["%s=%s" % (s, os.path.join(self.w, "gc", l)) for l, s in laeufe]),
            ("huelle", self.py(W("huellenzaehler.py"), "zusammen", "--aus", h, "--py", os.path.join(aus, "py_huelle.json"),
                               "--r", os.path.join(aus, "r_huelle.tsv"))),
            ("lauf_einheiten", self.py(W("lauf_einheiten.py"), reg, os.path.join(aus, "funktionen.tsv"), os.path.join(aus, "r_huelle.tsv"),
                                       os.path.join(aus, "py_huelle.json"), j, os.path.join(aus, "lauf.tsv")))]
        if nie:
            schritte.append(("nie_aufgerufen", self.py(W("nie_aufgerufen.py"), "--register", reg, "--lauf", os.path.join(aus, "lauf.tsv"),
                                                       "--aus", os.path.join(aus, "nie_aufgerufen.tsv"), "--repo", self.quelle)))
        for n, cmd in schritte:
            with open(os.path.join(aus, n + ".log"), "w", encoding="utf-8") as fh:
                r = subprocess.run(cmd, env=self.env, stdout=fh, stderr=subprocess.STDOUT)
            if r.returncode:
                sys.exit("auswerten %s/%s: Ende %d (%s)" % (satz, n, r.returncode, os.path.join(aus, n + ".log")))
        self.setze(st)
        return aus


def code_hash(wurzel):
    """SHA-256 über den Code eines Baums ohne register/ und tests/werkzeuge/ (Prüfung, dass --arbeit zur Quelle gehört)."""
    import hashlib
    h = hashlib.sha256()
    for d in ("core", "r", "python", "julia", "tests"):
        for p in sorted(glob.glob(os.path.join(wurzel, d, "**", "*"), recursive=True)):
            rel = os.path.relpath(p, wurzel)
            if os.path.isfile(p) and not rel.startswith("tests/werkzeuge/") and "__pycache__" not in rel:
                h.update(rel.encode("utf-8") + b"\0" + open(p, "rb").read() + b"\0")
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--arbeit", required=True); ap.add_argument("--aus", required=True)
    q = ap.add_mutually_exclusive_group(required=True)
    q.add_argument("--git"); q.add_argument("--baum")
    ap.add_argument("--ohne-schalter", action="store_true"); ap.add_argument("--check", action="store_true")
    ap.add_argument("--sperre"); ap.add_argument("--julia-sperre")
    ap.add_argument("--nur", help="nur diese Läufe (durch Komma getrennt) und die Auswertungen, die damit vollständig sind; "
                                  "schreibt nichts nach --aus (Probeläufe)")
    a = ap.parse_args()
    L = Lauf(a)
    L.kopie()
    L.treiber()
    hq = code_hash(L.quelle)
    if a.baum and code_hash(a.baum) != hq:
        sys.exit("--arbeit gehört zu einem anderen Stand (Code außerhalb von register/ und tests/werkzeuge/ verschieden)")
    reg = L.karte()
    for s in SPR:
        L.bauen(s)
    gesamt = [("R_m", "R", True, "R", []), ("Rerz_m", "R", True, "Rerz", []), ("Py_m", "Python", True, "Py", PYTEST),
              ("Jl_m", "Julia", True, "Jl", [])]
    if a.ohne_schalter:
        gesamt += [("R_o", "R", False, "R", []), ("Rerz_o", "R", False, "Rerz", []), ("Py_o", "Python", False, "Py", PYTEST),
                   ("Jl_o", "Julia", False, "Jl", [])]
    faelle = L.faelle_dateien()
    # Julia: zuerst vorkompilieren (Laden mit denselben Schaltern, nicht ausgewertet), damit kein Lauf die Arbeitslast
    # der Vorkompilierung (julia/src/precompile.jl) mitzählt; das Ergebnis hinge sonst vom Zustand des Caches ab
    alle = [("Jl_vor", True, "Jldatei", ["-grund"])] + [(n, sch, art, args) for n, _, sch, art, args in gesamt]
    alle += [(Lauf.lauf_name(s, fall), True, art, list(args)) for s, fall, art, args in faelle]
    nur = set(a.nur.split(",")) if a.nur else None
    for n, sch, art, args in alle:
        if nur is None or n in nur:
            L.lauf(n, sch, art, *args)
    if nur is not None:
        for s, fall, _, _ in faelle:
            n = Lauf.lauf_name(s, fall)
            if L.fertig("lauf_" + n):
                L.auswerten(n, [(n, s)], reg, False)
        if all(L.fertig("lauf_" + n) for n, _, _, _, _ in gesamt):
            L.auswerten("gesamt", [(n, s) for n, s, _, _, _ in gesamt], reg, True)
        L.fehlschlaege()
        print("zaehllauf: Probelauf (--nur) beendet; nichts nach --aus geschrieben")
        return 0
    g = L.auswerten("gesamt", [(n, s) for n, s, _, _, _ in gesamt], reg, True)
    zeilen = []
    for s, fall, _, _ in faelle:
        n = Lauf.lauf_name(s, fall)
        for z in lese(os.path.join(L.auswerten(n, [(n, s)], reg, False), "lauf.tsv")):
            if int(z[s]) > 0:
                zeilen.append((fall, s, z["datei"], z["name"], z["signatur"], z["nr"]))
    with open(os.path.join(L.aus, "faelle.tsv"), "w", encoding="utf-8") as fh:
        fh.write("fall\tsprache\tdatei\tname\tsignatur\tnr\n")
        for z in sorted(zeilen):
            fh.write("\t".join(z) + "\n")
    for f in ("lauf.tsv", "nie_aufgerufen.tsv", "nie_aufgerufen_sperren.tsv"):
        shutil.copy2(os.path.join(g, f), os.path.join(L.aus, f))
    shutil.copy2(os.path.join(L.w, "laeufe.tsv"), os.path.join(L.aus, "laeufe.tsv"))
    L.fehlschlaege(os.path.join(L.aus, "fehlschlaege.txt"))
    print("zaehllauf: Ergebnisse in", L.aus)
    if not a.check:
        return 0
    return vergleich(os.path.join(a.baum or a.git, "register"), L.aus)


def stufe(x):
    v = int(x)
    return "-1" if v < 0 else "0" if v == 0 else "ausgefuehrt"


def vergleich(regq, aus):
    """nie_aufgerufen.tsv und faelle.tsv bytegleich; lauf.tsv gleiche Schlüssel und je Sprache gleiche Stufe (-1, 0,
    ausgeführt). Die Zählerwerte selbst sind nicht wiederholbar (Tests mit Strg-C nach einer Wartezeit, Abfragen des
    Abbruchs und der Laufzeitstatistik je Zeitspanne); abweichende Werte werden nur gezählt."""
    rc = 0
    for f in ("nie_aufgerufen.tsv", "faelle.tsv"):
        alt = os.path.join(regq, f)
        gleich = os.path.exists(alt) and filecmp.cmp(alt, os.path.join(aus, f), shallow=False)
        print("%s: %s" % (f, "gleich register/" + f if gleich else "weicht von register/%s ab" % f))
        rc |= not gleich
    alt_p = os.path.join(regq, "lauf.tsv")
    if not os.path.exists(alt_p):
        print("lauf.tsv: register/lauf.tsv fehlt"); return 1
    A, B = lese(alt_p), lese(os.path.join(aus, "lauf.tsv"))
    schl = lambda z: (z["datei"], z["name"], z["signatur"], z["nr"], z["schicht"])
    if [schl(z) for z in A] != [schl(z) for z in B]:
        print("lauf.tsv: Schlüssel oder Reihenfolge weichen von register/lauf.tsv ab"); return 1
    stufen = werte = 0
    for x, y in zip(A, B):
        for s in SPR:
            if stufe(x[s]) != stufe(y[s]):
                stufen += 1; print("lauf.tsv: Stufe anders: %s %s %s: %s -> %s" % (x["datei"], x["name"], s, x[s], y[s]))
            elif x[s] != y[s]:
                werte += 1
    print("lauf.tsv: %d Stufen anders, %d Zählerwerte anders (bei gleicher Stufe, nicht geprüft)" % (stufen, werte))
    return 1 if (rc or stufen) else 0


if __name__ == "__main__":
    sys.exit(main())
