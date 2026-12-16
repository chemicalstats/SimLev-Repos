"""simlev.__getattr__ für Untermodule (Prüfzugang ``_pz_*`` und verzögert geladene Module): ein fehlendes Untermodul
ist ein fehlendes Attribut (AttributeError, hasattr False, getattr mit Vorgabe), jeder andere Importfehler bleibt
sichtbar."""
import importlib
import os
import sys

import pytest

import simlev

FEHLT = "_pz_gibt_es_nicht"


def _meldung(name):
    return "module 'simlev' has no attribute '%s'" % name


def test_fehlendes_pz_modul_ist_attributfehler():
    assert "simlev." + FEHLT not in sys.modules
    with pytest.raises(AttributeError) as ei:
        getattr(simlev, FEHLT)
    assert str(ei.value) == _meldung(FEHLT)
    assert ei.value.__cause__ is None and ei.value.__context__ is None
    assert hasattr(simlev, FEHLT) is False
    assert getattr(simlev, FEHLT, None) is None
    marke = object()
    assert getattr(simlev, FEHLT, marke) is marke
    assert FEHLT not in dir(simlev)


def test_fehlendes_verzoegertes_untermodul_ist_attributfehler(monkeypatch):
    name = "_xx_gibt_es_nicht"
    monkeypatch.setattr(simlev, "_LAZY_SUBMODULES", simlev._LAZY_SUBMODULES + (name,))
    with pytest.raises(AttributeError) as ei:
        getattr(simlev, name)
    assert str(ei.value) == _meldung(name)
    assert hasattr(simlev, name) is False
    assert getattr(simlev, name, None) is None


def test_vorhandene_untermodule_laden():
    paket = os.path.dirname(os.path.abspath(simlev.__file__))
    pz = sorted(f[:-3] for f in os.listdir(paket) if f.startswith("_pz_") and f.endswith(".py"))
    assert pz
    m = getattr(simlev, pz[0])
    assert m is sys.modules["simlev." + pz[0]]
    v = simlev._LAZY_SUBMODULES[0]
    assert getattr(simlev, v) is sys.modules["simlev." + v]


def test_anderer_importfehler_bleibt_sichtbar(tmp_path, monkeypatch):
    # Ein vorhandenes Prüfzugangsmodul in einem zusätzlichen Paketpfad (nur für diesen Test), dessen Import an einem
    # anderen fehlenden Modul scheitert.
    name, fremd = "_pz_importfehler_probe", "simlev_probe_fehlendes_modul"
    (tmp_path / (name + ".py")).write_text("import %s\n" % fremd, encoding="utf-8")
    monkeypatch.setattr(sys, "dont_write_bytecode", True)
    monkeypatch.setattr(simlev, "__path__", list(simlev.__path__) + [str(tmp_path)])
    importlib.invalidate_caches()
    try:
        for zugriff in (lambda: getattr(simlev, name), lambda: hasattr(simlev, name),
                        lambda: getattr(simlev, name, None)):
            with pytest.raises(ModuleNotFoundError) as ei:
                zugriff()
            assert ei.value.name == fremd
    finally:
        sys.modules.pop("simlev." + name, None)
        sys.path_importer_cache.pop(str(tmp_path), None)
        importlib.invalidate_caches()
    assert not (tmp_path / "__pycache__").exists()
