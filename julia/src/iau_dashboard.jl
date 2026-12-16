# ─────────────────────────────────────────────────────────────────────────────
# Statisches Dashboard (Gegenstück zu dsh_plot_dashboard.R) als abhängigkeitsfreies SVG
#
# Prüfungen, Meldungen, Beschriftungen und alle berechneten Werte (Tagesrenditen
# wie `.dashboard_returns`, Kennzahlentexte, Monatsrenditen, rollierende
# Renditen und Korrelationen, Vergleichstabelle mit Farben) entsprechen SimLev
# 0.5.0. Nur das Zeichnen (Basisgrafik in R) ist als SVG nachgebaut;
# Schriftgrößen und Ränder sind angenähert.
#
# Hier stehen die Datenfunktionen und Panels; `SimLevPlot`, die plot-API und
# die Zeichenhilfen (`_Canvas`, `_text!`, `_frame!`, `r_pretty`, Farben, …)
# kommen aus iau_svg.jl (Abschnitt „Stil Dashboard“).
# ─────────────────────────────────────────────────────────────────────────────

const _PLOT_RESULT = _plot_method(plot_dashboard, "SimLevResult", true)   # unbekannte Argumente: Fehler

register_plot!("SimLevResult", _PLOT_RESULT)
