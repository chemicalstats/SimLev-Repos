"""Prüfzugang GZU: Funktionen, die nur die Tests rufen (aus _gzu_lib)."""

import numpy as np

from . import _ext
from ._abh_lib import nthreads
from ._boo_lib import _draw
from ._gzu_lib import _apply

__all__ = [
    "u64", "runif", "rnorm", "rexp", "rgeom", "rgamma", "rchisq", "pnorm", "qnorm", "dnorm", "erfc", "lgamma",
    "pbeta", "pt", "qt", "plogis", "qlogis"
]


def u64(n, stream=None):
    """rohe 64-Bit-Ausgaben als Hex (Testvektoren)."""
    v = _draw(_ext.slc_u64, stream, n, dtype=np.uint64)
    return ["%016x" % x for x in v]


def runif(n, min=0.0, max=1.0, stream=None):  # noqa: A002 (Namen wie in R)
    return _draw(_ext.slc_runif, stream, n, float(min), float(max))


def rnorm(n, mean=0.0, sd=1.0, stream=None):
    return _draw(_ext.slc_rnorm, stream, n, float(mean), float(sd))


def rexp(n, rate=1.0, stream=None):
    return _draw(_ext.slc_rexp, stream, n, float(rate))


def rgeom(n, prob, stream=None):
    return _draw(_ext.slc_rgeom, stream, n, float(prob))


def rgamma(n, shape, scale=1.0, stream=None):
    return _draw(_ext.slc_rgamma, stream, n, float(shape), float(scale))


def rchisq(n, df, stream=None):
    return _draw(_ext.slc_rchisq, stream, n, float(df))


def pnorm(q, mean=0.0, sd=1.0, lower_tail=True):
    return _apply(_ext.slc_pnorm, q, float(mean), float(sd), bool(lower_tail))


def qnorm(p, mean=0.0, sd=1.0, lower_tail=True):
    return _apply(_ext.slc_qnorm, p, float(mean), float(sd), bool(lower_tail))


def dnorm(x, mean=0.0, sd=1.0, log=False):
    return _apply(_ext.slc_dnorm, x, float(mean), float(sd), bool(log))


def erfc(x):
    return _apply(_ext.slc_erfc, x)


def lgamma(x):
    return _apply(_ext.slc_lgamma, x)


def pbeta(q, shape1, shape2, lower_tail=True):
    return _apply(_ext.slc_pbeta, q, float(shape1), float(shape2), bool(lower_tail))


def pt(q, df, lower_tail=True):
    return _apply(_ext.slc_pt_mt, q, float(df), bool(lower_tail), nthreads())


def qt(p, df, lower_tail=True):
    return _apply(_ext.slc_qt_mt, p, float(df), bool(lower_tail), nthreads())


def plogis(q):
    return _apply(_ext.slc_plogis, q)


def qlogis(p):
    return _apply(_ext.slc_qlogis, p)
