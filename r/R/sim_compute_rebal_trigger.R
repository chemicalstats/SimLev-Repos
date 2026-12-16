# =============================================================================
#  sim_compute_rebal_trigger.R  —  Vorberechnung der Event-Trigger-Spalte
# -----------------------------------------------------------------------------
#  Liefert die binaere Spalte, die simulation(..., rebalance = rebalance_plan(event_col = "...")) konsumiert.
#  Die gesamte Band-/Schwellenwert-Logik liegt HIER, ausserhalb der Engine.
# =============================================================================

#' Ereignis-Trigger-Spalte fuer Rebalancing vorberechnen
#'
#' Erzeugt eine logische Spalte fuer simulation(..., rebalance = rebalance_plan(event_col = ...)). Die
#' Referenz (Hebel bzw. Volatilitaet) ist der erste nicht fehlende Wert (bei
#' fuehrenden NA, z. B. EWMA-Anlaufphase, ein spaeterer Tag) und springt nur
#' an Tagen, an denen dieser Trigger ausloest; NA-Werte loesen nicht aus.
#' Massgebliche Beschreibung: Hilfeseite \code{?rebalance_trigger}.
#'
#' @param df        data.frame mit den taeglichen Feldern (mindestens eine Zeile).
#' @param type      "abs_leverage", "rel_leverage", "vol_band" oder "combined" (kein Standard).
#' @param threshold numerische Schwelle IN PROZENT (Paket-Konvention, intern /100).
#'   Bedeutung je Typ: "abs_leverage": Prozentpunkte des Hebels (10 = 0,10
#'   Hebelabweichung); "rel_leverage"/"vol_band": relative Abweichung in %
#'   (10 = 10 %). Bei "combined" ignoriert (Schwellen je Sub-Trigger). Standard: 10.
#' @param lev_col   Name der Ziel-Hebel-Spalte (fuer abs_leverage/rel_leverage). Standard "target_leverage".
#' @param vol_col   Name der Vola-Spalte (fuer vol_band). Standard "sigma_ewma".
#' @param triggers  Nur bei "combined": Liste von Sub-Trigger-Specs (type + Parameter), OR-verknuepft
#'   (seit 1.6.5 mit combine = "and" UND-verknuepft).
#' @param out_col   Name der zu erzeugenden Trigger-Spalte. Standard "rebal_trigger".
#' @param combine   Nur bei "combined" (seit 1.6.5): "or" (Standard; seit 1.7.0 gemeinsame Referenz am letzten
#'   Ausloesetag, bis 1.6.6 je Teil-Trigger eine eigene) oder "and" (alle Teil-Trigger zugleich, gemeinsame Referenz am
#'   letzten Ausloesetag).
#' @return df mit zusaetzlicher logischer Spalte `out_col` (Tag 1 immer FALSE).
#' @export
#' @noRd
rebalance_trigger <- function(df, type,
                                  threshold = 10,
                                  lev_col   = "target_leverage",
                                  vol_col   = "sigma_ewma",
                                  triggers  = NULL,
                                  out_col   = "rebal_trigger",
                                  combine   = "or"){
  # seit 1.7.0: Pruefen und Zerlegen in .trig_spec, die Rechnung im gemeinsamen Kern (core/slc_sim_chk.cpp, sl_trig_run;
  # bis 1.6.6 je Sprache eine Schleife)
  sp <- .trig_spec(df, type, threshold, lev_col, vol_col, triggers, out_col, combine)
  V <- matrix(as.double(unlist(sp$v, use.names = FALSE)), nrow = sp$n)
  # seit 1.7.0 Regel 1: relativ loest nach einer Referenz 0 der erste Wert != 0 aus; nach jedem Ausloeser schreiben alle
  # Teile ihre Referenz fort (gemeinsamer gehaltener Stand, auch bei "or")
  df[[out_col]] <- .Call(C_sl_trig_run, V, sp$abs, as.double(sp$thr), as.integer(sp$grp), 0L, 1L, NULL)
  df
}

# Pruefungen von rebalance_trigger in der bisherigen Reihenfolge (auch fuer die Teil-Trigger von "combined", die
# hierueber statt ueber den oeffentlichen Aufruf gehen) und Zerlegung in Teile: v (Werte je Teil), abs (absolut),
# thr (Schwelle in Prozent), grp (0 = eigener Ausloeser, g >= 1 = UND-Gruppe mit gemeinsamer Referenz). Ein
# verschachteltes "or" wird eingeebnet (ODER ueber unabhaengige Teile), ein "and" bleibt eine Gruppe.
.trig_spec <- function(df, type, threshold = 10, lev_col = "target_leverage", vol_col = "sigma_ewma",
                       triggers = NULL, out_col = "rebal_trigger", combine = "or") {
  fn <- "rebalance_trigger"
  # seit 1.6.4 Eingabepruefung vor der Rechnung: df nur als Tabelle, type aus der
  # Liste, threshold eine einzelne endliche Zahl >= 0, Spaltennamen einzeln und nicht leer, die genutzte Spalte
  # numerisch (eine Spalte nur aus NA zaehlt als Zahlenspalte) und ohne +-Inf, Teil-Trigger von
  # "combined" als Liste mit den Feldern type, threshold, lev_col, vol_col, triggers und df (eigenes df mit gleicher
  # Zeilenzahl; out_col dort nicht).
  # Bis 1.6.3 rechneten Python und Julia z. B. mit Text-Schwellen, Inf-Werten oder fremdem out_col anders als R.
  chk_df(df, fn, "df")
  n <- nrow(df)
  if(n < 1L) chk_stop("zeilen_keine", fn, "df")   # aus der Tabelle (bis dahin "leerer data.frame.")
  if (missing(type)) chk_stop("fehlt", fn, "type")
  chk_choice(type, fn, "type", c("abs_leverage", "rel_leverage", "vol_band", "combined"))
  chk_num1(threshold, fn, "threshold", lo = 0)
  chk_name1(lev_col, fn, "lev_col"); chk_name1(vol_col, fn, "vol_col"); chk_name1(out_col, fn, "out_col")
  chk_choice(combine, fn, "combine", c("or", "and"))   # seit 1.6.5
  # seit 1.6.4: eine vorhandene Spalte wird nicht still ueberschrieben
  if (out_col %in% names(df)) chk_stop("spalte_vorhanden", fn, out_col, "df", "out_col")
  .col <- function(col, arg) {
    # mit Funktions- und Argumentnamen (bis dahin "Spalte '<name>' fehlt.")
    if(is.null(df[[col]])) chk_stop("e2.spalte_von", fn, arg, "df")
    v <- df[[col]]
    if (is.logical(v) && all(is.na(v))) v <- as.numeric(v)
    if (is.factor(v)) chk_stop("spalte_faktor", fn, col)
    if (!is.numeric(v)) chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    if (any(is.infinite(v))) chk_stop("e1.spalte_endlich", fn, col)
    as.numeric(v)
  }
  # Referenz = erster nicht fehlender Wert (z. B. nach EWMA-Anlaufphase); NA loest nicht aus. Seit 1.6.5 vergleichen die
  # Schwellen mit einer kleinen Toleranz (absolut |d| > threshold + 1e-12 * max(1, |Referenz|), relativ |d| > threshold +
  # 1e-12) und ersetzt bei "rel_leverage"/"vol_band" der erste Wert != 0 eine Referenz 0 (ohne auszuloesen) – im Kern.
  if (type != "combined") {
    v <- if (type == "vol_band") .col(vol_col, "vol_col") else .col(lev_col, "lev_col")
    return(list(n = n, v = list(v), abs = type == "abs_leverage", thr = threshold, grp = 0L))
  }
  # "combined": OR-Verknuepfung beliebig vieler Sub-Trigger (jeder mit eigener Referenz-Fortschreibung), seit 1.6.5 mit
  # combine = "and" UND-Verknuepfung einfacher Teil-Trigger mit gemeinsamer Referenz am letzten Ausloesetag
  # aus der Tabelle (bis dahin "type='combined' benoetigt eine nicht-leere Liste 'triggers'.")
  if (is.null(triggers)) chk_stop("fehlt", fn, "triggers")
  if (length(triggers) == 0) chk_stop("ut1.liste_leer", fn, "triggers")
  # seit 1.6.5: eine benannte Liste (ein Teil-Trigger ohne aeussere Liste) meldet wie Python und Julia
  if (!is.list(triggers) || is.data.frame(triggers) || !is.null(names(triggers))) chk_stop("liste", fn, "triggers")
  for (i in seq_along(triggers)) {
    sub <- triggers[[i]]
    if (!is.list(sub) || is.data.frame(sub)) chk_stop("liste", fn, sprintf("triggers[[%d]]", i))
    nm <- names(sub); if (is.null(nm)) nm <- rep("", length(sub))
    bad <- nm[!nm %in% c("type", "threshold", "lev_col", "vol_col", "triggers", "df", "combine")]
    if (length(bad)) chk_stop("e1.trigger_feld", fn, bad[1], i)
    if (is.null(sub$type)) chk_stop("fehlt", fn, sprintf("triggers[[%d]]$type", i))
  }
  out <- list(n = n, v = list(), abs = logical(0), thr = numeric(0), grp = integer(0)); g <- 0L
  for (i in seq_along(triggers)) {
    sub <- triggers[[i]]
    # wie modifyList, aber ohne Zusammenfuehren der Spalten von df; seit 1.7.0 gelten lev_col und vol_col des aeusseren
    # Aufrufs fuer Teil-Trigger ohne eigene Angabe (bis 1.6.6 deren Standard)
    args   <- list(df = df, out_col = "..__sub__..", lev_col = lev_col, vol_col = vol_col)
    for (k in names(sub)) if (!is.null(sub[[k]])) args[k] <- list(sub[[k]])   # NULL im Teil: Angabe von aussen
    s <- do.call(.trig_spec, args)
    if (s$n != n) chk_stop("e1.trigger_df", fn, n)   # eigenes df eines Teil-Triggers: gleiche Zeilenzahl
    # "and" (seit 1.6.5): nur einfache Teil-Trigger; Spalte und Schwelle wie im Teilaufruf geprueft
    if (combine == "and" && identical(sub$type, "combined")) chk_stop("a.trigger_und", fn, i)
    gs <- if (combine == "and") rep(1L, length(s$grp)) else ifelse(s$grp > 0L, s$grp + g, 0L)
    out$v <- c(out$v, s$v); out$abs <- c(out$abs, s$abs); out$thr <- c(out$thr, s$thr); out$grp <- c(out$grp, gs)
    if (combine == "or" && length(gs)) g <- max(g, gs)
  }
  out
}
