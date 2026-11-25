# =============================================================================
#  backcast.R  —  Rueckrechnung (Backcast) von Produkt-Kursreihen
# -----------------------------------------------------------------------------
#  Verlaengert die Historie eines ETF/ETP (auch gehebelt oder invers) ueber
#  dessen Auflegung hinaus in die Vergangenheit:
#
#    1. backcast_fit()  passt die Modellparameter auf dem Ueberlappungszeitraum
#                       von Produkt und Basisindex an (Abweichungsminimierung),
#    2. backcast()      rechnet das Produkt vor der Auflegung zurueck und
#                       verkettet (Chain-Linking) mit der echten Kursreihe.
#
#  Strukturmodell (MSCI Daily Leveraged/Short Index, Aug 2021, plus Fondskosten):
#
#    r_t = beta * L * x_t                       Index-Exposure (x_t = I_t/I_{t-1} - 1)
#        + (1 - L) * rate_t * T_t / rate_basis  Finanzierung / Zinsertrag (Act/360)
#        - TER_t * T_t / ter_basis              laufende Kosten (taeglich, Act/365)
#        - spread * m(L) * T_t / rate_basis     Swap-/Finanzierungs-Spread auf m(L)
#        - drag * T_t / 365                     gefittete Restabweichung p. a.
#
#  mit T_t = Kalendertage seit der Vorzeile und m(L) = max(L-1, 0) + max(-L, 0).
#  Fuer L = 1 und rate = 0 reduziert sich das Modell auf "Index minus TER minus
#  Drag" (Skript '02 Funds Data'), fuer L = 2 auf die MSCI-Hebelformel und fuer
#  L = -1 auf die Short-Formel  -x + 2 * rate (Skript '01 Base Indices').
#
#  PROZENT-KONVENTION: ter, rate, spread und drag werden in Prozent p. a.
#  uebergeben (0.5 = 0,5 % p. a.), wie im restlichen Paket.
# =============================================================================


# ─────────────────────────────────────────────────────────────────────────────
# Interne Helfer
# ─────────────────────────────────────────────────────────────────────────────

#' Zeitreihe aus flexibler Nutzerangabe aufloesen
#'
#' @param x NULL, Skalar, Vektor der Laenge n, Spaltenname in \code{data},
#'   data.frame(date, value) als Stufenfunktion oder benannter Vektor mit
#'   Datumsnamen (Wert gilt ab diesem Datum).
#' @param data data.frame mit Spalte \code{date}.
#' @param what Bezeichnung fuer Fehlermeldungen.
#' @param default Wert fuer NULL.
#' @return numerischer Vektor der Laenge nrow(data).
#' @keywords internal
#' @noRd
# seit 1.6.7 vorher = FALSE (Lueckenregel, nie rueckwaerts fuellen): vor dem ersten Datum einer Tabelle bzw. dem ersten
# Wert einer Spalte NA (bis 1.6.6 und mit vorher = TRUE der erste Wert)
.resolve_series <- function(x, data, what, default = 0, vorher = TRUE) {
  n <- nrow(data)
  if (is.null(x)) return(rep(default, n))
  # seit 1.6.5: Stufentabelle bzw. Vektor mit Datumsnamen braucht die Spalte date in data (bis 1.6.4 je
  # Sprache eine andere Rohmeldung)
  if ((is.data.frame(x) || (is.numeric(x) && !is.null(names(x)))) && !"date" %in% names(data)) chk_stop("spalten", what, "'date'")
  if (is.data.frame(x)) {
    if (ncol(x) < 2) stop(chk_msg("c.m_resolve_series", what))
    dcol <- if ("date" %in% names(x)) "date" else names(x)[1]
    vcol <- setdiff(names(x), dcol)[1]
    fd <- .to_date(x[[dcol]], sprintf("%s: Datum", what))
    # seit 1.6.4 in allen drei Sprachen abgelehnt (bis 1.6.3 in R Abbruch in findInterval,
    # in Python und Julia wurde die Zeile still uebergangen)
    if (anyNA(fd)) chk_stop("ut3.datum_fehlt", what, which(is.na(fd))[1L])
    return(.step_series(fd, as.numeric(x[[vcol]]), .to_date(data$date, what), vorher))
  }
  if (is.character(x) && length(x) == 1L) {
    if (!x %in% names(data)) stop(chk_msg("a.m_cpi_level", what, x))
    v <- as.numeric(data[[x]])
    # seit 1.6.7 Rolle stufe (sl_kal_spalte), LOCF; mit vorher = FALSE ohne Rueckwaertsfuellen
    if (anyNA(v)) v <- .Call(C_sl_kal_spalte, v, 1L, if (vorher) 1L else 2L)
    return(v)
  }
  if (is.numeric(x) && !is.null(names(x)) && length(x) >= 1L &&
      all(!is.na(suppressWarnings(as.Date(names(x), optional = TRUE))))) {
    return(.step_series(as.Date(names(x)), as.numeric(x), .to_date(data$date, what), vorher))
  }
  if (is.numeric(x) && length(x) == 1L) return(rep(as.numeric(x), n))
  if (is.numeric(x) && length(x) == n) return(as.numeric(x))
  stop(chk_msg("m.resolve_series", what, n))
}

# --- Eingabepruefung Backcast (seit 1.6.4; Hilfen in pruefen.R und dependence.R) -----------

# Angabe einer Reihe (ter, rate, fx) vor .resolve_series: Zahl(en) endlich, Spaltenname einer Zahlenspalte mit
# endlichen Werten oder NA, Tabelle (date, Wert) mit endlichen Zahlen; Faktor, Wahrheitswerte, Listen und Matrizen
# sind ein Fehler. Form und Laenge prueft .resolve_series (unveraenderte Meldungen).
.bc_check_series <- function(x, data, fn, arg) {
  if (is.null(x)) return(invisible(x))
  if (is.factor(x)) chk_stop("faktor", fn, arg)
  if (is.data.frame(x)) {
    if (ncol(x) >= 2L) {
      dcol <- if ("date" %in% names(x)) "date" else names(x)[1]; vcol <- setdiff(names(x), dcol)[1]
      if (is.factor(x[[dcol]])) chk_stop("spalte_faktor", fn, dcol)
      .e4_numcol(x, vcol, fn)
      # seit 1.6.5: Tabelle ohne Zeile wie fehlende Werte abgelehnt (bis 1.6.4 still waagerecht)
      if (!nrow(x) || !all(is.finite(x[[vcol]]))) chk_stop("e3.werte", fn, arg)
    }
    return(invisible(x))
  }
  if (is.character(x)) {
    if (length(x) != 1L || is.na(x) || !nzchar(x)) chk_stop("e4.reihe", fn, arg)
    if (x %in% names(data)) {
      .e4_numcol(data, x, fn)
      v <- data[[x]]; if (any(is.infinite(v))) chk_stop("e1.spalte_endlich", fn, x)
      # seit 1.6.5: Spalte ohne Wert Fehler, spaeterer Beginn Hinweis; seit 1.6.7 gilt davor kein Wert (bis 1.6.6 der
      # erste Wert; Hinweis mit Datum statt Zeilenzahl)
      ok <- which(!is.na(v))
      if (length(v) && !length(ok)) chk_stop("c.bc_spalte_leer", fn, x, arg)
      if (length(ok) && ok[1L] > 1L) {
        d <- tryCatch(.to_date(data$date, "x"), error = function(e) NULL)
        if (!is.null(d)) message(chk_msg("c.bc_spalte_spaet", fn, x, arg, format(d[ok[1L]]), format(d[1L])))
      }
    }
    return(invisible(x))
  }
  nur_na <- is.logical(x) && length(x) && all(is.na(x))           # NA (logisch) wie NA_real_
  if (!(is.numeric(x) || nur_na) || !is.null(dim(x)) || !length(x)) chk_stop("e4.reihe", fn, arg)
  if (!all(is.finite(x))) chk_stop("e3.werte", fn, arg)
  invisible(x)
}

# gemeinsame Modellangaben von backcast_fit() und backcast() ohne Fit
.bc_check_args <- function(fn, data, product, index, ter, leverage, rate, fx, rate_lag, ter_basis, rate_basis) {
  chk_df(data, fn, "data")
  chk_name1(product, fn, "product"); chk_name1(index, fn, "index")
  if ("date" %in% names(data)) chk_col_nofactor(data, "date", fn)
  for (col in c(product, index)) if (col %in% names(data)) .e4_numcol(data, col, fn)
  if (is.factor(leverage) || !is.numeric(leverage) || length(leverage) != 1L || !is.finite(leverage) || leverage == 0)
    stop(chk_msg("c.m_bc_check_args"))            # seit 1.6.4 auch NA und Inf
  # seit 1.6.7 ohne Rueckwaertsfuellen: ter, rate und fx gelten erst ab ihrem ersten Datum bzw. Wert, davor rechnet die
  # Rueckrechnung nicht (Hinweis statt Warnung bzw. "davor gilt ihr erster Wert")
  .bc_check_series(ter, data, fn, "ter"); .bc_check_series(rate, data, fn, "rate"); .bc_check_series(fx, data, fn, "fx")
  # seit 1.6.5: Stufentabelle beginnt nach dem ersten Datentag -> Warnung; seit 1.6.7 Hinweis (davor kein Wert)
  .step_start_warn(ter, data, fn, "ter", vorher = FALSE); .step_start_warn(rate, data, fn, "rate", vorher = FALSE)
  .step_start_warn(fx, data, fn, "fx", vorher = FALSE)
  chk_int1(rate_lag, fn, "rate_lag", lo = 0, hi = max(0, nrow(data) - 1))
  chk_num1(ter_basis, fn, "ter_basis", lo = 0, lo_open = TRUE); chk_num1(rate_basis, fn, "rate_basis", lo = 0, lo_open = TRUE)
  invisible(TRUE)
}

# lag: "auto" oder ganze Zahl mit |lag| < nrow(data)
.bc_check_lag <- function(lag, data, fn, auto_ok = TRUE) {
  key <- if (auto_ok) "e4.lag" else "e4.lag_ohne_fit"
  if (auto_ok && identical(lag, "auto")) return(invisible(lag))
  if (!(!is.factor(lag) && is.numeric(lag) && length(lag) == 1L && is.finite(lag) && lag == trunc(lag) && abs(lag) < nrow(data)))
    chk_stop(key, fn)
  invisible(lag)
}

# drag, spread, beta als benannte Liste einzelner endlicher Zahlen (fixed, params)
.bc_check_par <- function(p, fn, arg, null_ok = FALSE) {
  if (is.null(p) && null_ok) return(invisible(p))
  ok <- is.list(p) && !is.data.frame(p) && (!length(p) || (!is.null(names(p)) && all(names(p) %in% c("drag", "spread", "beta")) &&
                                                           !anyDuplicated(names(p))))
  if (ok) for (v in p) if (!(!is.factor(v) && is.numeric(v) && length(v) == 1L && is.finite(v))) ok <- FALSE
  if (!ok) chk_stop("e4.parameter", fn, arg)
  invisible(p)
}

#' Stufenfunktion: Wert gilt ab Datum (vor dem ersten Datum: erster Wert)
#' @keywords internal
#' @noRd
.step_series <- function(from, value, dates, vorher = TRUE) {
  o <- order(from); from <- from[o]; value <- value[o]
  p <- .Call(C_sl_kal_asof, as.vector(as.numeric(from)), as.vector(as.numeric(dates)), vorher)   # seit 1.6.7 im Kern
  if (vorher) return(value[p])
  v <- rep(NA_real_, length(p)); v[p > 0] <- value[p[p > 0]]   # seit 1.6.7: vor dem ersten Datum NA
  v
}

#' Fehlende Werte fuellen
#'
#' @param v numerischer Vektor.
#' @param method "none", "locf", "linear" oder "stine" (Stineman-Interpolation
#'   der inneren Luecken, seit 1.0.0; Stuetzstellen sind die Positionen der
#'   vorhandenen Werte). Seit 1.6.7 alle im Kern (sl_kal_spalte).
#' @param keep_leading Fuehrende NAs beibehalten (TRUE) oder rueckwaerts fuellen.
#' @keywords internal
#' @noRd
.fill_na <- function(v, method = c("locf", "linear", "stine", "none"), keep_leading = FALSE) {
  method <- match.arg(method)
  if (method == "none") return(v)
  # seit 1.6.7 im Kern (sl_kal_spalte, core/slc_kal.cpp; Rolle kurs, Fuellung je Verfahren)
  .Call(C_sl_kal_spalte, v, 0L, switch(method, locf = 1L, linear = 3L, stine = 5L) + if (keep_leading) 1L else 0L)
}

#' Verlustfunktionen fuer den Fit
#' @keywords internal
#' @noRd
.bc_loss <- function(e, loss) {
  # seit 1.6.7 im Kern (sl_backcast_loss, kompensierte Summen wie die Zielfunktion)
  if (!any(is.finite(e))) return(Inf)
  k <- match(loss, .BC_LOSS)
  if (is.na(k)) stop(chk_msg("m.bc_loss", loss))
  .sl_backcast_loss(e, k)
}
.BC_LOSS <- c("rmse", "mse", "mae", "median", "max")
.BC_ZIEL <- c("level", "return", "hybrid")
.BC_METRIK <- c("median_absolute_error", "mean_absolute_error", "mean_squared_error", "root_mean_squared_error",
                "max_absolute_error", "final_absolute_error")

#' Grid-Search-Metriken (korrigierte Fassung von search_metrics aus '02 Funds Data')
#'
#' Die Prozent-Metriken des Skripts teilten den Fehler durch sich selbst
#' (x / (x + 1e-8) ~ 1) und waren daher konstant. Hier beziehen sich die
#' Fehler auf das Verhaeltnis Simulation/Produkt (relative Abweichung).
#' @keywords internal
#' @noRd
.bc_metric_table <- function(err_mat, grid) {
  # seit 1.6.7 im Kern (sl_backcast_metric_table; je Spalte a = |x ohne NA|: median, mean, mean(a^2), Wurzel, max,
  # |letzter endlicher Wert|; je Kennzahl erstes Minimum)
  b <- .sl_backcast_metric_table(matrix(as.double(err_mat), nrow(err_mat)))
  stats::setNames(as.double(grid[b]), .BC_METRIK)
}

#' Ueberlappung, Komponenten und Hilfsgroessen vorbereiten
#' @keywords internal
#' @noRd
.bc_prepare <- function(data, product, index, ter, leverage, rate, fx, rate_lag,
                        ter_basis, rate_basis, accrual, index_fill, lag) {
  if (!is.data.frame(data)) stop(chk_msg("c.m_bc_prepare"))
  if (!"date" %in% names(data)) stop(chk_msg("c.m_bc_prepare_2"))
  data$date <- .to_date(data$date, "'data$date'")
  if (anyNA(data$date)) stop(chk_msg("c.m_bc_prepare_3"))
  if (is.unsorted(data$date) || anyDuplicated(data$date))
    stop(chk_msg("c.m_bc_prepare_4"))
  for (col in c(product, index)) if (!col %in% names(data))
    stop(chk_msg("c.m_bc_prepare_5", col))
  if (!is.numeric(leverage) || length(leverage) != 1L || leverage == 0)
    stop(chk_msg("c.m_bc_check_args"))

  nv <- nrow(data)
  day <- as.numeric(data$date)
  # seit 1.6.7: Rechnung nur auf den Handelszeilen (Index oder Produkt handelt; Kern trading_mask: Attribut filled der
  # Spalte, sonst Regel auto, Zeilen ohne Kurs zaehlen nicht); Kurse an Tagen ohne Handel gelten als fehlend, Kosten
  # und Zins laufen ueber die Kalendertage seit der letzten Handelszeile. Bis 1.6.6 zaehlte jede Zeile (Kalenderraster:
  # Achsenabschnitt und Zinsanrechnung je Kalenderzeile, fortgeschriebene Kurse als Beobachtungen).
  hI <- .tac_handel(data, index, day); hP <- .tac_handel(data, product, day)
  hd <- hI | hP
  z <- which(hd)
  idx <- as.numeric(data[[index]])
  # seit 1.6.7 ohne Rueckwaertsfuellen (vorher = FALSE): vor dem ersten Datum bzw. Wert von fx, ter, rate kein Wert
  if (!is.null(fx)) idx <- .bcs_rv(0, c(idx, .resolve_series(fx, data, "fx", vorher = FALSE)), nv, nv)   # Index mal Wechselkurs
  prod_voll <- .bcs_rv(1, as.numeric(data[[product]]))            # Kurse <= 0 als NA (seit 1.6.7 im Kern)
  ter_v  <- .resolve_series(ter, data, "ter", vorher = FALSE)[z]
  rate_v <- .resolve_series(rate, data, "rate", vorher = FALSE)[z]
  idx <- idx[z]; idx[!hI[z]] <- NA
  prod <- prod_voll[z]; prod[!hP[z]] <- NA
  if (anyNA(idx)) idx <- .fill_na(idx, index_fill, keep_leading = TRUE)
  if (any(idx <= 0, na.rm = TRUE)) stop(chk_msg("c.m_bc_prepare_6"))

  n  <- length(z)
  if (rate_lag != 0L) rate_v <- .fill_na(.shift(rate_v, rate_lag), "locf", keep_leading = TRUE)
  # Index erst ab der ersten Zeile mit allen Angaben (ter, rate; davor NA, Startwert dort)
  k0 <- which(!is.na(idx) & !is.na(ter_v) & !is.na(rate_v))[1L]
  if (is.na(k0)) idx[] <- NA_real_ else if (k0 > 1L) idx[seq_len(k0 - 1L)] <- NA_real_
  # seit 1.6.7 im Kern (sl_backcast_prep): Kalendertage T_t, Indexrendite (um lag verschoben), TER linear bzw.
  # geometrisch, Finanzierung, Einheiten fuer spread und drag
  k <- .sl_backcast_prep(idx, day[z], ter_v, rate_v, leverage, accrual == "geometric", ter_basis, rate_basis, lag)
  list(data = data, n = n, dates = data$date[z], idx = idx, prod = prod, x = k$x, dd = k$dd,
       leverage = leverage, ter = ter_v, rate = rate_v, ter_cost = k$ter_cost, fin = k$fin,
       sp_unit = k$sp_unit, dr_unit = k$dr_unit, handel = hd, n_voll = nv, dates_voll = data$date, prod_voll = prod_voll)
}

#' Vektor um k Zeilen verschieben (k > 0: Verzoegerung)
#' @keywords internal
#' @noRd
.shift <- function(v, k) {
  n <- length(v)
  if (k == 0L) return(v)
  # seit 1.6.5 wie Python/Julia: k > n ohne Rohfehler
  if (k > 0L) c(rep(NA_real_, k), v[seq_len(max(n - k, 0L))]) else c(v[(1 - k):n], rep(NA_real_, -k))
}

#' Modellrenditen fuer einen Parametersatz
#' @keywords internal
#' @noRd
.bc_model_returns <- function(prep, par, model, reg = NULL) {
  # seit 1.6.7 im Kern (sl_backcast_mr, dieselbe Formel wie die Zielfunktion); der Spline liefert die Basis
  p <- c(par[["drag"]], par[["spread"]], par[["beta"]])
  if (model == "structural")
    return(.sl_backcast_mr(0L, prep$x, prep$fin, prep$ter_cost, prep$leverage, NULL, prep$sp_unit, prep$dr_unit, p))
  if (model == "linear")
    return(.sl_backcast_mr(1L, prep$x, prep$dd, NULL, prep$leverage, reg$coef[1:2], prep$sp_unit, prep$dr_unit, p))
  base <- rep(NA_real_, prep$n); ok <- is.finite(prep$x)
  base[ok] <- .sl_smspline_predict(reg$fit, prep$x[ok])   # ausserhalb der Knoten linear fortgesetzt
  .sl_backcast_mr(2L, NULL, base, NULL, prep$leverage, NULL, prep$sp_unit, prep$dr_unit, p)
}

#' Abweichungsvektor(en) im Fit-Fenster
#' @keywords internal
#' @noRd
.bc_errors <- function(r, win, obs, objective, horizon) {
  # seit 1.6.7 im Kern (sl_backcast_obj, die eine Zielfunktion)
  e <- .sl_backcast_err(.bc_rprob(r, win, obs, objective, horizon, 1L, 0.5), c(0, 0, 1))
  if (objective == "level") return(e$level)
  if (objective == "return") return(e$ret)
  list(level = e$level, ret = e$ret)
}
# Problem der Zielfunktion aus gegebenen Modellrenditen r[win] (Basis c1 = r, ohne spread und drag)
.bc_rprob <- function(r, win, obs, objective, horizon, loss, hybrid_weight) {
  rr <- as.double(r[win]); z <- rep(0, length(rr))
  o <- if (identical(objective, "level")) 1L else if (identical(objective, "return")) 2L else 3L
  list(NULL, rr, NULL, 1, z, z, as.integer(obs$pos), as.double(obs$logp), c(o, loss, max(1L, as.integer(horizon))),
       as.double(hybrid_weight))
}

#' Daten der Zielfunktion fuer die C-Bibliothek (.sl_backcast_fit, slc_backcast.cpp)
#'
#' Zeilen \code{rows} des Fit-Fensters: im Strukturmodell x, fin und ter_cost (r = beta L x + fin -
#' ter_cost - ...), sonst die Basis der Regression als c1 (wie .bc_model_returns ohne spread und drag).
#' @keywords internal
#' @noRd
.bc_cprob <- function(prep, model, reg, rows, obs, objective, loss, horizon, hybrid_weight) {
  if (model == "structural") {
    x <- as.double(prep$x[rows]); c1 <- as.double(prep$fin[rows]); c2 <- as.double(prep$ter_cost[rows])
  } else {
    x <- NULL; c2 <- NULL
    c1 <- as.double(.bc_model_returns(prep, list(drag = 0, spread = 0, beta = 1), model, reg)[rows])
  }
  list(x, c1, c2, as.double(prep$leverage), as.double(prep$sp_unit[rows]), as.double(prep$dr_unit[rows]),
       as.integer(obs$pos), as.double(obs$logp),
       c(match(objective, c("level", "return", "hybrid")), match(loss, c("rmse", "mse", "mae", "median", "max")),
         max(1L, as.integer(horizon))),
       as.double(hybrid_weight))
}

#' Zielfunktion
#' @keywords internal
#' @noRd
.bc_objective <- function(r, win, obs, objective, horizon, loss, hybrid_weight) {
  # seit 1.6.7 im Kern (sl_backcast_obj, kompensierte Summen); hybrid: gewichtete Summe der quadrierten RMS-Fehler
  l <- if (identical(objective, "hybrid")) 1L else match(loss, .BC_LOSS)
  if (is.na(l)) return(.bc_loss(.bc_errors(r, win, obs, objective, horizon), loss))
  .sl_backcast_obj(.bc_rprob(r, win, obs, objective, horizon, l, hybrid_weight), c(0, 0, 1), integer(0))$value
}

#' Kennzahlen Simulation vs. Produkt
#' @keywords internal
#' @noRd
.bc_diagnostics <- function(r, win, obs, dates) .bc_diag_kern(r, win, obs, dates)$d
# Diagnosen und Merker des Kerns (seit 1.6.7: Bit 1 = R^2 der Renditen unter der Hinweisschwelle)
.bc_diag_kern <- function(r, win, obs, dates) {
  # seit 1.6.7 im Kern (sl_backcast_diag; Summenregeln von R); die Warnung von cor bei Standardabweichung 0 wie bisher
  # zweimal (erster Aufruf und Wiederholung)
  pos <- obs$pos; m <- length(pos)
  d_obs <- dates[win][pos]
  k <- .sl_backcast_diag(r[win], pos, obs$logp, as.numeric(d_obs))
  o <- k$out
  if (bitwAnd(k$flags, 1L)) for (i in 1:2) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"),
                                                         quote(stats::cor(ret_s, ret_p)))
  list(d = list(
    n_obs = m, years = o[1], start = d_obs[1], end = d_obs[m],
    tracking_error = o[2], tracking_difference = o[3], cagr_sim = o[4], cagr_product = o[5],
    final_deviation = o[6], max_abs_deviation = o[7], rmse_level = o[8], correlation = o[9],
    r_squared = .bcs_rv(2, o[9], m),
    deviation = data.frame(date = d_obs, deviation = k$rel)
  ), flags = k$flags)
}

# ─────────────────────────────────────────────────────────────────────────────
# Oeffentliche Funktionen
# ─────────────────────────────────────────────────────────────────────────────

#' Backcast-Modell an ein Produkt anpassen
#'
#' Passt das Rueckrechnungsmodell eines ETF/ETP (auch gehebelt oder invers)
#' auf dem Zeitraum an, in dem sowohl das Produkt als auch sein Basisindex
#' vorliegen. Die freien Parameter werden so gewaehlt, dass die Abweichung
#' zwischen simuliertem und echtem Produkt minimal wird (taeglich, kumuliert
#' oder beides). Eingabe ist ein data.frame mit Datum, Produktkursen (vor der
#' Auflegung \code{NA}) und Indexniveaus; das Ergebnis wird mit [backcast()]
#' in eine verlaengerte Kursreihe umgerechnet.
#'
#' Strukturmodell (\code{model = "structural"}) je Zeile t mit
#' Kalendertagen \eqn{T_t} seit der Vorzeile und Indexrendite \eqn{x_t}:
#' \deqn{r_t = \beta L x_t + (1 - L)\, i_t T_t / B_r - TER_t T_t / B_T
#'       - s\, m(L) T_t / B_r - drag\, T_t / 365}
#' mit \eqn{m(L) = \max(L-1, 0) + \max(-L, 0)}, \eqn{B_r} =
#' \code{rate_basis}, \eqn{B_T} = \code{ter_basis}; \eqn{i}, \eqn{TER},
#' \eqn{s} und \eqn{drag} gehen als Prozent p. a. / 100 ein. Bei den
#' Regressionsmodellen ersetzt die geschaetzte Regression die ersten drei
#' Terme (\code{ter} und \code{rate} gehen dann nicht ein); \code{spread} und
#' \code{drag} werden zusaetzlich abgezogen.
#'
#' @param data data.frame mit Spalte \code{date} (Date oder umwandelbar,
#'   streng aufsteigend, ohne Duplikate) sowie den Spalten fuer Produkt und
#'   Basisindex. Typisch ein Kalendertagsraster (wie in den Projekt-Skripten)
#'   oder Handelstage; Luecken im Produkt (Feiertage, Boersenschluss) sind
#'   erlaubt.
#'   Seit 1.7.0 rechnen Fit und Rueckrechnung nur auf den Handelszeilen, an denen der Index oder das Produkt
#'   handelt (Attribut filled der Spalte, sonst Regel auto der Indikatoren; Zeilen ohne Kurs zaehlen nicht):
#'   fortgeschriebene Kurse zaehlen nicht als Beobachtung, Kosten, Zins und drag laufen ueber die Kalendertage
#'   seit der letzten Handelszeile, lag und rate_lag zaehlen Handelszeilen. Handelstagstabelle,
#'   Kalendertabelle mit oder ohne filled und Rohtabelle geben damit dieselben Ergebnisse.
#' @param product Spaltenname der Produkt-Kursreihe (NAV oder Boersenkurs;
#'   Niveaus, \code{NA} vor der Auflegung; Werte <= 0 gelten als fehlend).
#' @param index Spaltenname der Basisindex-Reihe (Niveau > 0, nicht Rendite;
#'   Luecken werden nach \code{index_fill} gefuellt).
#' @param ter Laufende Kosten in Prozent p. a. (0.5 = 0,5 Prozent; Standard 0):
#'   Skalar, Vektor der Laenge \code{nrow(data)}, Spaltenname,
#'   data.frame(date, ter) (Stufenfunktion, gueltig ab Datum) oder benannter
#'   Vektor mit Datumsnamen, z. B.
#'   \code{c("2010-02-24" = 0.35, "2023-10-10" = 0.50)}.
#'   Seit 1.7.0 gilt jede dieser Angaben erst ab ihrem ersten Datum bzw. Wert (kein Rueckwaertsfuellen,
#'   Hinweis): davor rechnet die Rueckrechnung nicht (Index und Ergebnis dort NA, das Fit-Fenster beginnt
#'   spaeter); bis 1.6.6 galt davor der erste Wert.
#' @param leverage Hebel L des Produkts relativ zum Index als Zahl ungleich 0
#'   (Standard 1; z. B. 2, -1, -2). Ist der Index bereits ein Hebelindex
#'   (z. B. MSCI USA Leveraged 2x Daily), ist \code{leverage = 1} zu setzen.
#' @param rate Finanzierungszins in Prozent p. a. (Tagesgeld, z. B. ESTR,
#'   EONIA, SOFR, EFFR) in denselben Formen wie \code{ter}; \code{NULL}
#'   (Standard) = 0. Wirkt nur fuer \code{leverage != 1} (Faktor 1 - L).
#' @param fx Optional (Standard \code{NULL} = keine Umrechnung):
#'   Umrechnungsfaktor Indexwaehrung -> Produktwaehrung in denselben Formen wie
#'   \code{ter} (z. B. Spaltenname). Der Index wird mit \code{fx} multipliziert.
#' @param model \code{"structural"} (Standard, Hebel-/Kostenmodell oben),
#'   \code{"linear"} (Regression Produktrendite ~ Indexrendite, Stambaugh-
#'   Backfill) oder \code{"spline"} (kubischer Glaettungsspline nach Reinsch
#'   mit Knoten an allen Stuetzstellen und GCV-Wahl der Glaettung, Ersatz fuer
#'   das GAM aus '01 Base Indices'; die Kurve weicht leicht von
#'   \code{smooth.spline()} ab, das bei vielen Punkten Knoten auswaehlt). Die Regressionsmodelle werden auf Renditen direkt
#'   aufeinanderfolgender Produktbeobachtungen geschaetzt und eignen sich fuer
#'   Proxy-Rueckrechnungen (z. B. MSCI USA aus S&P 500).
#'   Seit 1.7.0 gilt der Achsenabschnitt der linearen Regression je Kalendertag (r = a T + b x; bis 1.6.6 je
#'   Zeile). Beide Regressionsmodelle setzen den bedingten Erwartungswert ein: ihre Schwankung ist um den
#'   Faktor sqrt(R^2) kleiner als die des Produkts; bei R^2 der Tagesrenditen unter 0,9 gibt es einen Hinweis
#'   (Reststreuung ueber backcast(residuals = "resample")).
#' @param fit Zeichenvektor der zu schaetzenden Parameter (Standard
#'   \code{"drag"}): Teilmenge von \code{"drag"} (Restabweichung in Prozent
#'   p. a.), \code{"spread"} (Spread auf den finanzierten Anteil in Prozent
#'   p. a., nur fuer L != 1, sonst mit Warnung ignoriert) und \code{"beta"}
#'   (effektiver Hebel-Multiplikator, Faktor; nur Strukturmodell).
#'   \code{character(0)} schaetzt nichts (reine Kostenrechnung).
#'   Seit 1.7.0 wird spread auch fuer 0 < leverage < 1 (m(L) = 0) nicht geschaetzt (Warnung).
#' @param fixed Benannte Liste fester Parameterwerte, z. B.
#'   \code{list(spread = 0.4)}; nicht genannte Parameter: drag = 0,
#'   spread = 0 (Prozent p. a.), beta = 1. Die Werte dienen auch als
#'   Startwerte der Optimierung.
#' @param objective \code{"level"} (Standard; kumulierte Pfadabweichung der
#'   Log-Niveaus, wie im Skript '02 Funds Data'; bestimmt die Tracking
#'   Difference), \code{"return"} (Log-Renditeabweichungen ueber
#'   \code{horizon} Beobachtungen; Tracking Error) oder \code{"hybrid"}
#'   (gewichtete Kombination beider RMS-Fehler).
#' @param loss Fehlermass fuer "level" und "return": "rmse" (Standard),
#'   "mse", "mae", "median" (Median der Betraege) oder "max". Bei "hybrid"
#'   ohne Wirkung (immer RMS).
#' @param horizon Renditehorizont in Produktbeobachtungen fuer "return"/"hybrid"
#'   (ganze Zahl >= 1, Standard 1). Werte > 1 (z. B. 5) daempfen asynchrone
#'   Schlusskurse (Xetra vs. US-Index).
#'   Seit 1.6.4 kleiner als die Zahl der Produktbeobachtungen im Fit-Fenster.
#' @param hybrid_weight Gewicht des Renditeterms bei "hybrid" als Anteil
#'   (0..1, Standard 0.5); der Niveauterm erhaelt 1 - \code{hybrid_weight}.
#'   Seit 1.7.0 zaehlen beide mittleren Quadrate in Einheiten der Wirkung von drag: der Niveaufehler geteilt
#'   durch das Mittel von ((t_j - t_1) / 36500)^2, der Renditefehler durch das Mittel von ((t_{j+h} - t_j) /
#'   36500)^2 ueber die Beobachtungstage t_j. Das Gewicht wirkt damit wie ein Anteil zwischen den beiden
#'   reinen Loesungen (bis 1.6.6 ueberwog der Niveaufehler, die Loesung lag fast bei "level"); loss_value hat
#'   bei "hybrid" die Einheit Prozent p. a.
#' @param lag Verzoegerung des Index gegenueber dem Produkt in Zeilen
#'   (ganzzahlig, Standard 0; bei k > 0 wird die Produktrendite in Zeile t mit
#'   der Indexrendite aus Zeile t - k modelliert) oder \code{"auto"} (Lag aus
#'   -2..2 mit der hoechsten Korrelation, bei negativem Hebel der niedrigsten).
#'   Seit 1.6.4 mit Betrag kleiner als die Zeilenzahl von data.
#'   Ist bei "auto" keine der fuenf Korrelationen bestimmbar (jede braucht mindestens 30 gemeinsame Renditen, keine konstante Reihe), meldet die Funktion das seit 1.6.4 (lag dann angeben).
#' @param rate_lag Verzoegerung des Zinssatzes in Zeilen (Standard 0 = Satz
#'   des Tages t; k > 0 = Satz aus Zeile t - k).
#' @param start,end Optionales Fit-Fenster (Datum oder Zeichenkette
#'   "JJJJ-MM-TT"); \code{NULL} (Standard) = gesamte Ueberlappung. Mindestens
#'   20 gemeinsame Beobachtungen.
#' @param method \code{"optimize"} (Standard; ein Parameter mit
#'   \code{stats::optimize()} (Brent), mehrere mit projiziertem BFGS (C-Bibliothek von SimLev) innerhalb von
#'   \code{bounds}) oder \code{"grid"} (Gittersuche fuer genau einen Parameter,
#'   wie im Skript).
#' @param grid Gitterwerte fuer \code{method = "grid"} in der Einheit des
#'   Parameters (drag, spread: Prozent p. a.; beta: Faktor); Standard
#'   \code{seq(-3, 3, by = 0.005)}.
#' @param bounds Benannte Liste von Suchintervallen \code{c(unten, oben)} je
#'   Parameter fuer \code{method = "optimize"}, in der Einheit des Parameters;
#'   Standard \code{list(drag = c(-10, 10), spread = c(-5, 10),
#'   beta = c(0.5, 1.5)}. Eine eigene Liste ergaenzt die Standardliste:
#'   Nicht genannte Parameter behalten ihr Standardintervall (je Eintrag
#'   \code{c(unten, oben)} mit unten < oben).
#' @param ter_basis,rate_basis Tagesbasis fuer TER (Standard 365) und fuer
#'   Zins und Spread (Standard 360, Act/360).
#'   Seit 1.6.4 Zahlen > 0.
#' @param accrual Abgrenzung der TER: \code{"linear"} (Standard,
#'   TER * T / 365, Fondsbuchhaltung) oder \code{"geometric"}
#'   ((1 + TER)^(T/365) - 1, wie in den Skripten).
#' @param index_fill Fuellmethode fuer Indexluecken: "locf" (Standard),
#'   "linear" oder "stine" (Stineman-Interpolation nach Stineman 1980, skaliert
#'   wie stinepack; eigene Umsetzung in der C-Bibliothek von SimLev).
#'   Fuehrende Luecken bleiben \code{NA}.
#' @param validate Logisch (Standard \code{TRUE}): Out-of-Sample-Pruefung
#'   (Fit auf der juengeren Haelfte der Produktbeobachtungen, Test auf der
#'   aelteren, also in Backcast-Richtung); erst ab 80 Beobachtungen.
#'
#' @return Objekt der Klasse \code{SimLevBackcastFit}, eine Liste mit u. a.
#'   \describe{
#'     \item{params}{Liste \code{drag}, \code{spread} (Prozent p. a.) und
#'       \code{beta} (Faktor).}
#'     \item{fitted, model, objective, loss, loss_value, method, horizon, lag}{Fit-Einstellungen,
#'       Wert der Zielfunktion und verwendeter Lag (Zeilen).}
#'     \item{diagnostics, diagnostics_unfitted}{Kennzahlen Simulation vs.
#'       Produkt mit bzw. ohne gefittete Parameter: \code{n_obs},
#'       \code{years}, \code{start}, \code{end}, \code{tracking_error}
#'       (Prozent p. a.), \code{tracking_difference} (Prozentpunkte p. a.),
#'       \code{cagr_sim}, \code{cagr_product}, \code{final_deviation},
#'       \code{max_abs_deviation} (jeweils Prozent), \code{rmse_level}
#'       (RMSE der Log-Niveaus x 100), \code{correlation}, \code{r_squared}
#'       und \code{deviation} (data.frame date, deviation = 1 - Sim/Produkt
#'       als Anteil).}
#'     \item{grid, grid_metrics}{Bei \code{method = "grid"}: data.frame
#'       (value, loss) und bestes Gitterelement je Fehlermetrik, sonst \code{NULL}.}
#'     \item{validation}{Out-of-Sample-Ergebnis (Zeitraeume \code{train},
#'       \code{test}, Parameter \code{par}, Testkennzahlen in Prozent) oder
#'       \code{NULL}.}
#'     \item{regression}{Regressionsfit (nur "linear"/"spline"): \code{coef}
#'       (Achsenabschnitt, Steigung) bzw. \code{fit} (Splineobjekt der C-Bibliothek
#'       mit \code{x}, \code{y}, \code{gam}, \code{lambda}, \code{df},
#'       \code{gcv}; kein \code{smooth.spline}-Objekt).}
#'     \item{inception, window}{Erstes Produktdatum und Fit-Fenster.}
#'     \item{drag_per_day}{Drag in Prozent je Kalendertag.}
#'     \item{call_args}{Daten und Modellangaben fuer [backcast()].}
#'   }
#'
#' @examples
#' set.seed(1)
#' n <- 3000
#' d <- seq.Date(as.Date("2010-01-01"), by = "day", length.out = n)
#' idx <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' rate <- rep(2, n)
#' etf_ret <- 2 * c(0, diff(idx) / head(idx, -1)) - 1 * rate / 100 / 360 -
#'   0.6 / 100 / 365
#' etf <- 50 * cumprod(1 + etf_ret)
#' etf[1:1500] <- NA                          # Produkt erst ab Tag 1501
#' df <- data.frame(date = d, etf = etf, idx = idx, rate = rate)
#' fit <- backcast_fit(df, product = "etf", index = "idx", ter = 0.5,
#'                     leverage = 2, rate = "rate")
#' fit
#' fit$params$drag                            # ca. 0.1 (Prozent p. a.)
#' bc <- backcast(fit)
#' head(bc)
#'
#' @seealso [backcast()], [series_leverage()], [simulation()]
#' @export
backcast_fit <- function(data, product, index,
                         ter = 0, leverage = 1, rate = NULL, fx = NULL,
                         model = c("structural", "linear", "spline"),
                         fit = "drag", fixed = list(),
                         objective = c("level", "return", "hybrid"),
                         loss = c("rmse", "mse", "mae", "median", "max"),
                         horizon = 1L, hybrid_weight = 0.5,
                         lag = 0L, rate_lag = 0L,
                         start = NULL, end = NULL,
                         method = c("optimize", "grid"),
                         grid = seq(-3, 3, by = 0.005),
                         bounds = list(drag = c(-10, 10), spread = c(-5, 10), beta = c(0.5, 1.5)),
                         ter_basis = 365, rate_basis = 360,
                         accrual = c("linear", "geometric"),
                         index_fill = c("locf", "linear", "stine"),
                         validate = TRUE) {
  model     <- .sl_arg(model, "backcast_fit")
  objective <- .sl_arg(objective, "backcast_fit")
  loss      <- .sl_arg(loss, "backcast_fit")
  method    <- .sl_arg(method, "backcast_fit")
  accrual   <- .sl_arg(accrual, "backcast_fit")
  index_fill <- .sl_arg(index_fill, "backcast_fit")
  fn <- "backcast_fit"                                            # seit 1.6.4 vor der Rechnung
  .bc_check_args(fn, data, product, index, ter, leverage, rate, fx, rate_lag, ter_basis, rate_basis)
  if (is.factor(fit)) chk_stop("faktor", fn, "fit")
  .bc_check_par(fixed, fn, "fixed")
  .e4_count(horizon, fn, "horizon")
  chk_prob(hybrid_weight, fn, "hybrid_weight")
  .bc_check_lag(lag, data, fn)
  if (!is.null(start)) start <- chk_date1(start, fn, "start")     # keine Zahl
  if (!is.null(end)) end <- chk_date1(end, fn, "end")
  if (is.factor(grid) || !is.numeric(grid) || !is.null(dim(grid)) || !length(grid) || !all(is.finite(grid)))
    chk_stop("e2.zahlen_endlich", fn, "grid")
  chk_bool1(validate, fn, "validate")
  fit <- unique(as.character(fit))
  if (length(fit) && !all(fit %in% c("drag", "spread", "beta")))
    stop(chk_msg("c.m_backcast_fit"))
  # Eigene Suchintervalle ergaenzen die Standardliste (fehlende Parameter behalten ihr Intervall)
  if (!is.list(bounds) || (length(bounds) && (is.null(names(bounds)) || !all(names(bounds) %in% c("drag", "spread", "beta")))))
    stop(chk_msg("c.m_backcast_fit_2"))
  bounds <- utils::modifyList(list(drag = c(-10, 10), spread = c(-5, 10), beta = c(0.5, 1.5)), bounds)
  for (k in names(bounds)) { b <- bounds[[k]]
    if (is.factor(b) || !is.numeric(b) || length(b) != 2L || !all(is.finite(b)) || b[1] >= b[2] ||
        !is.finite(b[2] - b[1]))   # seit 1.6.4 ohne Wert, endlich; Breite endlich (sonst endlose Brent-Suche)
      stop(chk_msg("c.m_backcast_fit_3", k)) }
  # seit 1.6.7: Parametersatz im Kern (sl_backcast_fitset), Warnungen in derselben Reihenfolge
  fs <- .sl_backcast_fitset(if (model == "structural") 0L else 1L, leverage, match(fit, c("drag", "spread", "beta")))
  for (cd in fs$codes) {
    if (cd == 4L) warning(chk_msg("c.m_backcast_fit_4"))
    else if (cd == 5L) warning(chk_msg("c.m_backcast_fit_5", format(leverage)))
    else warning(chk_msg("c.bc_kollinear", fn), call. = FALSE)   # seit 1.6.5: drag und spread gemeinsam nicht bestimmbar
  }
  fit <- c("drag", "spread", "beta")[fs$fit]

  # Lag automatisch bestimmen (seit 1.6.7 im Kern, sl_backcast_lag)
  lag_auto <- identical(lag, "auto")
  prep <- .bc_prepare(data, product, index, ter, leverage, rate, fx, as.integer(rate_lag),
                      ter_basis, rate_basis, accrual, index_fill, if (lag_auto) 0L else as.integer(lag))
  if (lag_auto) {
    lg <- .sl_backcast_lag(prep$x, prep$prod, leverage)
    for (k in which(lg$sd0 != 0L)) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"),
                                               quote(stats::cor(xs[ok], pr[ok])))
    # keine der fuenf Korrelationen bestimmbar (<= 30 gemeinsame Renditen, Luecken, konstante Reihe): seit 1.6.4 eine
    # Meldung in allen drei Sprachen (bis 1.6.3 "argument is of length zero")
    if (lg$code) chk_stop("ut3.lag_auto", "backcast_fit")
    lag <- lg$lag
    prep <- .bc_prepare(data, product, index, ter, leverage, rate, fx, as.integer(rate_lag),
                        ter_basis, rate_basis, accrual, index_fill, as.integer(lag))
  }

  # Fit-Fenster: Ueberlappung Produkt & Index (seit 1.6.7 im Kern, sl_backcast_window)
  day <- as.numeric(prep$dates)
  t0 <- if (is.null(start)) NaN else as.numeric(as.Date(start)); t1 <- if (is.null(end)) NaN else as.numeric(as.Date(end))
  wd <- .sl_backcast_window(prep$prod, prep$idx, day, t0, t1)
  if (wd$code) stop(chk_msg("c.m_backcast_fit_6"))
  w0 <- wd$w0; w1 <- wd$w1
  win <- w0:w1
  inception <- prep$dates[.bcs_rv(4, prep$prod, nout = 1L)]

  make_obs <- function(rows) {
    k <- .sl_backcast_window(prep$prod, prep$idx, day, t0, t1, rows[1], rows[length(rows)])
    list(pos = k$pos, logp = k$logp)
  }
  obs <- list(pos = wd$pos, logp = wd$logp)
  # seit 1.6.4: ohne Renditepaare waere die Zielfunktion leer (bis 1.6.3 Ergebnis an der Suchgrenze)
  if (objective != "level" && horizon >= length(obs$pos)) chk_stop("e4.horizont", fn, length(obs$pos))

  # Regression (nur Regressionsmodelle), auf 1-Schritt-Renditen der Beobachtungen (Paare im Kern, sl_backcast_regpairs)
  fit_reg <- function(rows) {
    if (model == "structural") return(NULL)
    rp <- .sl_backcast_regpairs(prep$prod, prep$x, prep$dd, make_obs(rows)$pos, rows[1])   # direkt aufeinanderfolgende Zeilen
    if (length(rp$y) < 20) stop(chk_msg("c.m_fit_reg"))
    # seit 1.6.7 Achsenabschnitt je Kalendertag: y = a dd + b x (bis 1.6.6 a je Zeile)
    if (model == "linear") list(coef = stats::setNames(.sl_lsfit(cbind(rp$dd, rp$x), rp$y)$coefficients, c("x1", "x2")))
    else list(fit = .sl_smspline_fit(rp$x, rp$y))   # Glaettungsspline (Reinsch 1967, GCV)
  }
  reg <- fit_reg(win)

  par0 <- utils::modifyList(list(drag = 0, spread = 0, beta = 1), fixed)
  # seit 1.6.7 alle Suchwege im Kern mit der einen Zielfunktion (kompensierte Summen): ohne Parameter ein Zielwert,
  # Gitter (sl_backcast_grid; metrics = FALSE in der Validierung nur die Zielwerte), ein Parameter Brent
  # (sl_backcast_fit1, tol 1e-8, danach ein weiterer Zielwert wie optimize), mehrere projizierter BFGS (sl_backcast_fit;
  # rmse, mse, hybrid mit analytischem Gradienten, mae, median, max mit zentralen Differenzen wie bisher .sl_optim)
  run_fit <- function(rows, ob, rg, metrics = TRUE) {
    pb <- .bc_cprob(prep, model, rg, rows, ob, objective, loss, horizon, hybrid_weight)
    p0 <- as.double(c(par0[["drag"]], par0[["spread"]], par0[["beta"]]))
    if (!length(fit)) return(list(par = par0, value = .sl_backcast_obj(pb, p0, integer(0))$value, grid = NULL))
    fi <- match(fit, c("drag", "spread", "beta"))
    if (method == "grid") {
      if (length(fit) != 1L) stop(chk_msg("c.m_run_fit"))
      g <- .sl_backcast_grid(pb, p0, fi, grid, metrics)
      p <- par0; p[[fit]] <- grid[g$best]
      if (!metrics) return(list(par = p, value = g$value, grid = NULL))
      return(list(par = p, value = g$value, grid = data.frame(value = grid, loss = g$vals),
                  metrics = stats::setNames(as.double(grid[g$metrics]), .BC_METRIK), rand = g$rand))
    }
    if (length(fit) == 1L) {
      b <- bounds[[fit]]
      o <- .sl_backcast_fit1(pb, p0, fi, b[1], b[2], 1e-8)
      for (i in seq_len(o$nbad)) .sl_st_warn(.sl_fmin_msg(2L), quote(stats::optimize(function(t) obj(t), lower = b[1],
                                                                                     upper = b[2], tol = 1e-8)))
      p <- par0; p[[fit]] <- o$par
      return(list(par = p, value = o$value, grid = NULL, rand = o$rand))
    }
    lo <- vapply(fit, function(k) bounds[[k]][1], 0); hi <- vapply(fit, function(k) bounds[[k]][2], 0)
    o <- .sl_backcast_fit(pb, p0, fi, lo, hi, rand = TRUE)
    p <- par0; p[fit] <- as.list(o$par)
    list(par = p, value = o$value, grid = NULL, convergence = o$convergence, rand = o$rand)
  }

  res <- run_fit(win, obs, reg)
  # seit 1.6.5: Schaetzwert an der Suchgrenze bzw. am Gitterrand und fehlende Konvergenz melden (Rand seit 1.6.7 aus
  # dem Kern: Gitterrand bzw. 1e-6 der Intervallbreite)
  rb <- as.integer(if (is.null(res$rand)) 0L else res$rand)
  for (i in seq_along(fit)) if (bitwAnd(rb, bitwShiftL(1L, i - 1L)) != 0L)
    warning(chk_msg("c.bc_rand", fn, fit[i], format(res$par[[fit[i]]], digits = 6)), call. = FALSE)
  if (!is.null(res$convergence) && res$convergence != 0) warning(chk_msg("c.bc_konvergenz", fn, res$convergence), call. = FALSE)
  r_all <- .bc_model_returns(prep, res$par, model, reg)
  dk <- .bc_diag_kern(r_all[win], seq_along(win), obs, prep$dates[win]); diag <- dk$d
  # seit 1.6.7: Regressionsmodelle setzen den bedingten Erwartungswert ein; bei niedrigem R^2 ein Hinweis (Merker des Kerns)
  if (model != "structural" && bitwAnd(dk$flags, 2L) != 0L)
    message(chk_msg("c.bc_r2", fn, model, format(diag$r_squared, digits = 3), format(sqrt(diag$r_squared), digits = 3)))
  diag_naive <- .bc_diagnostics(.bc_model_returns(prep, par0, model, reg)[win], seq_along(win), obs, prep$dates[win])

  # Out-of-Sample: Fit auf juengerer Haelfte, Test auf aelterer Haelfte
  oos <- NULL
  if (validate && length(obs$pos) >= 80) {
    cut_row <- win[obs$pos[floor(length(obs$pos) / 2)]]
    tr_rows <- cut_row:w1; te_rows <- w0:cut_row
    ob_tr <- make_obs(tr_rows); ob_te <- make_obs(te_rows)
    rg_tr <- tryCatch(fit_reg(tr_rows), error = function(e) NULL)
    if (model == "structural" || !is.null(rg_tr)) {
      res_tr <- run_fit(tr_rows, ob_tr, rg_tr, metrics = FALSE)   # nur par
      d_te <- .bc_diagnostics(.bc_model_returns(prep, res_tr$par, model, rg_tr)[te_rows],
                              seq_along(te_rows), ob_te, prep$dates[te_rows])
      d_te0 <- .bc_diagnostics(.bc_model_returns(prep, par0, model, rg_tr)[te_rows],
                               seq_along(te_rows), ob_te, prep$dates[te_rows])
      oos <- list(train = c(prep$dates[tr_rows[1]], prep$dates[w1]),
                  test = c(prep$dates[w0], prep$dates[cut_row]),
                  par = res_tr$par,
                  test_rmse_level = d_te$rmse_level, test_tracking_difference = d_te$tracking_difference,
                  test_tracking_error = d_te$tracking_error,
                  naive_rmse_level = d_te0$rmse_level, naive_tracking_difference = d_te0$tracking_difference)
    }
  }

  out <- list(
    params = res$par, fitted = fit, model = model, objective = objective, loss = loss,
    loss_value = res$value, method = method, horizon = horizon, lag = as.integer(lag),
    diagnostics = diag, diagnostics_unfitted = diag_naive,
    grid = res$grid, grid_metrics = res$metrics, validation = oos,
    convergence = if (is.null(res$convergence)) 0L else as.integer(res$convergence),   # seit 1.6.5
    regression = reg, inception = inception, window = c(prep$dates[w0], prep$dates[w1]),
    drag_per_day = .bcs_rv(3, res$par$drag),   # Prozent je Kalendertag (Skript-Einheit; seit 1.6.7 im Kern)
    call_args = list(data = data, product = product, index = index, ter = ter,
                     leverage = leverage, rate = rate, fx = fx, rate_lag = as.integer(rate_lag),
                     ter_basis = ter_basis, rate_basis = rate_basis, accrual = accrual,
                     index_fill = index_fill)
  )
  class(out) <- "SimLevBackcastFit"
  out
}


#' Produkt-Kursreihe zurueckrechnen und verketten
#'
#' Rechnet ein Produkt mit den Parametern aus [backcast_fit()] (oder fest
#' vorgegebenen Parametern) ueber die gesamte Indexhistorie und verkettet die
#' Simulation renditebasiert (Chain-Linking) mit der echten Produktreihe ab
#' Auflegung. Es entsteht kein Sprung am Verkettungstag; ab dem
#' Verkettungstag stimmt \code{value} (ohne \code{rebase}) an allen
#' Beobachtungstagen mit den echten Kursen ueberein. Das Ergebnis kann z. B.
#' nach Umbenennen von \code{value} als Kursspalte fuer [simulation()]
#' dienen.
#'
#' @param fit Ein \code{SimLevBackcastFit}-Objekt aus [backcast_fit()].
#'   Alternativ \code{NULL} (Standard), dann werden \code{data},
#'   \code{product}, \code{index} und die Modellangaben ueber \code{...}
#'   uebergeben und \code{params} direkt verwendet (nur Strukturmodell).
#' @param data Bei \code{fit}: optional anderer Datensatz (z. B. laengere
#'   Indexhistorie) mit denselben Spaltennamen; \code{NULL} (Standard) =
#'   Datensatz des Fits. Bei \code{fit = NULL} Pflicht (Format wie in
#'   [backcast_fit()]).
#'   Seit 1.7.0 rechnet die Rueckrechnung nur auf den Handelszeilen (wie in backcast_fit()); Zeilen ohne
#'   Handel von Index und Produkt tragen den Vorwert (return 0, source "filled" nach dem Verkettungstag).
#' @param params Optional Liste mit \code{drag}, \code{spread} (Prozent p. a.)
#'   und/oder \code{beta} (Faktor). Ueberschreibt einzelne Parameter des Fits;
#'   ohne Fit gelten fuer fehlende Eintraege drag = 0, spread = 0, beta = 1.
#' @param splice \code{"inception"} (Standard: echte Renditen ab dem ersten
#'   Produktkurs), \code{"none"} (reine Modellreihe) oder ein Datum: echte
#'   Renditen ab dem ersten Produktkurs an oder nach diesem Datum (Fehler,
#'   wenn danach kein Produktkurs vorliegt).
#' @param fill Fuellmethode fuer Produktluecken nach der Verkettung:
#'   "locf" (Standard, wie die Engine), "linear", "stine" (Stineman, wie bei \code{index_fill}) oder "model"
#'   (Lueckentage mit Modellrenditen, Endpunkte aus echten Kursen; erhaelt die
#'   echten Kurse an allen Beobachtungstagen).
#' @param rebase \code{NULL} (Standard; Produkteinheiten, echte Kurse bleiben
#'   erhalten) oder Startwert der Reihe am ersten Indextag, z. B. 100
#'   (\code{value} und \code{model} werden skaliert, \code{product} nicht).
#'   Seit 1.6.4 eine Zahl > 0.
#' @param residuals "none" (Standard) oder "resample" (seit 1.7.0, nur mit fit): zu den Modellrenditen der
#'   Rueckrechnungszeilen wird je Zeile ein Residuum addiert (Produkt- minus Modellrendite
#'   aufeinanderfolgender Handelszeilen im Fit-Fenster, gleichmaessig mit Zuruecklegen gezogen); die
#'   Schwankung der Rueckrechnung entspricht dann der des Produkts. model bleibt ohne Residuen.
#' @param seed Startwert der Ziehung der Residuen (nur mit residuals = "resample"); NULL = aus dem Zufallszustand der
#'   Sitzung (simlev_seed()).
#' @param ... Bei \code{fit = NULL}: Argumente wie in [backcast_fit()]
#'   (\code{product}, \code{index} als Pflicht; \code{ter} (Standard 0),
#'   \code{leverage} (1), \code{rate} (\code{NULL} = 0), \code{fx},
#'   \code{rate_lag}, \code{ter_basis}, \code{rate_basis}, \code{accrual},
#'   \code{index_fill}, \code{lag}; \code{model} nur "structural").
#'   Seit 1.6.4 mit \code{fit} nicht erlaubt (die Angaben stammen aus dem Fit).
#'
#' @return data.frame der Klasse \code{c("SimLevBackcast", "data.frame")} mit
#'   einer Zeile je Zeile von \code{data}: \code{date}, \code{value}
#'   (verkettete Reihe; \code{NA} vor dem ersten Indexwert), \code{return}
#'   (einfache Rendite von \code{value} als Anteil), \code{model} (reine
#'   Modellreihe auf gleichem Niveau), \code{product} (Rohdaten) und
#'   \code{source} ("backcast", "product" oder "filled"). Attribute
#'   \code{"fit"} (Fit-Objekt oder \code{NULL}), \code{"params"} (verwendete
#'   Parameter) und \code{"splice_date"} (Verkettungsdatum oder \code{NA}).
#' @examples
#' # Ohne Fit: Hebelprodukt mit bekannten Kosten zurueckrechnen
#' set.seed(1); n <- 1000
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$idx <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' d$etf <- series_leverage(d, "idx", leverage = 2, rate = 2, expense = 0.6)
#' d$etf[1:600] <- NA                       # Produkt erst ab Tag 601
#' bc <- backcast(data = d, product = "etf", index = "idx", leverage = 2,
#'                rate = 2, ter = 0.6, rebase = 100)
#' bc[599:602, ]
#' table(bc$source)
#' attr(bc, "splice_date")
#' @seealso [backcast_fit()], [series_leverage()], [simulation()]
#' @export
backcast <- function(fit = NULL, data = NULL, params = NULL,
                     splice = "inception",
                     fill = c("locf", "linear", "stine", "model"),
                     rebase = NULL, residuals = c("none", "resample"), seed = NULL, ...) {
  fill <- .sl_arg(fill, "backcast")
  residuals <- .sl_arg(residuals, "backcast")
  fn <- "backcast"                                                # seit 1.6.4 vor der Rechnung
  dots <- list(...)
  if (length(dots) && (is.null(names(dots)) || any(!nzchar(names(dots))))) chk_stop("argument_unbekannt", fn, "")
  chk_dots(names(dots), c("product", "index", "ter", "leverage", "rate", "fx", "rate_lag", "ter_basis", "rate_basis",
                          "accrual", "index_fill", "lag", "model"), fn)
  if (!is.null(fit) && !inherits(fit, "SimLevBackcastFit")) stop(chk_msg("c.m_backcast"))
  chk_df(data, fn, "data", null_ok = TRUE)
  .bc_check_par(params, fn, "params", null_ok = TRUE)
  if (!(identical(splice, "inception") || identical(splice, "none") || inherits(splice, c("Date", "POSIXt")) ||
        (is.character(splice) && length(splice) == 1L && !is.na(splice))) || length(splice) != 1L)
    chk_stop("e4.splice", fn)                                     # keine Zahl, kein Faktor
  if (!is.null(rebase)) chk_num1(rebase, fn, "rebase", lo = 0, lo_open = TRUE)
  if (is.null(fit)) {
    if (is.null(data)) stop(chk_msg("c.m_backcast_2"))
    a <- utils::modifyList(list(ter = 0, leverage = 1, rate = NULL, fx = NULL, rate_lag = 0L,
                                ter_basis = 365, rate_basis = 360, accrual = "linear",
                                index_fill = "locf"), dots)
    # seit 1.6.5: genaue Namen ([[ ]], $ fand per Teilnamen index_fill)
    if (is.null(a[["product"]]) || is.null(a[["index"]])) stop(chk_msg("c.m_backcast_3"))
    a$data <- data
    model <- dots$model %||% "structural"
    if (!identical(model, "structural")) stop(chk_msg("c.m_backcast_4"))
    .bc_check_args(fn, data, a$product, a$index, a$ter, a$leverage, a$rate, a$fx, a$rate_lag, a$ter_basis, a$rate_basis)
    chk_choice(a$accrual, fn, "accrual", c("linear", "geometric"))     # bis 1.6.3 unbekannte Werte still "linear"
    chk_choice(a$index_fill, fn, "index_fill", c("locf", "linear", "stine"))
    .bc_check_lag(dots$lag %||% 0L, data, fn, auto_ok = FALSE)    # ohne Fit kein 'auto'
    reg <- NULL
    par <- utils::modifyList(list(drag = 0, spread = 0, beta = 1), params %||% list())
    lag <- as.integer(dots$lag %||% 0L)
  } else {
    if (!inherits(fit, "SimLevBackcastFit")) stop(chk_msg("c.m_backcast"))
    if (length(dots)) chk_stop("e4.fit_angabe", fn, names(dots)[1])   # bis 1.6.3 still ignoriert
    a <- fit$call_args
    if (!is.null(data)) {
      a$data <- data                                              # seit 1.6.4 wie im Fit geprueft
      .bc_check_args(fn, data, a$product, a$index, a$ter, a$leverage, a$rate, a$fx, a$rate_lag, a$ter_basis, a$rate_basis)
    }
    model <- fit$model; reg <- fit$regression; lag <- fit$lag
    par <- utils::modifyList(fit$params, params %||% list())
  }

  prep <- .bc_prepare(a$data, a$product, a$index, a$ter, a$leverage, a$rate, a$fx,
                      as.integer(a$rate_lag), a$ter_basis, a$rate_basis, a$accrual,
                      a$index_fill, lag)
  r_mod <- .bc_model_returns(prep, par, model, reg)
  n <- prep$n
  prod <- prep$prod
  first_idx <- min(which(!is.na(prep$idx)))
  seq_len(first_idx)                                              # ohne Indexwert wie bisher (seq_len(Inf))
  obs <- which(!is.na(prod))

  # Verkettungszeitpunkt (seit 1.6.7 im Kern, sl_backcast_k0)
  sd0 <- NaN
  if (identical(splice, "none") || !length(obs)) {
    md <- 0L
  } else if (identical(splice, "inception")) {
    md <- 1L
  } else {
    sd0 <- .to_date(splice, "splice")
    if (length(sd0) != 1L || is.na(sd0)) stop(chk_msg("c.m_backcast_5"))
    md <- 2L
  }
  kk <- .sl_backcast_k0(prod, as.numeric(prep$dates), md, as.numeric(sd0))
  if (kk[3]) stop(chk_msg("m.backcast", # seit 1.6.4 ohne Eingabewert
                          format(prep$dates[kk[2]])))
  k0 <- kk[1]

  # Verkettung im Kern (seit 1.6.7, sl_backcast_chain): echte Renditen ab k0 mit Lueckenbehandlung (fill, "model":
  # Modellrenditen auf echte Endpunkte skaliert), Niveau mit Anker am ersten echten Produktkurs (oder 100 am
  # Indexbeginn), an Produkttagen genau der Produktkurs, rebase
  # seit 1.6.7 Reststreuung auf Wunsch: Residuen (Produkt- minus Modellrendite) des Fit-Fensters, gleichmaessig mit
  # Zuruecklegen gezogen (Hauptstrom von seed) und zur Modellrendite der Rueckrechnungszeilen addiert (Kern)
  resid <- NULL
  if (residuals == "resample") {
    if (is.null(fit)) chk_stop("c.bc_resid_fit", fn)
    wd <- .sl_backcast_window(prod, prep$idx, as.numeric(prep$dates), as.numeric(fit$window[1L]), as.numeric(fit$window[2L]))
    rz <- .sl_backcast_resid(prod, r_mod, max(wd$w0, 1L), max(wd$w1, 1L), k0)
    if (wd$w0 < 1L || rz$pool_n < 1L) chk_stop("c.bc_resid_leer", fn)
    dr <- .sl_sample(rz$pool_n, rz$back_n, replace = TRUE, stream = .sl_main_stream(seed, fn))
    resid <- .sl_backcast_resid(prod, r_mod, wd$w0, wd$w1, k0, dr)$out
  }
  # seit 1.6.7 auf den Handelszeilen; Zeilen ohne Handel tragen den Vorwert (Kern, handel)
  ch <- .sl_backcast_chain(prod, prep$idx, r_mod, k0, switch(fill, locf = 1L, linear = 3L, stine = 5L, model = 8L),
                           if (is.null(rebase)) NaN else rebase, handel = prep$handel, resid = resid)
  nv <- prep$n_voll
  # seit 1.6.5: Produktkurse enden vor dem Datenende -> Warnung
  if (k0 > 0L && ch$last_obs < nv)
    warning(chk_msg("c.bc_ende", fn, format(prep$dates_voll[ch$last_obs]), nv - ch$last_obs), call. = FALSE)
  out <- data.frame(date = prep$dates_voll, value = ch$value,
                    return = ch$ret,
                    model = ch$model, product = prep$prod_voll, source = c("backcast", "product", "filled")[ch$source + 1L],
                    stringsAsFactors = FALSE)
  attr(out, "fit") <- fit
  attr(out, "params") <- par
  attr(out, "splice_date") <- if (k0 > 0L) prep$dates[k0] else NA
  class(out) <- c("SimLevBackcast", "data.frame")
  out
}


# ─────────────────────────────────────────────────────────────────────────────
# Methoden
# ─────────────────────────────────────────────────────────────────────────────

#' Methoden fuer Backcast-Objekte
#'
#' Ausgabe-, Zusammenfassungs- und Grafikmethoden fuer Ergebnisse von
#' [backcast_fit()] (\code{SimLevBackcastFit}) und [backcast()]
#' (\code{SimLevBackcast}). \code{print()} eines Fits zeigt Parameter und
#' Abweichungskennzahlen ohne und mit Fit (in Prozent);
#' \code{plot()} eines Fits zeigt die Pfadabweichung im Fit-Fenster (und bei
#' Gittersuche die Verlustkurve), \code{plot()} eines Backcasts die
#' verkettete Reihe, die durchgehende Modellreihe und das Verkettungsdatum.
#'
#' @param x Ein \code{SimLevBackcastFit}- bzw. \code{SimLevBackcast}-Objekt.
#' @param object Ein \code{SimLevBackcastFit}-Objekt.
#' @param log Logisch: logarithmische y-Achse (Standard \code{TRUE}; nur
#'   \code{plot()} eines \code{SimLevBackcast}).
#' @param ... Weitere Argumente: bei \code{plot()} an \code{plot()} der ersten
#'   Grafik weitergereicht, bei \code{print()} eines \code{SimLevBackcast} an
#'   \code{print()} der ersten Zeilen; sonst ohne Wirkung.
#' @return \code{print()} und \code{plot()}: das Objekt (unsichtbar).
#'   \code{summary()} eines Fits druckt den Fit und gibt unsichtbar eine Liste
#'   mit \code{params}, \code{diagnostics} (ohne \code{deviation}) und
#'   \code{validation} zurueck.
#' @name SimLevBackcast-methods
#' @keywords internal
NULL

#' @rdname SimLevBackcast-methods
#' @export
print.SimLevBackcastFit <- function(x, ...) {
  d <- x$diagnostics; d0 <- x$diagnostics_unfitted
  cat("\n")
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  cat("                    SimLev Backcast-Fit                        \n")
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n\n")
  cat(sprintf("  Modell:           %s (Ziel: %s, Verlust: %s, Methode: %s)\n",
              x$model, x$objective, x$loss, x$method))
  cat(sprintf("  Fit-Fenster:      %s bis %s (%d Beobachtungen, %.1f Jahre)\n",
              format(d$start), format(d$end), d$n_obs, d$years))
  cat(sprintf("  Hebel / Lag:      %s / %d Zeilen\n", format(x$call_args$leverage), x$lag))
  cat("\n  Parameter\n  \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\n")
  p <- x$params
  mark <- function(k) if (k %in% x$fitted) "(gefittet)" else "(fest)"
  if (x$model == "structural") cat(sprintf("  Beta:             %.5f %s\n", p$beta, mark("beta")))
  if (x$call_args$leverage != 1) cat(sprintf("  Spread:           %+.4f %% p. a. %s\n", p$spread, mark("spread")))
  cat(sprintf("  Drag:             %+.4f %% p. a. %s  (= %+.6f %% je Tag)\n", p$drag, mark("drag"), x$drag_per_day))
  if (!is.null(x$regression$coef))
    cat(sprintf("  Regression:       a = %.3e je Kalendertag, b = %.5f\n", x$regression$coef[1], x$regression$coef[2]))
  cat("\n  Abweichung Simulation vs. Produkt     ohne Fit     mit Fit\n  \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\n")
  row <- function(lbl, a, b, unit = "%") cat(sprintf("  %-34s %9.4f%s %9.4f%s\n", lbl, a, unit, b, unit))
  row("Tracking Error p. a.", d0$tracking_error, d$tracking_error)
  row("Tracking Difference p. a.", d0$tracking_difference, d$tracking_difference)
  row("Endabweichung kumuliert", d0$final_deviation, d$final_deviation)
  row("Max. Pfadabweichung", d0$max_abs_deviation, d$max_abs_deviation)
  row("RMSE Log-Niveau", d0$rmse_level, d$rmse_level)
  cat(sprintf("  %-34s %10.4f  %10.4f\n", "Korrelation Tagesrenditen", d0$correlation, d$correlation))
  if (!is.null(x$validation)) {
    v <- x$validation
    cat("\n  Out-of-Sample (Fit j\u00fcngere, Test \u00e4ltere H\u00e4lfte)\n  \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\n")
    cat(sprintf("  Test-Zeitraum:    %s bis %s\n", format(v$test[1]), format(v$test[2])))
    cat(sprintf("  RMSE Log-Niveau:  %.4f %% (ohne Fit: %.4f %%)\n", v$test_rmse_level, v$naive_rmse_level))
    cat(sprintf("  Tracking Diff.:   %+.4f %% p. a. (ohne Fit: %+.4f %%)\n",
                v$test_tracking_difference, v$naive_tracking_difference))
  }
  if (!is.null(x$grid_metrics)) {
    cat("\n  Gittersuche: bestes Gitterelement je Metrik\n  \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\n")
    for (k in names(x$grid_metrics)) cat(sprintf("  %-26s %+.4f\n", k, x$grid_metrics[[k]]))
  }
  cat("\n\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  invisible(x)
}

#' @rdname SimLevBackcast-methods
#' @export
summary.SimLevBackcastFit <- function(object, ...) {
  print(object)
  invisible(list(params = object$params, diagnostics = object$diagnostics[setdiff(names(object$diagnostics), "deviation")],
                 validation = object$validation))
}

#' @rdname SimLevBackcast-methods
#' @export
plot.SimLevBackcastFit <- function(x, ...) {
  dev <- x$diagnostics$deviation
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mfrow = c(if (is.null(x$grid)) 1 else 2, 1), mar = c(4, 4.6, 2.5, 1), mgp = c(2.9, 0.7, 0), las = 1)
  plot(dev$date, dev$deviation * 100, type = "l", col = "#2C6E9B", lwd = 1,
       xlab = "Datum", ylab = "1 - Sim/Produkt (%)", main = "Pfadabweichung im Fit-Fenster", ...)
  graphics::abline(h = 0, col = "grey50", lty = 2)
  if (!is.null(x$grid)) {
    plot(x$grid$value, x$grid$loss, type = "l", col = "#B5562B",
         xlab = sprintf("%s (%% p. a.)", x$fitted[1]), ylab = x$loss, main = "Gittersuche")
    graphics::abline(v = x$params[[x$fitted[1]]], col = "grey40", lty = 3)
  }
  invisible(x)
}

#' @rdname SimLevBackcast-methods
#' @export
plot.SimLevBackcast <- function(x, log = TRUE, ...) {
  chk_bool1(log, "plot.SimLevBackcast", "log")                    # seit 1.6.4
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(4, 4.6, 2.5, 1), mgp = c(2.9, 0.7, 0), las = 1)
  ok <- is.finite(x$value)
  plot(x$date[ok], x$value[ok], type = "n", log = if (log) "y" else "", xlab = "Datum",
       ylab = if (log) "Wert (log. Skala)" else "Wert", main = "Backcast und Produkt", yaxt = "n", ...)
  at <- graphics::axTicks(2)
  graphics::axis(2, at = at, labels = formatC(at, format = "fg", big.mark = " "))   # Dezimalpunkt, Leerzeichen als Tausendertrenner
  bc <- x$source == "backcast" & ok
  graphics::lines(x$date[ok], x$model[ok], col = "grey65", lwd = 1)
  graphics::lines(x$date[bc], x$value[bc], col = "#B5562B", lwd = 1.2)
  graphics::lines(x$date[!bc & ok], x$value[!bc & ok], col = "#2C6E9B", lwd = 1.2)
  sd0 <- attr(x, "splice_date")
  if (!is.null(sd0) && !is.na(sd0)) graphics::abline(v = sd0, lty = 3, col = "grey40")
  graphics::legend("topleft", bty = "n", lwd = 1.2, col = c("#B5562B", "#2C6E9B", "grey65"),
                   legend = c("Backcast", "Produkt", "Modell durchgehend"))
  invisible(x)
}

#' @rdname SimLevBackcast-methods
#' @export
print.SimLevBackcast <- function(x, ...) {
  n_bc <- sum(x$source == "backcast" & is.finite(x$value))
  cat(sprintf("SimLev Backcast: %d Zeilen, %s bis %s; %d Backcast-Tage, Verkettung am %s\n",
              nrow(x), format(min(x$date)), format(max(x$date)), n_bc,
              format(attr(x, "splice_date"))))
  print(utils::head(as.data.frame(x)), ...)
  invisible(x)
}
