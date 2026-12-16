#!/usr/bin/env python3
"""Hüllenzähler für den Zählbau: ausgeführte Zeilen des Python-Pakets, auch in Fork-Kindern; Zusammenführen der Zähler.

    huellenzaehler.py python --aus <ordner> -- (-m <modul> | <skript.py>) [argumente …]
    huellenzaehler.py zusammen --aus <ordner> --py <py_huelle.json> --r <r_huelle.tsv>

python    führt das Modul (z. B. pytest) bzw. das Skript in diesem Prozess aus und zählt über sys.monitoring (Python
          3.12 oder neuer, Werkzeugnummer COVERAGE_ID) die ausgeführten Zeilen der Dateien unter …/python/simlev/.
          Jeder Prozess schreibt <ordner>/py_huelle.<pid>.json (Format wie coverage json: files -> Pfad ->
          executed_lines): der Hauptprozess an seinem Ende (atexit), ein Kind aus multiprocessing (Fork, simlev._r.parallel
          ._forked) am Ende des Kinds (multiprocessing.util.Finalize, läuft vor os._exit). Im Zählbau (-DSLC_ZAEHLBAU)
          ruft das Kind vorher simlev._ext.slc_zaehl_sichern() und schreibt so auch seine Kernzähler (.gcda); im
          Lieferbau fehlt die Funktion, dann nur die Zeilen. Nicht gezählt: Kinder aus os.fork ohne multiprocessing, die
          über os._exit enden, und neue Interpreter (subprocess).
zusammen  vereinigt die Zeilen aller <ordner>/py_huelle.*.json zu --py und hängt alle <ordner>/r_huelle.*.tsv
          (huellenzaehler.R) zu --r aneinander (lauf_einheiten.py summiert je Funktionsname).
Ein Kind erbt die Zeilen des Elternprozesses bis zum Fork; die Vereinigung zählt sie einmal. Nur Standardbibliothek.
"""
import atexit, glob, json, os, runpy, sys

sys.dont_write_bytecode = True


class _Zaehler:
    def __init__(self, aus):
        self.aus, self.zeilen, self.geschrieben = aus, {}, False

    def zeile(self, code, n):
        f = code.co_filename
        if "/python/simlev/" in f:
            self.zeilen.setdefault(f, set()).add(n)
        return sys.monitoring.DISABLE          # je Stelle einmal genügt (ausgeführt ja/nein)

    def schreiben(self, kind=False):
        if self.geschrieben:
            return
        self.geschrieben = True
        if kind:
            f = getattr(sys.modules.get("simlev._ext"), "slc_zaehl_sichern", None)
            if f is not None:
                f()                            # nur im Zählbau vorhanden: .gcda des Kinds
        p = os.path.join(self.aus, "py_huelle.%d.json" % os.getpid())
        with open(p + ".neu", "w", encoding="utf-8") as fh:
            json.dump({"files": {k: {"executed_lines": sorted(v)} for k, v in sorted(self.zeilen.items())}}, fh)
        os.replace(p + ".neu", p)


def _nach_fork(z):
    """Im multiprocessing-Kind nach dem Leeren der Finalize-Liste (BaseProcess._bootstrap): Schreiben am Ende anmelden."""
    import multiprocessing.util as mu
    z.geschrieben = False
    mu.Finalize(None, z.schreiben, kwargs={"kind": True}, exitpriority=100)


def python(aus, rest):
    import multiprocessing.util as mu
    os.makedirs(aus, exist_ok=True)
    z = _Zaehler(os.path.abspath(aus))
    m = sys.monitoring
    m.use_tool_id(m.COVERAGE_ID, "huellenzaehler")
    m.register_callback(m.COVERAGE_ID, m.events.LINE, z.zeile)
    m.set_events(m.COVERAGE_ID, m.events.LINE)
    atexit.register(z.schreiben)
    mu.register_after_fork(z, _nach_fork)
    if rest[0] == "-m":
        sys.argv = [rest[1]] + rest[2:]
        runpy.run_module(rest[1], run_name="__main__", alter_sys=True)
    else:
        sys.argv = list(rest)
        runpy.run_path(rest[0], run_name="__main__")
    return 0


def zusammen(aus, py, r):
    alle = {}
    for p in sorted(glob.glob(os.path.join(aus, "py_huelle.*.json"))):
        for f, v in json.load(open(p, encoding="utf-8"))["files"].items():
            alle.setdefault(f, set()).update(v["executed_lines"])
    with open(py, "w", encoding="utf-8") as fh:
        json.dump({"files": {k: {"executed_lines": sorted(v)} for k, v in sorted(alle.items())}}, fh)
    with open(r, "w", encoding="utf-8") as fh:
        for p in sorted(glob.glob(os.path.join(aus, "r_huelle.*.tsv"))):
            fh.write(open(p, encoding="utf-8").read())
    print("zusammen: %d Python-Dateien, %d R-Dateien" % (len(alle), len(glob.glob(os.path.join(aus, "r_huelle.*.tsv")))))
    return 0


def main():
    a = sys.argv[1:]
    if not a or a[0] not in ("python", "zusammen"):
        sys.exit(__doc__)
    o = {}
    i = 1
    while i < len(a) and a[i] != "--":
        o[a[i]] = a[i + 1]; i += 2
    if a[0] == "python":
        return python(o["--aus"], a[i + 1:])
    return zusammen(o["--aus"], o["--py"], o["--r"])


if __name__ == "__main__":
    sys.exit(main())
