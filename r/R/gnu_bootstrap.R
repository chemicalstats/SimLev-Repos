# =============================================================================
#  gnu_bootstrap.R  —  Bootstrap-Pfade fuer Indizes, Hebelprodukte und Signale
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .boot_data_check()
#   .boot_numcols()
#   .extract_returns()
#   .pfad_tage()
# .Call-Huellen: src/b_gka.cpp (C_sl_kal_pfadtage); src/b_gre.cpp (C_sl_ret_paar), registriert in src/init.cpp;
#   Rechnung in slc_gka_kal.cpp, slc_gre_ret.cpp, slc_gre_ret.h (Kopien von core/).
# =============================================================================



#' Renditematrix und Zusatzreihen extrahieren
#' @keywords internal
#' @noRd
.boot_data_check <- function(data, who = "bootstrap") {
  if (!is.data.frame(data) && !is.matrix(data)) chk_stop("ut2.boot_data", who)   # seit 1.6.4 mit Funktionsnamen
  if (nrow(data) == 0) chk_stop("rs.data_leer", who)
  invisible(NULL)
}
# Spalten der Konfiguration (Indizes und Zusatzreihen) nur als Zahlen (seit 1.6.4;
# bis 1.6.3 rechneten R und Python mit Zahlen als Text, Julia brach ab): Faktor -> spalte_faktor, sonst nicht numerisch
# -> spalte_typ; eine Spalte nur aus NA zaehlt als Zahlenspalte. Fehlende Spalten meldet
# .extract_returns. Nur bootstrap() und bootstrap_study() (E4 nutzt .extract_returns ohne diese Pruefung).
.boot_numcols <- function(data, config, who) {
  nms <- if (is.data.frame(data)) names(data) else colnames(data)
  cols <- c(vapply(config$indices, function(ix) ix$col, ""), unlist(unname(config$aux)))
  for (col in intersect(cols, nms)) {
    v <- if (is.data.frame(data)) data[[col]] else data[, col]
    if (is.factor(v)) chk_stop("spalte_faktor", who, col)
    if (!(is.numeric(v) || (is.logical(v) && all(is.na(v))))) chk_stop("spalte_typ", who, col, chk_msg("typ.numerisch"))
  }
  invisible(NULL)
}
.extract_returns <- function(data, config, who = "bootstrap") {
  .boot_data_check(data, who)
  get_col <- function(col) {
    nms <- if (is.data.frame(data)) names(data) else colnames(data)
    if (!col %in% nms) chk_stop("rs.spalte_fehlt", who, col, paste(nms, collapse = ", "))
    # seit 1.6.4: keine Faktorspalte (vorher rechnete R mit den Codes)
    if (is.data.frame(data) && is.factor(data[[col]])) chk_stop("spalte_faktor", who, col)
    as.numeric(if (is.data.frame(data)) data[[col]] else data[, col])
  }
  ret <- vapply(config$indices, function(ix) get_col(ix$col), numeric(nrow(data)))
  if (!is.matrix(ret)) ret <- matrix(ret, nrow = nrow(data))
  colnames(ret) <- config$index_names
  aux <- aux0 <- aux_ratio <- aux_start <- NULL
  if (config$n_aux) {
    aux <- vapply(unname(config$aux), get_col, numeric(nrow(data)))
    if (!is.matrix(aux)) aux <- matrix(aux, nrow = nrow(data))
    colnames(aux) <- config$aux_names
    aux0 <- aux
  }
  naht <- FALSE
  if (config$input == "prices") {
    # Bruttorenditen aus Kursen (seit 1.7.0 ueber die gemeinsame Renditefunktion, core/slc_gre_ret.cpp); seit 1.7.0 keine
    # Rendite ueber eine Nahtstelle der Episoden von regime_subset() (Zeile entfaellt, eigener Hinweis)
    gr <- .sl_grenze(.sl_abschnitt(data))
    if (!is.null(gr)) naht <- gr[-1L]
    ret <- .Call(C_sl_ret_paar, ret[-1, , drop = FALSE], ret[-nrow(ret), , drop = FALSE], 1L, if (!is.null(gr)) naht)
    if (!is.null(aux)) aux <- aux[-1, , drop = FALSE]
  }
  ok <- stats::complete.cases(ret) & (if (is.null(aux)) TRUE else stats::complete.cases(aux))
  if (!all(ok)) {
    if (any(!ok & !naht)) message(sprintf("Hinweis: %d unvollst\u00e4ndige Zeilen entfernt.", sum(!ok & !naht)))
    ret <- ret[ok, , drop = FALSE]; if (!is.null(aux)) aux <- aux[ok, , drop = FALSE]
  }
  if (!nrow(ret)) chk_stop("rs.keine_zeile", who)
  bad <- which(!is.finite(ret), arr.ind = TRUE)
  if (nrow(bad)) chk_stop("rs.nicht_endlich", who, colnames(ret)[bad[1, 2]], bad[1, 1])
  if (!is.null(aux)) {
    # Zeilenverhaeltnisse der Zusatzreihen (fuer Niveau-Reihen wie einen CPI): Wert je Zeile
    # geteilt durch den Wert vor diesem Schritt (bei "prices" die Vorzeile der Kurse, bei
    # "returns" die vorige verwendete Zeile; die erste Zeile erhaelt dann das Verhaeltnis 1)
    prev1 <- if (config$input == "prices") aux0[which(ok)[1], ] else aux[1, ]
    # Niveau-Reihen (aux_type "level") muessen positiv und endlich sein (Zeilenverhaeltnisse)
    rows <- if (config$input == "prices") c(which(ok)[1], which(ok) + 1L) else c(which(ok)[1], which(ok))
    for (a in names(which((config$aux_type %||% character(0)) == "level"))) {
      v <- c(prev1[[a]], aux[, a]); b <- which(!is.finite(v) | v <= 0)
      if (length(b)) stop(chk_msg("m.get_col", a, config$aux[[a]], rows[b[1]], format(v[b[1]])))
    }
    prev1[!is.finite(prev1)] <- aux[1, !is.finite(prev1)]   # fehlende Startzeile (nur "rate"-Reihen): Verhaeltnis 1
    aux_ratio <- .Call(C_sl_ret_paar, aux, rbind(prev1, aux[-nrow(aux), , drop = FALSE]), 1L, NULL)   # seit 1.7.0 im Kern
    rownames(aux_ratio) <- NULL
    aux_start <- prev1                       # Startwert der Niveau-Variante (erste Historienzeile bzw. Startzeile der Kurse)
  }
  if (any(ret <= 0)) chk_stop("rs.rendite_null", who)
  if (stats::median(abs(ret - 1)) > 0.5)
    warning(chk_msg("b1.m_get_col"))
  # seit 1.6.5: Zeile von data je Renditezeile (fuer das Regime-Fenster in Kalendertagen)
  src_rows <- if (config$input == "prices") which(ok) + 1L else which(ok)
  list(ret = ret, aux = aux, aux_ratio = aux_ratio, aux_start = aux_start, src_rows = src_rows)
}

# Tage der Pfadzeilen ohne dates (seit 1.7.0 eine Pfadzeile = ein Handelstag; Kern sl_kal_pfadtage): Abstaende der
# Handelstage der Daten ab start (erster Tag mit dem Wochentag des ersten Datentags), ohne Kalender Montag bis Freitag;
# Hinweis mit dem ersten Pfadtag (bis 1.6.6 still Kalendertage ab start)
.pfad_tage <- function(n, start, cal, who) {
  day <- .Call(C_sl_kal_pfadtage, as.double(n), as.numeric(start), if (is.null(cal)) NULL else as.double(cal))
  message(chk_msg(if (is.null(cal)) "kal.pfad_mofr" else "kal.pfad_daten", who,
                  format(structure(day[1L], class = "Date"))))
  day
}
