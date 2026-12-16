# Tactical – taktische Allokation über zeitvariable Zielgewichte (r/R/tak_tactical.R)
#
# Gewichts-Erzeuger (liefern ein `SimLevWeights`: `RFrame` mit `date` und je
# Anlage einer Spalte Zielgewicht, Klasse `["SimLevWeights", "data.frame"]`,
# Attribute in `attrs(w)`):
#   tactical_rules()          geordnete Bedingungen → Zielportfolio, Rückfall
#   tactical_rotation()       Momentum-Rotation: Top-N, Dual Momentum, Canary-Schutz
#   tactical_target_volatility()       Zielvolatilität (Moreira & Muir 2017)
#   tactical_conditional_volatility()  nur in extremen Volatilitätsphasen skalieren
#   tactical_glidepath()               Gewichte zeitlich zwischen zwei Allokationen
#   tactical_blend()           Kern-Satellit: Mischung mehrerer Gewichtsreihen
#   signal_state()            Kauf-/Verkaufssignale → dauerhafter Zustand
#   momentum_score()          Momentum-Score je Anlage
# Ausführung:
#   tactical_simulation()     übersetzt die Gewichte in event_col/event_weight
#                             von simulation()
#
# Bedingungen als Text in tactical_rules(): Ausdruck in R-Syntax, ausgewertet
# vom gemeinsamen Auswerter `SimLev.RExpr` (R's Vorrang einschließlich des
# schwach bindenden einstelligen `!`, dreiwertige NA-Logik, `%in%`, `%%`,
# Funktionen wie abs, sqrt, exp, log, round, is.na, ifelse, pmin, pmax …).
# Variablen: Spalten von `data`, danach `env` (Standard `Main`); unbekannte
# Funktionen werden in `env` gesucht.
module Tactical

import ..SimLev
using ..SimLev: _alloc_c, _alloc_ramp, _esc
using ..SimLev: RList, RFrame, RVector, NamedMat, NA
using ..SimLev: _sprintf, _ldsum, _colmeans, _rowsums, _mean_lgl, _unique, _setdiff, _isna, _strip_nl   # por_util.jl, gnu_util.jl
using Dates
using ..SimLev: chk_bool1, chk_date1, chk_df, chk_int1, chk_intvec, chk_max, chk_name1, chk_nofactor, chk_num1,
                chk_stop   # ipr_pruefen.jl

include("tak_tactical.jl")
include("ind_tactical.jl")
include("por_tactical.jl")
include("gnu_tactical.jl")
include("pz_por_tactical.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_tak.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
