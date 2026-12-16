# Bootstrap – Gegenstück zu r/R/boo_bootstrap.R und python/simlev/_boo_bootstrap.py
#
# Bootstrap-Pfade für Indizes, Hebelprodukte und Signale:
#   bootstrap_config  Spezifikation (Indizes, Hebelprodukte, Zusatzreihen)
#   bootstrap                         Preis-Pfade im Speicher (Klasse bootstrap_result)
#   bootstrap_validate, bootstrap_data, bootstrap_study_metrics, bootstrap_study,
#   bootstrap_probability, block_length
#
# Datenstrukturen wie in R: Pfade sind Matrizen mit Spaltennamen (NamedMat),
# die Niveau-Variante der Zusatzreihen steht im Attribut `aux_level`
# (`attrs(P)["aux_level"]`). Konfigurationen und Ergebnisse sind RList mit
# S3-Klasse; Ausgabe über register_print!/register_summary!.
#
# Bedingungen in bootstrap_probability(): Zeichenketten in R-Syntax (z. B.
# "cagr > 0 & max_drawdown <= 0.3"), ausgewertet vom gemeinsamen Auswerter
# `SimLev.RExpr` (Vorrang, NA-Logik und Funktionen wie in R). Spaltennamen der
# Ergebnistabelle sind Variablen; freie Variablen kommen aus `env` (Modul,
# NamedTuple oder Dict, Voreinstellung `Main`). Alternativ eine Julia-Funktion
# `RFrame -> Vektor`.
module Bootstrap

import ..SimLev
using ..SimLev: _match_arg   # ipr_pruefen.jl (seit 1.6.1 eine Fassung)
using ..SimLev: chk_bool1, chk_date1, chk_int1, chk_name1, chk_num1, chk_scalar, chk_stop   # ipr_pruefen.jl (seit 1.6.4)
using Dates
using Printf

export bootstrap_config, bootstrap_block_length, bootstrap, bootstrap_validate, bootstrap_data,
       bootstrap_study_metrics, bootstrap_study, bootstrap_probability

include("gnu_bootstrap.jl")
include("gel_bootstrap.jl")
include("grx_bootstrap.jl")
include("ent_bootstrap.jl")
include("boo_bootstrap.jl")
include("stu_bootstrap.jl")
include("pz_boo_bootstrap.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
