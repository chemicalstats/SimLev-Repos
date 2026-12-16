# Sensitivity – Gegenstück zu r/R/stu_sensitivity.R und python/simlev/_stu_sensitivity.py
#
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Bänder
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#  sensitivity_leverage()     Kennzahlen über den Hebel, optimaler Hebel

# simulation() mit aufgelösten sim_args (Bausteine, Pfade; R: .sim_call)
# seit 1.7.0 ohne _quiet: Hinweise und Warnungen der Läufe sammelt DataPrep._lauf_sammeln (bis 1.6.6 verworfen)
_sim(data, strategy, args) = SL._sim_call(data, strategy, args)
