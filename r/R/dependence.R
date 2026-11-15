# =============================================================================
#  dependence.R  —  Abhaengigkeiten, Tail-Risiko und Drittvariablen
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
#  regime_subset()         Zeilen eines Regimes fuer Stress-Bootstraps
#
#  Alles ohne Zusatzpakete; die univariaten GARCH-Fits der DCC-Stufe nutzen
#  wie der Bootstrap die eigene ML-Schaetzung der C-Bibliothek slc (.sl_fit_garch11).
#  Drittvariablen gehen immer verzoegert ein: Die Rendite der Periode t wird
#  dem Zustand zugeordnet, der am Ende der Periode t - 1 bekannt war. Fuer
#  Makrodaten mit Veroeffentlichungsverzug vorher series_align_macro() verwenden.
# =============================================================================

# ─────────────────────────────────────────────────────────────────────────────
# Eingabepruefung Abhaengigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# pruefen.R, Bausteine e4.* der Tabelle eingabe). Gegenstuecke in dependence.py und dependence.jl.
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

# Zahlenspalte (kein Faktor, kein Text, keine Wahrheitswerte); eine Spalte nur aus NA gilt als Zahlenspalte
.e4_numcol <- function(data, col, fn) {
  chk_col_nofactor(data, col, fn)
  v <- data[[col]]
  # seit 1.6.5 wie Python/Julia: Spalte nur aus NA gleich welchen Typs (kein Faktor) erlaubt
  if (!(is.numeric(v) || all(is.na(v)))) chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
  invisible(data)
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

# Anzahl: ganze Zahl >= lo, hoechstens hi (Anzahlen <= 10^8)
.e4_count <- function(x, fn, arg, lo = 1, hi = SL_MAX_N, null_ok = FALSE) {
  if (is.null(x) && null_ok) return(invisible(x))
  chk_int1(x, fn, arg, lo = lo)
  chk_max(x, hi, fn, arg)
  invisible(x)
}

# Vektor von Anteilen echt zwischen 0 und 1, ohne doppelte Werte
.e4_probs <- function(x, fn, arg) {
  chk_nofactor(x, fn, arg)
  if (!(is.numeric(x) && is.null(dim(x)) && length(x) >= 1L && all(is.finite(x)) && all(x > 0 & x < 1) && !anyDuplicated(x)))
    chk_stop("e4.anteile", fn, arg)
  invisible(x)
}

# ─────────────────────────────────────────────────────────────────────────────
# Renditen und Pseudo-Beobachtungen
# ─────────────────────────────────────────────────────────────────────────────

#' Zeilen nach Datum ordnen: fehlende oder doppelte Daten sind ein Fehler,
#' unsortierte Zeilen werden mit Hinweis aufsteigend sortiert; 'date' wird per
#' .to_date() in Date gewandelt (POSIXct mit dem Kalendertag der eigenen Zeitzone)
#' @keywords internal
#' @noRd
.dep_sort_dates <- function(data, what = "data") {
  d <- data$date <- .to_date(data$date, sprintf("%s: Spalte 'date'", what))
  if (anyNA(d)) stop(chk_msg("c.m_dep_sort_dates", what, paste(utils::head(which(is.na(d)), 5), collapse = ", ")))
  if (anyDuplicated(d)) {
    dup <- unique(d[duplicated(d)])
    stop(chk_msg("c.m_dep_sort_dates_2", what, paste(format(utils::head(dup, 5)), collapse = ", "), if (length(dup) > 5) sprintf(" und %d weitere", length(dup) - 5) else ""))
  }
  if (is.unsorted(d)) {
    message(chk_msg("bs.sortiert", what))
    # seit 1.6.6 mit dem Attribut filled in derselben Ordnung (bis dahin blieb es in R in der alten Zeilenordnung
    # stehen und wurde falsch gelesen; Python und Julia liessen es weg)
    o <- order(d); f <- attr(data, "filled")
    data <- data[o, , drop = FALSE]
    if (is.matrix(f) && nrow(f) == length(o)) attr(data, "filled") <- f[o, , drop = FALSE]
  }
  data
}

#' Kursspalte pruefen: vorhandene Werte muessen positiv und endlich sein
#' @keywords internal
#' @noRd
.dep_check_prices <- function(v, a, d) {
  bad <- which(!is.na(v) & (!is.finite(v) | v <= 0))
  # seit 1.6.4 ohne den Wert, mit dem Datum als Ort in data
  if (length(bad)) stop(chk_msg("c.m_dep_check_prices", a, format(d[bad[1]]), if (length(bad) > 1) sprintf(" und %d weitere Werte", length(bad) - 1) else ""))
  v
}

# Gemeinsame Handelstage mehrerer Kursspalten (seit 1.6.6): eine Zeile zaehlt, wenn sie fuer jede
# Anlage ein Handelstag ist (Kern der Indikatoren, trading_mask Modus "auto": Attribut filled der Tabelle, sonst Regel
# 216/217) und jede Anlage dort einen Kurs hat. .dep_sort_dates sortiert filled mit den Zeilen (seit 1.6.6).
.dep_trading <- function(data, assets, day) {
  K <- rep(TRUE, length(day))
  for (a in assets) {
    x <- as.numeric(data[[a]])
    K <- K & .Call(C_ind_mask, x, .ind_filled(data, a, day), day, .IND_MASK[["auto"]])$mask & !is.na(x)
  }
  K
}

#' Periodenrenditen und verzoegerte Zustandsvariablen
#' @keywords internal
#' @noRd
.dep_returns <- function(data, assets, conditions = NULL, frequency = "week", drop_flat = TRUE) {
  if (!is.data.frame(data) || !"date" %in% names(data)) stop(chk_msg("c.m_dep_returns"))
  miss <- setdiff(c(assets, conditions), names(data))
  if (length(miss)) stop(chk_msg("m.dep_returns", paste(miss, collapse = ", ")))
  data <- .dep_sort_dates(data)
  d <- data$date
  # seit 1.6.6: bei "day" nur gemeinsame Handelstage (bis 1.6.5 jede Zeile, nur ganz unbewegte
  # Tage fielen weg; bei verschiedenen Kalendern blieben Nullrenditen an den Feiertagen einer Anlage)
  end <- if (frequency == "day") which(.dep_trading(data, assets, as.numeric(d))) else {
    key <- .date_key(d, frequency)                    # seit 1.5.1 ganzzahlig statt format() je Tag
    if (is.null(key)) key <- if (frequency == "week") format(d, "%G-%V") else format(d, "%Y-%m")
    which(c(key[-1] != key[-length(key)], TRUE))
  }
  V <- vapply(assets, function(a) .fill_na(.dep_check_prices(as.numeric(data[[a]]), a, d), "locf", keep_leading = TRUE),
              numeric(nrow(data)))
  if (!is.matrix(V)) V <- matrix(V, ncol = length(assets))
  V <- V[end, , drop = FALSE]
  R <- if (nrow(V) > 1L) diff(log(V)) else log(V)[0L, , drop = FALSE]   # seit 1.6.4: eine Periode = 0 Renditen
  out <- data.frame(date = d[end][-1], R, check.names = FALSE)
  names(out)[-1] <- assets
  for (cn in conditions) {
    cv <- .fill_na(as.numeric(data[[cn]]), "locf", keep_leading = TRUE)[end]
    out[[cn]] <- cv[-length(cv)]                     # Zustand am Ende der Vorperiode
  }
  ok <- stats::complete.cases(out[, assets, drop = FALSE])
  if (drop_flat && frequency == "day") ok <- ok & rowSums(abs(as.matrix(out[, assets, drop = FALSE])) > 0) > 0
  out <- out[ok, , drop = FALSE]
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
.pobs <- function(x) rank(x, ties.method = "average") / (length(x) + 1)

# ─────────────────────────────────────────────────────────────────────────────
# Copulas
# ─────────────────────────────────────────────────────────────────────────────

#' Log-Dichte einer Copula (Summe), Familien inkl. Rotationen
#' @keywords internal
#' @noRd
.cop_ll <- function(family, par, u, v) {
  rot <- sub("^[a-z]+_?", "", family); base <- sub("_.*$", "", family)
  if (rot == "180") { u <- 1 - u; v <- 1 - v } else if (rot == "90") u <- 1 - u else if (rot == "270") v <- 1 - v
  ll <- switch(base,
    gaussian = {
      r <- par[1]; x <- .sl_qnorm(u); y <- .sl_qnorm(v)
      .cop_g_ll(r, x, y, x^2, y^2)
    },
    t = {                                                         # Hilfen .cop_t_c0, .cop_t_ll
      r <- par[1]; nu <- par[2]; x <- .sl_qt(u, nu); y <- .sl_qt(v, nu)
      .cop_t_ll(r, nu, .cop_t_c0(nu), x, y, x^2, y^2, (nu + 1) / 2 * (log1p(x^2 / nu) + log1p(y^2 / nu)))
    },
    clayton = {
      th <- par[1]
      .cop_ll_log(log1p(th) - (1 + th) * (log(u) + log(v)) - (2 + 1 / th) * log(u^(-th) + v^(-th) - 1), "clayton", th, u, v)
    },
    gumbel = {
      th <- par[1]; a <- -log(u); b <- -log(v); A <- a^th + b^th; A1 <- A^(1 / th)
      .cop_ll_log(-A1 + a + b + (th - 1) * (log(a) + log(b)) + (2 / th - 2) * log(A) + log1p((th - 1) / A1), "gumbel", th, u, v)
    },
    frank = {
      th <- par[1]
      if (abs(th) < 1e-8) return(0)
      e1 <- -expm1(-th)
      # seit 1.6.5 Nenner ohne Ausloeschung: (1 - e^-th) - (1 - e^-th u)(1 - e^-th v) =
      # e^-th u (1 - e^-th v) + e^-th v (1 - e^-th (1 - v)), beide Summanden mit gleichem Vorzeichen (bis 1.6.4 ab
      # th u, th v > 36,7 genau 0 und die Strafe -1e10)
      D <- exp(-th * u) * (-expm1(-th * v)) + exp(-th * v) * (-expm1(-th * (1 - v)))
      log(th * e1) - th * (u + v) - 2 * log(abs(D))
    },
    stop(chk_msg("m.cop_ll", family)))
  s <- sum(ll)
  if (!is.finite(s)) -1e10 else s
}

# Seit 1.6.6: nicht endliche Terme der Log-Dichte von Clayton und Gumbel (u^-th
# bzw. a^th laufen ueber oder unter, erst bei th > 30 und u nahe 0 bzw. 1) ganz im Logarithmus aus dem Kern
# (core/slc_cop.cpp, gleiche Ersatzrechnung wie die Vine); bitgleich, wo die Formel endlich ist; bis 1.6.5 wurde die
# Summe dann -1e10. u, v schon gedreht, daher die ungedrehte Familie
.cop_ll_log <- function(ll, base, th, u, v) {
  b <- !is.finite(ll)
  if (any(b)) ll[b] <- .cop_eval(base, th, u[b], v[b], 0L)
  ll
}

# Teile der Log-Dichten der Gauss- und t-Copula (je Beobachtung), auch für die Profil-Likelihood in
# .cop_fit_t; x2 = x^2, y2 = y^2, B = (nu + 1)/2 (log1p(x^2/nu) + log1p(y^2/nu)) vorab. Seit 1.6.2 log(1 - r^2) als
# .log1mr2(r) und 1 - r^2 als (1 - r)(1 + r) (genau auch fuer r -> 1), sonst gleiche Rechenfolge wie bisher in .cop_ll.
#' @keywords internal
#' @noRd
.cop_g_ll <- function(r, x, y, x2, y2) -0.5 * .log1mr2(r) - (r^2 * (x2 + y2) - 2 * r * x * y) / (2 * ((1 - r) * (1 + r)))

#' @keywords internal
#' @noRd
.cop_t_ll <- function(r, nu, c0, x, y, x2, y2, B)
  c0 - 0.5 * .log1mr2(r) - (nu + 2) / 2 * log1p((x2 - 2 * r * x * y + y2) / (nu * ((1 - r) * (1 + r)))) + B

# c0(nu) = lgamma((nu + 2)/2) + lgamma(nu/2) - 2 lgamma((nu + 1)/2) der t-Copula. Für nu > 64 löschen sich die
# lgamma-Werte aus (bei nu = 1e8 ist die Differenz reines Rundungsrauschen), daher dort die Stirling-Reihe mit
# Bernoulli-Polynomen (DLMF 5.11.8, h = 0 und 1/2): c0 = -2 sum_{k ungerade} (2^-k - 2) B_{k+1} / (k (k+1) a^k),
# a = nu/2, also 1/(4a) - 1/(96 a^3) + 1/(320 a^5) - 17/(7168 a^7) + 31/(9216 a^9) (Rest < 1e-16 relativ).
#' @keywords internal
#' @noRd
.cop_t_c0 <- function(nu) {
  if (nu <= 64) return(.sl_lgamma((nu + 2) / 2) + .sl_lgamma(nu / 2) - 2 * .sl_lgamma((nu + 1) / 2))
  a <- nu / 2; ia2 <- 1 / (a * a)
  ((((31 / 9216 * ia2 - 17 / 7168) * ia2 + 1 / 320) * ia2 - 1 / 96) * ia2 + 1 / 4) / a
}

# t-Copula per Profil-Likelihood in nu (statt Nelder-Mead in beiden Parametern; die Likelihood ist in nu sehr
# flach). Für festes nu hängt die Log-Likelihood nur über x = qt(u, nu), y = qt(v, nu) von nu ab; das Maximum in
# rho (Variable atanh rho in [-20, 20], Brent mit tol 1e-10) braucht daher nur eine qt-Auswertung je nu.
# Raster nu = 2 + 2^k, k = -4 ... 12, und nu = Inf (Grenzfall Gauss-Copula, Dichte .cop_g_ll); um den besten
# Rasterpunkt Brent in log(nu - 2) zwischen den Nachbarn (unten bis 2^-4 e^-30), am oberen Ende in s = 1/nu auf
# [0, 1/(2 + 2^11)]. Ergebnis: bester ausgewerteter Punkt c(atanh rho, nu, -loglik).
#' @keywords internal
#' @noRd
.cop_fit_t <- function(u, v) {
  # seit 1.6.0 ganz im Kern (sl_tcop_fit, qt auf mehreren Threads); NULL nur bei einer nicht endlichen Auswertung
  # oder einer Warnung von qt: dann wie bisher in R (gleiche Meldungen)
  if (is.double(u) && is.double(v) && length(u) == length(v) && length(u) >= 1L &&
      !is.null(r <- .Call(C_sl_tcop_fit, u, v, .sl_nthreads()))) return(r)
  best <- c(0, Inf, Inf)
  prof <- function(nu) {
    if (is.infinite(nu)) {
      x <- .sl_qnorm(u); y <- .sl_qnorm(v); x2 <- x^2; y2 <- y^2
      g <- function(th) { s <- sum(.cop_g_ll(tanh(th), x, y, x2, y2)); if (!is.finite(s)) 1e10 else -s }
    } else {
      x <- .sl_qt(u, nu); y <- .sl_qt(v, nu); x2 <- x^2; y2 <- y^2
      B <- (nu + 1) / 2 * (log1p(x2 / nu) + log1p(y2 / nu)); c0 <- .cop_t_c0(nu)
      g <- function(th) { s <- sum(.cop_t_ll(tanh(th), nu, c0, x, y, x2, y2, B)); if (!is.finite(s)) 1e10 else -s }
    }
    o <- .sl_optimize(g, c(-20, 20), tol = 1e-10)
    if (o$objective < best[3]) best <<- c(o$minimum, nu, o$objective)
    o$objective
  }
  nus <- c(2 + 2^(-4:12), Inf); K <- length(nus)
  f <- vapply(nus, prof, 0)
  k <- which.min(f)
  if (k >= K - 1L) {
    .sl_optimize(function(s) prof(if (s == 0) Inf else 1 / s), c(0, 1 / nus[K - 2L]), tol = 1e-9)
  } else {
    lo <- if (k == 1L) log(nus[1] - 2) - 30 else log(nus[k - 1L] - 2)
    .sl_optimize(function(t2) prof(2 + exp(t2)), c(lo, log(nus[k + 1L] - 2)), tol = 1e-6)
  }
  best
}

#' Tail-Koeffizienten einer Copula (unten, oben)
#' @keywords internal
#' @noRd
.cop_lambda <- function(family, par) {
  rot <- sub("^[a-z]+_?", "", family); base <- sub("_.*$", "", family)
  lam <- switch(base,
    gaussian = c(0, 0), frank = c(0, 0),
    t = rep(2 * .sl_pt(-sqrt((par[2] + 1) * (1 - par[1]) / (1 + par[1])), par[2] + 1), 2),
    clayton = c(2^(-1 / par[1]), 0),
    gumbel = c(0, 2 - 2^(1 / par[1])))
  if (rot == "180") lam <- rev(lam)
  if (rot %in% c("90", "270")) lam <- c(0, 0)
  stats::setNames(lam, c("lower", "upper"))
}

# ── Familien im Kern (seit 1.6.6; core/slc_cop.h) ──
# Nummern der Familien im Kern (eigene Nummern, nicht die von VineCopula); neue Familien nur über den Kern
.COP_FAM <- c(independence = 0L, gaussian = 1L, t = 2L, clayton = 3L, gumbel = 4L, frank = 5L, joe = 6L,
              galambos = 7L, tawn1 = 8L, tawn2 = 9L)
.COP_NEU <- c("joe", "galambos", "tawn1", "tawn2")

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

# Standardliste nach dem Vorzeichen von tau (seit 1.6.6 mit Joe, Galambos, tawn1, tawn2); die
# bisherigen sieben Namen stehen vorn in der Reihenfolge bis 1.6.5
.cop_default <- function(tau) {
  if (tau >= 0) c("gaussian", "t", "clayton", "gumbel", "frank", "joe", "galambos", "tawn1", "tawn2",
                  "clayton_180", "gumbel_180", "joe_180", "galambos_180", "tawn1_180", "tawn2_180")
  else c("gaussian", "t", "frank", "clayton_90", "clayton_270", "gumbel_90", "gumbel_270", "joe_90", "joe_270",
         "galambos_90", "galambos_270", "tawn1_90", "tawn1_270", "tawn2_90", "tawn2_270")
}

# Auswahlkriterium "aic" (Standard) oder "bic"
.cop_criterion <- function(criterion, fn) {
  if (identical(criterion, c("aic", "bic"))) return("aic")
  chk_choice(criterion, fn, "criterion", c("aic", "bic"))
  criterion
}

# Kern-Auswertungen für Tests und die Vine-Copulas: what wie core/slc_cop.h (0 Log-Dichte, 1 h1(u | v), 2 h2(v | u),
# 3 h1^-1, 4 h2^-1, 5 Verteilung); par Länge 1 oder 2
.cop_par2 <- function(par) { p <- c(as.numeric(par), 0, 0)[1:2]; p[is.na(p)] <- 0; p }
.cop_eval <- function(family, par, u, v, what) {
  cd <- .cop_code(family)
  .Call(C_sl_cop_eval, cd[1], cd[2], .cop_par2(par), as.numeric(u), as.numeric(v), as.integer(what), .sl_nthreads())
}
.cop_tau <- function(family, par) { cd <- .cop_code(family); .Call(C_sl_cop_tau, cd[1], cd[2], .cop_par2(par)) }
.cop_tau_par <- function(family, tau, par2 = 0) {
  cd <- .cop_code(family); .Call(C_sl_cop_tau_par, cd[1], cd[2], as.numeric(tau), .cop_par2(c(0, par2)))
}
.cop_tail <- function(family, par) { cd <- .cop_code(family); .Call(C_sl_cop_tail, cd[1], cd[2], .cop_par2(par)) }
.cop_fit_core <- function(family, u, v) {
  cd <- .cop_code(family); .Call(C_sl_cop_fit, cd[1], cd[2], as.numeric(u), as.numeric(v), .sl_nthreads())
}
.cop_indep_test <- function(n, tau) .Call(C_sl_cop_indep_test, as.numeric(n), as.numeric(tau))
# Auswahl im Kern (sl_cop_select): list(Matrix je Kandidat par1, par2, nll, k, aic, bic, edge, flag; best 1-basiert)
.cop_select <- function(families, u, v, criterion = "aic") {
  cd <- vapply(families, .cop_code, integer(2), USE.NAMES = FALSE)
  .Call(C_sl_cop_select, cd[1, ], cd[2, ], match(criterion, c("aic", "bic")) - 1L, as.numeric(u), as.numeric(v),
        .sl_nthreads())
}

# Familien von copula_fit: NULL oder Textvektor nicht leerer Namen ohne NA, mindestens einer (seit 1.6.4)
.e4_families <- function(families, fn) {
  if (!is.null(families)) .e4_names(families, fn, "families", no_date = FALSE)
  invisible(families)
}

#' Copulas an zwei Reihen anpassen
#'
#' Passt mehrere bivariate Copula-Familien an zwei Reihen (z. B.
#' Periodenrenditen zweier Anlagen) an und vergleicht sie per AIC.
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
#' (\eqn{\theta} bis 60 bzw. \eqn{\pm 60}), gibt die Funktion einen Hinweis;
#' Schaetzung, Log-Likelihood und AIC dieser Familie sind dann unzuverlaessig.
#' Andere Programme begrenzen die Parameter frueher (VineCopula: Clayton 28,
#' Gumbel 17, Frank \eqn{\pm 35}, Joe 30), weil ihre Formeln darueber
#' ueberlaufen; SimLev rechnet Dichten und h-Funktionen im Logarithmus und
#' bleibt bis 60 stabil. Bei so starker Abhaengigkeit sind die Reihen fast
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
#' \eqn{(\log(\theta - 1), \psi)} auf \eqn{[\log 10^{-5}, \log 60] \times
#' [0.05, 1]} (untere Grenze: darunter passt sich die
#' Tawn-Copula an einzelne Randbeobachtungen an) mit zwei Starts aus der Gumbel-Copula derselben Rotation (der
#' bessere Endpunkt zaehlt; die Gumbel-Loesung mit \eqn{\psi = 1}, wenn sie
#' besser ist). Galambos und Gumbel liegen im AIC oft dicht beieinander (beide
#' Extremwert-Copulas). Der Randhinweis gilt auch fuer diese Familien.
#' \code{tawn1}/\code{tawn2} entsprechen den Tawn-Typen 1/2 des R-Pakets
#' VineCopula (Zuordnung nicht am Paket geprueft); rvinecopulib und
#' pyvinecopulib schaetzen eine Tawn-Copula mit drei Parametern.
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
#'   = Auswahl nach dem Vorzeichen von Kendalls Tau: bei Tau >= 0
#'   \code{gaussian}, \code{t}, \code{clayton}, \code{gumbel}, \code{frank},
#'   \code{joe}, \code{galambos}, \code{tawn1}, \code{tawn2},
#'   \code{clayton_180}, \code{gumbel_180}, \code{joe_180},
#'   \code{galambos_180}, \code{tawn1_180}, \code{tawn2_180}; sonst
#'   \code{gaussian}, \code{t}, \code{frank} und \code{clayton},
#'   \code{gumbel}, \code{joe}, \code{galambos}, \code{tawn1}, \code{tawn2}
#'   je mit \code{_90} und \code{_270}. \code{"all"} (allein) ist dieselbe
#'   Liste. Bis 1.6.5 enthielt die Standardliste nur die ersten sieben Namen
#'   (ohne Joe, Galambos, Tawn); deren Zeilen sind unveraendert. Rotationen
#'   gibt es nicht fuer die radialsymmetrischen Gauss-, t- und Frank-Copulas;
#'   andere Namen sind ein Fehler, ebenso eine konstante Reihe.
#'   Seit 1.6.4 nicht leer.
#' @param criterion Sortierung der Tabelle (seit 1.6.6): \code{"aic"}
#'   (Standard, wie bisher) oder \code{"bic"}. Die Spalten \code{aic} und
#'   \code{bic} stehen immer beide in der Tabelle.
#' @return data.frame mit einer Zeile je Familie, aufsteigend nach \code{criterion}
#'   sortiert (erste Zeile = beste Familie; Gleichstand: die Reihenfolge von
#'   \code{families}): \code{family}, \code{par1}
#'   (Korrelation bei Gauss/t, sonst \eqn{\theta} bzw. \eqn{\delta} bei
#'   Galambos), \code{par2}
#'   (Freiheitsgrade der t-Copula, hoechstens 500; \eqn{\psi} bei
#'   \code{tawn1}/\code{tawn2}; sonst \code{NA}),
#'   \code{loglik}, \code{aic}, \code{bic}, \code{lambda_lower},
#'   \code{lambda_upper} (implizite Tail-Koeffizienten der Copula, Anteile
#'   0 bis 1; fuer die um 90/270 Grad rotierten Familien 0). Attribute
#'   \code{tau} (Kendalls Tau) und \code{n} (Anzahl Paare).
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
copula_fit <- function(x, y, families = NULL, criterion = c("aic", "bic")) {
  .e4_vec(x, "copula_fit", "x"); .e4_vec(y, "copula_fit", "y")                  # seit 1.6.4
  .e4_families(families, "copula_fit")
  if (length(x) != length(y)) stop(chk_msg("m.copula_fit", length(x), length(y)))
  ok <- is.finite(x) & is.finite(y); x <- x[ok]; y <- y[ok]
  n <- length(x)
  if (n < 20) stop(chk_msg("c.m_copula_fit"))
  # seit 1.6.6: Joe, Galambos, tawn1, tawn2 mit Rotationen; "all" allein = Liste
  # nach dem Vorzeichen von tau (wie NULL); criterion sortiert die Tabelle
  crit <- .cop_criterion(criterion, "copula_fit")
  alle <- identical(families, "all")
  if (!is.null(families) && !alle) {
    if (any(families == "all")) stop(chk_msg("co1.copula_fit_all"))
    bad <- !.cop_name_ok(families)
    if (any(bad)) stop(chk_msg("co1.copula_fit_familie", paste0("'", families[bad], "'", collapse = ", ")))
  }
  u <- .pobs(x); v <- .pobs(y)
  tau <- .kendall(x, y)
  if (!is.finite(tau)) stop(chk_msg("c.m_copula_fit_3"))
  if (is.null(families) || alle) families <- .cop_default(tau)
  # Startwert rho0 = sin(pi tau / 2) entfällt (t-Copula per Profil-Likelihood, .cop_fit_t)
  fit1 <- function(fam) {
    base <- sub("_.*$", "", fam)
    if (base %in% .COP_NEU) {                                   # seit 1.6.6 im Kern (core/slc_cop.cpp)
      cd <- .cop_code(fam)
      r <- .Call(C_sl_cop_fit, cd[1], cd[2], u, v, .sl_nthreads())
      res <- list(par = c(r[1], if (base %in% c("tawn1", "tawn2")) r[2] else NA), nll = r[3], k = r[4],
                  edge = r[7] != 0)
      if (isTRUE(res$edge)) message(chk_msg("c.cop_rand", "copula_fit", fam, format(res$par[1], digits = 6)))
      return(data.frame(family = fam, par1 = res$par[1], par2 = res$par[2], loglik = -res$nll,
                        aic = 2 * res$k + 2 * res$nll, bic = log(n) * res$k + 2 * res$nll,
                        lambda_lower = r[9], lambda_upper = r[10], stringsAsFactors = FALSE))
    }
    f <- function(p) -.cop_ll(fam, p, u, v)
    res <- switch(base,
      # seit 1.6.5 ueber atanh rho in [-20, 20] wie die t-Copula (Brent, tol 1e-10), ohne die Schranke 0,995
      gaussian = { o <- .sl_optimize(function(th) f(tanh(th)), c(-20, 20), tol = 1e-10)
                   # seit 1.6.5: Hinweis bei |rho| bis auf 1e-12 an 1 (Log-Likelihood dort Rundungsergebnis)
                   list(par = c(tanh(o$minimum), NA), nll = o$objective, k = 1, edge = 1 - abs(tanh(o$minimum)) <= 1e-12) },
      t = {                                                     # Profil-Likelihood in nu
        o <- .cop_fit_t(u, v)
        # seit 1.6.6: nu > 500 (auch Inf) -> Zeile an den gezeigten Parametern
        # (rho, 500) neu bewertet; bis 1.6.5 galten loglik, AIC und BIC fuer das gefundene nu
        nll <- if (isTRUE(o[2] > 500)) -.cop_ll(fam, c(tanh(o[1]), 500), u, v) else o[3]
        list(par = c(tanh(o[1]), min(o[2], 500)), nll = nll, k = 2, edge = 1 - abs(tanh(o[1])) <= 1e-12)
      },
      clayton = { o <- .sl_optimize(function(lt) f(exp(lt)), c(log(1e-4), log(60))); list(par = c(exp(o$minimum), NA), nll = o$objective, k = 1,
                                                                                            edge = o$minimum > log(60) - 1e-3 * (log(60) - log(1e-4))) },
      gumbel = { o <- .sl_optimize(function(lt) f(1 + exp(lt)), c(log(1e-5), log(60))); list(par = c(1 + exp(o$minimum), NA), nll = o$objective, k = 1,
                                                                                             edge = o$minimum > log(60) - 1e-3 * (log(60) - log(1e-5))) },
      frank = { o <- .sl_optimize(function(th) f(th), c(-60, 60)); list(par = c(o$minimum, NA), nll = o$objective, k = 1,
                                                                         edge = abs(o$minimum) > 60 - 1e-3 * 120) })
    # seit 1.6.5: Hinweis, wenn der Parameter am Rand starker Abhaengigkeit des Suchbereichs liegt
    if (isTRUE(res$edge)) message(chk_msg("c.cop_rand", "copula_fit", fam, format(res$par[1], digits = 6)))
    lam <- .cop_lambda(fam, res$par)
    data.frame(family = fam, par1 = res$par[1], par2 = res$par[2], loglik = -res$nll,
               aic = 2 * res$k + 2 * res$nll, bic = log(n) * res$k + 2 * res$nll,
               lambda_lower = lam[1], lambda_upper = lam[2], stringsAsFactors = FALSE)
  }
  out <- do.call(rbind, lapply(families, fit1))
  out <- out[order(out[[crit]]), , drop = FALSE]; rownames(out) <- NULL
  attr(out, "tau") <- tau; attr(out, "n") <- n
  out
}

#' Empirische Tail-Abhaengigkeit und Exceedance-Korrelationen
#'
#' Misst fuer zwei Reihen (z. B. Periodenrenditen), wie oft extreme Werte
#' gemeinsam auftreten, ohne ein Copula-Modell anzunehmen:
#' \deqn{\hat\lambda_L(q) = \frac{\#\{R_i \le q (n + 1), S_i \le q (n + 1)\}}{n q}, \quad
#'       \hat\lambda_U(q) = \frac{\#\{n + 1 - R_i \le q (n + 1), n + 1 - S_i \le q (n + 1)\}}{n q}}
#' mit den Raengen \eqn{R_i, S_i} (Mittel bei Bindungen). Seit 1.6.5 sind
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
  ok <- is.finite(x) & is.finite(y); x <- x[ok]; y <- y[ok]; n <- length(x)
  if (n < 2) stop(chk_msg("c.m_tail_dependence_2"))
  u <- rank(x, ties.method = "average"); v <- rank(y, ties.method = "average")   # seit 1.6.5 Raenge
  do.call(rbind, lapply(q, function(p) {
    r <- .tail_dep_core(x, y, u, v, n, p)
    data.frame(q = p, lower = r[[1L]], upper = r[[2L]], exceed_lower = r[[3L]], exceed_upper = r[[4L]],
               n_lower = r[[5L]], n_upper = r[[6L]])
  }))
}

# Kern von tail_dependence fuer ein p auf endlichen Paaren (seit 1.6.4): je Reihe ein quantile() fuer p und
# 1 - p (dieselben Ordnungsstatistiken wie zwei Einzelaufrufe; die Quantile gehen nur in Vergleiche ein), ohne
# data.frame. Liste lower, upper, exceed_lower, exceed_upper, n_lower, n_upper.
# Seit 1.6.5 u, v Raenge (Mittel bei Bindungen) und beide Raender spiegelbildlich: unten
# Rang <= q (n + 1), oben n + 1 - Rang <= q (n + 1) (Toleranz 1e-7 gegen Rundung; Raenge sind Vielfache von 0,5);
# bis 1.6.4 oben u > 1 - q, eine Grenzbeobachtung weniger als unten. Teiler n q wie bisher.
.tail_dep_core <- function(x, y, u, v, n, p) {
  ec <- function(s) if (sum(s) >= 8 && .sl_sd(x[s]) > 0 && .sl_sd(y[s]) > 0) .sl_cor(x[s], y[s]) else NA_real_
  cq <- p * (n + 1) + 1e-7
  lo <- u <= cq & v <= cq; hi <- (n + 1 - u) <= cq & (n + 1 - v) <= cq
  qx <- stats::quantile(x, c(p, 1 - p), names = FALSE); qy <- stats::quantile(y, c(p, 1 - p), names = FALSE)
  el <- x <= qx[1L] & y <= qy[1L]; eh <- x >= qx[2L] & y >= qy[2L]
  list(sum(lo) / (n * p), sum(hi) / (n * p), ec(el), ec(eh), sum(lo), sum(hi))
}

# tail_dependence(x, y, p)[, c("lower", "upper", "exceed_lower")] als Liste fuer ein mit chk_num1 geprueftes p in
# Schleifen (dependence_validate, dependence_analysis; x, y Zahlenvektoren): gleiche Filterung und Meldung ohne
# data.frame. Ein p mit dim (1 x 1-Matrix) laeuft wie bisher ueber tail_dependence (dortige Meldung).
.tail_dep_fun <- function(p) {
  if (!is.null(dim(p))) return(function(x, y) { td <- tail_dependence(x, y, p); list(td$lower, td$upper, td$exceed_lower) })
  p <- p[[1L]]                                                   # wie lapply(q, ...) in tail_dependence
  function(x, y) {
    ok <- is.finite(x) & is.finite(y); x <- x[ok]; y <- y[ok]; n <- length(x)
    if (n < 2) stop(chk_msg("c.m_tail_dependence_2"))
    .tail_dep_core(x, y, rank(x, ties.method = "average"), rank(y, ties.method = "average"), n, p)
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
#' C-Bibliothek von SimLev, notfalls Momentschaetzer), danach die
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
#' (seit 1.0.0).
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
#'   DCC-Parameter haengen in den letzten Stellen (etwa ab der 7.) von der
#'   Einheit ab.
#' @return Liste mit \code{a}, \code{b} (DCC-Parameter), \code{loglik}
#'   (Korrelationsteil der Quasi-Log-Likelihood), \code{correlation} (Matrix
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
  flat <- which(apply(Z, 2, .sl_sd) == 0)
  if (length(flat)) stop(chk_msg("c.m_dependence_dcc_2", paste0("'", nm[flat], "'", collapse = ", ")))
  Qb <- .sl_cor(Z)
  # (nahezu) perfekt korrelierte Reihen: Qbar und damit R_t sind singulaer
  ev <- .sl_eigen_sym(Qb, only.values = TRUE)$values
  if (min(ev) < 1e-8) {
    C0 <- Qb; diag(C0) <- 0; ij <- which(abs(C0) == max(abs(C0)), arr.ind = TRUE)[1, ]
    stop(chk_msg("c.m_dependence_dcc_4", nm[ij[1]], nm[ij[2]], sprintf("%.6f", Qb[ij[1], ij[2]])))
  }
  # Stufe 2 ganz in C: s = 0.999 plogis(th1), a = s plogis(th2), b = s - a; Start
  # (qlogis(0.98/0.999), qlogis(0.03/0.98)); BFGS mit analytischem
  # Gradienten (bis 1.1.0 Nelder-Mead, maxit 2000, reltol 1e-10); deterministisch
  o <- .sl_dcc_fit(Z, Qb)
  p <- c(o$a, o$b)
  fl <- .sl_dcc_filter(Z, p[1], p[2], Qb, TRUE)
  if (!isTRUE(fl$ok)) stop(chk_msg("c.m_dependence_dcc_3"))
  pn <- utils::combn(nm, 2, paste, collapse = " ~ ")
  C <- fl$R; colnames(C) <- pn
  list(a = p[1], b = p[2], loglik = -o$nll, correlation = C, pairs = pn,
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
    qs <- stats::quantile(cv, seq(0, 1, length.out = n_regimes + 1L), na.rm = TRUE, names = FALSE)
    inner <- qs[-c(1, length(qs))]; u <- sort(unique(cv[is.finite(cv)]))
    # Jede innere Grenze q trennt wie der naechste Datenwert >= q oberhalb des
    # Minimums; Grenzen mit gleicher Trennung entfallen, und eine Grenze auf dem
    # Minimum (diskrete Zustaende wie 1/2) wird auf diesen Datenwert gelegt.
    # So bleibt kein Regime leer; bei stetigen Daten aendert sich nichts.
    br <- if (length(u) < 2 || !length(inner)) numeric(0) else {
      b <- vapply(inner, function(q) u[-1][which(u[-1] >= q)[1]], 0)
      ifelse(inner > u[1], inner, b)[!duplicated(b)]
    }
    breaks <- c(-Inf, br, Inf)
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
  f <- cut(cv, breaks, labels = lab, right = FALSE)
  list(regime = f, breaks = breaks)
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

#' Korrelationen je Regime fuer alle Paare (Pearson, Spearman) als Matrix
#' @keywords internal
#' @noRd
.dep_reg_cor <- function(X, reg, levels, pairs, rank = FALSE) {
  vapply(levels, function(l) {
    s <- which(reg == l)
    if (length(s) < 10) return(rep(NA_real_, nrow(pairs)))
    Y <- X[s, , drop = FALSE]; if (rank) Y <- apply(Y, 2, rank)
    C <- suppressWarnings(.sl_cor(Y))
    C[pairs]
  }, numeric(nrow(pairs)))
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
#'   Regime ab 40 Perioden).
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
#'     \item{returns}{data.frame mit \code{date} (Periodenende), den
#'       Log-Renditen der Anlagen (Anteile je Periode) und den verzoegerten
#'       Zustandsvariablen.}
#'     \item{correlation}{Liste der Matrizen \code{pearson},
#'       \code{spearman}, \code{kendall}.}
#'     \item{pairs}{data.frame je Paar: \code{pair}, \code{pearson},
#'       \code{spearman}, \code{kendall}, je Wert von \code{quantiles}
#'       \code{lambda_lower_}q und \code{lambda_upper_}q (z. B.
#'       \code{lambda_lower_0.05}); mit
#'       \code{copulas = TRUE} zusaetzlich \code{copula} (beste Familie nach
#'       AIC), \code{copula_lambda_lower}, \code{copula_lambda_upper},
#'       \code{t_rho}, \code{t_nu} (Parameter der t-Copula).}
#'     \item{tail}{Ergebnis von [tail_dependence()] je Paar (Spalte
#'       \code{pair}) und Quantil.}
#'     \item{copulas}{Benannte Liste der [copula_fit()]-Tabellen je Paar oder
#'       \code{NULL}.}
#'     \item{rolling}{data.frame mit \code{date} und der rollierenden
#'       Korrelation je Paar (\code{NULL}, wenn die Historie nicht laenger als
#'       \code{window} ist).}
#'     \item{dcc}{Ergebnis von [dependence_dcc()] oder \code{NULL}.}
#'     \item{conditional}{Liste je Zustandsvariable: data.frame je Paar und
#'       Regime mit \code{n}, \code{vol_1}, \code{vol_2} (annualisierte
#'       Volatilitaet der Log-Renditen als Anteil), \code{pearson},
#'       \code{spearman}, \code{kendall}, \code{lambda_lower},
#'       \code{lambda_upper}, \code{exceed_lower} (bei \code{tail_q}),
#'       \code{t_rho}, \code{t_nu}, \code{copula},
#'       \code{copula_lambda_lower} und mit Bootstrap \code{pearson_lo},
#'       \code{pearson_hi} (90-%-Intervall).}
#'     \item{regimes}{Liste je Zustandsvariable: \code{regime}, \code{n},
#'       \code{mean_state} (mittlerer Zustand im Regime).}
#'     \item{differences}{data.frame (oder \code{NULL}): oberstes minus
#'       unterstes Regime je Paar und Zustandsvariable, \code{diff_pearson},
#'       \code{diff_spearman} mit 95-%-Bootstrap-Intervall
#'       (\code{lo_}, \code{hi_}) und zweiseitigem p-Wert (\code{p_}).}
#'   }
#'   sowie \code{assets}, \code{conditions}, \code{frequency}, \code{ppy}
#'   (Perioden je Jahr, aus den Daten), \code{window}, \code{block},
#'   \code{B}, \code{tail_q}. Methoden \code{print} und \code{plot}.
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
#' @export
dependence_analysis <- function(data, assets, conditions = NULL, frequency = c("week", "day", "month"),
                                quantiles = c(0.05, 0.10), breaks = NULL, n_regimes = 3L, window = NULL,
                                dcc = TRUE, copulas = TRUE, B = 499L, block = NULL, tail_q = 0.10, seed = NULL) {
  frequency <- match.arg(frequency)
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
  ppy <- (n - 1) / (as.numeric(rd$date[n] - rd$date[1]) / 365.25)
  window <- window %||% max(10L, round(ppy))
  cors <- list(pearson = .sl_cor(X), spearman = .sl_cor(X, method = "spearman"),
               kendall = .kendall(X))
  pidx <- t(utils::combn(length(assets), 2)); pn <- apply(pidx, 1, function(p) paste(assets[p], collapse = " ~ "))
  tails <- lapply(seq_len(nrow(pidx)), function(i) cbind(pair = pn[i], tail_dependence(X[, pidx[i, 1]], X[, pidx[i, 2]], quantiles)))
  cops <- if (copulas) lapply(seq_len(nrow(pidx)), function(i) copula_fit(X[, pidx[i, 1]], X[, pidx[i, 2]])) else NULL
  if (!is.null(cops)) names(cops) <- pn
  ptab <- data.frame(pair = pn, pearson = cors$pearson[pidx], spearman = cors$spearman[pidx], kendall = cors$kendall[pidx],
                     stringsAsFactors = FALSE)
  for (q in quantiles) {
    ptab[[sprintf("lambda_lower_%g", q)]] <- vapply(tails, function(t) t$lower[t$q == q], 0)
    ptab[[sprintf("lambda_upper_%g", q)]] <- vapply(tails, function(t) t$upper[t$q == q], 0)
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
    roll <- data.frame(date = rd$date)
    for (i in seq_len(nrow(pidx))) {
      x <- X[, pidx[i, 1]]; y <- X[, pidx[i, 2]]
      cv <- .roll_cov(x, y, window); vx <- .roll_var(x, window); vy <- .roll_var(y, window)
      roll[[pn[i]]] <- cv / sqrt(pmax(vx * vy, 1e-300))
    }
  }
  dc <- if (dcc && n >= 100) tryCatch(dependence_dcc(X), error = function(e) { message("DCC nicht gesch\u00e4tzt: ", conditionMessage(e)); NULL }) else NULL
  # bedingte Analyse
  cond <- diffs <- regimes <- NULL
  if (length(conditions)) {
    if (is.null(block)) {
      # seit 1.6.5: Anlage ohne Schwankung -> klare Meldung (bis 1.6.4 je Sprache anders)
      flat <- assets[vapply(seq_along(assets), function(j) !isTRUE(.sl_sd(X[, j]) > 0), TRUE)]
      if (length(flat)) chk_stop("c.dep_konstant", fn, paste0("'", flat, "'", collapse = ", "))
      bl <- vapply(seq_len(nrow(pidx)), function(i) {
        x <- scale(X[, pidx[i, 1]])[, 1]; y <- scale(X[, pidx[i, 2]])[, 1]; .pw_block(x * y)[["stationary"]] }, 0)
      block <- min(max(2, max(bl)), n / 10)
    }
    cond <- list(); diffs <- list(); regimes <- list(); td_fun <- .tail_dep_fun(tail_q)
    for (cn in conditions) {
      cv <- rd[[cn]]; keep <- which(is.finite(cv))
      if (length(keep) < 30) { warning(chk_msg("c.m_dependence_analysis", cn)); next }
      rg <- .dep_regimes(cv[keep], breaks[[cn]], n_regimes)
      lv <- levels(rg$regime); Xk <- X[keep, , drop = FALSE]; rk <- rg$regime
      regimes[[cn]] <- data.frame(regime = lv, n = as.integer(table(rk)[lv]),
                                  mean_state = vapply(lv, function(l) mean(cv[keep][rk == l]), 0))
      rows <- list()
      for (i in seq_len(nrow(pidx))) for (l in lv) {
        s <- which(rk == l); x <- Xk[s, pidx[i, 1]]; y <- Xk[s, pidx[i, 2]]
        td <- if (length(s) >= 20) td_fun(x, y) else NULL     # seit 1.6.4 ohne data.frame
        fams <- if (length(s) >= 2 && isTRUE(.kendall(x, y) < 0)) c("t", "gaussian", "clayton_90", "clayton_270")
                else c("t", "gaussian", "clayton", "gumbel")
        tc <- if (copulas && length(s) >= 40) tryCatch(copula_fit(x, y, fams), error = function(e) NULL) else NULL
        tt <- if (!is.null(tc)) tc[tc$family == "t", ] else NULL
        rows[[length(rows) + 1L]] <- data.frame(
          pair = pn[i], regime = l, n = length(s),
          vol_1 = .sl_sd(x) * sqrt(ppy), vol_2 = .sl_sd(y) * sqrt(ppy),
          pearson = if (length(s) >= 10) .sl_cor(x, y) else NA_real_,
          spearman = if (length(s) >= 10) .sl_cor(x, y, method = "spearman") else NA_real_,
          kendall = if (length(s) >= 10) .kendall(x, y) else NA_real_,
          lambda_lower = if (!is.null(td)) td[[1L]] else NA_real_, lambda_upper = if (!is.null(td)) td[[2L]] else NA_real_,
          exceed_lower = if (!is.null(td)) td[[3L]] else NA_real_,
          t_rho = if (!is.null(tt) && nrow(tt)) tt$par1 else NA_real_, t_nu = if (!is.null(tt) && nrow(tt)) tt$par2 else NA_real_,
          copula = if (!is.null(tc)) tc$family[1] else NA_character_,
          copula_lambda_lower = if (!is.null(tc)) tc$lambda_lower[1] else NA_real_,
          stringsAsFactors = FALSE)
      }
      ct <- do.call(rbind, rows)
      if (B > 0 && length(lv) >= 2) {
        nk <- nrow(Xk)
        # seed = NULL -> einmal k aus G (beim ersten Bootstrap), dann je Zustand wie seed = k
        if (is.null(seed)) seed <- .sl_next_seed()
        S <- .sl_main_stream(seed, "dependence_analysis")
        boot <- lapply(seq_len(B), function(b) {
          idx <- .sl_boot_idx_stationary(nk, nk, block, stream = S)
          list(p = .dep_reg_cor(Xk[idx, , drop = FALSE], rk[idx], lv, pidx),
               s = .dep_reg_cor(Xk[idx, , drop = FALSE], rk[idx], lv, pidx, rank = TRUE))
        })
        bp <- simplify2array(lapply(boot, `[[`, "p")); bs <- simplify2array(lapply(boot, `[[`, "s"))
        if (length(dim(bp)) == 2) { bp <- array(bp, c(1, dim(bp))); bs <- array(bs, c(1, dim(bs))) }
        ci <- function(A, i, j) stats::quantile(A[i, j, ], c(0.05, 0.95), na.rm = TRUE, names = FALSE)
        ct$pearson_lo <- ct$pearson_hi <- NA_real_
        for (r in seq_len(nrow(ct))) { i <- match(ct$pair[r], pn); j <- match(ct$regime[r], lv)
          q <- ci(bp, i, j); ct$pearson_lo[r] <- q[1]; ct$pearson_hi[r] <- q[2] }
        dl <- lapply(seq_along(pn), function(i) {
          est_p <- ct$pearson[ct$pair == pn[i] & ct$regime == lv[length(lv)]] - ct$pearson[ct$pair == pn[i] & ct$regime == lv[1]]
          est_s <- ct$spearman[ct$pair == pn[i] & ct$regime == lv[length(lv)]] - ct$spearman[ct$pair == pn[i] & ct$regime == lv[1]]
          dp <- bp[i, length(lv), ] - bp[i, 1, ]; ds <- bs[i, length(lv), ] - bs[i, 1, ]
          pv <- function(dd) { dd <- dd[is.finite(dd)]; min(1, 2 * min(mean(dd <= 0), mean(dd >= 0))) }
          data.frame(pair = pn[i], condition = cn, from = lv[1], to = lv[length(lv)],
                     diff_pearson = est_p, lo_pearson = stats::quantile(dp, 0.025, na.rm = TRUE, names = FALSE),
                     hi_pearson = stats::quantile(dp, 0.975, na.rm = TRUE, names = FALSE), p_pearson = pv(dp),
                     diff_spearman = est_s, lo_spearman = stats::quantile(ds, 0.025, na.rm = TRUE, names = FALSE),
                     hi_spearman = stats::quantile(ds, 0.975, na.rm = TRUE, names = FALSE), p_spearman = pv(ds),
                     stringsAsFactors = FALSE)
        })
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
  type <- match.arg(type)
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
.qr_scale <- function(X, intercept) {
  p <- ncol(X); m <- numeric(p); s <- rep(1, p)
  for (j in seq_len(p)) {
    if (intercept && j == 1L) next
    v <- X[, j]
    if (intercept) m[j] <- mean(v)
    sj <- .sl_sd(v)
    s[j] <- if (is.finite(sj) && sj > 0) sj else max(abs(v))
  }
  Z <- X
  for (j in seq_len(p)) if (!(intercept && j == 1L)) Z[, j] <- (X[, j] - m[j]) / s[j]
  list(Z = Z, m = m, s = s)
}
# Rueckrechnung: Steigung g_j / s_j, Konstante g_0 - sum(g_j m_j / s_j)
.qr_unscale <- function(g, sx, intercept) {
  b <- g / sx$s
  if (intercept && length(g) > 1L) b[1L] <- g[1L] - sum(b[-1L] * sx$m[-1L])
  b
}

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
#'   empirische \eqn{\tau}-Quantil von \code{y}. Zeilen mit nicht endlichen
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
  sc <- max(.sl_sd(y), 1e-12)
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
#' stationaerem Block-Bootstrap der Perioden.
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
  frequency <- match.arg(frequency)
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
  # seit 1.6.5: Bootstrap auf denselben zentrierten/skalierten Treibern wie die Punktschaetzung (Mittel und
  # Standardabweichung der ganzen Stichprobe), Start bei der umgerechneten Punktschaetzung, Ergebnis zurueckgerechnet
  sx <- .qr_scale(X1, TRUE); Z1 <- sx$Z; storage.mode(Z1) <- "double"
  g0 <- est; if (nrow(est) > 1L) for (k in seq_len(ncol(est))) {
    g0[-1L, k] <- est[-1L, k] * sx$s[-1L]; g0[1L, k] <- est[1L, k] + sum(est[-1L, k] * sx$m[-1L]) }
  qfit <- function(yb, Xb, k)                                   # Bootstrap: Start bei der Punktschaetzung
    .qr_unscale(as.numeric(.quantile_reg_core(yb, Xb, quantiles[k], g0[, k], max(.sl_sd(yb), 1e-12), 1e-10, 2000L)), sx, TRUE)
  terms <- c("(Intercept)", drivers)
  se <- lo <- hi <- matrix(NA_real_, nrow(est), ncol(est))
  n_failed <- 0L
  if (B > 0) {
    block <- block %||% min(max(2, .pw_block(abs(y - mean(y)))[["stationary"]]), n / 10)
    S <- .sl_main_stream(seed, "tail_regression")                                  # Hauptstrom
    bs <- lapply(seq_len(B), function(b) { idx <- .sl_boot_idx_stationary(n, n, block, stream = S)
      yb <- y[idx]; Xb <- Z1[idx, , drop = FALSE]
      # z. B. Treiber in der Stichprobe konstant -> singulaer: Wiederholung als NA
      tryCatch(vapply(seq_along(quantiles), function(k) qfit(yb, Xb, k), numeric(ncol(X) + 1)),
               error = function(e) matrix(NA_real_, ncol(X) + 1, length(quantiles))) })
    n_failed <- sum(vapply(bs, anyNA, TRUE))
    if (n_failed == B) warning(chk_msg("m.qfit", B))
    else if (n_failed > 0) warning(chk_msg("m.qfit_2", n_failed, B, B - n_failed))
    A <- simplify2array(bs); if (length(dim(A)) == 2) A <- array(A, c(1, dim(A)))
    se <- apply(A, c(1, 2), .sl_sd, na.rm = TRUE)
    lo <- apply(A, c(1, 2), stats::quantile, 0.05, na.rm = TRUE); hi <- apply(A, c(1, 2), stats::quantile, 0.95, na.rm = TRUE)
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
#' @return Objekt der Klasse \code{SimLevCoVaR} mit
#'   \describe{
#'     \item{summary}{data.frame je Anlage: \code{asset}, \code{beta}
#'       (Steigung der Systemrendite auf die Anlagerendite im q-Quantil,
#'       ohne Einheit), \code{var}, \code{covar}, \code{delta_covar} (Mittel
#'       ueber die Zeit) und \code{delta_covar_min} (kleinster Wert), alle
#'       ausser \code{beta} in Prozent je Periode (Renditen mit Vorzeichen,
#'       Verluste negativ).}
#'     \item{series}{data.frame mit \code{date}, \code{asset}, \code{var},
#'       \code{covar}, \code{delta_covar} je Periode und Anlage (Prozent je
#'       Periode).}
#'   }
#'   sowie \code{system}, \code{state}, \code{q}, \code{frequency} und
#'   \code{n} (Anzahl Perioden). Methoden \code{print} und \code{plot}.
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
#' @export
tail_covar <- function(data, system, assets, state = NULL, q = 0.05, frequency = c("week", "day", "month")) {
  frequency <- match.arg(frequency)
  fn <- "tail_covar"                                              # seit 1.6.4 vor der Rechnung
  chk_name1(system, fn, "system")
  if (system == "date") chk_stop("e4.date", fn, "system")
  .e4_names(assets, fn, "assets")
  .e4_names(state, fn, "state", null_ok = TRUE)
  .e4_disjoint(c(system, assets), state, fn, "system/assets", "state")
  .e4_data(data, unique(c(system, assets, state)), fn)
  chk_num1(q, fn, "q", lo = 0, hi = 1, lo_open = TRUE, hi_open = TRUE)
  rd <- .dep_returns(data, unique(c(system, assets)), state, frequency)
  rd <- rd[stats::complete.cases(rd), , drop = FALSE]
  M <- if (length(state)) as.matrix(rd[, state, drop = FALSE]) else NULL
  if (!is.null(M)) storage.mode(M) <- "double"                   # Zustand nur NA wie Python/Julia
  ys <- 100 * rd[[system]]
  # seit 1.6.5: Fehler bei weniger Perioden als Koeffizienten + 1, Warnung bei weniger
  # als 5 erwarteten Randbeobachtungen (n min(q, 1 - q) < 5; eigene Schwelle)
  n <- nrow(rd); kc <- 2L + if (is.null(M)) 0L else ncol(M)
  if (n > 0L && n < kc + 1L) chk_stop("c.covar_perioden", fn, n, kc, kc + 1L)
  if (n > 0L && n * min(q, 1 - q) < 5) warning(chk_msg("c.covar_rand", fn, n, chk_fmt(q)), call. = FALSE)
  res <- lapply(assets, function(a) {
    xi <- 100 * rd[[a]]
    bq <- quantile_regression(xi, M, q); bm <- quantile_regression(xi, M, 0.5)
    Mi <- if (is.null(M)) matrix(1, length(xi), 1) else cbind(1, M)
    var_q <- drop(Mi %m% bq); var_m <- drop(Mi %m% bm)
    bs <- quantile_regression(ys, cbind(xi, M), q)
    covar <- bs[1] + bs[2] * var_q + (if (!is.null(M)) drop(M %m% bs[-(1:2)]) else 0)
    dcv <- bs[2] * (var_q - var_m)
    list(summary = data.frame(asset = a, beta = unname(bs[2]), var = mean(var_q), covar = mean(covar),
                              delta_covar = mean(dcv), delta_covar_min = min(dcv), stringsAsFactors = FALSE),
         series = data.frame(date = rd$date, asset = a, var = var_q, covar = covar, delta_covar = dcv))
  })
  structure(list(summary = do.call(rbind, lapply(res, `[[`, "summary")), series = do.call(rbind, lapply(res, `[[`, "series")),
                 system = system, state = state, q = q, frequency = frequency, n = nrow(rd)), class = "SimLevCoVaR")
}

#' @export
print.SimLevCoVaR <- function(x, ...) {
  cat(sprintf("CoVaR (q = %g) f\u00fcr System '%s'%s; %d Perioden (%s), Werte in %% je Periode\n\n", x$q, x$system,
              if (length(x$state)) sprintf(", Zustand: %s", paste(x$state, collapse = ", ")) else "", x$n, x$frequency))
  s <- x$summary
  print(data.frame(Anlage = s$asset, beta = sprintf("%.3f", s$beta), `VaR Anlage` = sprintf("%.2f", s$var),
                   CoVaR = sprintf("%.2f", s$covar), `Delta-CoVaR` = sprintf("%.2f", s$delta_covar),
                   `Delta-CoVaR min` = sprintf("%.2f", s$delta_covar_min), check.names = FALSE), row.names = FALSE)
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
#'   Aggregation).
#'   Seit 1.6.4 eine ganze Zahl >= 1, hoechstens 10^8.
#' @param q Tail-Wahrscheinlichkeit als Anteil fuer die Tail-Kennzahlen
#'   (Standard 0.10, siehe [tail_dependence()]).
#' @param max_paths Hoechstens so viele Pfade auswerten (die ersten
#'   \code{max_paths} Pfade; Standard 200).
#'   Seit 1.6.4 eine ganze Zahl >= 1 oder Inf (alle Pfade).
#' @return data.frame mit einer Zeile je Indexpaar und Kennzahl:
#'   \code{pair}, \code{metric} (\code{"kendall"}, \code{"pearson"},
#'   \code{"lambda_lower"}, \code{"lambda_upper"}, \code{"exceed_lower"}),
#'   \code{historical} (Wert der Historie), \code{median}, \code{p05},
#'   \code{p95} (Median und 5-/95-%-Quantil ueber die Pfade) und
#'   \code{percentile} (Anteil der Pfade mit Wert <= Historie, 0 bis 1;
#'   Werte nahe 0 oder 1 zeigen, dass die Pfade die Kennzahl nicht
#'   wiedergeben).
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
  hist <- log(.extract_returns(data, cfg, who = fn)$ret)
  aggr <- function(L) { k <- nrow(L) %/% agg; if (k < 20) stop(chk_msg("c.m_aggr"))
    rowsum(L[seq_len(k * agg), , drop = FALSE], rep(seq_len(k), each = agg)) }
  td_fun <- .tail_dep_fun(q)                                     # seit 1.6.4 ohne data.frame je Paar
  stats_of <- function(L) {
    A <- aggr(L); pr <- utils::combn(ncol(A), 2)
    unlist(lapply(seq_len(ncol(pr)), function(j) {
      x <- A[, pr[1, j]]; y <- A[, pr[2, j]]; td <- td_fun(x, y)
      c(kendall = .kendall(x, y), pearson = .sl_cor(x, y),
        lambda_lower = td[[1L]], lambda_upper = td[[2L]], exceed_lower = td[[3L]])
    }))
  }
  h <- stats_of(hist)
  paths <- utils::head(boot$paths, max_paths)
  P <- vapply(paths, function(p) { L <- diff(log(p[, cfg$index_names, drop = FALSE])); stats_of(L) }, numeric(length(h)))
  if (!is.matrix(P)) P <- matrix(P, nrow = length(h))
  pr <- utils::combn(cfg$index_names, 2, paste, collapse = " ~ ")
  data.frame(pair = rep(pr, each = 5), metric = rep(c("kendall", "pearson", "lambda_lower", "lambda_upper", "exceed_lower"), length(pr)),
             historical = h, median = apply(P, 1, stats::median, na.rm = TRUE),
             p05 = apply(P, 1, stats::quantile, 0.05, na.rm = TRUE), p95 = apply(P, 1, stats::quantile, 0.95, na.rm = TRUE),
             percentile = vapply(seq_along(h), function(i) mean(P[i, ] <= h[i], na.rm = TRUE), 0),
             row.names = NULL, stringsAsFactors = FALSE)
}

# Bedingung als Wahrheitswerte wie bisher ueber as.logical (Text "TRUE"/"FALSE", Zahlen ungleich 0 = TRUE), NA = FALSE
# (mildere Regel); Faktor, Datum, Liste und Matrix sind seit
# 1.6.4 ein Fehler
.e4_cond <- function(cond, fn) {
  ok <- is.null(dim(cond)) && !is.factor(cond) && !inherits(cond, c("Date", "POSIXt")) &&
    (is.logical(cond) || is.numeric(cond) || is.character(cond))
  if (!ok) chk_stop("e4.bedingung", fn)
  lg <- as.logical(cond)
  if (is.character(cond) && any(!is.na(cond) & is.na(lg))) chk_stop("e4.bedingung_text", fn)
  cond <- lg; cond[is.na(cond)] <- FALSE
  cond
}

#' Zeilen eines Regimes fuer Stress-Bootstraps
#'
#' Waehlt die Zeilen aus, in denen \code{condition} gilt (z. B. hohe
#' Inflation), und verwirft zu kurze Episoden. Mit Rendite-Eingabe
#' (\code{bootstrap_config(input = "returns")}) laesst sich das Ergebnis direkt
#' an [bootstrap()] oder [bootstrap_study()] uebergeben: Die Pfade bestehen
#' dann nur aus Bloecken dieses Regimes (inklusive der mitgezogenen
#' Zusatzreihen wie Zinsen). Die Episoden werden ohne Trennung
#' aneinandergehaengt; Bootstrap-Bloecke koennen daher ueber
#' Episodengrenzen hinwegreichen.
#'
#' @param data data.frame, eine Zeile je Beobachtung (fuer [bootstrap()]
#'   typischerweise Tage mit Brutto-Renditen wie 1.002 und Zusatzreihen).
#'   Eine Spalte \code{date} ist optional.
#' @param condition Logischer Vektor der Laenge \code{nrow(data)} (NA =
#'   FALSE) oder Ausdruck als Zeichenkette, der in \code{data} ausgewertet
#'   wird, z. B. \code{"inflation >= 4"}.
#'   Seit 1.6.4 in allen Sprachen wie R as.logical gelesen (NA = FALSE);
#'   nicht lesbarer Text, Faktor, Datum, Liste oder Matrix sind ein Fehler; auch das Ergebnis
#'   des Ausdrucks.
#'   Seit 1.6.4 gelten Texte in R, Python und Julia gleich im gemeinsamen Umfang der
#'   Regeltexte von [tactical_rules()] (bis 1.6.3 in R jeder R-Ausdruck); \code{condition} kann
#'   auch eine Funktion von \code{data} sein (Ergebnis wie oben).
#' @param min_run Mindestlaenge einer Episode in Zeilen (ganze Zahl,
#'   Standard 1); kuerzere zusammenhaengende Abschnitte werden verworfen.
#' @return Teilmenge von \code{data} (Zeilen der behaltenen Episoden in
#'   urspruenglicher Reihenfolge) mit Attribut \code{episodes}: data.frame
#'   mit \code{start}, \code{end} (Zeilennummern in \code{data}),
#'   \code{length} (Zeilen) und, falls \code{data} eine Spalte \code{date}
#'   hat, \code{start_date}, \code{end_date}. Fehler, wenn keine Episode
#'   die Bedingung erfuellt.
#' @seealso [bootstrap()], [bootstrap_study()], [bootstrap_config()],
#'   [dependence_analysis()] (Regime nach Zustandsvariablen).
#' @examples
#' set.seed(1)
#' d <- data.frame(r = 1 + rnorm(100, 0, 0.01), infl = c(rep(1, 40), rep(5, 30), rep(1, 30)))
#' s <- regime_subset(d, "infl >= 4", min_run = 10)
#' attr(s, "episodes")
#' @export
regime_subset <- function(data, condition, min_run = 1L) {
  fn <- "regime_subset"                                           # seit 1.6.4
  chk_df(data, fn, "data")
  if (is.character(condition) && length(condition) != 1L) chk_stop("e4.bedingung", fn)
  .e4_count(min_run, fn, "min_run")
  # seit 1.6.4 Text nur im gemeinsamen RExpr-Umfang wie tactical_rules und view_prob (59, 72;
  # bis 1.6.3 eval(parse()) im vollen Umfang von R); eine Funktion von data ist auch in R erlaubt
  cond <- if (is.character(condition)) { chk_text1(condition, fn, "condition"); rx <- .e5_rexpr_env(parent.frame())
                                         eval(.e5_rexpr_parse(condition), .sp_rexpr_data(data, rx), rx) }
          else if (is.function(condition)) condition(data)
          else condition
  cond <- .e4_cond(cond, fn)
  if (length(cond) != nrow(data)) stop(chk_msg("c.m_regime_subset"))
  r <- rle(cond); ends <- cumsum(r$lengths); starts <- ends - r$lengths + 1L
  keep <- r$values & r$lengths >= min_run
  if (!any(keep)) stop(chk_msg("c.m_regime_subset_2"))
  rows <- unlist(Map(seq.int, starts[keep], ends[keep]))
  out <- data[rows, , drop = FALSE]
  ep <- data.frame(start = starts[keep], end = ends[keep], length = r$lengths[keep])
  if ("date" %in% names(data)) { d <- .to_date(data$date, "regime_subset: data$date")
                                 ep$start_date <- d[ep$start]; ep$end_date <- d[ep$end] }
  attr(out, "episodes") <- ep
  out
}
