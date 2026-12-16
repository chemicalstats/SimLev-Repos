# ─────────────────────────────────────────────────────────────────────────────
# Grafikmodul: `SimLevPlot`, einheitliche plot-API und alle SVG-Zeichenbausteine
#
# Alle Grafiken entstehen ohne externe Pakete als SVG. Diese Datei (im Modul
# SimLev, eingebunden vor dsh_dashboard.jl und den Untermodulen) ist das Gegenstück
# zu python/simlev/_iau_svg.py; beide haben dieselbe Gliederung und dieselben Namen
# (Julias `name!` heißt dort `name`):
#
#  1. Grafikobjekt: `SimLevPlot`
#  2. Einheitliche Grafik-API: `_check_svg_file`, `_write_svg`, `_warn_unknown_kw`, `_plot_method`
#  3. Gemeinsame Hilfen: `_esc`, `r_pretty`, Farben, Datumshilfen
#  4. Stil Dashboard (plot_dashboard): `_Canvas`, `_text!`, `_line!`, `_rect!`, `_Panel`, …
#  5. Stil Analysegrafiken `_ana_*` (deep_analysis, analysis_tests, planning)
#  6. Stil Rastergrafiken `_grid_*` (dependence, regimes)
#  7. Stil Ergebnisgrafiken `_res_*` (overfitting, param_search, sensitivity)
#  8. Stil Rückrechnung `_bc_*` (backcast)
#  9. Stil Allokationsgrafiken `_alloc_*` (optimize, tactical)
# 10. Zahlen wie in Julia (nur in Python nötig)
#
# Die Untermodule enthalten nur ihre Zeichenfunktionen (`_plot_*`/`plot_SimLev*`)
# mit der Datenaufbereitung und holen die Bausteine mit `using ..SimLev: …`.
# Die Grafiken von withdrawal (SimLevWithdrawal) und bootstrap
# (SimLevBootstrapStudy) schreiben ihr SVG direkt in der Zeichenfunktion.
# ─────────────────────────────────────────────────────────────────────────────

# ═════════════════════════════════════════════════════════════════════════════
# 1. Grafikobjekt
# ═════════════════════════════════════════════════════════════════════════════

"Nur SVG, `data` leer (exportierter Konstruktor; `_plot_method` setzt `source` und `kind`)."
SimLevPlot(svg::AbstractString) = SimLevPlot(String(svg), RList(), nothing, "")

# ═════════════════════════════════════════════════════════════════════════════
# 10. Zahlen wie in Julia (nur Python)
# ═════════════════════════════════════════════════════════════════════════════
# Julia schreibt Zahlen mit Base (`string`, `round`, `@sprintf`, `10.0^k`, `log10`, …);
# python/simlev/_iau_svg.py bildet diese Funktionen in diesem Abschnitt nach (`_jl_str`, `_jl_round`, …).
