# ParamSearch – Gegenstück zu r/R/ueb_param_search.R und python/simlev/_ueb_param_search.py
#
#  param_space() / param_range()   Suchraum (diskret oder kontinuierlich)
#  param_search()                  Raster, Zufallssuche oder Latin Hypercube;
#                                  simulation() je Punkt, Kennzahlen und
#                                  tägliche TWR-Renditen
#  param_plateau()                       Nachbarschafts-Glättung der Zielgröße

# Platzhalter für ein R-Argument ohne Standardwert (space in param_search)
const _MISSING = SimLev.Bootstrap._MISSING
