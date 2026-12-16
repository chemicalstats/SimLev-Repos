# =============================================================================
#  abh_dependence.R  —  Abhaengigkeiten, Tail-Risiko und Drittvariablen
# -----------------------------------------------------------------------------
#  dependence_analysis()   Korrelationen (Pearson, Spearman, Kendall),
#                          empirische Tail-Abhaengigkeit, Exceedance-
#                          Korrelationen, Copula-Fits, rollierende Korrelation,
#                          DCC(1,1) und bedingte Analyse nach Regimen von
#                          Drittvariablen (Inflation, Zinsen, Spreads, ...)
#                          mit Block-Bootstrap-Konfidenzintervallen
#  copula_fit()            Gauss, t, Clayton, Gumbel, Frank inkl. Rotationen
#                          (pseudo-ML auf Raengen, Auswahl per AIC)
#  tail_dependence()       empirische Tail-Koeffizienten und Exceedance-
#                          Korrelationen je Quantil
#  dependence_dcc()               DCC(1,1) nach Engle (2002), Kern in C++
#  quantile_regression()          lineare Quantilsregression (MM-Algorithmus,
#                          Hunter & Lange 2000)
#  tail_regression()       Renditequantile in Abhaengigkeit von Drittvariablen
#  tail_covar()        CoVaR / Delta-CoVaR (Adrian & Brunnermeier 2016)
#  dependence_validate()   erhalten Bootstrap-Pfade die historische
#                          Abhaengigkeitsstruktur?
#
# Diese Datei enthaelt: .e4_names(), .e4_vec(), .e4_data(), .e4_disjoint(), .e4_probs(),
#   .dep_returns(), .kendall(), .pobs(), .COP_FAM, .cop_code(), .cop_name_ok(), .cop_default(),
#   .COP_EXPERIMENTELL, .cop_experimentell(), .COP_CRIT, .cop_criterion(), .cop_crit_code(), .cop_fit_core(),
#   .e4_families(), .tail_frame(), .tail_dep_fun(), .dep_regimes(), .e4_breaks(), .e4_pick(),
#   print.SimLevDependence(), plot.SimLevDependence(), .qr_scale(), .qr_unscale(), print.SimLevTailRegression(),
#   plot.SimLevTailRegression(), print.SimLevCoVaR(), plot.SimLevCoVaR().
# .Call-Huellen: src/b_abh.cpp (C_sl_cop_fit, C_sl_dep_basis, C_sl_dep_boot, C_sl_dep_cond_stats, C_sl_dep_dcc,
#   C_sl_dep_pair_stats, C_sl_dep_path_pick, C_sl_dep_paths_sum, C_sl_dep_regime_breaks, C_sl_dep_tail,
#   C_tail_covar_boot, C_tail_reg_boot); src/b_gre.cpp (C_sl_ret_dep); src/b_kon.cpp (C_kon_order_stable), registriert in src/init.cpp; Rechnung in
#   slc_abh_cop.cpp, slc_abh_cop.h, slc_abh_dep.cpp, slc_abh_dep.h, slc_gkx_ctx.cpp, slc_gre_ret.cpp, slc_gre_ret.h,
#   slk_abh_research.h (Kopien von core/).
# =============================================================================

# ─────────────────────────────────────────────────────────────────────────────
# Eingabepruefung Abhaengigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# ipr_pruefen.R, Bausteine e4.* der Tabelle eingabe). Gegenstuecke in _abh_dependence.py und abh_dependence.jl.
# ─────────────────────────────────────────────────────────────────────────────


# Vektor nicht leerer Namen (Spalten) ohne NA und ohne doppelte, mindestens einer; mit no_date nicht 'date'
.e4_names <- function(x, fn, arg, null_ok = FALSE, no_date = TRUE) {
  if (is.null(x) && null_ok) return(invisible(x))
  chk_nofactor(x, fn, arg)
  if (!(is.character(x) && is.null(dim(x)) && length(x) >= 1L && !anyNA(x) && all(nzchar(x)))) chk_stop("e3.namen", fn, arg)
  if (anyDuplicated(x)) chk_stop("e2.doppelt", fn, arg)
  if (no_date && "date" %in% x) chk_stop("e4.date", fn, arg)
  invisible(x)
}

# numerischer Vektor (keine Matrix, Tabelle oder Liste, kein Faktor, keine Wahrheitswerte); NA erlaubt
.e4_vec <- function(x, fn, arg) {
  chk_nofactor(x, fn, arg)
  ok <- is.numeric(x) || (is.logical(x) && length(x) && all(is.na(x)))   # nur NA
  if (!(ok && is.null(dim(x)) && length(x) >= 1L)) chk_stop("zahlen", fn, arg)
  invisible(x)
}

# Kursdaten: Tabelle mit Spalte 'date' (kein Faktor) und den Zahlenspalten cols
.e4_data <- function(data, cols, fn) {
  chk_df(data, fn, "data")
  chk_cols(data, c("date", cols), fn)
  chk_col_nofactor(data, "date", fn)
  for (k in cols) .e4_numcol(data, k, fn)
  invisible(data)
}

# keine gemeinsame Spalte in a und b (sonst ueberschreibt der Zustand die Rendite)
.e4_disjoint <- function(a, b, fn, arg_a, arg_b) {
  if (length(intersect(a, b))) chk_stop("e4.gemeinsam", fn, arg_a, arg_b)
  invisible(a)
}


# Vektor von Anteilen echt zwischen 0 und 1, ohne doppelte Werte
.e4_probs <- function(x, fn, arg) {
  chk_nofactor(x, fn, arg)
  if (!(is.numeric(x) && is.null(dim(x)) && length(x) >= 1L && all(is.finite(x)) && all(x > 0 & x < 1) && !anyDuplicated(x)))
    chk_stop("e4.anteile", fn, arg)
  invisible(x)
}

#' Periodenrenditen und verzoegerte Zustandsvariablen
#' @keywords internal
#' @noRd
.dep_returns <- function(data, assets, conditions = NULL, frequency = "week", drop_flat = TRUE) {
  if (!is.data.frame(data) || !"date" %in% names(data)) stop(chk_msg("c.m_dep_returns"))
  miss <- setdiff(c(assets, conditions), names(data))
  if (length(miss)) stop(chk_msg("m.dep_returns", paste(miss, collapse = ", ")))
  e <- .dep_inputs(data, assets, conditions, frequency)
  d <- e$d
  # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_dep): Periodenenden, Fortschreiben (fuehrende Luecken bleiben),
  # Log-Renditen, Zustand am Ende der Vorperiode, Zeilen ohne fehlende Rendite (bei "day" mit Bewegung)
  # seit 1.7.0 Lueckenregel (Regel 1): keine Rendite ueber eine Periode ohne eigenen Kurs, mit Hinweis je Spalte
  r <- .Call(C_sl_ret_dep, as.double(d), match(frequency, c("day", "week", "month")) - 1L, e$hd, e$V, e$Z,
             isTRUE(drop_flat), 1L, e$grenze)
  if (r$code == 1L) stop(simpleError("subscript out of bounds", quote(V[end, , drop = FALSE])))   # Tabelle ohne Zeilen
  for (j in which(r$gap > 0)) message(chk_msg("kal.luecke_rendite", assets[j], r$gap[j]))
  out <- data.frame(date = d[r$rows], r$R, check.names = FALSE)
  names(out)[-1] <- assets
  for (k in seq_along(conditions)) out[[conditions[k]]] <- r$Z[, k]
  rownames(out) <- NULL
  out
}

#' Kendalls Tau-b (Kern in C++, O(n log n) nach Knight 1966); fuer eine Matrix
#' die Korrelationsmatrix. Bei fehlenden Werten wie stats::cor.
#' @keywords internal
#' @noRd
.kendall <- function(x, y = NULL) {
  if (is.null(y) && is.matrix(x)) {
    # seit 1.6.4 ueber den Kern: mit NA-Spalte las R (stats::cor) ein nicht gesetztes
    # Hilfsfeld (NA-Bits und die Warnung "the standard deviation is zero" je nach Speicher); jetzt stilles NA ohne
    # Warnung wie in Python und Julia
    if (any(!is.finite(x))) return(.sl_cor(x, method = "kendall"))
    k <- ncol(x); M <- diag(1, k); dimnames(M) <- list(colnames(x), colnames(x))
    if (k > 1) for (i in 1:(k - 1)) for (j in (i + 1):k) M[i, j] <- M[j, i] <- .kendall_tau_core(as.numeric(x[, i]), as.numeric(x[, j]))
    return(M)
  }
  x <- as.numeric(x); y <- as.numeric(y)
  if (any(!is.finite(x)) || any(!is.finite(y))) return(.sl_cor(x, y, method = "kendall"))
  .kendall_tau_core(x, y)
}

#' Pseudo-Beobachtungen (Raenge / (n + 1))
#' @keywords internal
#' @noRd
# seit 1.7.0 im Kern (abh_pobs: rank(x, "average") / (n + 1), NA zuletzt wie rank)
.pobs <- function(x) { r <- .Call(C_abh_pobs, as.double(x), length(x)); names(r) <- names(x); r }


# ── Familien im Kern (seit 1.6.6; core/slc_abh_cop.h) ──
# Nummern der Familien im Kern (eigene Nummern, nicht die von VineCopula); neue Familien nur über den Kern
.COP_FAM <- c(independence = 0L, gaussian = 1L, t = 2L, clayton = 3L, gumbel = 4L, frank = 5L, joe = 6L,
              galambos = 7L, tawn1 = 8L, tawn2 = 9L)

# Name "<familie>[_<rotation>]" -> c(Nummer, Rotation) als integer (Name vorher geprüft)
.cop_code <- function(fam) {
  base <- sub("_.*$", "", fam); rot <- if (grepl("_", fam)) sub("^[^_]*_", "", fam) else "0"
  c(.COP_FAM[[base]], as.integer(rot))
}

# gültige Namen von copula_fit: Gauß, t, Frank ohne Rotation; Clayton, Gumbel, Joe, Galambos, tawn1, tawn2 mit
# optionaler Rotation _90, _180, _270
.cop_name_ok <- function(families) {
  base <- sub("_.*$", "", families); rot <- ifelse(grepl("_", families), sub("^[^_]*_", "", families), "")
  base %in% names(.COP_FAM)[-1] & rot %in% c("", "90", "180", "270") &
    !(base %in% c("gaussian", "t", "frank") & rot != "")
}

# Standardliste nach dem Vorzeichen von tau (seit 1.7.1 die sechs Familien der Vergleichspakete in der Reihenfolge des
# Kerns, Familie und Drehung 0, 180, 90, 270; bis 1.7.0 dazu Galambos, tawn1, tawn2)
.cop_default <- function(tau) {
  if (.Call(C_abh_threshold, as.double(tau), 0, 0, length(tau)) == 1)
    c("gaussian", "t", "clayton", "clayton_180", "gumbel", "gumbel_180", "frank", "joe", "joe_180")
  else c("gaussian", "t", "clayton_90", "clayton_270", "gumbel_90", "gumbel_270", "frank", "joe_90", "joe_270")
}

# Experimentelle Familien (seit 1.7.1): nur mit Namen in families, Hinweis einmal je Sitzung und Funktion
.COP_EXPERIMENTELL <- c("galambos", "tawn1", "tawn2")
.cop_experimentell <- function(families, fn) {
  if (any(sub("_.*$", "", families) %in% .COP_EXPERIMENTELL))
    .sl_experimentell(sprintf("%s(families: galambos, tawn1, tawn2)", fn))
  invisible(NULL)
}

# Auswahlkriterium "bic_aic" (seit 1.7.1: Unabhaengigkeit nach BIC, sonst Familie nach AIC), "aic" oder "bic"; ohne
# Angabe standard ("bic_aic" bei der Standardliste, sonst "aic" wie bis 1.7.0)
.COP_CRIT <- c("bic_aic", "aic", "bic")
.cop_criterion <- function(criterion, fn, standard = "aic") {
  if (identical(criterion, .COP_CRIT)) return(standard)
  chk_choice(criterion, fn, "criterion", .COP_CRIT)
  criterion
}
# Kriterium im Kern (SL_COP_AIC 0, SL_COP_BIC 1, SL_COP_BIC_AIC 2) und im Druck
.cop_crit_code <- function(crit) match(crit, c("aic", "bic", "bic_aic")) - 1L
# opt: Schalter SL_COP_FIT_* (core/slc_abh_cop.h; 1 = Güte an den gezeigten Parametern, wie copula_fit)
.cop_fit_core <- function(family, u, v, opt = 0L) {
  cd <- .cop_code(family)
  .Call(C_sl_cop_fit, cd[1], cd[2], as.integer(opt), as.numeric(u), as.numeric(v), .sl_nthreads())
}

# Familien von copula_fit: NULL oder Textvektor nicht leerer Namen ohne NA, mindestens einer (seit 1.6.4)
.e4_families <- function(families, fn) {
  if (!is.null(families)) .e4_names(families, fn, "families", no_date = FALSE)
  invisible(families)
}

#' Copulas an zwei Reihen anpassen
#'
#' Passt mehrere bivariate Copula-Familien an zwei Reihen (z. B.
#' Periodenrenditen zweier Anlagen) an und vergleicht sie. Seit 1.7.1
#' entscheidet im Standard zuerst das BIC, ob ueberhaupt Abhaengigkeit vorliegt,
#' danach waehlt das AIC die Familie (Abschnitt \dQuote{Details}).
#' Pseudo-Maximum-Likelihood auf Raengen (Genest, Ghoudi & Rivest 1995):
#' Die Reihen werden in Pseudo-Beobachtungen Rang / (n + 1) umgerechnet, die
#' Raender gehen also nicht ein. Familien: Gauss-, t-, Clayton-, Gumbel- und
#' Frank-Copula, seit 1.6.6 auch Joe-, Galambos- und Tawn-Copula. Clayton,
#' Gumbel, Joe, Galambos und Tawn erfassen asymmetrische Tails: Clayton die
#' gemeinsamen Abstuerze (unterer Tail), die uebrigen gemeinsame Anstiege; die
#' um 180 Grad rotierten Varianten jeweils umgekehrt. Bei negativer Abhaengigkeit
#' (z. B. Aktien und Anleihen in Deflationsphasen) werden die um 90/270 Grad
#' rotierten Varianten verwendet. Kendalls Tau wird intern in O(n log n)
#' berechnet (gleiches Ergebnis wie \code{stats::cor(method = "kendall")}).
#'
#' Die t-Copula wird ueber die Profil-Likelihood in den Freiheitsgraden
#' \eqn{\nu} geschaetzt, weil die Likelihood in \eqn{\nu} sehr flach ist:
#' fuer jedes \eqn{\nu} eines Rasters (\eqn{\nu = 2 + 2^k}, \eqn{k = -4,
#' \dots, 12}, und \eqn{\nu = \infty}, der Grenzfall Gauss-Copula) das
#' Maximum in der Korrelation, danach eine eindimensionale Suche um den
#' besten Rasterpunkt. Liegt das Maximum bei \eqn{\nu > 500} (auch
#' \eqn{\nu = \infty}), steht in \code{par2} 500; seit 1.6.6 gelten
#' \code{loglik}, \code{aic} und \code{bic} dann fuer die gezeigten
#' Parameter (\eqn{\rho}, 500) (bis 1.6.5 fuer das gefundene \eqn{\nu}).
#' Die Gauss-Copula wird seit 1.6.5 wie die t-Copula ueber \eqn{\mathrm{atanh}\,\rho}
#' geschaetzt (ohne die fruehere Schranke \eqn{|\rho| \le 0.995}). Die
#' Log-Dichte der Frank-Copula rechnet seit 1.6.5 ohne Ausloeschung (bis
#' 1.6.4 blieb die Schaetzung bei starker positiver Abhaengigkeit bei
#' \eqn{\theta \approx 37} stehen). Liegt der Parameter von Clayton,
#' Gumbel oder Frank am Rand starker Abhaengigkeit des Suchbereichs
#' (Clayton \eqn{\theta} bis 60, Gumbel \eqn{\theta} bis 61, Frank \eqn{\pm 60}), gibt die Funktion einen Hinweis;
#' Schaetzung, Log-Likelihood und AIC dieser Familie sind dann unzuverlaessig.
#' Andere Programme begrenzen die Parameter frueher (VineCopula: Clayton 28,
#' Gumbel 17, Frank \eqn{\pm 35}, Joe 30), weil ihre Formeln darueber
#' ueberlaufen; SimLev rechnet Dichten und h-Funktionen im Logarithmus und
#' bleibt bis 60 stabil (seit 1.7.1 auch die Umkehrung der h-Funktion der
#' Frank-Copula, mit der Szenarien und Vine-Pfade gezogen werden; bis 1.7.0
#' loeschte sie ab \eqn{\theta \approx 25} aus: Fehler 2e-3 bei \eqn{\theta = 34},
#' 0,38 bei 60, Szenarien mit zu schwacher Abhaengigkeit, in einer Probe mit
#' \eqn{\theta = 53} Kendalls \eqn{\tau} 0,898 statt 0,927). Bei so starker Abhaengigkeit sind die Reihen fast
#' gleich (Clayton \eqn{\theta = 28} entspricht Kendalls \eqn{\tau \approx 0.93},
#' \eqn{\theta = 60} \eqn{\tau \approx 0.97}); liegt das Maximum der
#' Likelihood ueber der Grenze eines anderen Programms, bleibt dieses an
#' seiner Grenze stehen, SimLev findet es.
#' Ebenso seit 1.6.5 fuer Gauss und t bei nahezu vollstaendiger Abhaengigkeit
#' (\eqn{1 - |\rho| \le 10^{-12}}, z. B. ein Index gegen seinen eigenen
#' Hebelindex): die Log-Likelihood waechst dort unbeschraenkt, ihr Wert haengt
#' nur von der Rundung ab und gewinnt den AIC-Vergleich ohne Aussage.
#'
#' Neue Familien seit 1.6.6 (Rechnung im gemeinsamen C++-Kern):
#' Joe \eqn{C = 1 - (\bar u^\theta + \bar v^\theta - \bar u^\theta
#' \bar v^\theta)^{1/\theta}}, \eqn{\bar u = 1 - u}, \eqn{\theta \ge 1}
#' (Joe 2014); Galambos \eqn{C = u v \exp((x^{-\delta} +
#' y^{-\delta})^{-1/\delta})}, \eqn{x = -\log u}, \eqn{y = -\log v},
#' \eqn{\delta > 0} (Galambos 1975); Tawn (asymmetrisches logistisches Modell,
#' Tawn 1988) \eqn{C = \exp(-(1 - \psi_1) x - (1 - \psi_2) y -
#' ((\psi_1 x)^\theta + (\psi_2 y)^\theta)^{1/\theta})}, \eqn{\theta \ge
#' 1}, mit \eqn{\psi_2 = 1} und \eqn{\psi = \psi_1 \in [0, 1]} bei
#' \code{tawn1} (die erste Reihe nimmt nur zum Anteil \eqn{\psi} an gemeinsamen
#' Extremen teil) bzw. \eqn{\psi_1 = 1}, \eqn{\psi = \psi_2} bei
#' \code{tawn2}; \eqn{\psi = 1} ist die Gumbel-Copula. Tail-Koeffizienten:
#' Joe \eqn{\lambda_U = 2 - 2^{1/\theta}}, Galambos \eqn{2^{-1/\delta}},
#' Tawn \eqn{\psi + 1 - (\psi^\theta + 1)^{1/\theta}}.
#' Schaetzung: Joe in \eqn{\log(\theta - 1)} auf \eqn{[\log 10^{-5}, \log 60]}
#' und Galambos in \eqn{\log\delta} auf \eqn{[\log 0.01, \log 60]} mit Brent
#' wie die uebrigen Familien; Tawn mit einem projizierten BFGS in
#' \eqn{(\log(\theta - 1), \psi)}
#' auf \eqn{[\log 10^{-5}, \log 60] \times [0.05, 1]} (untere Grenze: darunter passt sich die
#' Tawn-Copula an einzelne Randbeobachtungen an) mit zwei Starts aus der Gumbel-Copula derselben Rotation (der
#' bessere Endpunkt zaehlt; die Gumbel-Loesung mit \eqn{\psi = 1}, wenn sie
#' besser ist). Galambos und Gumbel liegen im AIC oft dicht beieinander (beide
#' Extremwert-Copulas). Der Randhinweis gilt auch fuer diese Familien.
#' \code{tawn1}/\code{tawn2} entsprechen den Tawn-Typen 1/2 des R-Pakets
#' VineCopula, auch gedreht (am Paket geprueft): \code{tawn1}, \code{tawn1_180},
#' \code{tawn1_90}, \code{tawn1_270} sind die Familien 104, 114, 124, 134,
#' \code{tawn2}, \code{tawn2_180}, \code{tawn2_90}, \code{tawn2_270} die Familien
#' 204, 214, 224, 234 (dort bei 90 und 270 Grad mit negativem \eqn{\theta}).
#' Seit 1.7.1; bis 1.7.0 waren die Namen bei 90 und 270 Grad vertauscht
#' (\code{tawn1_90} rechnete wie 224, \code{tawn2_90} wie 124, ebenso 270 Grad):
#' Ergebnisse aelterer Versionen mit diesen Namen tragen jetzt den anderen Namen.
#' rvinecopulib und
#' pyvinecopulib schaetzen eine Tawn-Copula mit drei Parametern.
#'
#' Suchbereiche aller Parameter (seit 1.7.0 vollstaendig genannt): Gauss und t
#' \eqn{\mathrm{atanh}\,\rho \in [-20, 20]}; t \eqn{\nu \ge 2} (Raster und
#' Suche wie oben, gezeigt hoechstens 500); Clayton \eqn{\theta \in [10^{-4},
#' 60]}; Gumbel und Joe \eqn{\theta - 1 \in [10^{-5}, 60]}; Frank
#' \eqn{\theta \in [-60, 60]}; Galambos \eqn{\delta \in [0.01, 60]}; Tawn
#' \eqn{\theta - 1 \in [10^{-5}, 60]} und \eqn{\psi \in [0.05, 1]}. Seit
#' 1.7.0 gibt es den Randhinweis auch fuer den zweiten Parameter: \eqn{\nu}
#' der t-Copula an der Untergrenze 2 (das Maximum der Likelihood liegt dann
#' bei noch schwereren Raendern; Schaetzung und AIC der t-Zeile sind dort
#' unzuverlaessig) und \eqn{\psi} der Tawn-Copula an 0.05 (die wahre
#' Abhaengigkeit ist dann schwaecher, als die Untergrenze zulaesst).
#'
#' Standard seit 1.7.1 (\code{families = NULL} oder \code{"all"},
#' \code{criterion} ohne Angabe): die sechs Familien, Unabhaengigkeit nach dem
#' BIC, sonst die Familie nach dem AIC. Bis 1.7.0 verglich die Tabelle nur
#' Familien (15 Namen, AIC); auch bei unabhaengigen Reihen stand oben eine
#' schwach abhaengige Familie. Grundlage des neuen Standards ist eine Studie nur
#' mit simulierten Daten (echte Maerkte sind nicht geprueft): wahre Familien
#' Gauss, t, Clayton, Gumbel, Frank und Joe mit Drehungen, Kendalls Tau
#' zwischen 0,1 und 0,6 (auch negativ), 250 bis 2 500 Werte, dazu unabhaengige
#' Reihen und Extremwert-Copulas (Galambos, Tawn). Die Zielgroesse (zu 75 % die
#' Trefferquote der wahren Familie, zu 15 %
#' die Quote \dQuote{unabhaengig} bei
#' unabhaengigen Reihen, zu 10 % die Trefferquote der besten Annaeherung bei
#' Extremwert-Daten) lag auf frischen Pruefdaten bei 80,5 gegen 76,2 fuer die
#' Wahl nur nach dem AIC mit denselben sechs Familien (die Unabhaengigkeit als
#' Kandidat mit AIC 0) und 62,5 fuer den Standard bis 1.7.0. Bei unabhaengigen Reihen waehlt der Standard bei 1 000 und 2 500
#' Werten in 2 % der Faelle eine Familie, bei 250 Werten in 8,3 % (die vorab
#' gesetzte Grenze von 8 % ist dort knapp verfehlt; der Standard wurde dennoch
#' uebernommen); das AIC mit der Unabhaengigkeit als Kandidat waehlt dort in
#' rund 34 %
#' der Faelle eine Familie, \code{criterion = "aic"} ohne
#' Unabhaengigkeits-Zeile immer.
#'
#' Abweichung von den Vergleichspaketen: rvinecopulib und VineCopula waehlen mit
#' denselben sechs Familien nach dem AIC ohne Unabhaengigkeit, also auch bei
#' unabhaengigen Reihen eine schwach abhaengige Familie. Diese Wahl gibt
#' \code{criterion = "aic"}: In einem Abgleich mit 1 860 simulierten
#' Datensaetzen (in den Paketen Kriterium AIC, ohne Vorauswahl
#' \code{presel = FALSE}, ohne Unabhaengigkeit) waehlten SimLev, rvinecopulib
#' und VineCopula in allen Faellen dieselbe Familie. Die wahre Familie (zehn
#' Modelle aus Gauss, t mit 4 und 10 Freiheitsgraden, Clayton, Gumbel, Frank,
#' Joe und drei gedrehten; Kendalls Tau 0,1, 0,3 und 0,6) trafen damit alle drei
#' gleich oft: bei 250 / 1 000 / 2 500 Werten in 53,5 / 80,5 / 90,8 % der
#' Faelle. Der Standard seit 1.7.1 waehlt anders als die Pakete (Unabhaengigkeit
#' nach dem BIC); fuer ihn gelten die Zahlen der Studie oben (andere Daten, mit
#' diesen nicht unmittelbar vergleichbar). Die Wahl bis 1.7.0 gibt
#' \code{criterion = "aic"} mit den 15 frueheren Namen in \code{families}.
#' Ob ueberhaupt Abhaengigkeit vorliegt, zeigt auch Kendalls Tau (Attribut
#' \code{tau}) bzw. der Unabhaengigkeitstest in
#' [copula_vine_fit()] (\code{independence}).
#'
#' @param x,y Numerische Vektoren gleicher Laenge (z. B. Renditen; nur die
#'   Raenge zaehlen). Paare mit nicht endlichen Werten werden entfernt;
#'   mindestens 20 Paare noetig.
#'   Seit 1.6.4 nur Zahlenvektoren (keine Matrix, Liste, Wahrheitswerte, Faktor oder Text).
#' @param families Zeichenvektor der Familien: \code{"gaussian"}, \code{"t"},
#'   \code{"frank"} sowie \code{"clayton"}, \code{"gumbel"}, \code{"joe"},
#'   \code{"galambos"}, \code{"tawn1"}, \code{"tawn2"} (die letzten vier seit
#'   1.6.6), diese jeweils optional mit Rotation \code{"_90"}, \code{"_180"}
#'   oder \code{"_270"} (z. B. \code{"clayton_180"}). Namen gelten woertlich
#'   (\code{"joe"} ist nur die ungedrehte Joe-Copula). \code{NULL} (Standard)
#'   = Auswahl nach dem Vorzeichen von Kendalls Tau, seit 1.7.1 aus den sechs
#'   Familien der Vergleichspakete rvinecopulib und VineCopula: bei Tau >= 0
#'   \code{gaussian}, \code{t}, \code{clayton}, \code{clayton_180},
#'   \code{gumbel}, \code{gumbel_180}, \code{frank}, \code{joe},
#'   \code{joe_180}; sonst \code{gaussian}, \code{t}, \code{frank} und
#'   \code{clayton}, \code{gumbel}, \code{joe} je mit \code{_90} und
#'   \code{_270}. \code{"all"} (allein) ist dieselbe Liste. Bis 1.7.0 gehoerten
#'   auch \code{galambos}, \code{tawn1} und \code{tawn2} mit denselben Drehungen
#'   zur Standardliste (die Reihenfolge war gaussian, t, clayton, gumbel, frank,
#'   joe, galambos, tawn1, tawn2, danach die gedrehten Namen); seit 1.7.1 sind sie
#'   experimentell und nur mit Namen zu waehlen (Abschnitt \dQuote{Experimentell}).
#'   Bis 1.6.5 enthielt die Standardliste weder Joe noch Galambos noch Tawn. Rotationen
#'   gibt es nicht fuer die radialsymmetrischen Gauss-, t- und Frank-Copulas;
#'   andere Namen sind ein Fehler, ebenso eine konstante Reihe.
#'   Seit 1.6.4 nicht leer.
#' @param criterion Auswahl und Sortierung der Tabelle (seit 1.6.6;
#'   \code{"bic_aic"} seit 1.7.1): \code{"bic_aic"} = Unabhaengigkeit, wenn keine
#'   Familie ein BIC unter 0 hat (0 ist das BIC der Unabhaengigkeits-Copula, die
#'   keinen Parameter hat), sonst die Familie mit dem kleinsten AIC; die Familien
#'   stehen nach dem AIC sortiert. \code{"aic"} bzw. \code{"bic"}: nur Familien,
#'   nach AIC bzw. BIC sortiert, ohne Unabhaengigkeits-Zeile. Ohne Angabe gilt
#'   \code{"bic_aic"} mit der Standardliste (\code{families = NULL} oder
#'   \code{"all"}) und \code{"aic"} mit einer eigenen Familienliste (wie bis
#'   1.7.0; solche Aufrufe rechnen unveraendert). Bis 1.7.0 war der Standard immer
#'   \code{"aic"}. Die Spalten \code{aic} und \code{bic} stehen immer beide in
#'   der Tabelle.
#' @return data.frame mit einer Zeile je Familie, aufsteigend nach \code{criterion}
#'   (bei \code{"bic_aic"} nach dem AIC) sortiert (erste Zeile = gewaehlte
#'   Copula; Gleichstand: die Reihenfolge von \code{families}). Seit 1.7.1 steht
#'   mit \code{"bic_aic"} bei Unabhaengigkeit davor die Zeile
#'   \code{independence} (wie in den Paaren von
#'   [copula_vine_fit()]: \code{par1} und \code{par2}
#'   \code{NA}, \code{loglik}, \code{aic}, \code{bic}, \code{lambda_lower} und
#'   \code{lambda_upper} 0); sie ist dann die gewaehlte Copula, und
#'   [dependence_analysis()] zeigt fuer das Paar
#'   \code{independence}. Spalten: \code{family}, \code{par1}
#'   (Korrelation bei Gauss/t, sonst \eqn{\theta} bzw. \eqn{\delta} bei
#'   Galambos), \code{par2}
#'   (Freiheitsgrade der t-Copula, hoechstens 500; \eqn{\psi} bei
#'   \code{tawn1}/\code{tawn2}; sonst \code{NA}),
#'   \code{loglik}, \code{aic}, \code{bic}, \code{lambda_lower},
#'   \code{lambda_upper} (implizite Tail-Koeffizienten der Copula, Anteile
#'   0 bis 1; fuer die um 90/270 Grad rotierten Familien 0). Attribute
#'   \code{tau} (Kendalls Tau) und \code{n} (Anzahl Paare).
#' @section Experimentell:
#' Die Familien \code{galambos}, \code{tawn1} und \code{tawn2} (mit allen
#'   Drehungen) sind seit 1.7.1 experimentell: Sie gehoeren nicht zur
#'   Standardliste (auch nicht zu \code{"all"}) und werden nur gerechnet, wenn
#'   \code{families} sie mit Namen nennt. Grund: Die Vergleichspakete kennen
#'   Galambos nicht (Tawn schaetzt rvinecopulib mit drei Parametern), und bei
#'   Extremwert-Daten senkt ihre Aufnahme die Treffer der Gumbel-Copula (selbst eine
#'   Extremwert-Copula): In einem Abgleich nur mit simulierten Daten traf die Wahl
#'   bis 1.7.0 (mit Galambos und Tawn) bei Gumbel-Daten die wahre Familie in
#'   42,8 % der Faelle, ohne sie in 72,8 % (um 180 Grad gedreht 50,0 gegen
#'   80,6 %), in der Studie zum Standard (Gumbel-Daten aller Drehungen, Pruefdaten, Wahl nach dem AIC) in 48,5
#'   gegen 82,1 %. Der Fehlgriff ist oft knapp: Wo Galambos oder Tawn gewannen,
#'   lag die wahre Familie in 59 % der Faelle weniger als 2 AIC-Punkte zurueck. Daten aus
#'   Extremwert-Copulas naehert der Standard mit der Gumbel-Copula an. Auf Daten aus Galambos- oder Tawn-Copulas passen sie besser (in der Studie 2,8 bis 27,9 hoehere Log-Likelihood
#'   je Datensatz bei 250 bis 2 500 Werten); fuer die Wahl der Familie ist ein Nutzen nicht belegt. Der erste Aufruf mit einer dieser Familien
#'   in einer Sitzung gibt einen Hinweis; die Umgebungsvariable
#'   \code{SIMLEV_EXPERIMENTAL=0} schaltet ihn ab. Aufrufe mit einer eigenen
#'   Familienliste rechnen wie bis 1.7.0.
#' @seealso [tail_dependence()] fuer die empirischen Tail-Koeffizienten,
#'   [dependence_analysis()] (Copula-Fits fuer alle Paare),
#'   [scenario_copula()].
#' @references Genest, C., Ghoudi, K. & Rivest, L.-P. (1995), Biometrika
#'   82(3); Joe, H. (2014), Dependence Modeling with Copulas; Galambos, J.
#'   (1975), Journal of the American Statistical Association 70(351), 674-680;
#'   Tawn, J. A. (1988), Biometrika 75(3), 397-415.
#' @examples
#' set.seed(1); z <- matrix(rnorm(2000), ncol = 2) %*% chol(matrix(c(1, .6, .6, 1), 2))
#' w <- sqrt(rchisq(1000, 4) / 4); x <- z[, 1] / w; y <- z[, 2] / w   # t-Abhaengigkeit
#' copula_fit(x, y)[, c("family", "par1", "par2", "aic", "lambda_lower")]
#' @export
copula_fit <- function(x, y, families = NULL, criterion = c("bic_aic", "aic", "bic")) {
  .e4_vec(x, "copula_fit", "x"); .e4_vec(y, "copula_fit", "y")                  # seit 1.6.4
  .e4_families(families, "copula_fit")
  if (length(x) != length(y)) stop(chk_msg("m.copula_fit", length(x), length(y)))
  ok <- is.finite(x) & is.finite(y); x <- x[ok]; y <- y[ok]
  n <- length(x)
  if (n < 20) stop(chk_msg("c.m_copula_fit"))
  # seit 1.6.6: Joe, Galambos, tawn1, tawn2 mit Rotationen; "all" allein = Liste
  # nach dem Vorzeichen von tau (wie NULL); criterion sortiert die Tabelle; seit 1.7.1 Standard "bic_aic" bei der
  # Standardliste (Unabhaengigkeits-Zeile, wenn keine Familie ein BIC unter 0 hat), sonst "aic"
  alle <- identical(families, "all")
  crit <- .cop_criterion(criterion, "copula_fit", if (is.null(families) || alle) "bic_aic" else "aic")
  if (!is.null(families) && !alle) {
    if (any(families == "all")) stop(chk_msg("co1.copula_fit_all"))
    bad <- !.cop_name_ok(families)
    if (any(bad)) stop(chk_msg("co1.copula_fit_familie", paste0("'", families[bad], "'", collapse = ", ")))
  }
  u <- .pobs(x); v <- .pobs(y)
  tau <- .kendall(x, y)
  if (!is.finite(tau)) stop(chk_msg("c.m_copula_fit_3"))
  if (is.null(families) || alle) families <- .cop_default(tau) else .cop_experimentell(families, "copula_fit")
  # seit 1.7.0 alle Familien im Kern (core/slc_abh_cop.cpp, sl_cop_fit); Güte an den gezeigten Parametern (t mit nu > 500:
  # Zeile an (rho, 500), seit 1.6.6); Randhinweis aus Bit 0 von edge, seit 1.7.0 aus Bit 1 fuer den zweiten Parameter
  # (t: nu an 2, Tawn: psi an 0,05)
  fit1 <- function(fam) {
    base <- sub("_.*$", "", fam)
    r <- .cop_fit_core(fam, u, v, 1L)
    p2 <- if (base %in% c("t", "tawn1", "tawn2")) r[2] else NA_real_
    if (bitwAnd(as.integer(r[7]), 1L) != 0L) message(chk_msg("c.cop_rand", "copula_fit", fam, format(r[1], digits = 6)))
    if (bitwAnd(as.integer(r[7]), 2L) != 0L)
      message(chk_msg("c.cop_rand2", "copula_fit", fam, format(r[2], digits = 6), if (base == "t") "2" else "0.05"))
    data.frame(family = fam, par1 = r[1], par2 = p2, loglik = -r[3], aic = r[5], bic = r[6],
               lambda_lower = r[9], lambda_upper = r[10], stringsAsFactors = FALSE)
  }
  out <- do.call(rbind, lapply(families, fit1))
  if (crit == "bic_aic") {
    # seit 1.7.1 im Kern (abh_bic_aic_order): Unabhaengigkeit, wenn keine Familie ein BIC unter 0 hat; Reihenfolge nach AIC
    o <- .Call(C_abh_bic_aic_order, as.double(c(out$aic, out$bic)), nrow(out), nrow(out) + 1L)
    out <- out[o[-1L], , drop = FALSE]
    if (o[1L] == 1) out <- rbind(data.frame(family = "independence", par1 = NA_real_, par2 = NA_real_, loglik = 0, aic = 0,
                                            bic = 0, lambda_lower = 0, lambda_upper = 0, stringsAsFactors = FALSE), out)
  } else out <- out[.Call(C_kon_order_stable, as.double(out[[crit]]), nrow(out)), , drop = FALSE]   # order() im Kern
  rownames(out) <- NULL
  attr(out, "tau") <- tau; attr(out, "n") <- n
  out
}

#' Empirische Tail-Abhaengigkeit und Exceedance-Korrelationen
#'
#' Misst fuer zwei Reihen (z. B. Periodenrenditen), wie oft extreme Werte
#' gemeinsam auftreten, ohne ein Copula-Modell anzunehmen:
#' \deqn{\hat\lambda_L(q) = \frac{\#\{R_i \le q (n + 1), S_i \le q (n + 1)\}}{k}, \quad
#'       \hat\lambda_U(q) = \frac{\#\{n + 1 - R_i \le q (n + 1), n + 1 - S_i \le q (n + 1)\}}{k}}
#' mit den Raengen \eqn{R_i, S_i} (Mittel bei Bindungen) und der Zahl der
#' Raenge im Rand \eqn{k = \lfloor q (n + 1) \rfloor}. Seit 1.7.0 ist der
#' Teiler k (bis 1.6.6 \eqn{n q}): Bei vollstaendiger Abhaengigkeit (y = x)
#' ohne Bindungen ergibt sich genau 1 (bei Bindungen auch weniger), und Werte verschieden langer Reihen oder Regime sind
#' vergleichbar; bei \eqn{q (n + 1) < 1} (kein Rang im Rand) sind beide
#' \code{NA} (bis 1.6.6 0). Seit 1.6.5 sind
#' beide Raender spiegelbildlich (bis 1.6.4 oben \eqn{u_i > 1 - q} mit
#' \eqn{u_i = R_i / (n + 1)}, eine Grenzbeobachtung weniger als unten). Unter
#' Unabhaengigkeit ist \eqn{\hat\lambda(q) \approx q}, bei
#' Gauss-Abhaengigkeit faellt es fuer \eqn{q \to 0} gegen 0, bei echter
#' Tail-Abhaengigkeit bleibt es positiv.
#' Die Exceedance-Korrelation (Longin & Solnik 2001) ist die
#' Pearson-Korrelation der Beobachtungen, in denen beide Reihen hoechstens auf
#' ihrem empirischen q-Quantil (bzw. mindestens auf ihrem (1 - q)-Quantil)
#' liegen.
#'
#' @param x,y Numerische Vektoren gleicher Laenge (z. B. Periodenrenditen).
#'   Paare mit nicht endlichen Werten werden entfernt.
#'   Seit 1.6.4 nur Zahlenvektoren (keine Matrix, Liste, Wahrheitswerte, Faktor oder Text).
#' @param q Numerischer Vektor von Tail-Wahrscheinlichkeiten als Anteil
#'   echt zwischen 0 und 1 (0.05 = die unteren bzw. oberen 5 % der
#'   Beobachtungen).
#' @return data.frame mit einer Zeile je Wert von \code{q}: \code{q},
#'   \code{lower}, \code{upper} (\eqn{\hat\lambda_L(q)},
#'   \eqn{\hat\lambda_U(q)}), \code{exceed_lower}, \code{exceed_upper}
#'   (Exceedance-Korrelationen; \code{NA} bei weniger als 8 gemeinsamen
#'   Ueberschreitungen oder Streuung 0), \code{n_lower}, \code{n_upper}
#'   (Anzahl der Paare, die gemeinsam im unteren bzw. oberen Tail liegen).
#' @seealso [copula_fit()] (implizite Tail-Koeffizienten),
#'   [dependence_analysis()], [dependence_validate()].
#' @references Longin, F. & Solnik, B. (2001), Journal of Finance 56(2).
#' @examples
#' set.seed(1); z <- rnorm(2000); x <- z + rnorm(2000); y <- z + rnorm(2000)
#' tail_dependence(x, y, q = c(0.05, 0.10))
#' @export
tail_dependence <- function(x, y, q = c(0.01, 0.025, 0.05, 0.10, 0.20)) {
  .e4_vec(x, "tail_dependence", "x"); .e4_vec(y, "tail_dependence", "y")        # seit 1.6.4
  if (length(x) != length(y)) stop(chk_msg("m.tail_dependence", length(x), length(y)))
  chk_nofactor(q, "tail_dependence", "q")
  if (!is.numeric(q) || !is.null(dim(q)) || !length(q) || any(!is.finite(q) | q <= 0 | q >= 1))   # seit 1.6.4 ohne Wert
    stop(chk_msg("c.m_tail_dependence"))
  # seit 1.7.0 im Kern (core/slc_abh_dep.cpp, sl_dep_tail: endliche Paare, Raenge, alle q in einem Aufruf)
  r <- .Call(C_sl_dep_tail, as.double(x), as.double(y), NULL, NULL, 0, as.double(q), 1L)   # seit 1.7.0 Teiler k
  if (r$code == 1L) stop(chk_msg("c.m_tail_dependence_2"))
  .tail_frame(r$tab, q)
}

# Tabelle von tail_dependence aus den Kernwerten tb (Zeile je q: lower, upper, exceed_lower, exceed_upper, n_lower,
# n_upper; auch fuer dependence_analysis)
.tail_frame <- function(tb, q) {
  if (!is.matrix(tb)) tb <- matrix(tb, nrow = length(q))
  do.call(rbind, lapply(seq_along(q), function(k)
    data.frame(q = q[[k]], lower = tb[k, 1L], upper = tb[k, 2L], exceed_lower = tb[k, 3L], exceed_upper = tb[k, 4L],
               n_lower = as.integer(tb[k, 5L]), n_upper = as.integer(tb[k, 6L]))))
}

# tail_dependence(x, y, p)[, c("lower", "upper", "exceed_lower")] als Liste fuer ein mit chk_num1 geprueftes p in
# Schleifen (dependence_validate, dependence_analysis; x, y Zahlenvektoren): gleiche Filterung und Meldung ohne
# data.frame. Ein p mit dim (1 x 1-Matrix) laeuft wie bisher ueber tail_dependence (dortige Meldung).
.tail_dep_fun <- function(p) {
  if (!is.null(dim(p))) return(function(x, y) { td <- tail_dependence(x, y, p); list(td$lower, td$upper, td$exceed_lower) })
  p <- as.double(p[[1L]])                                        # wie lapply(q, ...) in tail_dependence
  function(x, y) {
    r <- .Call(C_sl_dep_tail, as.double(x), as.double(y), NULL, NULL, 0, p, 1L)
    if (r$code == 1L) stop(chk_msg("c.m_tail_dependence_2"))
    list(r$tab[1L], r$tab[2L], r$tab[3L])
  }
}

# ─────────────────────────────────────────────────────────────────────────────
# DCC
# ─────────────────────────────────────────────────────────────────────────────

#' DCC(1,1)-Modell (Engle 2002)
#'
#' Schaetzt zeitvariable Korrelationen zwischen mehreren Renditereihen.
#' Zweistufige Schaetzung: univariate GARCH(1,1) mit Konstante je Reihe (wie
#' im Bootstrap: Maximum Likelihood unter Normalverteilung mit der
#' C-Bibliothek von SimLev, notfalls Momentschaetzer; am Rand, seit 1.7.1 auch bei omega <= 1e-6 x Stichprobenvarianz, konstante Schwankung mit Weg "konstant"), danach die
#' Korrelationsdynamik der standardisierten
#' Residuen \eqn{z_t}
#' \deqn{Q_t = (1 - a - b)\bar Q + a z_{t-1} z_{t-1}' + b Q_{t-1}}
#' mit \eqn{Q_1 = \bar Q} (Stichproben-Korrelation der \eqn{z_t}) und
#' \eqn{a, b > 0}, \eqn{a + b < 0.999}, per Quasi-Maximum-Likelihood
#' (BFGS mit analytischem Gradienten, ganz in der
#' C-Bibliothek von SimLev). Die bedingte Korrelation ist
#' \eqn{R_t = \mathrm{diag}(Q_t)^{-1/2} Q_t \mathrm{diag}(Q_t)^{-1/2}}.
#' Die Schaetzung ist deterministisch: Den frueheren zufaelligen Rueckfall der
#' GARCH-Stufe (gosolnp mit Startwert aus der Uhrzeit) gibt es nicht mehr; die
#' GARCH-Stufe meldet \code{method = "ml"} statt \code{"rugarch"}/\code{"optim"}
#' (seit 1.0.0). Die GARCH-Stufe ist dieselbe Schaetzung wie bei
#' \code{\link[=bootstrap]{bootstrap(method = "garch")}} (in einer Probe mit 150
#' Paaren zu 2 500 Tagen Weg und Parameter Bit fuer Bit gleich), warnt aber
#' nicht: Eine Persistenz ab 0,99 oder eine Langfrist-Volatilitaet ausserhalb
#' des 0,5- bis 2-Fachen der Daten, bei der [bootstrap()] warnt, hatten in einer
#' Simulationsstudie (nur simulierte Daten) bei 250 / 500 / 1 250 / 2 500 / 5
#' 000 Tagen 6,5 / 5,5 / 2,7 / 1,1 / 0,1 % der GARCH(1,1)-Schaetzungen (mit
#' GJR-GARCH zusammen 8,7 / 7,6 / 3,4 / 1,1 / 0,05 %). Urteil (traegt
#' eingeschraenkt) und Grenzen (Ausreisser) bei [bootstrap()].
#'
#' Seit 1.7.0 mit Startraster: Die Likelihood hat oft mehrere lokale Maxima.
#' Nach der Schaetzung vom bisherigen Start (a = 0.03, a + b = 0.98) wird sie
#' auf einem Raster ausgewertet (seit 1.7.1 a in 0.003, 0.006, 0.01, 0.03, 0.05,
#' 0.1, 0.2, 0.3; b in 1e-6, 0.1, 0.2, 0.3, 0.4, 0.5, 0.7, 0.8, 0.9, 0.95, 0.97;
#' a + b < 0.999; bis 1.7.0 nur a ab 0.01 und b ab 0.5); ist ein Rasterpunkt
#' besser, folgt eine zweite Schaetzung von dort, seit 1.7.1 je Teil des Rasters
#' (bisheriges Raster, neue Punkte) vom besten Punkt, und das beste Ergebnis
#' zaehlt (sonst bleibt die Schaetzung unveraendert). Bei a nahe 0 liegt das
#' beste Maximum oft bei kleinem a und b nahe 0: In einer Simulationsstudie (nur
#' simulierte Daten, zwei Reihen mit konstanter oder schwach schwankender
#' Korrelation, 1 250 Tage) fand eine Suche auf einem feineren Raster mit b
#' unter 0,5 bis 1.7.0 in 4 bis 11 % der Laeufe ein um mehr als 0,001 besseres
#' Maximum, seit 1.7.1 in hoechstens 0,3 %. Dazu der Vergleich mit konstanter
#' Korrelation (a = b = 0, \eqn{R_t = \bar Q}): Likelihood-Quotient \eqn{LR = 2
#' (\ell - \ell_0)} und p-Wert \eqn{P(\chi^2_2 > LR) = e^{-LR/2}}. Der p-Wert
#' ist eine Naeherung: Unter a = 0 ist b nicht bestimmt. Bei a nahe 0
#' (Korrelation praktisch konstant) haengt die Likelihood kaum von b ab; b
#' streut dann stark und ist nicht zu deuten. Der p-Wert ist bei normalen
#' Schocks vorsichtig, bei dicken Raendern nicht immer: In derselben Studie (konstante Korrelation 0,5, 500 bis 2 500 Tage) lag der
#' Fehlalarm bei 5 % mit normalen Schocks (mit und ohne GARCH-Raender) bei 1,3
#' bis 2,4 %, mit dicken Raendern (t mit 5 Freiheitsgraden) bei 4,7 bis 8,5 %
#' und mit der Laenge steigend; schwache Dynamik (a = 0,01, b = 0,95) wurde bei
#' 500 bis 5 000 Tagen nur in 7 bis 64 % erkannt.
#'
#' @param R Numerische Renditematrix oder data.frame (Zeilen = Zeit, Spalten
#'   = Reihen; mindestens zwei Spalten und 100 Zeilen, keine fehlenden
#'   Werte). Die Einheit ist frei (z. B. Log-Renditen als Anteil); die
#'   Korrelationen haengen nicht davon ab. Spaltennamen werden uebernommen
#'   (sonst \code{V1}, \code{V2}, ...). Konstante oder (nahezu) perfekt
#'   korrelierte Reihen (singulaere Korrelationsmatrix der standardisierten
#'   Residuen, kleinster Eigenwert unter 1e-8) sind ein Fehler.
#'   Seit 1.6.4 geprueft: nur Zahlen, alle endlich.
#'   Grenze der Einheit: eine Reihe mit Varianz unter 1e-16 (Streuung unter
#'   1e-8, z. B. Renditen mal 1e-8) gilt als konstant; die geschaetzten
#'   DCC-Parameter haengen etwa ab der 5. bis 6. Stelle von der Einheit ab
#'   (gemessen mit Faktor 0,01 und 100: a absolut bis 3e-7, b bis 3e-5; Ursache
#'   ist die GARCH-Stufe).
#' @return Liste mit \code{a}, \code{b} (DCC-Parameter), \code{loglik}
#'   (Korrelationsteil der Quasi-Log-Likelihood), seit 1.7.0
#'   \code{loglik_const} (derselbe Teil bei konstanter Korrelation, a = b = 0),
#'   \code{lr_stat} (\eqn{2 (loglik - loglik_const)}, mindestens 0) und
#'   \code{p_value} (Naeherung \eqn{e^{-lr\_stat/2}}; klein: die Korrelation
#'   schwankt), \code{correlation} (Matrix
#'   Zeit x Paare der bedingten Korrelationen \eqn{R_t}; Spaltennamen wie
#'   \code{pairs}), \code{pairs} (Paarnamen \code{"A ~ B"}), \code{garch}
#'   (data.frame je Reihe: \code{series}, \code{alpha}, \code{beta},
#'   \code{method} = Schaetzweg der GARCH-Stufe: \code{"ml"}, \code{"momente"}
#'   oder \code{"konstant"}), \code{z} (Matrix der
#'   standardisierten Residuen) und \code{Qbar}.
#' @seealso [dependence_analysis()] (ruft \code{dependence_dcc()} fuer alle Anlagen
#'   auf), [copula_fit()], [tail_dependence()].
#' @examples
#' set.seed(1); n <- 500
#' R <- cbind(a = rnorm(n, 0, 0.01), b = rnorm(n, 0, 0.01))
#' R[, "b"] <- 0.5 * R[, "a"] + sqrt(0.75) * R[, "b"]
#' fit <- dependence_dcc(R)
#' c(a = fit$a, b = fit$b)
#' tail(fit$correlation, 3)
#' @references Engle, R. (2002), Journal of Business & Economic Statistics
#'   20(3), 339-350.
#' @export
dependence_dcc <- function(R) {
  # seit 1.6.4: nur Zahlen (Matrix oder Tabelle mit Zahlenspalten), endlich (Doku: keine fehlenden Werte)
  if (is.data.frame(R)) for (k in names(R)) .e4_numcol(R, k, "dependence_dcc")
  else if (!(is.numeric(R) && is.matrix(R))) chk_stop("e4.matrix", "dependence_dcc")
  R <- as.matrix(R)
  if (!all(is.finite(R))) chk_stop("e3.werte", "dependence_dcc", "R")
  if (ncol(R) < 2 || nrow(R) < 100) stop(chk_msg("c.m_dependence_dcc"))
  nm <- colnames(R) %||% paste0("V", seq_len(ncol(R)))
  g <- lapply(seq_len(ncol(R)), function(j) .fit_garch11(R[, j], quiet = TRUE))
  Z <- vapply(g, `[[`, numeric(nrow(R)), "z")
  if (!is.matrix(Z)) Z <- matrix(Z, ncol = ncol(R))
  # seit 1.7.0 ab den Residuen im Kern (core/slc_abh_dep.cpp, sl_dep_dcc): Streuung 0, Qbar = cor(Z), kleinster
  # Eigenwert ((nahezu) perfekt korrelierte Reihen: Qbar und R_t singulaer), Stufe 2 mit s = 0.999 plogis(th1),
  # a = s plogis(th2), b = s - a, Start (qlogis(0.98/0.999), qlogis(0.03/0.98)), BFGS mit analytischem Gradienten (bis
  # 1.1.0 Nelder-Mead), Filter; deterministisch
  # seit 1.7.0 mit Startraster und Vergleich mit konstanter Korrelation (Regeln 1 und 2 von sl_dep_dcc)
  storage.mode(Z) <- "double"
  dz <- .Call(C_sl_dep_dcc, Z, 3L)
  if (dz$code == 1L) stop(chk_msg("c.m_dependence_dcc_2", paste0("'", nm[which(dz$flat)], "'", collapse = ", ")))
  Qb <- dz$Qbar; ij <- dz$ij
  if (dz$code == 2L) stop(chk_msg("c.m_dependence_dcc_4", nm[ij[1]], nm[ij[2]], sprintf("%.6f", Qb[ij[1], ij[2]])))
  if (dz$code == 3L) stop(chk_msg("c.m_dependence_dcc_3"))
  p <- c(dz$a, dz$b)
  pn <- utils::combn(nm, 2, paste, collapse = " ~ ")
  C <- dz$R; colnames(C) <- pn
  list(a = p[1], b = p[2], loglik = -dz$nll, loglik_const = dz$test[1L], lr_stat = dz$test[2L], p_value = dz$test[3L],
       correlation = C, pairs = pn,
       garch = data.frame(series = nm, alpha = vapply(g, `[[`, 0, "alpha"), beta = vapply(g, `[[`, 0, "beta"),
                          method = vapply(g, `[[`, "", "method")), z = Z, Qbar = Qb)
}

# ─────────────────────────────────────────────────────────────────────────────
# Bedingte Analyse
# ─────────────────────────────────────────────────────────────────────────────

#' Regime aus einer Zustandsvariable
#' @keywords internal
#' @noRd
.dep_regimes <- function(cv, breaks = NULL, n_regimes = 3L) {
  if (is.null(breaks)) {
    # Jede innere Grenze q trennt wie der naechste Datenwert >= q oberhalb des
    # Minimums; Grenzen mit gleicher Trennung entfallen, und eine Grenze auf dem
    # Minimum (diskrete Zustaende wie 1/2) wird auf diesen Datenwert gelegt.
    # So bleibt kein Regime leer; bei stetigen Daten aendert sich nichts.
    # Seit 1.7.0 im Kern (core/slc_abh_dep.cpp, sl_dep_regime_breaks).
    breaks <- c(-Inf, .Call(C_sl_dep_regime_breaks, as.double(cv), as.integer(n_regimes)), Inf)
  }
  # seit 1.6.5: alle Grenzen mit so vielen gueltigen Stellen (3 bis 15), dass sie verschieden lauten (bis
  # 1.6.4 immer 3: gleiche Namen fuer verschiedene Regime, R legte sie zusammen)
  sf <- function(b, dg) if (dg <= 7L) format(signif(b, dg)) else format(signif(b, dg), digits = dg)
  fb <- breaks[is.finite(breaks)]; dg <- 3L
  while (dg < 15L && anyDuplicated(vapply(fb, function(b) sf(b, dg), ""))) dg <- dg + 1L
  lab <- vapply(seq_len(length(breaks) - 1L), function(i) {
    a <- breaks[i]; b <- breaks[i + 1L]
    if (!is.finite(a)) sprintf("< %s", sf(b, dg)) else if (!is.finite(b)) sprintf(">= %s", sf(a, dg))
    else sprintf("%s bis %s", sf(a, dg), sf(b, dg))
  }, "")
  # Einteilung wie cut(cv, breaks, labels = lab, right = FALSE) im Kern (seit 1.7.0, abh_cut_code: sortierte Grenzen,
  # .bincode; Code 0 = NA)
  if (anyDuplicated(breaks)) stop("'breaks' are not unique")
  code <- .Call(C_abh_cut_code, as.double(c(cv, breaks)), length(cv), length(breaks), 0, 0, length(cv))
  list(regime = factor(code, seq_along(lab), lab), breaks = breaks)
}

# breaks: NULL oder nach Spalten aus conditions benannte Liste streng steigender Zahlengrenzen ohne NA (Laenge >= 2;
# seit 1.6.4)
.e4_breaks <- function(breaks, conditions, fn) {
  if (is.null(breaks)) return(invisible(breaks))
  if (!is.list(breaks) || is.data.frame(breaks) || (length(breaks) && (is.null(names(breaks)) || any(!nzchar(names(breaks))) ||
                                                                       anyDuplicated(names(breaks)))))
    chk_stop("e4.breaks", fn)
  for (k in names(breaks)) {
    if (!k %in% conditions) chk_stop("e4.breaks_name", fn, k)
    b <- breaks[[k]]
    # seit 1.6.5: !isTRUE(all(diff > 0)), damit doppelte unendliche Grenzen (diff NaN) die Meldung geben
    if (is.factor(b) || !is.numeric(b) || !is.null(dim(b)) || length(b) < 2L || anyNA(b) || !isTRUE(all(diff(b) > 0))) chk_stop("e4.breaks", fn)
  }
  invisible(breaks)
}

# Auswahl als Name aus nm oder ganze Zahl 1 bis length(nm) (seit 1.6.4: bis 1.6.3 0 und negative Nummern still
# anders ausgewertet)
.e4_pick <- function(v, nm, fn, arg) {
  if (is.character(v) && length(v) == 1L && !is.na(v)) {
    if (!v %in% nm) chk_stop("auswahl", fn, arg, paste0("\"", nm, "\"", collapse = ", "))
  } else chk_int1(v, fn, arg, lo = 1, hi = length(nm))
  invisible(v)
}

#' Abhaengigkeitsanalyse mit Tail-Risiko und Drittvariablen
#'
#' Untersucht die Abhaengigkeit zwischen Anlagen (Kursreihen) ueber die reine
#' Korrelation hinaus: Rangkorrelationen, empirische Tail-Abhaengigkeit,
#' Exceedance-Korrelationen, die am besten passende Copula je Paar,
#' rollierende Korrelation und DCC. Mit \code{conditions} wird zusaetzlich
#' gefragt, wie sich die Abhaengigkeit mit dem Zustand von Drittvariablen
#' aendert - etwa die Aktien-Anleihen-Korrelation bei hoher gegenueber
#' niedriger Inflation oder bei steigenden gegenueber fallenden Zinsen.
#' Unterschiede zwischen Regimen werden mit einem stationaeren
#' Block-Bootstrap abgesichert (Standardtests unterschaetzen bei
#' autokorrelierten Reihen die Unsicherheit).
#'
#' Renditen: Die Zeilen werden nach \code{date} sortiert (mit Hinweis, falls
#' noetig; fehlende oder doppelte Daten sind ein Fehler, ebenso Kurse <= 0
#' oder nicht endliche Kurse). Die Kurse werden je Anlage mit dem letzten Wert fortgeschrieben
#' (fuehrende Luecken bleiben leer), auf die letzte vorhandene Zeile jeder
#' Periode reduziert (\code{"week"}: ISO-Woche, \code{"month"}:
#' Kalendermonat, \code{"day"}: jede Zeile) und in Log-Renditen
#' \eqn{\log(P_t / P_{t-1})} (Anteile, keine Prozent) umgerechnet. Zeilen mit
#' fehlenden Renditen entfallen; bei \code{"day"} auch Zeilen, in denen alle
#' Anlagen die Rendite 0 haben (z. B. Feiertage). Zustandsvariablen werden
#' ebenfalls fortgeschrieben und gehen mit ihrem Wert am Ende der Vorperiode
#' ein.
#'
#' @param data data.frame mit Spalte \code{date} (Klasse Date oder in Date
#'   umwandelbar), Kursspalten (Kursniveaus, keine Renditen) und
#'   Zustandsspalten (z. B. mit [series_align()] und [series_align_macro()]
#'   vorbereitet).
#' @param assets Zeichenvektor der Kursspalten (mindestens zwei).
#'   Seit 1.6.4 ohne doppelte Namen und ohne 'date'.
#' @param conditions Zeichenvektor der Zustandsspalten (Drittvariablen, in
#'   ihrer eigenen Einheit); gehen um eine Periode verzoegert ein.
#'   \code{NULL} (Standard) = keine bedingte Analyse.
#'   Seit 1.6.4 ohne doppelte Namen und keine Spalte aus assets.
#' @param frequency Renditefrequenz: \code{"week"} (Standard; ISO-Woche,
#'   vermeidet Effekte unterschiedlicher Handelszeiten), \code{"day"} oder
#'   \code{"month"}.
#'   Seit 1.6.6: bei \code{"day"} nur gemeinsame Handelstage aller Anlagen (Attribut \code{filled} aus \code{series_align}, ohne \code{filled} die Regel der Indikatoren; fehlende Kurse zaehlen nicht); die Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie \code{calendar = "intersect"}). Bis 1.6.5 jede Zeile mit Nullrenditen an den Feiertagen einzelner Anlagen.
#' @param quantiles Numerischer Vektor von Tail-Wahrscheinlichkeiten als
#'   Anteil (Standard \code{c(0.05, 0.10)}) fuer die Tail-Kennzahlen ueber
#'   die ganze Stichprobe (siehe [tail_dependence()]).
#'   Seit 1.6.4 echt zwischen 0 und 1, ohne doppelte Werte.
#' @param breaks Optional benannte Liste von Grenzen je Zustandsvariable in
#'   deren Einheit, z. B. \code{list(inflation = c(-Inf, 2, 4, Inf))};
#'   Intervalle links geschlossen, rechts offen. \code{NULL} (Standard) bzw.
#'   fehlender Eintrag = \code{n_regimes} gleich besetzte Quantilsgruppen.
#'   Seit 1.6.4 nur Namen aus conditions, Grenzen streng steigend ohne NA.
#' @param n_regimes Anzahl Regime ohne \code{breaks} (ganze Zahl, Standard 3:
#'   niedrig, mittel, hoch). Fallen Quantilsgrenzen zusammen oder bliebe eine
#'   Quantilsgruppe leer (diskrete Zustaende wie 1/2 aus [regime_states()]),
#'   entstehen weniger Regime. Leere Regime aus vorgegebenen \code{breaks}
#'   erscheinen mit \code{n = 0} und \code{NA}-Kennzahlen.
#' @param window Fenster der rollierenden Pearson-Korrelation in Perioden der
#'   gewaehlten Frequenz. \code{NULL} (Standard) = Anzahl Perioden je Jahr
#'   (aus den Daten ermittelt, mindestens 10).
#'   Seit 1.6.4 eine ganze Zahl >= 1.
#' @param dcc Logisch: DCC(1,1) mit [dependence_dcc()] schaetzen (nur bei
#'   mindestens 100 Perioden; Fehler werden als Meldung ausgegeben).
#' @param copulas Logisch: Copula-Fits mit [copula_fit()] je Paar (und je
#'   Regime ab 40 Perioden). Die Anpassungen bestimmen die
#'   Laufzeit: sie wachsen mit Paaren mal Regimen (20 Anlagen = 190 Paare; in
#'   einer Messung mit 1043 Wochen rund 93 %
#'   der Rechenzeit); \code{copulas =
#'   FALSE} spart sie.
#' @param B Anzahl Bootstrap-Wiederholungen fuer die Regime-Vergleiche
#'   (ganze Zahl, Standard 499; 0 = aus).
#'   Seit 1.6.4 hoechstens 10^8.
#' @param block Mittlere Blocklaenge des stationaeren Bootstraps in Perioden.
#'   \code{NULL} (Standard) = Politis-White-Schaetzung auf dem Produkt der
#'   standardisierten Renditen (Maximum ueber die Paare, begrenzt auf 2 bis
#'   n / 10).
#'   Seit 1.6.4 eine Zahl >= 1.
#' @param tail_q Tail-Wahrscheinlichkeit als Anteil (Standard 0.10) fuer die
#'   Tail-Kennzahlen je Regime.
#' @param seed Startwert fuer den Bootstrap. Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @return Objekt der Klasse \code{SimLevDependence}, eine Liste mit
#'   \describe{
#'   \item{returns}{data.frame mit \code{date} (Periodenende), den
#'   Log-Renditen der Anlagen (Anteile je Periode) und den verzoegerten
#'   Zustandsvariablen.}
#'   \item{correlation}{Liste der Matrizen \code{pearson},
#'   \code{spearman}, \code{kendall}.}
#'   \item{pairs}{data.frame je Paar: \code{pair}, \code{pearson},
#'   \code{spearman}, \code{kendall}, je Wert von \code{quantiles}
#'   \code{lambda_lower_}q und \code{lambda_upper_}q (z. B.
#'   \code{lambda_lower_0.05}); mit
#'   \code{copulas = TRUE} zusaetzlich \code{copula} (gewaehlte Copula nach dem
#'   Standard von \code{\link[=copula_fit]{copula_fit()}}, seit 1.7.1 sechs Familien und
#'   \code{"independence"}, wenn keine Familie ein BIC unter 0 hat, sonst die
#'   Familie mit dem kleinsten AIC; bis 1.7.0 die beste von 15 Familien nach dem AIC),
#'   \code{copula_lambda_lower}, \code{copula_lambda_upper} (bei Unabhaengigkeit 0),
#'   \code{t_rho}, \code{t_nu} (Parameter der t-Copula).}
#'   \item{tail}{Ergebnis von \code{\link[=tail_dependence]{tail_dependence()}} je Paar (Spalte
#'   \code{pair}) und Quantil.}
#'   \item{copulas}{Benannte Liste der \code{\link[=copula_fit]{copula_fit()}}-Tabellen je Paar oder
#'   \code{NULL}.}
#'   \item{rolling}{data.frame mit \code{date} und der rollierenden
#'   Korrelation je Paar (\code{NULL}, wenn die Historie nicht laenger als
#'   \code{window} ist).}
#'   \item{dcc}{Ergebnis von \code{\link[=dependence_dcc]{dependence_dcc()}} oder \code{NULL}.}
#'   \item{conditional}{Liste je Zustandsvariable: data.frame je Paar und
#'   Regime mit \code{n}, \code{vol_1}, \code{vol_2} (annualisierte
#'   Volatilitaet der Log-Renditen als Anteil), \code{pearson},
#'   \code{spearman}, \code{kendall}, \code{lambda_lower},
#'   \code{lambda_upper}, \code{exceed_lower} (bei \code{tail_q}),
#'   \code{t_rho}, \code{t_nu}, \code{copula},
#'   \code{copula_lambda_lower} und mit Bootstrap \code{pearson_lo},
#'   \code{pearson_hi} (90-%-Intervall).
#'   \code{copula} ist je Regime mit mindestens 40 Zeilen die Familie mit dem kleinsten AIC unter
#'   t, gaussian, clayton und gumbel (bei negativem Kendall-tau des Regimes t, gaussian, clayton_90 und
#'   clayton_270), ohne Unabhaengigkeits-Copula (sonst NA). Der Bootstrap nutzt fuer jede Zustandsvariable
#'   denselben Zufallsstrom (gemeinsame Zufallszahlen aus einem Startwert).}
#'   \item{regimes}{Liste je Zustandsvariable: \code{regime}, \code{n},
#'   \code{mean_state} (mittlerer Zustand im Regime).}
#'   \item{differences}{data.frame (oder \code{NULL}): oberstes minus
#'   unterstes Regime je Paar und Zustandsvariable, \code{diff_pearson},
#'   \code{diff_spearman} mit 95-%-Bootstrap-Intervall
#'   (\code{lo_}, \code{hi_}; Perzentil-Intervall, eine Naeherung, die
#'   die wahre Differenz etwas haeufiger als in 5 % der Faelle verfehlt),
#'   zweiseitigem p-Wert (\code{p_}) und seit 1.7.0 \code{n_boot} (Zahl der
#'   gueltigen Wiederholungen: in einer Ziehung kann ein Regime weniger als
#'   10 Perioden haben, dann zaehlt sie nicht). Seit 1.7.0 ist
#'   \eqn{p = \min(1, 2 (m + 1) / (n_{boot} + 1))} mit m der kleineren der
#'   Zahlen der Wiederholungen mit Differenz \eqn{\le 0} bzw. \eqn{\ge 0}
#'   (nie 0; kleinster Wert \eqn{2 / (n_{boot} + 1)}); bis 1.6.6 ohne den
#'   Zuschlag 1. Sind weniger als die Haelfte der B Wiederholungen gueltig
#'   oder fehlt der Schaetzwert, sind Intervall und p-Wert \code{NA}
#'   (ersteres mit Warnung).}
#'   }
#'   sowie \code{assets}, \code{conditions}, \code{frequency}, \code{ppy}
#'   (Perioden je Jahr, aus den Daten), \code{window}, \code{block},
#'   \code{B}, \code{tail_q}. Methoden \code{print} und \code{plot}.
#' @references Politis, D. N. & White, H. (2004), Econometric Reviews 23(1), 53-70, mit der Korrektur von Patton,
#'   A., Politis, D. N. & White, H. (2009), Econometric Reviews 28(4), 372-375 (Blocklaenge); Engle, R. (2002),
#'   Journal of Business & Economic Statistics 20(3), 339-350 (DCC); Longin, F. & Solnik, B. (2001), Journal of
#'   Finance 56(2), 649-676 (Exceedance-Korrelationen). Die Copula-Familien wie bei \code{copula_fit} und
#'   \code{copula_vine_fit}, Quellen dort.
#' @seealso [series_align()], [series_align_macro()] zur Vorbereitung;
#'   [tail_regression()], [tail_covar()], [regime_subset()].
#' @examples
#' \donttest{
#' set.seed(1); n <- 3000
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n))
#' infl <- 2 + cumsum(rnorm(n, 0, 0.05))
#' e1 <- rnorm(n); e2 <- rnorm(n)
#' rho <- ifelse(infl > 2, 0.5, -0.3)                       # Korrelation haengt am Zustand
#' d$stocks <- 100 * exp(cumsum(0.01 * e1))
#' d$bonds <- 100 * exp(cumsum(0.005 * (rho * e1 + sqrt(1 - rho^2) * e2)))
#' d$inflation <- infl
#' da <- dependence_analysis(d, c("stocks", "bonds"), conditions = "inflation", B = 99, seed = 1)
#' da
#' }
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Reihe ohne Schwankung (Standardabweichung der Renditen hoechstens 1e-10 je Periode, z. B. konstanter Kurs
#'   oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab. Fenster der rollierenden Korrelation, in denen
#'   eine der beiden Reihen ohne Schwankung ist, ergeben NA mit einem Hinweis (bis 1.6.6 0).
#' @export
dependence_analysis <- function(data, assets, conditions = NULL, frequency = c("week", "day", "month"),
                                quantiles = c(0.05, 0.10), breaks = NULL, n_regimes = 3L, window = NULL,
                                dcc = TRUE, copulas = TRUE, B = 499L, block = NULL, tail_q = 0.10, seed = NULL) {
  frequency <- .sl_arg(frequency, "dependence_analysis")
  fn <- "dependence_analysis"                                     # seit 1.6.4 vor der Rechnung
  .e4_names(assets, fn, "assets")
  if (length(assets) < 2) stop(chk_msg("m.dependence_analysis"))
  .e4_names(conditions, fn, "conditions", null_ok = TRUE)
  .e4_disjoint(assets, conditions, fn, "assets", "conditions")
  .e4_data(data, c(assets, conditions), fn)
  .e4_probs(quantiles, fn, "quantiles")
  .e4_breaks(breaks, conditions, fn)
  .e4_count(n_regimes, fn, "n_regimes")
  .e4_count(window, fn, "window", null_ok = TRUE)
  chk_bool1(dcc, fn, "dcc"); chk_bool1(copulas, fn, "copulas")
  .e4_count(B, fn, "B", lo = 0)
  if (!is.null(block)) chk_num1(block, fn, "block", lo = 1)
  chk_num1(tail_q, fn, "tail_q", lo = 0, hi = 1, lo_open = TRUE, hi_open = TRUE)
  if (nrow(data) < 2L) stop(chk_msg("m.dependence_analysis_2"))   # seit 1.6.4 wie Python/Julia (0 oder 1 Zeile)
  rd <- .dep_returns(data, assets, conditions, frequency)
  X <- as.matrix(rd[, assets, drop = FALSE]); n <- nrow(X)
  if (n < 30) stop(chk_msg("m.dependence_analysis_3", n))
  .flach_stop(fn, X, assets)                     # seit 1.7.0: Reihe ohne Schwankung -> Abbruch mit Spaltennamen
  # seit 1.7.0 im Kern (core/slc_abh_dep.cpp, sl_dep_basis): ppy (sl_kal_ppy, (n - 1) / Spanne in Jahren), Fenster
  # max(10, round(ppy)), Korrelationsmatrizen und Tail-Kennzahlen je Paar und Quantil
  bs <- .Call(C_sl_dep_basis, X, as.double(rd$date), if (is.null(window)) NA_real_ else as.double(window),
              as.double(quantiles), 1L)
  ppy <- bs$ppy
  window <- window %||% bs$window
  sdw <- function(k, cl) if (bs$sd0[k]) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), cl)
  sdw(1L, quote(stats::cor(X))); sdw(2L, quote(stats::cor(X, method = "spearman"))); sdw(3L, quote(stats::cor(x, method = "kendall")))
  dn <- list(assets, assets)
  cors <- list(pearson = matrix(bs$C[, , 1L], ncol(X), dimnames = dn), spearman = matrix(bs$C[, , 2L], ncol(X), dimnames = dn),
               kendall = matrix(bs$C[, , 3L], ncol(X), dimnames = dn))
  pidx <- t(utils::combn(length(assets), 2)); pn <- apply(pidx, 1, function(p) paste(assets[p], collapse = " ~ "))
  tails <- lapply(seq_len(nrow(pidx)), function(i) cbind(pair = pn[i], .tail_frame(bs$tail[i, , , drop = TRUE], quantiles)))
  cops <- if (copulas) lapply(seq_len(nrow(pidx)), function(i) copula_fit(X[, pidx[i, 1]], X[, pidx[i, 2]])) else NULL
  if (!is.null(cops)) names(cops) <- pn
  ptab <- data.frame(pair = pn, pearson = bs$ptab[, 1L], spearman = bs$ptab[, 2L], kendall = bs$ptab[, 3L],
                     stringsAsFactors = FALSE)
  for (k in seq_along(quantiles)) {
    ptab[[sprintf("lambda_lower_%g", quantiles[[k]])]] <- bs$ptab[, 2L + 2L * k]
    ptab[[sprintf("lambda_upper_%g", quantiles[[k]])]] <- bs$ptab[, 3L + 2L * k]
  }
  if (!is.null(cops)) {
    ptab$copula <- vapply(cops, function(c) c$family[1], "")
    ptab$copula_lambda_lower <- vapply(cops, function(c) c$lambda_lower[1], 0)
    ptab$copula_lambda_upper <- vapply(cops, function(c) c$lambda_upper[1], 0)
    tf <- lapply(cops, function(c) c[c$family == "t", ])
    ptab$t_rho <- vapply(tf, `[[`, 0, "par1"); ptab$t_nu <- vapply(tf, `[[`, 0, "par2")
  }
  # rollierende Korrelation
  roll <- NULL
  if (n > window) {
    # seit 1.7.0 im Kern (abh_dep_rollcor: cv / sqrt(pmax(vx vy, 1e-300)) je Paar aus der rollierenden Kovarianz);
    # Fenster ohne Schwankung (eine Reihe mit Standardabweichung <= 1e-10) NA mit Hinweis (regel 1, bis 1.6.6 0)
    roll <- data.frame(date = rd$date)
    rc <- .Call(C_abh_dep_rollcor, as.numeric(X), n, ncol(X), as.integer(window), 1, n * nrow(pidx) + 1)
    for (i in seq_len(nrow(pidx))) roll[[pn[i]]] <- rc[(i - 1L) * n + seq_len(n)]
    nfl <- rc[[n * nrow(pidx) + 1L]]
    if (nfl > 0) message(chk_msg("k.flach_fenster", fn, as.integer(nfl), as.integer(nrow(pidx) * (n - window + 1L)),
                                 chk_msg("k.name_rollkor")))
  }
  dc <- if (dcc && n >= 100) tryCatch(dependence_dcc(X), error = function(e) { message("DCC nicht gesch\u00e4tzt: ", conditionMessage(e)); NULL }) else NULL
  # bedingte Analyse
  cond <- diffs <- regimes <- NULL
  if (length(conditions)) {
    if (is.null(block)) {
      # seit 1.6.5: Anlage ohne Schwankung -> klare Meldung (bis 1.6.4 je Sprache anders); seit 1.7.0 Pruefung und
      # Blocklaenge (Politis-White auf scale(x) * scale(y), Maximum ueber die Paare) im Kern (abh_dep_block)
      bk <- .Call(C_abh_dep_block, as.numeric(X), n, ncol(X), 0, ncol(X) + 1)
      flat <- assets[bk[seq_along(assets)] != 0]
      if (length(flat)) chk_stop("c.dep_konstant", fn, paste0("'", flat, "'", collapse = ", "))
      block <- bk[[length(assets) + 1L]]
    }
    cond <- list(); diffs <- list(); regimes <- list(); td_fun <- .tail_dep_fun(tail_q)
    for (cn in conditions) {
      cv <- rd[[cn]]; keep <- which(is.finite(cv))
      if (length(keep) < 30) { warning(chk_msg("c.m_dependence_analysis", cn)); next }
      rg <- .dep_regimes(cv[keep], breaks[[cn]], n_regimes)
      lv <- levels(rg$regime); Xk <- X[keep, , drop = FALSE]; rk <- rg$regime
      cd <- as.integer(rk); cd[is.na(cd)] <- 0L; nl <- length(lv)
      pi1 <- as.integer(pidx[, 1]); pi2 <- as.integer(pidx[, 2])
      # seit 1.7.0 Kennzahlen je Paar und Regime im Kern (core/slc_abh_dep.cpp, sl_dep_cond_stats); die Copulas bleiben hier
      cs <- .Call(C_sl_dep_cond_stats, Xk, as.double(cv[keep]), cd, nl, pi1, pi2, as.double(ppy), as.double(tail_q), 1L)
      tb <- cs$tab
      # tail_q als 1 x 1-Matrix: Meldung von tail_dependence wie bisher beim ersten Regime mit mindestens 20 Zeilen
      if (!is.null(dim(tail_q)) && any(tb[, 1L] >= 20)) td_fun(0, 0)
      # Zeilen je Regime und Vorzeichen (tau unter 0) fuer die Familienwahl im Kern (seit 1.7.0, abh_class_rows, abh_threshold)
      n_rg <- as.integer(.Call(C_abh_class_rows, as.double(cd), nl, nl))
      regimes[[cn]] <- data.frame(regime = lv, n = n_rg, mean_state = stats::setNames(cs$mean_state, lv))
      neg <- .Call(C_abh_threshold, as.double(tb[, 10L]), 0, 1, nrow(tb))
      rows <- list()
      for (i in seq_len(nrow(pidx))) for (jl in seq_len(nl)) {
        r <- (i - 1L) * nl + jl; l <- lv[jl]; ns <- tb[r, 1L]
        fams <- if (isTRUE(neg[r] == 1)) c("t", "gaussian", "clayton_90", "clayton_270")
                else c("t", "gaussian", "clayton", "gumbel")
        tc <- if (copulas && ns >= 40) {
          s <- which(rk == l)
          tryCatch(copula_fit(Xk[s, pidx[i, 1]], Xk[s, pidx[i, 2]], fams), error = function(e) NULL)
        } else NULL
        tt <- if (!is.null(tc)) tc[tc$family == "t", ] else NULL
        # Warnungen von cor (Streuung 0) an der Stelle der bisherigen Aufrufe
        if (bitwAnd(cs$warn[r], 1L)) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), quote(stats::cor(x, y)))
        if (bitwAnd(cs$warn[r], 2L)) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"),
                                                quote(stats::cor(x, y, method = "spearman")))
        rows[[length(rows) + 1L]] <- data.frame(
          pair = pn[i], regime = l, n = as.integer(ns),
          vol_1 = tb[r, 2L], vol_2 = tb[r, 3L], pearson = tb[r, 4L], spearman = tb[r, 5L], kendall = tb[r, 6L],
          lambda_lower = tb[r, 7L], lambda_upper = tb[r, 8L], exceed_lower = tb[r, 9L],
          t_rho = if (!is.null(tt) && nrow(tt)) tt$par1 else NA_real_, t_nu = if (!is.null(tt) && nrow(tt)) tt$par2 else NA_real_,
          copula = if (!is.null(tc)) tc$family[1] else NA_character_,
          copula_lambda_lower = if (!is.null(tc)) tc$lambda_lower[1] else NA_real_,
          stringsAsFactors = FALSE)
      }
      ct <- do.call(rbind, rows)
      if (B > 0 && nl >= 2) {
        # seed = NULL -> einmal k aus G (beim ersten Bootstrap), dann je Zustand wie seed = k
        if (is.null(seed)) seed <- .sl_next_seed()
        S <- .sl_main_stream(seed, "dependence_analysis")
        # seit 1.7.0 die Schleife ueber die Wiederholungen im Kern (core/slc_abh_dep.cpp, sl_dep_boot: je Wiederholung eine
        # Ziehung wie .sl_boot_idx_stationary, Korrelationen je Regime, danach Intervalle und p-Werte); seit 1.7.0
        # p = min(1, 2 (Anzahl + 1) / (gueltige + 1)) und NA bei weniger als B / 2 gueltigen Wiederholungen (Regeln 1, 2)
        bo <- .sl_draw(C_sl_dep_boot, S, Xk, cd, nl, pi1, pi2, as.double(B), as.double(block), tb, 3L)
        nb <- bo$nfin[, 1L]                                       # gueltige Wiederholungen (Pearson)
        ct$pearson_lo <- ct$pearson_hi <- NA_real_
        for (r in seq_len(nrow(ct))) { i <- match(ct$pair[r], pn); j <- match(ct$regime[r], lv)
          ct$pearson_lo[r] <- bo$ci[i, j, 1L]; ct$pearson_hi[r] <- bo$ci[i, j, 2L] }
        dl <- lapply(seq_along(pn), function(i)
          data.frame(pair = pn[i], condition = cn, from = lv[1], to = lv[nl],
                     diff_pearson = bo$dif[i, 7L], lo_pearson = bo$dif[i, 1L], hi_pearson = bo$dif[i, 2L], p_pearson = bo$dif[i, 3L],
                     diff_spearman = bo$dif[i, 8L], lo_spearman = bo$dif[i, 4L], hi_spearman = bo$dif[i, 5L], p_spearman = bo$dif[i, 6L],
                     n_boot = as.integer(nb[i]), stringsAsFactors = FALSE))
        for (i in seq_along(pn)) if (nb[i] < B / 2)
          warning(chk_msg("c.dep_boot_wenige", fn, cn, pn[i], as.integer(nb[i]), as.integer(B)), call. = FALSE)
        diffs[[cn]] <- do.call(rbind, dl)
      }
      cond[[cn]] <- ct
    }
  }
  structure(list(returns = rd, assets = assets, conditions = conditions, frequency = frequency, ppy = ppy,
                 correlation = cors, pairs = ptab, tail = do.call(rbind, tails), copulas = cops,
                 rolling = roll, window = window, dcc = dc, conditional = cond, regimes = regimes,
                 differences = if (length(diffs)) do.call(rbind, diffs) else NULL, block = block, B = B, tail_q = tail_q),
            class = "SimLevDependence")
}

#' @export
print.SimLevDependence <- function(x, ...) {
  rd <- x$returns
  cat(sprintf("SimLev Abh\u00e4ngigkeitsanalyse: %d Perioden (%s), %s bis %s\n\n", nrow(rd), x$frequency,
              format(rd$date[1]), format(rd$date[nrow(rd)])))
  cat("Korrelation (Pearson unten links, Kendall oben rechts)\n")
  M <- x$correlation$pearson; M[upper.tri(M)] <- x$correlation$kendall[upper.tri(M)]
  print(round(M, 3))
  p <- x$pairs
  cat("\nTail-Abh\u00e4ngigkeit je Paar\n")
  qs <- grep("^lambda_lower_", names(p), value = TRUE)
  y <- data.frame(Paar = p$pair, Kendall = sprintf("%.3f", p$kendall), check.names = FALSE)
  for (k in qs) { q <- sub("lambda_lower_", "", k)
    y[[sprintf("lamL %s", q)]] <- sprintf("%.2f", p[[k]]); y[[sprintf("lamU %s", q)]] <- sprintf("%.2f", p[[sub("lower", "upper", k)]]) }
  if (!is.null(p$copula)) {
    y$Copula <- p$copula; y$`Cop. lamL` <- sprintf("%.2f", p$copula_lambda_lower); y$`Cop. lamU` <- sprintf("%.2f", p$copula_lambda_upper)
    y$`t: rho/nu` <- sprintf("%.2f / %.1f", p$t_rho, p$t_nu)
  }
  print(y, row.names = FALSE)
  cat("  (Unabh\u00e4ngigkeit: lam(q) ~ q; Gau\u00df-Abh\u00e4ngigkeit: lam -> 0 f\u00fcr kleine q)\n")
  if (!is.null(x$dcc)) cat(sprintf("\nDCC(1,1): a = %.4f, b = %.4f (Persistenz %.4f); Korrelation zuletzt: %s\n",
                                   x$dcc$a, x$dcc$b, x$dcc$a + x$dcc$b,
                                   paste(sprintf("%s %.2f", x$dcc$pairs, x$dcc$correlation[nrow(x$dcc$correlation), ]), collapse = ", ")))
  if (!is.null(x$dcc$p_value))                                    # seit 1.7.0
    cat(sprintf("  gegen konstante Korrelation: LR = %.2f, p = %.4f (N\u00e4herung)\n", x$dcc$lr_stat, x$dcc$p_value))
  for (cn in names(x$conditional)) {
    ct <- x$conditional[[cn]]
    cat(sprintf("\nBedingt auf '%s' (Zustand am Ende der Vorperiode)\n", cn))
    z <- data.frame(Paar = ct$pair, Regime = ct$regime, n = ct$n,
                    Pearson = sprintf("%.2f", ct$pearson),
                    `90%-KI` = if (!is.null(ct$pearson_lo)) sprintf("[%.2f, %.2f]", ct$pearson_lo, ct$pearson_hi) else "",
                    Kendall = sprintf("%.2f", ct$kendall), `lamL` = sprintf("%.2f", ct$lambda_lower),
                    `t-rho` = sprintf("%.2f", ct$t_rho), Copula = ct$copula, check.names = FALSE)
    names(z)[names(z) == "lamL"] <- sprintf("lamL %g", x$tail_q)
    print(z, row.names = FALSE)
    if (!is.null(x$differences)) {
      dd <- x$differences[x$differences$condition == cn, ]
      for (r in seq_len(nrow(dd))) cat(sprintf("  %s: Pearson %s -> %s: %+.2f [%+.2f, %+.2f], p = %.3f; Spearman %+.2f, p = %.3f\n",
                                              dd$pair[r], dd$from[r], dd$to[r], dd$diff_pearson[r], dd$lo_pearson[r], dd$hi_pearson[r],
                                              dd$p_pearson[r], dd$diff_spearman[r], dd$p_spearman[r]))
    }
  }
  if (!is.null(x$differences)) cat(sprintf("  (station\u00e4rer Block-Bootstrap, B = %d, mittlere Blockl\u00e4nge %.1f Perioden)\n", x$B, x$block))
  invisible(x)
}

#' @rdname dependence_analysis
#' @param x Objekt der Klasse \code{SimLevDependence}.
#' @param type Grafik: \code{"overview"} (Standard; die vier folgenden in
#'   einem 2 x 2-Raster), \code{"rolling"} (rollierende und DCC-Korrelation),
#'   \code{"tail"} (\eqn{\hat\lambda(q)} ueber q mit Copula-Werten),
#'   \code{"conditional"} (Pearson-Korrelation je Regime mit Intervall und
#'   unterem Tail-Koeffizienten) oder \code{"scatter"}
#'   (Pseudo-Beobachtungen, Tail-Bereiche bei \code{tail_q} markiert).
#' @param pair Paar als Nummer (Zeile in \code{x$pairs}, Standard 1) oder
#'   Name wie \code{"stocks ~ bonds"}.
#' @param condition Zustandsvariable als Nummer (Standard 1) oder Name.
#' @param ... ungenutzt.
#' @export
plot.SimLevDependence <- function(x, type = c("overview", "rolling", "tail", "conditional", "scatter"),
                                  pair = 1, condition = 1, ...) {
  type <- .sl_arg(type, "plot.SimLevDependence")
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  pn <- x$pairs$pair
  .e4_pick(pair, pn, "plot.SimLevDependence", "pair")             # seit 1.6.4
  if (length(x$conditional)) .e4_pick(condition, names(x$conditional), "plot.SimLevDependence", "condition")
  i <- if (is.character(pair)) match(pair, pn) else pair
  # seit 1.6.5: Anlagen aus der Paarliste (Reihenfolge wie combn in dependence_analysis), nicht aus dem Text
  ab <- x$assets[utils::combn(length(x$assets), 2)[, i]]
  X <- x$returns
  bp <- function() graphics::par(mar = c(3.8, 4.2, 2.6, 1), mgp = c(2.4, 0.6, 0), las = 1, cex.axis = 0.8)
  p_roll <- function() {
    if (is.null(x$rolling)) return(graphics::plot.new())
    v <- x$rolling[[pn[i]]]
    graphics::plot(x$rolling$date, v, type = "l", col = "#2C6E9B", ylim = c(-1, 1), xlab = "", ylab = "Korrelation",
                   main = sprintf("%s: rollierend (%d) und DCC", pn[i], x$window))
    if (!is.null(x$dcc)) graphics::lines(X$date, x$dcc$correlation[, pn[i]], col = "#B5562B")
    graphics::abline(h = 0, col = "grey60", lty = 3)
    # seit 1.6.5: "DCC" nur mit gerechneter DCC in der Legende (wie Python/Julia)
    graphics::legend("bottomleft", c("rollierend", if (!is.null(x$dcc)) "DCC"), col = c("#2C6E9B", if (!is.null(x$dcc)) "#B5562B"),
                     lwd = 2, bty = "n", cex = 0.75)
  }
  p_tail <- function() {
    qg <- c(0.01, 0.02, 0.03, 0.05, 0.075, 0.1, 0.15, 0.2, 0.3, 0.4, 0.5)
    td <- tail_dependence(X[[ab[1]]], X[[ab[2]]], qg)
    graphics::plot(qg, td$lower, type = "b", pch = 19, col = "#B5562B", ylim = c(0, 1), log = "x", xlab = "Quantil q",
                   ylab = expression(hat(lambda)(q)), main = sprintf("%s: Tail-Abh\u00e4ngigkeit", pn[i]))
    graphics::lines(qg, td$upper, type = "b", pch = 17, col = "#2C6E9B")
    graphics::lines(qg, qg, lty = 3, col = "grey40")
    if (!is.null(x$copulas)) { cp <- x$copulas[[pn[i]]][1, ]
      graphics::abline(h = cp$lambda_lower, col = "#B5562B", lty = 2); graphics::abline(h = cp$lambda_upper, col = "#2C6E9B", lty = 2) }
    graphics::legend("topright", c("unten (gemeinsame Verluste)", "oben (gemeinsame Gewinne)", "Unabh\u00e4ngigkeit",
                                   if (!is.null(x$copulas)) sprintf("Copula: %s", x$copulas[[pn[i]]]$family[1])),
                     col = c("#B5562B", "#2C6E9B", "grey40", "grey20"), lty = c(1, 1, 3, 2), bty = "n", cex = 0.72)
  }
  p_cond <- function() {
    if (!length(x$conditional)) return(graphics::plot.new())
    cn <- if (is.character(condition)) condition else names(x$conditional)[condition]
    ct <- x$conditional[[cn]]; ct <- ct[ct$pair == pn[i], ]
    mids <- graphics::barplot(ct$pearson, names.arg = ct$regime, col = "#2C6E9B", border = NA, ylim = c(-1, 1),
                              ylab = "Korrelation", main = sprintf("%s nach '%s'", pn[i], cn), cex.names = 0.75)
    if (!is.null(ct$pearson_lo)) graphics::arrows(mids, ct$pearson_lo, mids, ct$pearson_hi, angle = 90, code = 3, length = 0.04)
    graphics::points(mids, ct$lambda_lower, pch = 19, col = "#B5562B")
    graphics::abline(h = 0, col = "grey40")
    graphics::legend("topleft", c(if (!is.null(ct$pearson_lo)) "Pearson (90%-KI)" else "Pearson", sprintf("lam unten (q = %g)", x$tail_q)), pch = c(15, 19),
                     col = c("#2C6E9B", "#B5562B"), bty = "n", cex = 0.72)
  }
  p_scatter <- function() {
    u <- .pobs(X[[ab[1]]]); v <- .pobs(X[[ab[2]]])
    lo <- u <= x$tail_q & v <= x$tail_q; hi <- u > 1 - x$tail_q & v > 1 - x$tail_q
    graphics::plot(u, v, pch = 16, cex = 0.45, col = ifelse(lo, "#B5562B", ifelse(hi, "#2C6E9B", "grey65")),
                   xlab = paste("Rang", ab[1]), ylab = paste("Rang", ab[2]), main = "Pseudo-Beobachtungen")
    graphics::rect(0, 0, x$tail_q, x$tail_q, border = "#B5562B"); graphics::rect(1 - x$tail_q, 1 - x$tail_q, 1, 1, border = "#2C6E9B")
  }
  if (type == "overview") {
    graphics::par(mfrow = c(2, 2)); bp(); p_roll(); bp(); p_tail(); bp(); p_cond(); bp(); p_scatter()
  } else { bp(); switch(type, rolling = p_roll(), tail = p_tail(), conditional = p_cond(), scatter = p_scatter()) }
  invisible(x)
}

# ─────────────────────────────────────────────────────────────────────────────
# Quantilsregression, Tail-Regression, CoVaR
# ─────────────────────────────────────────────────────────────────────────────

# Zentrieren/Skalieren der Regressoren fuer quantile_regression (seit 1.6.5): Z = (X - m) / s je Spalte ausser der
# Konstanten (erste Spalte bei intercept); m = Mittel (nur mit Konstante, sonst 0), s = Standardabweichung (0: max |x|)
# (seit 1.7.0 im Kern, abh_qr_scale; bis 1.6.6 hier)
.qr_scale <- function(X, intercept) {
  n <- nrow(X); p <- ncol(X)
  o <- .Call(C_abh_qr_scale, as.numeric(X), n, p, intercept, n * p + 2 * p)
  Z <- X; Z[] <- o[seq_len(n * p)]
  list(Z = Z, m = o[n * p + seq_len(p)], s = o[n * p + p + seq_len(p)])
}
# Rueckrechnung: Steigung g_j / s_j, Konstante g_0 - sum(g_j m_j / s_j) (seit 1.7.0 im Kern, abh_qr_unscale)
.qr_unscale <- function(g, sx, intercept) .Call(C_abh_qr_unscale, as.numeric(c(g, sx$m, sx$s)), length(g), intercept,
                                                length(g))

#' Lineare Quantilsregression
#'
#' Schaetzt die Koeffizienten des bedingten \eqn{\tau}-Quantils von \code{y}
#' (Koenker & Bassett 1978), d. h. minimiert
#' \eqn{\sum_i \rho_\tau(y_i - x_i'\beta)} mit
#' \eqn{\rho_\tau(r) = r(\tau - 1\{r < 0\})}. Geliefert wird die exakte
#' Loesung dieses linearen Programms mit Optimalitaetsnachweis (Ausnahme:
#' entartete Faelle, siehe unten), berechnet in zwei Schritten (Kern in
#' C++). Seit 1.6.5 werden die Regressoren vorher zentriert (mit Konstante)
#' und auf Standardabweichung 1 skaliert, die Koeffizienten danach
#' zurueckgerechnet; so haengt das Ergebnis nicht von Einheit oder Niveau
#' der Regressoren ab (bis 1.6.4 bei Indexstaenden oder Jahreszahlen
#' Steigungen bis 85 % daneben, mit der Warnung "Optimalitaet nicht
#' nachgewiesen").
#' Seit 1.6.6 beginnt die Rechnung direkt mit den Austauschschritten (siehe
#' unten, Simplex-Verfahren nach Barrodale & Roberts 1974 wie quantreg "br") ab
#' der Ecke an der KQ-Loesung, deren Konstante um das \eqn{\tau}-Quantil der
#' Residuen verschoben ist; gelingt dort der Optimalitaetsnachweis (Regelfall),
#' ist diese Ecke das Ergebnis (bei n = 5521, p = 3 rund 15- bis 35-mal
#' schneller als bis 1.6.5, Ergebnis gleich). Nur sonst folgen die Schritte wie
#' bis 1.6.5:
#' \enumerate{
#'   \item MM-Algorithmus von Hunter & Lange (2000), ausgehend von der
#'     KQ-Loesung: iterativ gewichtete kleinste Quadrate mit
#'     \deqn{\beta \leftarrow (X'WX)^{-1}(X'Wy + (\tau - 1/2) X'1),\quad
#'       W = \mathrm{diag}(1 / (2(\epsilon + |r_i|)))}
#'     in vier Stufen mit \eqn{\epsilon} = sd(y) mal 1e-2, 1e-4, 1e-6, 1e-8.
#'   \item Ecken-Politur: Aus den p Beobachtungen mit den kleinsten Residuen
#'     der Naeherung (linear unabhaengig gewaehlt) wird die Ecke des linearen
#'     Programms berechnet, die diese Beobachtungen exakt interpoliert, und
#'     ueber die Subgradientenbedingung auf Optimalitaet geprueft (an
#'     entarteten Ecken wie unten per linearem Programm). Ist der
#'     Nachweis erbracht (nach jeder Stufe und alle 25 Iterationen
#'     geprueft), ist diese Ecke das Ergebnis.
#' }
#' Gelingt der Nachweis bis zur letzten Stufe nicht (z. B. bei \eqn{\tau}
#' nahe 0 oder 1, wenn die Naeherung noch weit von der Ecke entfernt ist),
#' folgen von dieser Ecke aus Austauschschritten wie im Simplex-Verfahren von
#' Barrodale & Roberts (1974): Solange eine Kante der Ecke abwaerts fuehrt,
#' wird entlang der steilsten bis zum Minimum gegangen; die Zielfunktion
#' faellt dabei streng. Ohne Abstiegskante wird die Optimalitaet exakt
#' nachgewiesen; an entarteten Ecken (weitere Residuen exakt 0, z. B. bei
#' diskreten Regressoren, gerundeten Werten oder doppelten Beobachtungen)
#' ueber die Bedingung, dass 0 im Teildifferential liegt: Es muss
#' \eqn{\lambda_j \in [\tau - 1, \tau]} fuer die Beobachtungen mit
#' Residuum 0 geben mit \eqn{\sum_j \lambda_j x_j = -\sum_{r_i \neq 0}
#' \psi_\tau(r_i) x_i}; geprueft als lineares Zulaessigkeitsproblem (Phase 1
#' des Simplex-Verfahrens mit beschraenkten Variablen, gleiche Zeilen
#' \eqn{x_j} zusammengefasst). Scheitert der Nachweis, erscheint eine
#' Warnung, und geliefert wird die gefundene Ecke, sofern ihr Zielwert nicht
#' groesser ist als der der MM-Naeherung, sonst die MM-Naeherung. Ist die Loesung nicht eindeutig (z. B. ohne Regressoren,
#' wenn n * tau ganzzahlig ist), wird eine der optimalen Loesungen
#' geliefert.
#'
#' @param y Numerischer Vektor, Zielvariable (beliebige Einheit).
#' @param X Regressoren als numerischer Vektor, Matrix oder data.frame (ohne
#'   Konstante). \code{NULL} (Standard) = nur Konstante, d. h. das
#'   empirische \eqn{\tau}-Quantil von \code{y} als Minimierer der
#'   Check-Verlustfunktion (kann von \code{quantile()} mit dem Standard
#'   \code{type = 7} abweichen). Zeilen mit nicht endlichen
#'   Werten in \code{y} oder \code{X} werden entfernt. Erwartet werden
#'   \code{length(y)} Zeilen, nur numerische Spalten (Faktoren vorher in
#'   Indikatorspalten umwandeln) und linear unabhaengige Regressoren
#'   einschliesslich der Konstante; sonst bricht die Funktion mit Fehler ab.
#' @param tau Quantil als Anteil, echt zwischen 0 und 1 (Standard 0.5 =
#'   Median-Regression).
#' @param intercept Logisch: Konstante aufnehmen (Standard \code{TRUE}).
#' @param tol Konvergenzschwelle der MM-Stufen: Eine Stufe endet, wenn sich
#'   kein Koeffizient um mehr als \code{tol * (1 + max|beta|)} aendert (in
#'   den ersten drei Stufen wird hoechstens 1e-7 verlangt). Standard 1e-10.
#'   Seit 1.6.4 eine Zahl > 0. Seit 1.6.6 nur im Rueckfall (siehe oben) verwendet.
#' @param maxit Hoechstzahl der Iterationen je MM-Stufe (ganze Zahl,
#'   Standard 2000).
#'   Seit 1.6.4 hoechstens 10^8. Seit 1.6.6 nur im Rueckfall (siehe oben) verwendet.
#' @return Benannter numerischer Koeffizientenvektor in der Einheit von
#'   \code{y} je Einheit des Regressors: \code{"(Intercept)"} (falls
#'   \code{intercept = TRUE}) und je Spalte von \code{X} deren Name (sonst
#'   \code{x1}, \code{x2}, ...).
#' @seealso [tail_regression()] und [tail_covar()] nutzen
#'   \code{quantile_regression()} fuer Renditen.
#' @references Koenker, R. & Bassett, G. (1978), Econometrica 46(1);
#'   Hunter, D. R. & Lange, K. (2000), Journal of Computational and Graphical
#'   Statistics 9(1); Barrodale, I. & Roberts, F. D. K. (1974), Communications
#'   of the ACM 17(6).
#' @examples
#' set.seed(1); x <- rnorm(500); y <- 1 + 2 * x + rnorm(500) * (1 + abs(x))
#' quantile_regression(y, x, 0.9)
#' @export
quantile_regression <- function(y, X = NULL, tau = 0.5, intercept = TRUE, tol = 1e-10, maxit = 2000L) {
  if (!is.numeric(tau) || length(tau) != 1 || !is.finite(tau) || tau <= 0 || tau >= 1)   # seit 1.6.4 ohne Wert
    stop(chk_msg("c.m_quantile_regression"))
  if (is.factor(y) || !is.numeric(y) || !is.null(dim(y))) stop(chk_msg("c.m_quantile_regression_2"))   # seit 1.6.4 Vektor
  fn <- "quantile_regression"
  if (is.factor(X)) chk_stop("faktor", fn, "X")
  chk_bool1(intercept, fn, "intercept")
  chk_num1(tol, fn, "tol", lo = 0, lo_open = TRUE)
  .e4_count(maxit, fn, "maxit")
  y <- as.numeric(y)
  if (is.data.frame(X)) {
    nn <- names(X)[!vapply(X, is.numeric, TRUE)]
    if (length(nn)) stop(chk_msg("c.m_quantile_regression_3", paste0("'", nn, "'", collapse = ", ")))
  }
  X <- if (is.null(X)) matrix(0, length(y), 0) else as.matrix(X)
  if (!is.numeric(X)) stop(chk_msg("c.m_quantile_regression_4"))
  if (nrow(X) != length(y)) stop(chk_msg("m.quantile_regression", nrow(X), length(y)))
  nm <- colnames(X) %||% if (ncol(X)) paste0("x", seq_len(ncol(X))) else character(0)
  if (intercept) { X <- cbind(rep(1, nrow(X)), X); nm <- c("(Intercept)", nm) }   # 0 Zeilen ohne Warnung
  ok <- is.finite(y) & rowSums(!is.finite(X)) == 0; y <- y[ok]; X <- X[ok, , drop = FALSE]
  if (!ncol(X)) stop(chk_msg("c.m_quantile_regression_5"))
  if (length(y) < ncol(X)) stop(chk_msg("m.quantile_regression_2", length(y), ncol(X)))
  qx <- .sl_lsfit(X, y)                                        # OLS-Start: Householder-QR
  if (qx$rank < ncol(X))
    stop(chk_msg("c.m_quantile_regression_6", paste0("'", nm[qx$pivot[(qx$rank + 1):ncol(X)]], "'", collapse = ", ")))
  # seit 1.6.5: Regressoren vor dem Kern zentrieren (mit Konstante) und auf Standardabweichung 1
  # skalieren, Koeffizienten danach zurueckrechnen; die Toleranzen des Kerns (Eckensuche) wirken sonst in den
  # Einheiten von X (Indexstand, Jahreszahl: Steigungen bis 85 % daneben). Spalte ohne Streuung (nur ohne Konstante
  # moeglich): Teiler max |x|.
  sx <- .qr_scale(X, intercept)
  Z <- sx$Z
  beta <- .sl_lsfit(Z, y)$coefficients
  sc <- .Call(C_abh_qr_sd, as.double(y), 1L)                  # max(sd(y), 1e-12) im Kern (seit 1.7.0, abh_qr_sd)
  storage.mode(Z) <- "double"
  g <- .quantile_reg_core(y, Z, tau, as.numeric(beta), sc, tol, as.integer(maxit))
  if (!isTRUE(attr(g, "optimal")))
    warning(chk_msg("c.m_quantile_regression_7"))
  stats::setNames(.qr_unscale(as.numeric(g), sx, intercept), nm)
}

#' Renditequantile in Abhaengigkeit von Drittvariablen
#'
#' Schaetzt fuer mehrere Quantile, wie sich die Verteilung der Periodenrendite
#' einer Anlage mit dem (verzoegerten) Zustand von Drittvariablen verschiebt
#' (lineare Quantilsregression mit [quantile_regression()], zum Vergleich OLS fuer
#' den Mittelwert). Ein negativer Koeffizient der Inflation im 5-%-Quantil
#' heisst z. B.: Bei hoeherer Inflation fallen die schlechten Perioden
#' schlechter aus, auch wenn sich der Median kaum bewegt. Standardfehler per
#' stationaerem Block-Bootstrap der Perioden (Voraussetzung: Renditen und
#' Treiber sind stationaer).
#'
#' Zielgroesse ist die Log-Rendite der Periode in Prozent,
#' \eqn{100 \log(P_t / P_{t-1})}; die Kurse werden wie in
#' [dependence_analysis()] aufbereitet (Fortschreiben fehlender Werte,
#' letzte Zeile je ISO-Woche bzw. Monat). Die Treiber gehen mit ihrem Wert am
#' Ende der Vorperiode in ihrer eigenen Einheit ein.
#'
#' @param data data.frame mit Spalte \code{date} (Date), Kursspalte
#'   (Kursniveaus, keine Renditen) und Zustandsspalten.
#' @param asset Name der Kursspalte (Zeichenkette).
#' @param drivers Zeichenvektor der Zustandsspalten (Drittvariablen).
#'   Seit 1.6.4 mindestens einer, ohne doppelte Namen und nicht asset.
#' @param quantiles Numerischer Vektor der Quantile als Anteil (Standard
#'   \code{c(0.05, 0.25, 0.5, 0.75, 0.95)}).
#' @param frequency Renditefrequenz: \code{"week"} (Standard, ISO-Woche),
#'   \code{"day"} oder \code{"month"}.
#'   Seit 1.6.6: bei \code{"day"} nur gemeinsame Handelstage aller Anlagen (Attribut \code{filled} aus \code{series_align}, ohne \code{filled} die Regel der Indikatoren; fehlende Kurse zaehlen nicht); die Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie \code{calendar = "intersect"}). Bis 1.6.5 jede Zeile mit Nullrenditen an den Feiertagen einzelner Anlagen.
#' @param B Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 199; 0 =
#'   keine Standardfehler und Intervalle).
#'   Seit 1.6.4 hoechstens 10^8.
#' @param block Mittlere Blocklaenge des stationaeren Bootstraps in Perioden.
#'   \code{NULL} (Standard) = Politis-White-Schaetzung auf den absoluten
#'   Abweichungen der Rendite vom Mittel (begrenzt auf 2 bis n / 10).
#' @param seed Startwert fuer den Bootstrap. Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @return Objekt der Klasse \code{SimLevTailRegression} mit
#'   \code{coefficients} (data.frame: \code{quantile}, \code{term},
#'   \code{estimate}, \code{se} (Bootstrap-Standardabweichung),
#'   \code{lower}, \code{upper} (90-%-Bootstrap-Intervall, 5- und
#'   95-%-Quantil); Koeffizienten in Prozentpunkten Log-Rendite je Periode
#'   bzw. je Einheit des Treibers), \code{ols} (OLS-Koeffizienten, gleiche
#'   Einheit), \code{data} (aufbereitete Perioden: \code{date}, Log-Rendite
#'   als Anteil, verzoegerte Treiber) sowie \code{asset}, \code{drivers},
#'   \code{quantiles}, \code{n} (Anzahl Perioden), \code{frequency},
#'   \code{B}, \code{B_failed} (Anzahl Bootstrap-Stichproben, die nicht
#'   schaetzbar waren, z. B. weil ein Treiber in der Stichprobe konstant ist;
#'   sie fehlen in Standardfehlern und Intervallen, mit Warnung),
#'   \code{block}. Methoden \code{print} und \code{plot}.
#' @seealso [series_align_macro()] zur Vorbereitung der Treiber,
#'   [dependence_analysis()], [tail_covar()], [quantile_regression()].
#' @examples
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$inflation <- 2 + cumsum(rnorm(n, 0, 0.05))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' tr <- tail_regression(d, "aktien", "inflation", quantiles = c(0.05, 0.5, 0.95),
#'                       B = 49, seed = 1)
#' tr
#' @export
tail_regression <- function(data, asset, drivers, quantiles = c(0.05, 0.25, 0.5, 0.75, 0.95),
                            frequency = c("week", "day", "month"), B = 199L, block = NULL, seed = NULL) {
  frequency <- .sl_arg(frequency, "tail_regression")
  fn <- "tail_regression"                                         # seit 1.6.4 vor der Rechnung
  chk_name1(asset, fn, "asset")
  if (asset == "date") chk_stop("e4.date", fn, "asset")
  .e4_names(drivers, fn, "drivers")
  .e4_disjoint(asset, drivers, fn, "asset", "drivers")
  .e4_data(data, c(asset, drivers), fn)
  .e4_probs(quantiles, fn, "quantiles")
  .e4_count(B, fn, "B", lo = 0)
  if (!is.null(block)) chk_num1(block, fn, "block", lo = 1)
  rd <- .dep_returns(data, asset, drivers, frequency)
  rd <- rd[stats::complete.cases(rd[, c(asset, drivers)]), , drop = FALSE]
  y <- 100 * rd[[asset]]; X <- as.matrix(rd[, drivers, drop = FALSE]); n <- length(y)
  if (n < 30) stop(chk_msg("c.m_tail_regression"))
  est <- vapply(quantiles, function(q) quantile_regression(y, X, q), numeric(ncol(X) + 1))
  if (!is.matrix(est)) est <- matrix(est, nrow = 1)
  X1 <- cbind(1, X); storage.mode(X1) <- "double"
  terms <- c("(Intercept)", drivers)
  se <- lo <- hi <- matrix(NA_real_, nrow(est), ncol(est))
  n_failed <- 0L
  if (B > 0) {
    # seit 1.7.0 im Kern (abh_tail_block, Blocklaenge wie boo_block_length)
    block <- block %||% .Call(C_abh_tail_block, as.double(y), 1L)
    S <- .sl_main_stream(seed, "tail_regression")                                  # Hauptstrom
    # seit 1.7.0 im Kern (tail_reg_boot in core/slk_abh_research.h; bis 1.6.6 hier mit einem Kernaufruf je Quantil und
    # Wiederholung): Treiber zentriert/skaliert wie die Punktschaetzung (.qr_scale(X1, TRUE)), Start bei der umgerechneten
    # Punktschaetzung, je Wiederholung eine stationaere Bootstrap-Stichprobe; ist ein Quantil nicht schaetzbar (z. B.
    # Treiber in der Stichprobe konstant -> singulaer), zaehlt die ganze Wiederholung als NA; sd und 5-/95-%-Quantile
    # je Koeffizient ohne NA
    o <- .sl_draw(C_tail_reg_boot, S, as.double(y), X1, as.double(quantiles), as.double(est), c(as.double(block), B))
    n_failed <- as.integer(o$n_failed)
    if (n_failed == B) warning(chk_msg("m.qfit", B))
    else if (n_failed > 0) warning(chk_msg("m.qfit_2", n_failed, B, B - n_failed))
    se <- matrix(o$se, nrow(est)); lo <- matrix(o$lo, nrow(est)); hi <- matrix(o$hi, nrow(est))
  }
  coefs <- data.frame(quantile = rep(quantiles, each = length(terms)), term = rep(terms, length(quantiles)),
                      estimate = as.vector(est), se = as.vector(se), lower = as.vector(lo), upper = as.vector(hi),
                      stringsAsFactors = FALSE)
  ols <- .sl_lsfit(X1, y)$coefficients; names(ols) <- terms   # OLS
  structure(list(coefficients = coefs, ols = ols, asset = asset, drivers = drivers, quantiles = quantiles,
                 n = n, frequency = frequency, B = B, B_failed = n_failed, block = block, data = rd), class = "SimLevTailRegression")
}

#' @export
print.SimLevTailRegression <- function(x, ...) {
  cat(sprintf("Quantilsregression: Rendite '%s' (%% je %s) auf verz\u00f6gerte %s; %d Perioden\n\n",
              x$asset, switch(x$frequency, week = "Woche", day = "Tag", month = "Monat"), paste(x$drivers, collapse = ", "), x$n))
  cf <- x$coefficients
  y <- data.frame(Quantil = sprintf("%g %%", 100 * cf$quantile), Term = cf$term, Koeffizient = sprintf("%.4f", cf$estimate),
                  SE = ifelse(is.na(cf$se), "", sprintf("%.4f", cf$se)),
                  `90%-KI` = ifelse(is.na(cf$lower), "", sprintf("[%.4f, %.4f]", cf$lower, cf$upper)), check.names = FALSE)
  print(y, row.names = FALSE)
  cat(sprintf("\nOLS (Mittelwert): %s\n", paste(sprintf("%s %.4f", names(x$ols), x$ols), collapse = ", ")))
  invisible(x)
}

#' @export
plot.SimLevTailRegression <- function(x, ...) {
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  k <- length(x$drivers)
  graphics::par(mfrow = c(1, k), mar = c(4, 4.4, 2.6, 1), mgp = c(2.5, 0.6, 0), las = 1, cex.axis = 0.8)
  for (dv in x$drivers) {
    cf <- x$coefficients[x$coefficients$term == dv, ]
    yl <- range(c(cf$estimate, cf$lower, cf$upper, x$ols[dv], 0), na.rm = TRUE)
    graphics::plot(cf$quantile, cf$estimate, type = "b", pch = 19, col = "#2C6E9B", ylim = yl, xlab = "Quantil",
                   ylab = "Koeffizient", main = sprintf("%s: Effekt von %s", x$asset, dv))
    if (!all(is.na(cf$lower))) graphics::polygon(c(cf$quantile, rev(cf$quantile)), c(cf$lower, rev(cf$upper)),
                                                 col = grDevices::adjustcolor("#2C6E9B", 0.15), border = NA)
    graphics::abline(h = x$ols[dv], col = "#B5562B", lty = 2); graphics::abline(h = 0, col = "grey50", lty = 3)
  }
  invisible(x)
}

#' CoVaR und Delta-CoVaR
#'
#' Nach Adrian & Brunnermeier (2016): Wie weit verschiebt sich das
#' \code{q}-Quantil der Rendite von \code{system} (z. B. das Portfolio), wenn
#' eine Anlage selbst in ihrem \code{q}-Quantil steht, gegenueber ihrem
#' Median? Mit \code{state} (Drittvariablen, verzoegert) werden VaR und CoVaR
#' zeitvariabel:
#' \deqn{X^{sys}_t = \alpha + \beta X^i_t + \gamma' M_{t-1} + \varepsilon \quad (\text{Quantil } q)}
#' \deqn{\Delta CoVaR_t = \beta\,(VaR^i_t(q) - VaR^i_t(0.5))}
#' Dabei ist \eqn{VaR^i_t(p)} das per [quantile_regression()] geschaetzte
#' (bei \code{state = NULL} konstante) p-Quantil der Rendite der Anlage, also
#' eine Rendite mit Vorzeichen (Verluste negativ), und
#' \eqn{CoVaR_t = \alpha + \beta VaR^i_t(q) + \gamma' M_{t-1}}.
#' Renditen sind Log-Renditen der Periode in Prozent,
#' \eqn{100 \log(P_t / P_{t-1})}, aufbereitet wie in
#' [dependence_analysis()] (Fortschreiben fehlender Kurse, letzte Zeile je
#' ISO-Woche bzw. Monat); Zustandsvariablen gehen mit dem Wert am Ende der
#' Vorperiode ein. Perioden mit fehlenden Werten entfallen.
#'
#' @param data data.frame mit Spalte \code{date} (Date), Kursspalten
#'   (Kursniveaus, keine Renditen) und gegebenenfalls Zustandsspalten.
#' @param system Name der Kursspalte des Systems bzw. Portfolios
#'   (Zeichenkette).
#' @param assets Zeichenvektor der Kursspalten der einzelnen Anlagen.
#' @param state Optionaler Zeichenvektor der Zustandsspalten (in ihrer
#'   eigenen Einheit). \code{NULL} (Standard) = zeitkonstante Quantile.
#'   Seit 1.6.4 keine Spalte aus system oder assets.
#' @param q Quantil als Anteil (Standard 0.05 = 5-%-Quantil).
#'   Seit 1.6.5 ein Fehler bei weniger Perioden als Koeffizienten + 1 und
#'   eine Warnung, wenn im Rand erwartet weniger als 5 Beobachtungen liegen
#'   (Perioden mal min(q, 1 - q) < 5; eigene Schwelle).
#' @param frequency Renditefrequenz: \code{"week"} (Standard, ISO-Woche),
#'   \code{"day"} oder \code{"month"}.
#'   Seit 1.6.6: bei \code{"day"} nur gemeinsame Handelstage aller Anlagen (Attribut \code{filled} aus \code{series_align}, ohne \code{filled} die Regel der Indikatoren; fehlende Kurse zaehlen nicht); die Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie \code{calendar = "intersect"}). Bis 1.6.5 jede Zeile mit Nullrenditen an den Feiertagen einzelner Anlagen.
#' @param B Seit 1.7.0: Anzahl Bootstrap-Wiederholungen fuer die
#'   Unsicherheit von \code{beta} und \code{delta_covar} (ganze Zahl,
#'   Standard 0 = keine Intervalle, Laufzeit wie bisher). Die Werte streuen
#'   stark (bei 200 Perioden kann \code{beta} einer Anlage zwischen Stichproben
#'   um mehr als den Faktor 2 schwanken); Intervalle zeigen das.
#' @param block Mittlere Blocklaenge des stationaeren Bootstraps in Perioden
#'   (nur mit \code{B > 0}). \code{NULL} (Standard) = Politis-White-Schaetzung
#'   auf den absoluten Abweichungen der Systemrendite vom Mittel (begrenzt auf
#'   2 bis n / 10), wie in [tail_regression()].
#' @param seed Startwert fuer den Bootstrap (nur mit \code{B > 0}). Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @return Objekt der Klasse \code{SimLevCoVaR} mit
#'   \describe{
#'     \item{summary}{data.frame je Anlage: \code{asset}, \code{beta}
#'       (Steigung der Systemrendite auf die Anlagerendite im q-Quantil,
#'       ohne Einheit), \code{var}, \code{covar}, \code{delta_covar} (Mittel
#'       ueber die Zeit) und \code{delta_covar_min} (kleinster Wert), alle
#'       ausser \code{beta} in Prozent je Periode (Renditen mit Vorzeichen,
#'       Verluste negativ). Mit \code{B > 0} zusaetzlich \code{beta_se},
#'       \code{beta_lower}, \code{beta_upper}, \code{delta_covar_se},
#'       \code{delta_covar_lower}, \code{delta_covar_upper} (Standardfehler
#'       und 90-%-Intervall aus dem 5- und 95-%-Quantil der Wiederholungen)
#'       und \code{B_failed} (Wiederholungen, in denen eine Regression nicht
#'       schaetzbar war; sie fehlen, mit Warnung).}
#'     \item{series}{data.frame mit \code{date}, \code{asset}, \code{var},
#'       \code{covar}, \code{delta_covar} je Periode und Anlage (Prozent je
#'       Periode).}
#'   }
#'   sowie \code{system}, \code{state}, \code{q}, \code{frequency} und
#'   \code{n} (Anzahl Perioden), mit \code{B > 0} auch \code{B} und
#'   \code{block}. Methoden \code{print} und \code{plot}.
#' @seealso [quantile_regression()], [tail_regression()], [dependence_analysis()],
#'   [portfolio_risk_contributions()].
#' @examples
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' e <- rnorm(n)
#' d$aktien <- 100 * cumprod(1 + 0.01 * e)
#' d$anleihen <- 100 * cumprod(1 + 0.004 * (0.3 * e + rnorm(n)))
#' d$portfolio <- 0.6 * d$aktien + 0.4 * d$anleihen
#' tail_covar(d, "portfolio", c("aktien", "anleihen"), q = 0.05)
#' @references Adrian, T. & Brunnermeier, M. K. (2016), American Economic
#'   Review 106(7), 1705-1741.
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Reihe ohne Schwankung (Standardabweichung der Renditen hoechstens 1e-10 je Periode, z. B. konstanter Kurs
#'   oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.
#' @export
tail_covar <- function(data, system, assets, state = NULL, q = 0.05, frequency = c("week", "day", "month"), B = 0L,
                       block = NULL, seed = NULL) {
  frequency <- .sl_arg(frequency, "tail_covar")
  fn <- "tail_covar"                                              # seit 1.6.4 vor der Rechnung
  chk_name1(system, fn, "system")
  if (system == "date") chk_stop("e4.date", fn, "system")
  .e4_names(assets, fn, "assets")
  .e4_names(state, fn, "state", null_ok = TRUE)
  .e4_disjoint(c(system, assets), state, fn, "system/assets", "state")
  .e4_data(data, unique(c(system, assets, state)), fn)
  chk_num1(q, fn, "q", lo = 0, hi = 1, lo_open = TRUE, hi_open = TRUE)
  .e4_count(B, fn, "B", lo = 0)                                   # seit 1.7.0
  if (!is.null(block)) chk_num1(block, fn, "block", lo = 1)
  rd <- .dep_returns(data, unique(c(system, assets)), state, frequency)
  rd <- rd[stats::complete.cases(rd), , drop = FALSE]
  .flach_stop(fn, as.matrix(rd[, unique(c(system, assets)), drop = FALSE]))   # seit 1.7.0: Abbruch mit Spaltennamen
  M <- if (length(state)) as.matrix(rd[, state, drop = FALSE]) else NULL
  if (!is.null(M)) storage.mode(M) <- "double"                   # Zustand nur NA wie Python/Julia
  ys <- 100 * rd[[system]]
  # seit 1.6.5: Fehler bei weniger Perioden als Koeffizienten + 1, Warnung bei weniger
  # als 5 erwarteten Randbeobachtungen (n min(q, 1 - q) < 5; eigene Schwelle)
  n <- nrow(rd); kc <- 2L + if (is.null(M)) 0L else ncol(M)
  if (n > 0L && n < kc + 1L) chk_stop("c.covar_perioden", fn, n, kc, kc + 1L)
  if (n > 0L && n * min(q, 1 - q) < 5) warning(chk_msg("c.covar_rand", fn, n, chk_fmt(q)), call. = FALSE)
  # seit 1.7.0 im Kern (abh_tail_covar): je Anlage die drei Quantilsregressionen (xi ~ M bei q und 0,5, ys ~ (xi, M)
  # bei q), CoVaR und Delta-CoVaR je Periode und die Zusammenfassung. Meldet der Kern eine Regression (Warnung oder
  # Abbruch), ruft die Huelle quantile_regression mit denselben Argumenten fuer die Meldung an der bisherigen Stelle.
  XA <- vapply(assets, function(a) 100 * rd[[a]], numeric(n))
  m <- if (is.null(M)) 0L else ncol(M)
  L <- 8L + 3L * n
  kc_out <- .Call(C_abh_tail_covar, as.numeric(c(ys, XA, if (m) M)), n, length(assets), m, q, 0, length(assets) * L)
  res <- lapply(seq_along(assets), function(k) {
    a <- assets[k]; o <- kc_out[(k - 1L) * L + seq_len(L)]
    xi <- 100 * rd[[a]]
    if (o[6L] != 0) quantile_regression(xi, M, q)
    if (o[7L] != 0) quantile_regression(xi, M, 0.5)
    if (o[8L] != 0) quantile_regression(ys, cbind(xi, M), q)
    if (any(o[6:8] == 2)) stop("interner Fehler: tail_covar")
    var_q <- o[8L + seq_len(n)]; covar <- o[8L + n + seq_len(n)]; dcv <- o[8L + 2L * n + seq_len(n)]
    if (!is.null(M)) names(var_q) <- names(covar) <- names(dcv) <- rownames(M)   # Zeilennamen wie Mi %m% bq bis 1.6.6
    list(summary = data.frame(asset = a, beta = o[1L], var = o[2L], covar = o[3L],
                              delta_covar = o[4L], delta_covar_min = o[5L], stringsAsFactors = FALSE),
         series = data.frame(date = rd$date, asset = a, var = var_q, covar = covar, delta_covar = dcv))
  })
  out <- list(summary = do.call(rbind, lapply(res, `[[`, "summary")), series = do.call(rbind, lapply(res, `[[`, "series")),
              system = system, state = state, q = q, frequency = frequency, n = nrow(rd))
  if (B > 0) {
    # seit 1.7.0 Bootstrap der Unsicherheit im Kern (covar_boot in core/slk_abh_research.h): je Wiederholung eine
    # stationaere Ziehung der Perioden und dieselbe Rechnung; sd und 5-/95-%-Quantile von beta und delta_covar
    block <- block %||% .Call(C_abh_tail_block, as.double(ys), 1L)   # Blocklaenge wie tail_regression (abh_tail_block)
    S <- .sl_main_stream(seed, fn)                               # Hauptstrom
    Mb <- if (is.null(M)) matrix(0, n, 0L) else M
    bo <- matrix(.sl_draw(C_tail_covar_boot, S, as.double(ys), XA, Mb, c(as.double(q), as.double(block), B))$out, 7L)
    sm <- out$summary
    sm$beta_se <- bo[1L, ]; sm$beta_lower <- bo[2L, ]; sm$beta_upper <- bo[3L, ]
    sm$delta_covar_se <- bo[4L, ]; sm$delta_covar_lower <- bo[5L, ]; sm$delta_covar_upper <- bo[6L, ]
    sm$B_failed <- as.integer(bo[7L, ])
    for (k in seq_along(assets)) if (sm$B_failed[k] > 0)
      warning(chk_msg("c.covar_boot", fn, sm$B_failed[k], as.integer(B), assets[k], as.integer(B - sm$B_failed[k])), call. = FALSE)
    out$summary <- sm; out$B <- as.integer(B); out$block <- block
  }
  structure(out, class = "SimLevCoVaR")
}

#' @export
print.SimLevCoVaR <- function(x, ...) {
  cat(sprintf("CoVaR (q = %g) f\u00fcr System '%s'%s; %d Perioden (%s), Werte in %% je Periode\n\n", x$q, x$system,
              if (length(x$state)) sprintf(", Zustand: %s", paste(x$state, collapse = ", ")) else "", x$n, x$frequency))
  s <- x$summary
  y <- data.frame(Anlage = s$asset, beta = sprintf("%.3f", s$beta), `VaR Anlage` = sprintf("%.2f", s$var),
                  CoVaR = sprintf("%.2f", s$covar), `Delta-CoVaR` = sprintf("%.2f", s$delta_covar),
                  `Delta-CoVaR min` = sprintf("%.2f", s$delta_covar_min), check.names = FALSE)
  if (!is.null(s$beta_se)) {                                     # seit 1.7.0 mit Bootstrap
    y$`beta 90%-KI` <- sprintf("[%.3f, %.3f]", s$beta_lower, s$beta_upper)
    y$`Delta-CoVaR 90%-KI` <- sprintf("[%.2f, %.2f]", s$delta_covar_lower, s$delta_covar_upper)
  }
  print(y, row.names = FALSE)
  if (!is.null(x$B)) cat(sprintf("  (station\u00e4rer Block-Bootstrap, B = %d, mittlere Blockl\u00e4nge %.1f Perioden)\n", x$B, x$block))
  invisible(x)
}

#' @export
plot.SimLevCoVaR <- function(x, ...) {
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(3.6, 4.4, 2.6, 1), mgp = c(2.5, 0.6, 0), las = 1, cex.axis = 0.85)
  s <- x$series; a <- unique(s$asset); cols <- rep_len(c("#2C6E9B", "#B5562B", "#3E8E5A", "#8A5BA8", "#C49A2C"), length(a))   # seit 1.6.5 wie Python/Julia
  graphics::plot(range(s$date), range(s$delta_covar), type = "n", xlab = "", ylab = "Delta-CoVaR (%)",
                 main = sprintf("Delta-CoVaR f\u00fcr '%s' (q = %g)", x$system, x$q))
  for (j in seq_along(a)) graphics::lines(s$date[s$asset == a[j]], s$delta_covar[s$asset == a[j]], col = cols[j])
  graphics::legend("bottomleft", a, col = cols, lwd = 2, bty = "n", cex = 0.8)
  invisible(x)
}

# ─────────────────────────────────────────────────────────────────────────────
# Bootstrap-Validierung und Stress-Regime
# ─────────────────────────────────────────────────────────────────────────────

#' Abhaengigkeitsstruktur von Bootstrap-Pfaden pruefen
#'
#' Vergleicht Kendalls Tau, Pearson-Korrelation, empirische
#' Tail-Abhaengigkeit und die untere Exceedance-Korrelation der Indizes in
#' der Historie mit ihrer Verteilung ueber die Bootstrap-Pfade. Liegt der
#' historische Wert am Rand der Pfadverteilung, gibt das Verfahren die
#' Abhaengigkeit nicht wieder (z. B. Tail-Abhaengigkeit beim IID-Bootstrap
#' zwar erhalten, Volatilitaets-Clustering aber nicht).
#'
#' Alle Kennzahlen werden auf Log-Renditen berechnet, die ueber
#' nicht ueberlappende Bloecke von \code{agg} Zeilen summiert werden (ein
#' unvollstaendiger Rest am Ende entfaellt; mindestens 20 Bloecke noetig).
#' Historie: Renditen der Indizes aus \code{data} gemaess
#' \code{boot$config} (Brutto-Renditen bzw. Kurse bei
#' \code{input = "prices"}); Pfade: Log-Differenzen der Indexspalten der
#' Pfade. Hebelprodukte und Zusatzreihen gehen nicht ein.
#'
#' @param boot Objekt der Klasse \code{bootstrap_result} aus [bootstrap()]
#'   mit mindestens zwei Indizes in der Konfiguration.
#' @param data Historische Daten wie fuer [bootstrap()] (data.frame oder
#'   Matrix mit den Spalten der Konfiguration).
#' @param agg Zeilen je Periode fuer die Aggregation (ganze Zahl, Standard 5;
#'   z. B. 5 Handelstage oder 7 Kalendertage ergibt Wochen; 1 = keine
#'   Aggregation). Seit 1.6.4 eine ganze Zahl >= 1, hoechstens 10^8.
#'   Hinweis: \code{agg} zaehlt Zeilen der Daten, bei Kalendertagsdaten also Kalendertage.
#' @param q Tail-Wahrscheinlichkeit als Anteil fuer die Tail-Kennzahlen
#'   (Standard 0.10, siehe [tail_dependence()]).
#' @param max_paths Hoechstens so viele Pfade auswerten (Standard 200): seit 1.7.0 gleichmaessig ueber alle
#'   N Pfade verteilt, mit m = min(max_paths, N) die Pfade floor(i N / m) + 1 fuer i = 0, ..., m - 1; bis 1.6.6
#'   die ersten \code{max_paths} (bei \code{ess = TRUE} nach Kombination geordnet, also nur kurze Bloecke).
#'   Seit 1.6.4 eine ganze Zahl >= 1 oder Inf (alle Pfade).
#' @return data.frame mit einer Zeile je Indexpaar und Kennzahl:
#'   \code{pair}, \code{metric} (\code{"kendall"}, \code{"pearson"},
#'   \code{"lambda_lower"}, \code{"lambda_upper"}, \code{"exceed_lower"}),
#'   \code{historical} (Wert der Historie), \code{median}, \code{p05},
#'   \code{p95} (Median und 5-/95-%-Quantil ueber die Pfade) und
#'   \code{percentile} (Anteil der Pfade mit Wert <= Historie, 0 bis 1;
#'   Lesart: geben die Pfade die Kennzahl wieder und ist ihr Modell nicht an
#'   derselben Historie geschaetzt, ist \code{percentile} etwa
#'   gleichverteilt; Werte unter 0,025 oder ueber 0,975 sind dann zweiseitig
#'   auf dem 5-%-Niveau auffaellig. Bei fuenf Kennzahlen je Paar ist ein
#'   auffaelliger Wert auch zufaellig haeufig (bei unabhaengigen Kennzahlen
#'   1 - 0,95^5, rund 23 %); erst mehrere auffaellige Werte je Paar oder
#'   Werte nahe 0 oder 1 deuten auf eine Abweichung).
#' @seealso [bootstrap()], [bootstrap_validate()], [tail_dependence()],
#'   [dependence_analysis()].
#' @examples
#' set.seed(2)
#' d <- data.frame(us = 1 + rnorm(1500, 3e-4, 0.01))
#' d$eu <- d$us * (1 + rnorm(1500, 0, 0.004))
#' cfg <- bootstrap_config(c(us = "us", eu = "eu"))
#' b <- bootstrap(d, cfg, "stationary", n = 20, params = list(L = 20), seed = 1,
#'                progress = FALSE)
#' dependence_validate(b, d, agg = 5, q = 0.10)
#' @export
dependence_validate <- function(boot, data, agg = 5L, q = 0.10, max_paths = 200L) {
  if (!inherits(boot, "bootstrap_result")) stop(chk_msg("c.m_dependence_validate"))
  fn <- "dependence_validate"                                     # seit 1.6.4
  .e4_count(agg, fn, "agg")
  chk_num1(q, fn, "q", lo = 0, hi = 1, lo_open = TRUE, hi_open = TRUE)
  if (!(identical(max_paths, Inf) || (is.numeric(max_paths) && length(max_paths) == 1L && is.finite(max_paths) &&
                                      max_paths == trunc(max_paths) && max_paths >= 1)))
    chk_stop("e1.ganz_inf", fn, "max_paths", chk_fmt(1))
  cfg <- boot$config
  if (length(cfg$index_names) < 2) stop(chk_msg("m.dependence_validate"))
  # seit 1.6.5: nur Zahlenspalten wie bootstrap(), Meldungen mit diesem Funktionsnamen
  .boot_numcols(data, cfg, fn)
  hist <- .extract_returns(data, cfg, who = fn)$ret         # log() und diff(log()) seit 1.7.0 im Kern (abh_log_diff)
  hist[] <- .Call(C_abh_log_diff, as.double(hist), NROW(hist), NCOL(hist), 0, length(hist))
  # seit 1.7.0 im Kern (core/slc_abh_dep.cpp): je Matrix Blocksummen und die Kennzahlen je Paar (sl_dep_pair_stats), die
  # Auswahl der Pfade (sl_dep_path_pick) und die Auswertung ueber die Pfade (sl_dep_paths_sum); Meldungen hier
  mn <- c("kendall", "pearson", "lambda_lower", "lambda_upper", "exceed_lower")
  aggr <- function(L) stop(chk_msg("c.m_aggr"))                  # Meldungen mit den bisherigen Aufrufen
  td_fun <- function(x, y) stop(chk_msg("c.m_tail_dependence_2"))
  stats_of <- function(L) {
    storage.mode(L) <- "double"
    r <- .Call(C_sl_dep_pair_stats, L, as.double(agg), as.double(q), 1L)
    if (r$code == 1L) aggr(L)
    if (!is.null(dim(q))) (.tail_dep_fun(q))(0, 0)              # q als 1 x 1-Matrix: Meldung wie bisher
    np <- if (r$code == 2L) r$wo - 1L else length(r$warn)
    for (j in seq_len(np)) {
      if (bitwAnd(r$warn[j], 1L)) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"),
                                              quote(stats::cor(x, y, method = "kendall")))
      if (bitwAnd(r$warn[j], 2L)) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), quote(stats::cor(x, y)))
    }
    if (r$code == 2L) eval(quote(td_fun(x, y)))                 # Aufruf wie bisher in der Meldung; x, y nie ausgewertet
    stats::setNames(r$out, rep(mn, length(r$out) / 5))
  }
  h <- stats_of(hist)
  # seit 1.7.0 gleichmaessig ueber alle Pfade (Regel 1; bis 1.6.6 die ersten max_paths, bei ESS nur kurze Bloecke)
  paths <- boot$paths[.Call(C_sl_dep_path_pick, as.double(length(boot$paths)), as.double(max_paths), 1L)]
  P <- vapply(paths, function(p) {
    L <- as.matrix(p[, cfg$index_names, drop = FALSE]); nl <- max(nrow(L) - 1L, 0L)
    stats_of(matrix(.Call(C_abh_log_diff, as.double(L), nrow(L), ncol(L), 1, nl * ncol(L)), nl, ncol(L)))
  }, numeric(length(h)))
  if (!is.matrix(P)) P <- matrix(P, nrow = length(h))
  sm <- .Call(C_sl_dep_paths_sum, P, as.double(h))
  pr <- utils::combn(cfg$index_names, 2, paste, collapse = " ~ ")
  data.frame(pair = rep(pr, each = 5), metric = rep(mn, length(pr)),
             historical = h, median = sm[, 1L], p05 = sm[, 2L], p95 = sm[, 3L], percentile = sm[, 4L],
             row.names = NULL, stringsAsFactors = FALSE)
}
