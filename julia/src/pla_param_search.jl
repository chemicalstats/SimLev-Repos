# ParamSearch – Gegenstück zu r/R/ueb_param_search.R und python/simlev/_ueb_param_search.py
#
#  param_space() / param_range()   Suchraum (diskret oder kontinuierlich)
#  param_search()                  Raster, Zufallssuche oder Latin Hypercube;
#                                  simulation() je Punkt, Kennzahlen und
#                                  tägliche TWR-Renditen
#  param_plateau()                       Nachbarschafts-Glättung der Zielgröße

"`seq(from, to, by = by)` für Doubles (seq.default; seit 1.7.0 C-Kern `sl_r_seq_by` über `RStats.seq_by`)."
_seq_by(frm, to, by) = SL.RStats.seq_by(frm, to, by)
