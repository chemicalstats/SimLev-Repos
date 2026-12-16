"""Module mit Importen untereinander (Bootstrap) einzeln in frischen Prozessen laden: ein Importzyklus zeigt sich nur,
wenn ein Modul als erstes geladen wird. Alle Module prüft tests/werkzeuge/ordnung/importe_frisch.py."""
import os
import subprocess
import sys

import pytest

import simlev

WURZEL = os.path.dirname(os.path.dirname(os.path.abspath(simlev.__file__)))
MODULE = sorted(f[:-3] for f in os.listdir(os.path.join(WURZEL, "simlev")) if f.endswith("_bootstrap.py"))


@pytest.mark.parametrize("modul", MODULE)
def test_modul_laedt_als_erstes(modul):
    code = "import sys; sys.path.insert(0, %r); import simlev.%s" % (WURZEL, modul)
    r = subprocess.run([sys.executable, "-I", "-B", "-c", code], capture_output=True, text=True)
    assert r.returncode == 0, r.stderr.strip().split("\n")[-1]

