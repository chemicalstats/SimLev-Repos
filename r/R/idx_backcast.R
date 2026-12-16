# =============================================================================
#  idx_backcast.R  —  Rueckrechnung (Backcast) von Produkt-Kursreihen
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
# seit 1.7.0 vorher = FALSE (Lueckenregel, nie rueckwaerts fuellen): vor dem ersten Datum einer Tabelle bzw. dem ersten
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
    # seit 1.7.0 Rolle stufe (sl_kal_spalte), LOCF; mit vorher = FALSE ohne Rueckwaertsfuellen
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

#' Stufenfunktion: Wert gilt ab Datum (vor dem ersten Datum: erster Wert)
#' @keywords internal
#' @noRd
.step_series <- function(from, value, dates, vorher = TRUE) {
  o <- order(from); from <- from[o]; value <- value[o]
  p <- .Call(C_sl_kal_asof, as.vector(as.numeric(from)), as.vector(as.numeric(dates)), vorher)   # seit 1.7.0 im Kern
  if (vorher) return(value[p])
  v <- rep(NA_real_, length(p)); v[p > 0] <- value[p[p > 0]]   # seit 1.7.0: vor dem ersten Datum NA
  v
}

#' Fehlende Werte fuellen
#'
#' @param v numerischer Vektor.
#' @param method "none", "locf", "linear" oder "stine" (Stineman-Interpolation
#'   der inneren Luecken, seit 1.0.0; Stuetzstellen sind die Positionen der
#'   vorhandenen Werte). Seit 1.7.0 alle im Kern (sl_kal_spalte).
#' @param keep_leading Fuehrende NAs beibehalten (TRUE) oder rueckwaerts fuellen.
#' @keywords internal
#' @noRd
.fill_na <- function(v, method = c("locf", "linear", "stine", "none"), keep_leading = FALSE) {
  method <- match.arg(method)
  if (method == "none") return(v)
  # seit 1.7.0 im Kern (sl_kal_spalte, core/slc_gka_kal.cpp; Rolle kurs, Fuellung je Verfahren)
  .Call(C_sl_kal_spalte, v, 0L, switch(method, locf = 1L, linear = 3L, stine = 5L) + if (keep_leading) 1L else 0L)
}
