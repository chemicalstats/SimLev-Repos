"""Zahl der nutzbaren Prozessoren (Kern sl_nprocs, Höchstwert für cores und Kern-Threads in R, Python und Julia).

Unter Linux zählt der Kern höchstens die Prozessoren, auf denen der Prozess laufen darf (Affinität: taskset, Slurm,
Docker --cpuset-cpus) und höchstens das aufgerundete CPU-Kontingent der cgroup. Die Affinität wird in einem
Kindprozess (Fork) mit os.sched_setaffinity eingeschränkt; der Elternprozess bleibt unverändert. Sollwert: die Zahl
der erlaubten Prozessoren laut Betriebssystem (os.sched_getaffinity), solange kein kleineres cgroup-Kontingent gilt.
"""
import os
import pickle
import sys

import pytest

from simlev import _gpa_lib

linux = pytest.mark.skipif(not sys.platform.startswith("linux") or not hasattr(os, "sched_setaffinity"),
                           reason="Affinität nur unter Linux")


def _im_kind(f):
    r, w = os.pipe()
    pid = os.fork()
    if pid == 0:
        try:
            os.close(r)
            try:
                out = f()
            except BaseException as ex:  # noqa: BLE001
                out = ("Fehler", repr(ex))
            with os.fdopen(w, "wb") as fo:
                fo.write(pickle.dumps(out))
        finally:
            os._exit(0)
    os.close(w)
    with os.fdopen(r, "rb") as fi:
        data = fi.read()
    os.waitpid(pid, 0)
    return pickle.loads(data)


@linux
def test_nprocs_hoechstens_erlaubte():
    erlaubt = os.sched_getaffinity(0)
    assert 1 <= _gpa_lib.nprocs() <= len(erlaubt)


@linux
def test_nprocs_folgt_der_affinitaet():
    erlaubt = sorted(os.sched_getaffinity(0))

    def f():
        os.environ.pop("SIMLEV_TEST_PARALLEL", None)        # Prüfschalter setzt nprocs fest; hier zählt die Affinität
        os.sched_setaffinity(0, {erlaubt[0]})
        return _gpa_lib.nprocs(), len(os.sched_getaffinity(0))
    assert _im_kind(f) == (1, 1)
    if len(erlaubt) >= 2:
        def g():
            os.environ.pop("SIMLEV_TEST_PARALLEL", None)
            os.sched_setaffinity(0, set(erlaubt[:2]))
            return _gpa_lib.nprocs()
        alt = os.environ.pop("SIMLEV_TEST_PARALLEL", None)
        try:
            n_sys = _gpa_lib.nprocs()                           # Rechner ohne Prüfschalter
        finally:
            if alt is not None:
                os.environ["SIMLEV_TEST_PARALLEL"] = alt
        assert _im_kind(g) == min(2, n_sys)
