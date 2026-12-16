"""Copula- und Vine-Wahl gegen rvinecopulib 1.0.0.1.0 und VineCopula 2.6.1 in Python (seit 1.7.1): feste Fälle mit
criterion = "aic" (Paketwahl) und die Wahl bis 1.7.0 (Gegenstück zu tests/methodik/test-copula-pakete.R; Daten, Sollwerte
und Grenzen dort)."""
import contextlib
import gzip
import io
import os
import warnings

import numpy as np
import pandas as pd

import simlev as sl

_M = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "methodik")


def _lies():
    d = {}
    with gzip.open(os.path.join(_M, "copula_pakete_daten.tsv.gz"), "rt", encoding="utf-8") as fh:
        next(fh)
        for z in fh:
            fall, sp, w = z.rstrip("\n").split("\t")
            d.setdefault(fall, {})[int(sp)] = np.array(w.split(" "), dtype=np.float64)
    s = pd.read_csv(os.path.join(_M, "copula_pakete_soll.tsv"), sep="\t", keep_default_na=False,
                    dtype={"kante": str, "modus": str, "struktur": str, "reihenfolge": str, "wahl": str})
    for k in ("par1", "par2", "loglik", "npar"):
        s[k] = [np.nan if x == "NA" else float(x) for x in s[k]]
    return d, s


def _still(f, *a, **k):
    with contextlib.redirect_stderr(io.StringIO()), warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return f(*a, **k)


def _par(a, b):
    if np.isnan(a) and np.isnan(b):
        return True
    return not np.isnan(a) and not np.isnan(b) and abs(a / b - 1) <= 2e-4


def _ll(ll, soll):
    soll = np.asarray(soll, dtype=np.float64)
    return bool(np.all(ll >= soll - 1e-3) and np.min(np.abs(ll - soll)) <= 1e-3)


def _alt15(tau):
    a = ["clayton", "gumbel", "joe", "galambos", "tawn1", "tawn2"]
    r = [x + "_180" for x in a] if tau >= 0 else [x + "_90" for x in a] + [x + "_270" for x in a]
    return ["gaussian", "t", "frank"] + (a if tau >= 0 else []) + r


def _kanten(v):
    """Kanten in fester Schreibweise "Baum:i,j|Bedingung" mit i < j; bei vertauschter Reihenfolge Drehung 90 <-> 270."""
    out = {}
    for _, p in v["pairs"].iterrows():
        x, y = int(p["var1"][1:]), int(p["var2"][1:])
        g = "" if p["given"] == "" else ",".join(str(i) for i in sorted(int(t[1:]) for t in p["given"].split(", ")))
        f = "indep" if p["family"] == "independence" else p["family"]
        if x > y and f.endswith("_90"):
            f = f[:-3] + "_270"
        elif x > y and f.endswith("_270"):
            f = f[:-4] + "_90"
        key = "%d:%d,%d|%s" % (int(p["tree"]), min(x, y), max(x, y), g)
        out[key] = (f, np.nan if f == "indep" else abs(float(p["par1"])),
                    float(p["par2"]) if f.split("_")[0] == "t" else np.nan)
    return out


def test_copula_fit_paketwahl():
    d, s = _lies()
    s = s[s["art"] == "paar"]
    falsch = []
    for fall in s["fall"].unique():
        u = d[fall]
        q = s[s["fall"] == fall]
        f = _still(sl.copula_fit, u[1], u[2], criterion="aic")
        o = _still(sl.copula_fit, u[1], u[2], families=_alt15(f.attrs["tau"]), criterion="aic")
        for pk in ("RV", "VC", "bis170"):
            r = q[q["paket"] == pk].iloc[0]
            g = o if pk == "bis170" else f
            if not (g["family"][0] == r["wahl"] and _par(abs(g["par1"][0]), r["par1"]) and _par(g["par2"][0], r["par2"])):
                falsch.append("%s %s: %s %.8g %.8g statt %s" % (fall, pk, g["family"][0], g["par1"][0], g["par2"][0], r["wahl"]))
        if not _ll(f["loglik"][0], q[q["paket"] != "bis170"]["loglik"]):
            falsch.append("%s: loglik %.10g" % (fall, f["loglik"][0]))
        if not _ll(o["loglik"][0], q[q["paket"] == "bis170"]["loglik"]):
            falsch.append("%s: loglik bis 1.7.0 %.10g" % (fall, o["loglik"][0]))
    assert falsch == []
    assert len(s["fall"].unique()) == 93


def test_copula_vine_fit_paketwahl():
    d, s = _lies()
    v_s, k_s = s[s["art"] == "vine"], s[s["art"] == "kante"]
    falsch, n_kanten = [], 0
    for (fall, mo), q in v_s.groupby(["fall", "modus"], sort=False):
        u = d[fall]
        X = pd.DataFrame({"V%d" % j: u[j] for j in sorted(u)})
        kw = {"structure": q["struktur"].iloc[0], "criterion": "aic"}
        if mo == "fix":
            kw["order"] = q["reihenfolge"].iloc[0].split(",")
        v = _still(sl.copula_vine_fit, X, **kw)
        E = _kanten(v)
        for _, r in q.iterrows():
            e = k_s[(k_s["fall"] == fall) & (k_s["modus"] == mo) & (k_s["paket"] == r["paket"])]
            ok = len(e) == len(E) and v["npar"] == r["npar"]
            for _, k in e.iterrows():
                g = E.get(k["kante"])
                ok = ok and g is not None and g[0] == k["wahl"] and _par(g[1], k["par1"]) and _par(g[2], k["par2"])
            if not ok:
                falsch.append("%s %s %s" % (fall, mo, r["paket"]))
            n_kanten += len(e)
        if not _ll(v["loglik"], q["loglik"]):
            falsch.append("%s %s: loglik %.10g" % (fall, mo, v["loglik"]))
    assert falsch == []
    assert (len(v_s), n_kanten) == (30, 202)
