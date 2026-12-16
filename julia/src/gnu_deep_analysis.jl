# DeepAnalysis – Gegenstück zu r/R/aus_deep_analysis.R und python/simlev/_aus_deep_analysis.py
#
# result_analysis() analysiert ein oder mehrere Ergebnisse von simulation()
# (oder beliebige Kursreihen) nachträglich: Benchmark-Kennzahlen (Alpha, Beta,
# Capture, Tracking Error, Information Ratio, M²), VaR/CVaR, Rendite- und
# Monatstabellen, Saisonalität, Drawdown-Tabelle, rollierende Kennzahlen und
# geldgewichtete Rendite (MWRR).
#
# Die Hilfen im ersten Abschnitt (Datum, Schlüssel, Statistik-/Formatierungs-
# aufrufe, SVG) nutzen auch Planning und AnalysisTests.

const _NA = SimLev.NA

# ── Vektoren ────────────────────────────────────────────────────────────────

using ..SimLev: _isnum   # idx_util.jl (seit 1.6.4 eine Fassung)
using ..SimLev: chk_fmt, chk_msg, chk_num1, chk_scalar, chk_stop   # ipr_pruefen.jl (seit 1.6.4)
const _isnum_el = _isnum

"`.to_date(x, what)` (Teil A) → Tage als Float64."
_to_date_days(x, what) = _days(SimLev.DataPrep._to_date(x, what))

"data.frame aus natürlichen Julia-Formen (NamedTuple, Dict, Pair-Vektor; siehe `SimLev.as_rframe`)."
_as_frame(x::SimLev.RFrame) = x
_as_frame(x::NamedTuple) = SimLev.RFrame((String(k) => v for (k, v) in pairs(x))...)
_as_frame(x::Union{AbstractVector{<:Pair},AbstractDict}) = SimLev.as_rframe(x)
