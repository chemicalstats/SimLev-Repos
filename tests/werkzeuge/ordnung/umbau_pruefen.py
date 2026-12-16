#!/usr/bin/env python3
"""Pflichtprüfungen eines Umbauschritts nach Schrittart (Tabelle TAB unten), Stand vorher gegen nachher.

    umbau_pruefen.py --schrittart <Schrittart aus TAB> --vorher <commit> --nachher <commit> --repo <repo> --arbeit <ordner>
                     --paketblatt <datei> [--register-vorher <ordner> --register-nachher <ordner>]
                     [--objekte-vorher <ordner> --objekte-nachher <ordner>] [--libs-vorher <dateien> --libs-nachher <dateien>]
                     [--baum-nachher <gebauter Baum mit rlib, python, julia, jldepot>]
                     [--stand-vorher <ordner> --stand-nachher <ordner>]   (fertige Kopien der Stände statt git archive)
                     [--symbole-erwartet <datei>]   (Schrittart verteiler_aufloesen: erwartete Symbolliste)

Prüfungen (je Schrittart Pflicht oder Ersatz laut Tabelle unten; immer dateiliste, gleichstand, bautabelle, karte, manifest):
  dateiliste       geänderte Dateien (git diff vorher..nachher) ⊆ Paketblatt (eine Datei je Zeile)
  fingerabdruck    Multimenge der Fingerabdrücke je Schicht gleich (fingerabdruck.py-Ausgaben in den Registerordnern);
                   Ersatz bei verteiler_aufloesen: Kern (K) gleich (Rümpfe wandern nur), Bindungen (B) vorher ⊆ nachher
                   (nur neue Bindungen), Hüllen (H) gezählt; Rumpf = case-Abschnitt prüft das Vergleichsprogramm des Schritts
  praeprozessor    g++ -E -P je Wirts-Übersetzungseinheit bytegleich (Ersatz: Multimenge der Zeilen gleich); die
                   Einheiten sind die .cpp-Zeilen von core/dateien.tsv im Stand nachher (R: r/src, Python: python/src,
                   Julia: julia/deps/core), übersetzt im jeweiligen Stand mit den Schaltern des Baus (Schrittart
                   bauumstellung: praeprozessor bis bautabelle)
  maschinencode    SHA-256 der .text-Abschnitte je Objekt gleich (Ersatz: je Symbol, Abweichung protokolliert)
  symbole          nm -D --defined-only der Bibliotheken gleich; bei verteiler_aufloesen statt dessen gleich der erwarteten
                   Liste (--symbole-erwartet: je Zeile "neu<TAB>symbol" oder "entfallen<TAB>symbol", # Kommentar): neue
                   Symbole genau die Zeilen "neu", entfallene genau die Zeilen "entfallen"
  faelle           R: Referenzfälle mit tests/werkzeuge/erzeugen.py im gebauten Baum neu erzeugen, bytegleich zum Stand
                   nachher; Python/Julia (--sprachen): Testgruppen grün (bitgleich zur R-Referenz außer Regeln in
                   tests/lib/toleranz.tsv)
  gleichstand      core/sync.py --check; tests/schnittstelle/run.py --check; Restliste (restliste.py --echt) im Stand
                   nachher ohne Stelle, die im Stand vorher nicht schon ohne Regel war (Vergleich Datei-unabhängig über
                   Sprache, Funktion, Ausdruck); Python: jedes Modul einzeln in einem frischen Prozess importierbar
                   (importe_frisch.py)
  bautabelle       bau_tabelle.py check (Makevars, Julia-Ladefolge)
  zeit             Zeit: messen.py ab/vergleich je betroffenem Export – als Auftrag ausgegeben
  karte            karte_pruefen.py: kein neuer Befund gegen den Stand vorher (Pfade über die ganzen
                   Dateiumbenennungen des Schritts aus umbenennung.tsv, verlagerte Einheiten über den
                   Einheitenschlüssel; volle Registerordner nötig)
  namensaufloesung Namensauflösung – nicht automatisiert, als offen gemeldet
  manifest         Manifest des Stands (patch_archiv.py)
  testdiff         Diff der Testdateien ⊆ Ersetzungen aus register/umbenennung.tsv
Schreibt <arbeit>/umbau_<schrittart>.tsv (pruefung, ergebnis, beleg). Ende 1, wenn eine Pflichtprüfung scheitert.
"""
import argparse, collections, hashlib, os, re, shutil, subprocess, sys

sys.dont_write_bytecode = True
HIER = os.path.dirname(os.path.abspath(__file__))
SPERRE_JL = ["flock", os.environ["SIMLEV_JULIA_SPERRE"]] if os.environ.get("SIMLEV_JULIA_SPERRE") else []   # Julia-Sperre (wahlweise)
TAB = {  # Schrittart: Pflicht/Ersatz (P, E, -) für die Prüfungen in SPALTEN
    "datei_umbenennen": "PPPPPP-P", "kopfkern_zerlegen": "PPPPPP--", "cpp_zerlegen": "P-EPPP-P",
    "verteilerzweig": "E-EPPP--", "wirt_teilen": "PEEPPP--", "huelle_zerlegen": "P---PPPP", "jl_bindung": "E---PPP-",
    "auslagern": "PEEPP-PP", "kopfkern_umordnen": "PEEPPP--", "bindung_zusammenlegen": "P-EPPPP-",
    "sammeldatei_umordnen": "E--PP---", "ladefolge": "----P-P-", "pruefzugang": "PPPPP-PP", "umschluesseln": "P------P",
    "bauumstellung": "-PPPP---", "verteiler_aufloesen": "E-EPPPP-"}
SPALTEN = ("fingerabdruck", "praeprozessor", "maschinencode", "symbole", "faelle", "zeit", "namensaufloesung", "testdiff")


def git(repo, *a): return subprocess.run(["git", "-C", repo, *a], capture_output=True, text=True, check=True).stdout


def lese(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def p_dateiliste(a):
    geaendert = set(git(a.repo, "diff", "--name-only", a.vorher, a.nachher).split())
    blatt = {z.strip() for z in open(a.paketblatt, encoding="utf-8") if z.strip() and not z.startswith("#")}
    aus = sorted(geaendert - blatt)
    return (not aus, f"{len(geaendert)} geändert, außerhalb des Blatts: {', '.join(aus) or 'keine'}")


def schicht_der_datei(d):
    """Schicht aus dem Pfad (wie register.py): core/ K außer cabi_* (B), r/src und python/src B, julia/src/b_<ber>.jl B,
    sonst H (Hüllen)."""
    b = os.path.basename(d)
    if d.startswith("core/"): return "B" if b.startswith("cabi_") else "K"
    if d.startswith(("r/src/", "python/src/")) or re.match(r"^julia/src/b_[a-z]{3}\.jl$", d): return "B"
    return "H"


def p_fingerabdruck_verteiler(a):
    """Ersatz der Schrittart verteiler_aufloesen: Kern-Rümpfe und -Konstanten nur verlegt (Multimenge K gleich), Bindungen
    nur ergänzt (Multimenge B vorher ⊆ nachher), Hüllen geändert (nur gezählt)."""
    if not (a.register_vorher and a.register_nachher): return (None, "Registerordner fehlen")
    def m(d):
        c = collections.defaultdict(collections.Counter)
        for z in lese(os.path.join(d, "fingerabdruck.tsv")):
            if z["art"] != "dateirest": c[schicht_der_datei(z["datei"])][(z["art"], z["sha256"])] += 1
        return c
    v, n = m(a.register_vorher), m(a.register_nachher)
    k_gleich = v["K"] == n["K"]; b_fehlt = v["B"] - n["B"]
    return (k_gleich and not b_fehlt,
            f"K vorher {sum(v['K'].values())}, nachher {sum(n['K'].values())}, {'gleich' if k_gleich else 'VERSCHIEDEN'}; "
            f"B vorher {sum(v['B'].values())}, nachher {sum(n['B'].values())}, entfallen {sum(b_fehlt.values())}, neu "
            f"{sum((n['B'] - v['B']).values())}; H nur vorher {sum((v['H'] - n['H']).values())}, nur nachher {sum((n['H'] - v['H']).values())}")


def p_fingerabdruck(a):
    if a.schrittart == "verteiler_aufloesen": return p_fingerabdruck_verteiler(a)
    if not (a.register_vorher and a.register_nachher): return (None, "Registerordner fehlen")
    m = lambda d: collections.Counter((z["art"], z["sha256"]) for z in lese(os.path.join(d, "fingerabdruck.tsv")) if z["art"] != "dateirest")
    v, n = m(a.register_vorher), m(a.register_nachher)
    return (v == n, f"Rümpfe/Konstanten: vorher {sum(v.values())}, nachher {sum(n.values())}, nur vorher {sum((v - n).values())}, nur nachher {sum((n - v).values())}")


def text_sha(obj):
    r = subprocess.run(["objcopy", "-O", "binary", "--only-section=.text", obj, "/dev/stdout"], capture_output=True)
    return hashlib.sha256(r.stdout).hexdigest()


EINHEITEN = (  # Sprache, Ordner im Stand, Auswahl aus der Tabelle, Schalter
    ("R", "r/src", lambda z: z["datei"].startswith("r/src/") or z["ziel_r"] == "1",
     ["-DNDEBUG", "-DSIMLEV_FP_CONTRACT_BY_FLAG", "-DSLC_THREADS"]),
    ("Python", "python/src", lambda z: z["datei"].startswith("python/src/"),
     ["-DNDEBUG", "-DSIMLEV_FP_CONTRACT_BY_FLAG=1", "-DSLC_THREADS=1", "-Ipython/src"]),
    ("Python", "python/src/core", lambda z: z["datei"].startswith("core/") and z["ziel_py"] == "1",
     ["-DNDEBUG", "-DSIMLEV_FP_CONTRACT_BY_FLAG=1", "-DSLC_THREADS=1", "-Ipython/src"]),
    ("Julia", "julia/deps/core", lambda z: z["datei"].startswith("core/") and z["ziel_jl"] == "1",
     ["-DSIMLEV_FP_CONTRACT_BY_FLAG=1", "-DSLC_THREADS"]))


def p_praeprozessor(a, ersatz):
    tab = os.path.join(im_stand(a, a.nachher, "true")[1], "core", "dateien.tsv")
    if not os.path.exists(tab): return (None, "core/dateien.tsv fehlt im Stand nachher")
    zeilen = [z for z in lese(tab) if z["datei"].endswith(".cpp")]
    r_inc = subprocess.run(["R", "CMD", "config", "--cppflags"], capture_output=True, text=True).stdout.split()
    import sysconfig
    py_inc = ["-I" + sysconfig.get_paths()["include"]]
    anders, n = [], 0
    for sprache, ordner, wahl, schalter in EINHEITEN:
        inc = r_inc if sprache == "R" else py_inc if sprache == "Python" else []
        for z in zeilen:
            if not wahl(z): continue
            rel = ordner + "/" + os.path.basename(z["datei"]); n += 1; aus = []
            for c in (a.vorher, a.nachher):
                d = im_stand(a, c, "true")[1]
                r = subprocess.run(["g++", "-std=gnu++17", "-E", "-P", *schalter, *inc, rel], cwd=d, capture_output=True)
                aus.append(r.stdout if r.returncode == 0 else None)
            if aus[0] is None or aus[1] is None or (aus[0] != aus[1] if not ersatz else
                                                    collections.Counter(aus[0].split(b"\n")) != collections.Counter(aus[1].split(b"\n"))):
                anders.append(f"{sprache}:{rel}")
    art = "Multimenge der Zeilen" if ersatz else "bytegleich"
    return (not anders, f"{n} Einheiten ({art}), abweichend: {', '.join(anders) or 'keine'}")


def p_maschinencode(a, ersatz):
    if not (a.objekte_vorher and a.objekte_nachher): return (None, "Objektordner fehlen")
    sv = {f: text_sha(os.path.join(a.objekte_vorher, f)) for f in sorted(os.listdir(a.objekte_vorher)) if f.endswith(".o")}
    sn = {f: text_sha(os.path.join(a.objekte_nachher, f)) for f in sorted(os.listdir(a.objekte_nachher)) if f.endswith(".o")}
    if not ersatz:
        anders = sorted(f for f in sv if sn.get(f) != sv[f]) + sorted(set(sn) - set(sv))
        return (not anders, f"{len(sv)} Objekte, abweichend: {', '.join(anders) or 'keine'}")
    hv = collections.Counter(sv.values()); hn = collections.Counter(sn.values())
    return (hv == hn, f"Ersatz: Multimenge der .text-Abschnitte {'gleich' if hv == hn else 'verschieden'} (je Symbol: Protokoll in faelle/zeit)")


def p_symbole(a):
    if not (a.libs_vorher and a.libs_nachher): return (None, "Bibliotheken fehlen")
    sym = lambda libs: sorted(z for l in libs.split(",") for z in subprocess.run(["nm", "-D", "--defined-only", l],
                                                                                   capture_output=True, text=True).stdout.split("\n") if z)
    sv = {z.split()[-1] for z in sym(a.libs_vorher)}; sn = {z.split()[-1] for z in sym(a.libs_nachher)}
    if a.schrittart == "verteiler_aufloesen":
        if not a.symbole_erwartet: return (False, "verteiler_aufloesen braucht --symbole-erwartet")
        erw = collections.defaultdict(set)
        for z in open(a.symbole_erwartet, encoding="utf-8").read().split("\n"):
            t = z.split("\t")
            if z.strip() and not z.startswith("#") and len(t) == 2 and t[0] in ("neu", "entfallen"): erw[t[0]].add(t[1].strip())
        neu_ab = sorted((sn - sv) ^ erw["neu"]); weg_ab = sorted((sv - sn) ^ erw["entfallen"])
        return (not neu_ab and not weg_ab,
                f"Symbole vorher {len(sv)}, nachher {len(sn)}; neu {len(sn - sv)} (erwartet {len(erw['neu'])}), entfallen "
                f"{len(sv - sn)} (erwartet {len(erw['entfallen'])}); abweichend: {', '.join(neu_ab + weg_ab)[:400] or 'keine'}")
    return (sv == sn, f"Symbole vorher {len(sv)}, nachher {len(sn)}, entfallen {len(sv - sn)}, neu {len(sn - sv)}")


def im_stand(a, commit, *cmd):
    fertig = {a.vorher: getattr(a, "stand_vorher", None), a.nachher: getattr(a, "stand_nachher", None)}.get(commit)
    if fertig: return subprocess.run(list(cmd), cwd=fertig, capture_output=True, text=True), os.path.abspath(fertig)
    d = os.path.join(a.arbeit, "stand_" + commit[:12]); os.makedirs(d, exist_ok=True)
    if not os.path.exists(os.path.join(d, "core")):
        tar = subprocess.run(["git", "-C", a.repo, "archive", commit], capture_output=True, check=True).stdout
        subprocess.run(["tar", "-x", "-C", d], input=tar, check=True)
    return subprocess.run(list(cmd), cwd=d, capture_output=True, text=True), d


def p_faelle(a):
    """R: Referenzfälle mit erzeugen.py neu erzeugen, bytegleich zum Stand nachher; Python/Julia: Testgruppen grün."""
    if not a.baum_nachher: return (None, "--baum-nachher fehlt")
    b = os.path.abspath(a.baum_nachher); env = dict(os.environ, LC_ALL="C.UTF-8", TMPDIR=os.path.join(b, "tmp"))
    os.makedirs(env["TMPDIR"], exist_ok=True); teile = []; ok = True
    if "R" in a.sprachen:
        r = subprocess.run([sys.executable, "-I", "-B", "tests/werkzeuge/erzeugen.py"], cwd=b, capture_output=True, text=True,
                           env=dict(env, R_LIBS=os.path.join(b, "rlib")))
        fs = git(a.repo, "ls-files", "tests/*/faelle/*").split()
        anders = [f for f in fs if open(os.path.join(b, f), "rb").read() !=
                  subprocess.run(["git", "-C", a.repo, "show", f"{a.nachher}:{f}"], capture_output=True).stdout]
        ok &= r.returncode == 0 and not anders; teile.append(f"R: {len(fs)} Falldateien neu erzeugt, abweichend {len(anders)}")
    if "Python" in a.sprachen:
        r = subprocess.run([sys.executable, "-B", "-s", "-m", "pytest", "-q", "-p", "no:cacheprovider", "tests/gleichlauf", "tests/fehler",
                            "tests/ausgabe", "tests/schnittstelle"], cwd=b, capture_output=True, text=True,
                           env=dict(env, PYTHONPATH=os.path.join(b, "python")))
        ok &= r.returncode == 0; teile.append("Python: " + (r.stdout.strip().split("\n") or [""])[-1])
    if "Julia" in a.sprachen:
        jl = os.environ.get("SIMLEV_JULIA", "julia")
        r = subprocess.run([*SPERRE_JL, jl, f"--project={b}/julia", "tests/run.jl"], cwd=b, capture_output=True,
                           text=True, env=dict(env, JULIA_DEPOT_PATH=os.path.join(b, "jldepot") + ":", JULIA_PKG_OFFLINE="true",
                                               JULIA_MAX_NUM_PRECOMPILE_FILES="2"))
        ok &= r.returncode == 0; teile.append(f"Julia: Ende {r.returncode}")
    teile.append("Rest: Stellen unter tests/lib/toleranz.tsv nur mit Toleranz gegen R")
    return (ok, "; ".join(teile))


def p_gleichstand(a):
    r1, d = im_stand(a, a.nachher, sys.executable, "-I", "-B", "core/sync.py", "--check")
    if not a.baum_nachher: return (None if r1.returncode == 0 else False, f"sync.py --check Ende {r1.returncode}; Schnittstelle offen (--baum-nachher fehlt)")
    b = os.path.abspath(a.baum_nachher)
    env = dict(os.environ, LC_ALL="C.UTF-8", R_LIBS=os.path.join(b, "rlib"), PYTHONPATH=os.path.join(b, "python"),
               JULIA_DEPOT_PATH=os.path.join(b, "jldepot") + ":", JULIA_PKG_OFFLINE="true", JULIA_MAX_NUM_PRECOMPILE_FILES="2",
               PATH=os.path.dirname(shutil.which(os.environ.get("SIMLEV_JULIA", "julia")) or "") + ":" + os.environ["PATH"])
    r2 = subprocess.run([*SPERRE_JL, sys.executable, "-I", "-B", "tests/schnittstelle/run.py", "--check"],
                        cwd=b, env=env, capture_output=True, text=True)
    open(os.path.join(a.arbeit, "gleichstand_schnittstelle.log"), "w").write(r2.stdout + r2.stderr)
    echt = {}
    for st in (a.vorher, a.nachher):
        aus = os.path.join(a.arbeit, "gleichstand_rest_%s.tsv" % st[:12].replace("/", "_"))
        im_stand(a, st, sys.executable, "-I", "-B", "tests/werkzeuge/restliste/restliste.py", ".", "--echt", "--tsv", aus)
        z = [l.rstrip("\n").split("\t") for l in open(aus, encoding="utf-8")]
        k = z[0]; echt[st] = collections.Counter((d["sprache"], d["funktion"], d["ausdruck"]) for d in (dict(zip(k, x)) for x in z[1:]))
    neu = echt[a.nachher] - echt[a.vorher]
    rp = subprocess.run([sys.executable, "-I", "-B", os.path.join(HIER, "importe_frisch.py"), os.path.join(b, "python")],
                        capture_output=True, text=True) if "Python" in a.sprachen else None
    if rp is not None: open(os.path.join(a.arbeit, "gleichstand_importe.log"), "w").write(rp.stdout + rp.stderr)
    open(os.path.join(a.arbeit, "gleichstand_rest_neu.txt"), "w").write("".join("%s\t%s\t%s\n" % x for x in sorted(neu.elements())))
    return (r1.returncode == 0 and r2.returncode == 0 and not neu and (rp is None or rp.returncode == 0),
            f"sync.py --check Ende {r1.returncode}; schnittstelle --check Ende {r2.returncode} (Baum {b}); "
            f"Restliste ohne Regel vorher {sum(echt[a.vorher].values())}, nachher {sum(echt[a.nachher].values())}, neu {sum(neu.values())}"
            + ("" if rp is None else "; Python-Module einzeln frisch geladen: " + (rp.stdout.strip().split("\n") or [""])[-1]))


def p_bautabelle(a):
    r, d = im_stand(a, a.nachher, sys.executable, "-I", "-B", os.path.join(HIER, "bau_tabelle.py"), "check", "--repo", ".",
                    "--tabelle", "core/dateien.tsv")
    if not os.path.exists(os.path.join(d, "core", "dateien.tsv")): return (None, "core/dateien.tsv fehlt")
    return (r.returncode == 0, r.stdout.strip().split("\n")[-1])


def karte_dateien(stand_vorher, stand_nachher):
    """Ganze Dateiumbenennungen des Schritts aus register/umbenennung.tsv des Stands nachher: alter Pfad besteht im Stand
    vorher und nicht mehr im Stand nachher, genau ein Ziel in der Tabelle, und das Ziel besteht im Stand nachher.
    Teilverlagerungen (alter Pfad besteht weiter oder mehrere Ziele) sind keine Umbenennung."""
    p = os.path.join(stand_nachher, "register", "umbenennung.tsv")
    ziele = collections.defaultdict(set)
    for z in (lese(p) if os.path.exists(p) else []): ziele[z["alt"]].add(z["neu"])
    da = lambda d, f: os.path.isfile(os.path.join(d, f))
    return {alt: next(iter(n)) for alt, n in sorted(ziele.items())
            if len(n) == 1 and da(stand_vorher, alt) and not da(stand_nachher, alt) and da(stand_nachher, next(iter(n)))}


def karte_einheiten(register):
    """(Datei, Name) -> Menge der Signaturen der Rumpf-Einheiten aus <register>/einheiten.tsv."""
    e = collections.defaultdict(set)
    for z in lese(os.path.join(register, "einheiten.tsv")):
        if z["art"] == "rumpf": e[(z["datei"], z["name"])].add(z["signatur"])
    return e


def karte_abbildung(stand_vorher, stand_nachher, register_vorher, register_nachher):
    """Abbildung der Befunde des Stands vorher auf Pfade des Stands nachher. Dateipfade über die ganzen
    Dateiumbenennungen (karte_dateien); eine Einheit Datei:Name, die es nachher unter ihrer (umbenannten) Datei nicht mehr
    gibt, über den Einheitenschlüssel ohne Datei (Name und Signatur): Ziel ist die einzige Datei des Stands nachher, die
    eine Einheit mit diesem Namen und einer der Signaturen enthält, die dort im Stand vorher noch nicht stand. Ohne
    eindeutiges Ziel bleibt der Ort unverändert. Gibt (Umschreibfunktion für Befundzeilen, Protokoll) zurück."""
    dateien = karte_dateien(stand_vorher, stand_nachher)
    ev, en = karte_einheiten(register_vorher), karte_einheiten(register_nachher)
    vorher_schl = {(dateien.get(d, d), n, s) for (d, n), ss in ev.items() for s in ss}
    nach_name = collections.defaultdict(list)
    for (d, n), ss in en.items(): nach_name[n].append((d, ss))
    protokoll = {("datei", alt, neu) for alt, neu in dateien.items()}
    def einheit(ort):
        d, sep, n = ort.partition(":")
        if not sep: return ort
        d1 = dateien.get(d, d)
        if (d1, n) in en or (d, n) not in ev: return f"{d1}:{n}"
        sig = ev[(d, n)]
        kand = {dn for dn, ss in nach_name[n] if any((dn, n, s) not in vorher_schl for s in ss & sig)}
        if len(kand) == 1:
            ziel = f"{kand.pop()}:{n}"; protokoll.add(("einheit", ort, ziel)); return ziel
        protokoll.add(("ohne_ziel" if not kand else "mehrdeutig", ort, ",".join(sorted(kand))))
        return f"{d1}:{n}"
    def zeile(t):
        b = t.split("\t")
        if len(b) == 3 and b[0] == "bereich_schicht": return "\t".join([b[0], dateien.get(b[1], b[1]), b[2]])
        if len(b) == 3 and b[0] == "Schicht" and " " in b[2]:
            s, _, ziel = b[2].partition(" "); return "\t".join([b[0], einheit(b[1]), s + " " + einheit(ziel)])
        if len(b) == 3 and b[0] == "Frost": return "\t".join([b[0], einheit(b[1]), einheit(b[2])])
        return re.sub(r"[\w./-]+", lambda m: dateien.get(m.group(0), m.group(0)), t)   # andere Prüfungen: nur Dateipfade
    return zeile, protokoll


def karte_vergleich(stand_vorher, stand_nachher, register_vorher, register_nachher, arbeit, karte=None):
    """Befundbestand des Stands vorher umschreiben (karte_abbildung) und karte_pruefen.py --check im Stand nachher gegen
    ihn laufen lassen, in einer Kopie des Registerordners nachher. Gibt (Ende, neue, entfallene, Zusammenfassung) zurück
    und schreibt <arbeit>/karte_abbildung.tsv und <arbeit>/karte_check.out."""
    import shutil
    tmp = os.path.join(arbeit, "karte_register"); shutil.rmtree(tmp, ignore_errors=True); shutil.copytree(register_nachher, tmp)
    zeile, protokoll = karte_abbildung(stand_vorher, stand_nachher, register_vorher, register_nachher)
    alt = open(os.path.join(register_vorher, "kanten_befunde.tsv"), encoding="utf-8").read().splitlines()
    with open(os.path.join(tmp, "kanten_befunde.tsv"), "w", encoding="utf-8") as fh:
        fh.write("\n".join([alt[0]] + sorted({zeile(z) for z in alt[1:]})) + "\n")
    with open(os.path.join(arbeit, "karte_abbildung.tsv"), "w", encoding="utf-8") as fh:
        fh.write("art\tvorher\tnachher\n" + "".join("\t".join(p) + "\n" for p in sorted(protokoll)))
    r = subprocess.run([sys.executable, "-I", "-B", karte or os.path.join(HIER, "karte_pruefen.py"), "--repo", stand_nachher,
                        "--register", tmp, "--check"], capture_output=True, text=True)
    open(os.path.join(arbeit, "karte_check.out"), "w", encoding="utf-8").write(r.stdout + r.stderr)
    z = r.stdout.strip().split("\n")
    neu = [x for x in z if x.startswith("neu\t")]; weg = [x for x in z if x.startswith("entfallen\t")]
    art = collections.Counter(p[0] for p in protokoll)
    zus = (f"{z[-1]}; Abbildung: {art['datei']} ganze Dateiumbenennungen, {art['einheit']} Einheiten über den Schlüssel, "
           f"{art['ohne_ziel'] + art['mehrdeutig']} ohne eindeutiges Ziel")
    return r.returncode, neu, weg, zus


def p_karte(a):
    """Befunde der Karte im Stand nachher gegen die des Stands vorher (Pfade über ganze Dateiumbenennungen aus
    register/umbenennung.tsv, verlagerte Einheiten über den Einheitenschlüssel): bestanden ohne neuen Befund; entfallene
    Befunde werden genannt. Braucht die vollständigen Registerordner."""
    if not a.register_nachher or not a.register_vorher: return (None, "Registerordner fehlt")
    if not os.path.exists(os.path.join(a.register_nachher, "einheiten.tsv")): return (None, "einheiten.tsv fehlt im Registerordner nachher")
    if not os.path.exists(os.path.join(a.register_vorher, "einheiten.tsv")): return (None, "einheiten.tsv fehlt im Registerordner vorher")
    rc, neu, weg, zus = karte_vergleich(im_stand(a, a.vorher, "true")[1], im_stand(a, a.nachher, "true")[1],
                                      a.register_vorher, a.register_nachher, a.arbeit)
    return (rc == 0 or not neu, "; ".join([zus] + neu[:20]))


def p_testdiff(a):
    p = os.path.join(a.repo, "register", "umbenennung.tsv")
    diff = git(a.repo, "diff", "-U0", a.vorher, a.nachher, "--", "tests", ":(exclude)tests/werkzeuge/ordnung")   # Werkzeuge sind keine Testdateien
    if not diff.strip(): return (True, "keine Testdatei geändert")
    if not os.path.exists(p): return (False, "Testdateien geändert, aber register/umbenennung.tsv fehlt")
    paare = [(z["alt"], z["neu"]) for z in lese(p)]
    paare += [(os.path.basename(x), os.path.basename(y)) for x, y in paare]   # Dateinamen ohne Pfad (Einbindungen, Kommentare)
    weg = [l[1:] for l in diff.split("\n") if l.startswith("-") and not l.startswith("---")]
    neu = [l[1:] for l in diff.split("\n") if l.startswith("+") and not l.startswith("+++")]
    def ersetze(s):
        for x, y in paare: s = s.replace(x, y)
        return s
    ok = collections.Counter(map(ersetze, weg)) == collections.Counter(neu)
    return (ok, f"{len(weg)} Zeilen ersetzt; {'nur Umbenennungen' if ok else 'Änderungen außerhalb der Umbenennungen'}")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    for x in ("schrittart", "vorher", "nachher", "repo", "arbeit", "paketblatt"): ap.add_argument("--" + x, required=True)
    for x in ("register-vorher", "register-nachher", "objekte-vorher", "objekte-nachher", "libs-vorher", "libs-nachher", "baum-nachher",
              "stand-vorher", "stand-nachher", "symbole-erwartet"):
        ap.add_argument("--" + x)
    ap.add_argument("--sprachen", nargs="*", default=["R", "Python"], choices=("R", "Python", "Julia"))
    a = ap.parse_args(); os.makedirs(a.arbeit, exist_ok=True)
    if a.schrittart not in TAB: sys.exit("unbekannte Schrittart")
    p = dict(zip(SPALTEN, TAB[a.schrittart])); erg = []
    erg.append(("dateiliste",) + p_dateiliste(a))
    if p["fingerabdruck"] != "-": erg.append(("fingerabdruck",) + p_fingerabdruck(a))
    if p["praeprozessor"] != "-": erg.append(("praeprozessor",) + p_praeprozessor(a, p["praeprozessor"] == "E"))
    if p["maschinencode"] != "-": erg.append(("maschinencode",) + p_maschinencode(a, p["maschinencode"] == "E"))
    if p["symbole"] != "-": erg.append(("symbole",) + p_symbole(a))
    if p["faelle"] != "-": erg.append(("faelle",) + p_faelle(a))
    erg.append(("gleichstand",) + p_gleichstand(a)); erg.append(("bautabelle",) + p_bautabelle(a))
    if p["zeit"] != "-": erg.append(("zeit", None, "Auftrag: messen.py ab/vergleich (k = 11) je betroffenem Export"))
    erg.append(("karte",) + p_karte(a))
    if p["namensaufloesung"] != "-": erg.append(("namensaufloesung", None, "offen: Namensauflösung nicht automatisiert"))
    erg.append(("manifest", None, "Auftrag: patch_archiv.py nach dem Zusammenführen, MANIFEST.sha256"))
    if p["testdiff"] != "-": erg.append(("testdiff",) + p_testdiff(a))
    fehl = [e for e in erg if e[1] is False]
    with open(os.path.join(a.arbeit, f"umbau_{a.schrittart}.tsv"), "w", encoding="utf-8") as fh:
        fh.write("pruefung\tergebnis\tbeleg\n")
        for u, ok, b in erg: fh.write(f"{u}\t{'bestanden' if ok else 'gescheitert' if ok is False else 'offen'}\t{b}\n")
    for u, ok, b in erg: print(f"{u}\t{'bestanden' if ok else 'gescheitert' if ok is False else 'offen'}\t{b}")
    return 1 if fehl else 0


if __name__ == "__main__":
    sys.exit(main())
