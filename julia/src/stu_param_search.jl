# ParamSearch – Gegenstück zu r/R/ueb_param_search.R und python/simlev/_ueb_param_search.py
#
#  param_space() / param_range()   Suchraum (diskret oder kontinuierlich)
#  param_search()                  Raster, Zufallssuche oder Latin Hypercube;
#                                  simulation() je Punkt, Kennzahlen und
#                                  tägliche TWR-Renditen
#  param_plateau()                       Nachbarschafts-Glättung der Zielgröße

# Kennzahlen aus metrics() als (Namen, Werte); seit 1.6.4 ergibt ein unbenannter Zahlenvektor keine Namen (statt eines
# Fehlers in OF._metric_pairs), damit chk_kennzahlen ihn wie in R und Python als unbenannt meldet
_e2_pairs(m) = (m isa AbstractVector && !(m isa SL.RVector) && !isempty(m) && all(v -> v isa Real, m)) ?
    (String[], Float64[SL._f64(v) for v in m]) : OF._metric_pairs(m)
