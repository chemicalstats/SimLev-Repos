# =============================================================================
#  ind_indicators_persistence.R  --  Indikatorbibliothek (seit 1.6.6): Persistenz (Hurst, DFA),
#                                Varianzquotient, Turbulenz (Kern core/slk_ind_persist.h)
# -----------------------------------------------------------------------------
#  Huellen ueber .ind_call (ind_indicators.R; Pruefung gegen .IND_SPEC aus core/indikatoren.tsv). Hier nur, was diese
#  Funktionen zusaetzlich brauchen: die Regeln zwischen Argumenten (.ind_regeln_i3c; die Zahl der Skalen von
#  indicator_persistence kommt aus dem Kern, Aufruf ohne Zeilen) und der Weg mehrerer Spalten fuer
#  indicator_turbulence (.ind_multi: alle Spalten in einem Aufruf, gemeinsame Handelstage = Schnitt der Masken).
#  Gegenstuecke: python/simlev/_ind_indicators_persistence.py, julia/src/ind_indicators_persistence.jl.
# =============================================================================

.IND_I3C <- c("indicator_persistence", "indicator_variance_ratio", "indicator_turbulence")

# Regeln zwischen Argumenten (nach den Pruefungen der einzelnen Argumente, gleiche Reihenfolge in Python und Julia):
# q < n (Sonderfallliste 30.2); peng: scales >= order + 2; mindestens zwei Skalen (29.4); Turbulenz mit Tabelle:
# n > Zahl der Spalten (31.2)
.ind_regeln_i3c <- function(fn, sp, j, wahl, par, tab, columns) {
  if (!(fn %in% .IND_I3C)) return(invisible(NULL))
  w <- function(a) .ind_wert(sp, par, a, j)
  if (fn == "indicator_variance_ratio" && !(w("q") < w("n"))) chk_stop("i3c.q_n", fn)
  if (fn == "indicator_persistence") {
    if (wahl == "peng" && .ind_gesetzt(sp, par, "scales") && w("scales") < w("order") + 2) chk_stop("i3c.scales_order", fn)
    r <- .Call(C_ind_run, sp$fam, sp$ids[j], matrix(numeric(0), ncol = 1L), NULL, NULL, par, 1L)
    if (r$info[1L] == 0) chk_stop("i3c.skalen", fn)
  }
  if (fn == "indicator_turbulence" && tab && !(w("n") > length(columns)))
    chk_stop("i3c.n_spalten", fn, length(columns))
  invisible(NULL)
}

# Mehrere Spalten in einem Aufruf (Eingabe "multi" in indikatoren.tsv): je Spalte Maske mit Hinweisen und Kurse > 0,
# dann ein Kernaufruf mit m x k Werten und k Masken; Ausgabe Tabelle mit date und einer Spalte (Name der Ausgabe der
# Funktion, z. B. turbulence), Attribut filled = keine gemeinsamen Handelstage
.ind_multi <- function(fn, sp, j, par, data, columns, trading_days) {
  nr <- nrow(data)
  day <- if (nr) as.numeric(.e5_data_dates(data, fn, paste0(fn, ": data$date"))) else numeric(0)
  xs <- vector("list", length(columns))
  ms <- vector("list", length(columns))
  for (i in seq_along(columns)) {
    col <- columns[i]
    xv <- as.numeric(data[[col]])
    mk <- .ind_spalte_maske(fn, col, xv, data, day, trading_days)
    if (!is.null(mk$x)) xv <- mk$x   # seit 1.7.0 Rolle "stufe": Vorwert in Luecken, alle Zeilen mit Wert
    .ind_kurs(xv, fn, "positiv", col)
    xs[[i]] <- xv
    ms[[i]] <- mk$mask
  }
  # seit 1.6.6: Werte als Vektor mit c(n_out, k), Ausgabe als Vektor; Hinweis-Test billig zuerst
  r <- .Call(C_ind_run, sp$fam, sp$ids[j], unlist(xs), unlist(ms), day, par, c(1L, length(columns)))
  if (nr && r$info[2L] < r$info[1L] && all(is.na(r$out)))
    message(chk_msg("i1a.hinweis_na", fn, r$info[1L], r$info[2L]))
  if (r$info[4L] > 0) message(chk_msg(.ind_flach_msg(fn, NULL, FALSE), fn, r$info[4L]))
  hd <- rep(TRUE, nr)
  for (m in ms) hd <- hd & m != 0
  nm <- sub("^indicator_", "", fn)
  out <- data.frame(date = data$date)
  out[[nm]] <- r$out
  fl <- matrix(!hd, ncol = 1L, dimnames = list(NULL, nm))
  attr(out, "filled") <- fl
  out
}

#' Persistenz: Hurst-Exponent und DFA
#'
#' Siehe die Hilfeseite \code{indicator_persistence}.
#' @export
indicator_persistence <- function(x = NULL, n = NULL, method = c("hurst", "peng"), scales = NULL, order = NULL,
                                  trading = NULL, data = NULL, columns = NULL,
                                  trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_persistence", x, method, list(n = n, scales = scales, order = order),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Varianzquotient nach Lo und MacKinlay
#'
#' Siehe die Hilfeseite \code{indicator_variance_ratio}.
#' @export
indicator_variance_ratio <- function(x = NULL, n = NULL, output = c("ratio", "z", "z_homo"), q = NULL,
                                     trading = NULL, data = NULL, columns = NULL,
                                     trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_variance_ratio", x, output, list(n = n, q = q),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Finanzielle Turbulenz nach Kritzman und Li
#'
#' Siehe die Hilfeseite \code{indicator_turbulence}.
#' @export
indicator_turbulence <- function(x = NULL, n = NULL, per_asset = NULL, trading = NULL, data = NULL, columns = NULL,
                                 trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_turbulence", x, NULL, list(n = n, per_asset = per_asset),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}
