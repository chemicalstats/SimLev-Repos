# Sensitivity – Gegenstück zu r/R/stu_sensitivity.R und python/simlev/_stu_sensitivity.py
#
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Bänder
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#  sensitivity_leverage()     Kennzahlen über den Hebel, optimaler Hebel

"""
Linie beim besten Wert (seit 1.7.0): Richtung aus dem Kern (Regel 1); (Zeile, 0 Maximum / 1 Minimum), Zeile 0 ohne
Linie (Kennzahl ohne Richtung oder ohne Wert).
"""
function _sens_best_line(v, metric)
    r = Int(SL.SLib.bst_richtung(metric; regel = 1))
    w = OF._tofloat(v)
    j = Int(SL.SignalsCore.research_vec(55, Float64.(w), Float64[14, length(w), r], 1)[1])   # im Kern (op 55 Art 14)
    return (j, j == 0 ? 0 : r)
end
