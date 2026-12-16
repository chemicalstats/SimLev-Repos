"""Bau der C++-Erweiterung ``simlev._ext`` (ein Modul für alle Kerne).

Alle übrigen Angaben stehen in ``pyproject.toml``. Seit 1.0.0 ist die Erweiterung
Pflicht (``optional=False``): Sie enthält die Bibliothek slc (Zufall,
Verteilungen), die es nur im Kern gibt. Ohne C++-Compiler scheitert die Installation mit der
Meldung von setuptools. Seit 1.0.0 gibt es auch keine reinen Python-Kerne als Rückfall
mehr (kein Schalter ``SIMLEV_NO_EXT``).

Quellen (seit 1.6.0 nur C++; bis 1.5.2 slc und ihre Hüllen in C99): die Bibliothek slc
``src/core/slc*.{cpp,h}``, die geteilten Kerne ``src/core/slk_*.h`` und
``src/core/slk_iho_core.h`` sind Byte-für-Byte-Kopien der kanonischen Dateien in ``core/``
(``core/sync.py --check``); die Python-Hüllen ``src/_ext*.cpp`` gibt es nur hier. Welche Dateien in welcher
Reihenfolge übersetzt werden, steht allein in der Bau-Tabelle (``src/core/dateien.tsv``, Kopie von
``core/dateien.tsv``). Die
früheren Kerne mit R-Zufall, die C-Übernahmen und die C-Nachbildung von R's Zufall
(``_rng_r.c``) sind seit 1.0.0 entfallen.

Gleitkomma-Einstellungen wie in den Builds von R und Julia, für alle Dateien gleich:
``-std=gnu++17 -O2 -ffp-contract=off -fno-fast-math`` (R: ``CXX_STD = CXX17``, ``-O2`` über
``CXXFLAGS``, die übrigen in ``r/src/Makevars``); kein Zusammenziehen zu fma (die geteilten
Kerne setzen dafür unter GCC ein Pragma nur dort, wo fma erzeugt werden kann, und lassen es mit
``SIMLEV_FP_CONTRACT_BY_FLAG`` weg); unter MSVC ``/O2 /fp:precise /std:c++17`` (``/fp:precise`` zieht ab Visual Studio 2022, Version 17.0,
nicht mehr zu fma zusammen; ältere Fassungen konnten es und sind für Bitgleichheit nicht geeignet). Wie R ohne ``-fwrapv``:
Python übersetzt Erweiterungen mit ``-fno-strict-overflow`` (= ``-fwrapv``);
``-fstrict-overflow`` (sofern der Compiler es kennt) stellt die Übersetzung der Schleifen
wie in R her (Engine-Kerne). Threads (``SLC_THREADS``) für die parallelen Starts des
MS-GARCH-Fits außer unter Windows (wie ``r/src/Makevars``).
"""
import os
import sys

from setuptools import Extension, setup
from setuptools.command.build_ext import build_ext

_GNU_FLAGS = ("-O2", "-fno-fast-math", "-ffp-contract=off")   # unix und mingw32 gleich (seit 1.6.3 einmal)
FLAGS = {"unix": list(_GNU_FLAGS), "mingw32": list(_GNU_FLAGS), "msvc": ["/O2", "/fp:precise"]}
CXX_FLAGS = {"unix": ["-std=gnu++17"], "mingw32": ["-std=gnu++17"], "msvc": ["/std:c++17"]}

_HERE = os.path.dirname(os.path.abspath(__file__))


def _tabelle():
    """Quellen und Kopfdateien der Erweiterung aus der Bau-Tabelle (Kopie ``src/core/dateien.tsv`` von
    ``core/dateien.tsv``, ``core/sync.py``): die Python-Bindungen ``src/*.cpp`` in der Reihenfolge der Spalte
    ``platz``, danach die Kerndateien mit Zielspalte ``ziel_py`` (Kopien in ``src/core/``) nach Namen."""
    p = os.path.join(_HERE, "src", "core", "dateien.tsv")
    if not os.path.isfile(p):
        raise SystemExit("SimLev: src/core/dateien.tsv fehlt (core/sync.py --write ausführen)")
    with open(p, encoding="utf-8") as fh:
        zeilen = fh.read().split("\n")
    kopf = zeilen[0].split("\t")
    tab = [dict(zip(kopf, z.split("\t"))) for z in zeilen[1:] if z]
    bind = [z["datei"][len("python/src/"):] for z in tab if z["datei"].startswith("python/src/")]
    kern = sorted("core/" + z["datei"][len("core/"):] for z in tab if z["datei"].startswith("core/") and z["ziel_py"] == "1")
    platz = {z["datei"][len("python/src/"):]: int(z["platz"]) for z in tab
             if z["datei"].startswith("python/src/") and z["datei"].endswith(".cpp")}
    quellen = sorted((f for f in bind if f.endswith(".cpp")), key=platz.get) + [f for f in kern if f.endswith(".cpp")]
    kopf = sorted(f for f in bind if f.endswith(".h")) + [f for f in kern if f.endswith(".h")]
    return quellen, kopf


SOURCES, HEADERS = _tabelle()


# wie R ohne -fwrapv, nur wenn der Compiler die Option ohne Warnung annimmt; seit 1.6.1 außerdem Sprünge nicht über
# 32-Byte-Grenzen (GNU as; Intel-JCC-Erratum: sonst schwankt die Laufzeit der Kerne je nach Lage im Code um bis zu
# 30 %; ändert nur die Auffüllung, nicht die Befehle), ebenfalls nur, wenn der Assembler die Option kennt
OPTIONAL_FLAGS = {"unix": ["-fstrict-overflow", "-Wa,-mbranches-within-32B-boundaries"],
                  "mingw32": ["-fstrict-overflow"]}


def _accepts(compiler, flag):
    """Übersetzt eine leere Datei mit ``flag`` (und ``-Werror``); True, wenn das gelingt."""
    import tempfile
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "probe.cpp")
        with open(src, "w") as fh:
            fh.write("int simlev_probe() { return 0; }\n")
        try:
            compiler.compile([src], output_dir=d, extra_postargs=[flag, "-Werror"])
        except Exception:      # noqa: BLE001 (CompileError und Verwandte)
            return False
    return True


class BuildExt(build_ext):
    """Setzt die Gleitkomma-Flags und ``-std=gnu++17`` passend zum Compiler (alle Quellen C++)."""

    def build_extensions(self):
        ctype = self.compiler.compiler_type
        extra = FLAGS.get(ctype, []) + [f for f in OPTIONAL_FLAGS.get(ctype, []) if _accepts(self.compiler, f)]
        cxx = CXX_FLAGS.get(ctype, [])
        for ext in self.extensions:
            ext.extra_compile_args = list(ext.extra_compile_args or []) + extra + cxx
        super().build_extensions()


setup(
    ext_modules=[
        Extension(
            "simlev._ext",
            sources=["src/" + f for f in SOURCES],
            depends=["src/" + f for f in HEADERS],
            include_dirs=["src"],
            # Gleitkomma ueber die Flags (-ffp-contract=off); das Pragma der Kerndateien entfaellt
            # außer unter Windows mit Threads für die parallelen Starts des MS-GARCH-Fits (wie r/src/Makevars)
            define_macros=[("SIMLEV_FP_CONTRACT_BY_FLAG", "1")] + ([] if sys.platform == "win32" else [("SLC_THREADS", "1")]),
            language="c++",
            libraries=[] if sys.platform == "win32" else ["m", "pthread"],   # exp, log aus der libm; pthread
            optional=False,     # Pflicht seit 1.0.0 (Bibliothek slc)
        )
    ],
    cmdclass={"build_ext": BuildExt},
)
