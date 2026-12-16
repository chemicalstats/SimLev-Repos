# AnalysisTests – Gegenstück zu r/R/ind_analysis_tests.R und python/simlev/_ind_analysis_tests.py
#
#   signal_analysis()    Vorwärtsrenditen je Signalbereich (Regressogramm)
#   sharpe_test()        Unterschied zweier Sharpe Ratios (Ledoit & Wolf 2008)
#   overfit_reality_check()      White (2000) Reality Check und Hansen (2005) SPA
#   sharpe_min_track_record()   Mindestlänge einer Historie (Bailey & López de Prado 2012)
#   result_heatmap()     annualisierte (reale) Renditen je Startjahr und Haltedauer

"Übrige Rechnungen von analysis_tests und optimize im Kern (seit 1.7.0, research_vec op 60; Arten in core/slk_por_research.h)."
_oa_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(60, Float64[Float64(v) for v in x],
                                                            Float64[art; Float64[Float64(p) for p in par]], nout)
