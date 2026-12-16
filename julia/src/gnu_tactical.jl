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

# ═══════════════════════════════════════════════════════════════════════════
# tactical_rules
# ═══════════════════════════════════════════════════════════════════════════

# _UserEnv (Umgebung eines Moduls ohne fremde Namen) seit 1.6.4 in por_util.jl, gemeinsam mit Dependence
const _UserEnv = SimLev._UserEnv
