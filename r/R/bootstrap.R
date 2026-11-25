# =============================================================================
#  bootstrap.R  —  Bootstrap-Pfade fuer Indizes, Hebelprodukte und Signale
# -----------------------------------------------------------------------------
#  Portierung und Verallgemeinerung von '00 Bootstraps' (boot_helper.R und
#  C++-Kerne) sowie der Studienlogik aus '06 Bootstraps':
#
#    bootstrap_config()   Spezifikation: Indizes, Hebelprodukte, Zusatzreihen
#    bootstrap()          erzeugt Preis-Pfade (im Speicher)
#    bootstrap_study()    erzeugt Pfade, berechnet Signale, simuliert
#                         Strategien mit simulation() und behaelt nur Kennzahlen
#                         (streamend, parallel, fortsetzbar)
#    bootstrap_block_length()       automatische Blocklaenge (Politis & White 2004,
#                         Korrektur Patton, Politis & White 2009)
#
#  Verfahren: raw, block, circular, stationary, wild, regime, evt, tails,
#  reset, garch, gjr_garch, ms_garch, ms_ar_garch_m, tvtp_ms_garch.
#
#  Neu gegenueber dem Original:
#    * beliebig viele Indizes (nicht nur USD/EUR), Zusatzreihen (Zins,
#      Inflation, Kalendertage) werden ueber denselben Zeilenindex mitgezogen
#    * Filtered Historical Simulation: ein gemeinsames historisches Datum je
#      Tag fuer alle Residuen (Korrelation Index/FX bleibt erhalten)
#    * Pfadlaenge frei waehlbar (length), zirkulaerer Block-Bootstrap
#    * Hebelprodukte nach MSCI-Formel mit Zinsreihe statt konstantem Satz
#    * reproduzierbare Zufallsstroeme je Pfad (unabhaengig von der Kernzahl)
# =============================================================================


# ─────────────────────────────────────────────────────────────────────────────
# Konfiguration
# ─────────────────────────────────────────────────────────────────────────────

#' Bootstrap-Konfiguration erstellen
#'
#' Beschreibt, welche Spalten eines Datensatzes gebootstrappt werden, welche
#' Hebelprodukte (LETFs) daraus je Pfad abgeleitet werden und welche
#' Zusatzreihen (Zinsen, Inflation, Kalendertage, ...) jeweils aus derselben
#' historischen Zeile mitgezogen werden. Das Ergebnis ist die Eingabe
#' \code{config} von [bootstrap()] und [bootstrap_study()].
#'
#' Eingabedaten (\code{data} in [bootstrap()]): ein data.frame oder eine
#' Matrix mit einer Zeile je Beobachtung (z. B. Kalendertage oder Handelstage)
#' und den hier genannten Spalten. Mit \code{input = "returns"} enthalten die
#' Index-Spalten Brutto-Renditen je Zeile (z. B. 1.002 fuer +0,2 Prozent), mit
#' \code{input = "prices"} Kursniveaus. Eine Datumsspalte wird nicht benoetigt
#' und nicht ausgewertet; Zeilen mit fehlenden Werten in den verwendeten
#' Spalten werden entfernt.
#'
#' @param indices Benannter Zeichenvektor oder benannte Liste: Pfadname ->
#'   Spaltenname in \code{data}, z. B.
#'   \code{c(us = "us_index_l1_return", eu = "eu_index_l1_return")}. Die
#'   Pfadnamen werden zu Spaltennamen der erzeugten Pfade.
#' @param letfs Liste von Hebelprodukten (Standard: keine). Jedes Element ist
#'   eine Liste mit
#'   \describe{
#'     \item{base}{Name des Basisindex (Pfadname aus \code{indices}), Pflicht.}
#'     \item{leverage}{Hebel L als Zahl ungleich 0 (Standard 2; negativ fuer
#'       Short-Produkte).}
#'     \item{finance}{Finanzierungszins in Prozent p. a. (3.5 = 3,5 Prozent) als
#'       Skalar oder Name einer Zusatzreihe aus \code{aux}, deren Werte
#'       ebenfalls in Prozent p. a. vorliegen (Standard 3.5).}
#'     \item{expense}{TER in Prozent p. a. (Standard 0.5; muss >= 0 sein).}
#'     \item{spread}{Spread auf den finanzierten bzw. leerverkauften Anteil
#'       \eqn{m(L)} in Prozent p. a. (Standard 0).}
#'     \item{days}{Kalendertage je Zeile: Skalar oder Name einer Zusatzreihe.
#'       Seit 1.7.0 ohne Angabe die Kalendertage der gezogenen Zeile in den
#'       Daten (Abstand zur Vorzeile in \code{data$date}; bis 1.6.6 Standard 1),
#'       ohne Datumsspalte 7/5 (eine Pfadzeile = ein Handelstag Montag bis
#'       Freitag).}
#'     \item{rate_basis, ter_basis}{Tagesbasis fuer Zins und Spread bzw. TER
#'       (Standard 360 bzw. 365).}
#'     \item{name}{Spaltenname im Pfad (Standard \code{<base>_l<L>}, z. B.
#'       "eu_l2", bei negativem Hebel \code{<base>_inv<|L|>}, z. B. "us_inv1").}
#'   }
#'   Zahlen sind einzelne endliche Zahlen, \code{base} und \code{name} ein
#'   einzelner Text, \code{finance} und \code{days} eine Zahl oder ein Name aus
#'   \code{aux}; andere Werte (Vektoren, logisch, Faktor, NA) ergeben einen
#'   Fehler (seit 1.6.3).
#'   Tagesrendite (MSCI Daily Leveraged/Short, plus Fondskosten):
#'   \deqn{r = 1 + L (R - 1) + (1 - L) i \cdot d / 360 - TER \cdot d / 365
#'         - s \cdot m(L) \cdot d / 360}
#'   mit Brutto-Indexrendite \eqn{R}, Tagen je Zeile \eqn{d}, \eqn{i},
#'   \eqn{TER} und \eqn{s} als Anteil (Prozentangabe / 100) und
#'   \eqn{m(L) = \max(L-1,0) + \max(-L,0)}; 360 und 365 stehen fuer
#'   \code{rate_basis} und \code{ter_basis}. Faellt \eqn{r} auf 0 oder
#'   darunter, bleibt das Produkt ab diesem Tag bei 0 (Totalverlust). Fuer
#'   L = 2 und konstantem Zins entspricht das dem Original (Finanzierung auf
#'   L - 1); fuer Short-Produkte wird - anders als im Original - der
#'   Zinsertrag auf Kapital und Leerverkaufserloes gutgeschrieben
#'   (MSCI-Methodik: \eqn{-R + 2i}).
#' @param regime_index Pfadname des Referenzindex fuer die Verfahren
#'   "regime", "evt", "tails" und die GARCH-Familie (Standard \code{NULL} =
#'   erster Index).
#' @param aux Optional (Standard \code{NULL} = keine) benannter Zeichenvektor
#'   Zusatzreihen: Pfadname -> Spaltenname, z. B.
#'   \code{c(rate = "eu_rate", cpi = "eu_cpi")}. Zusatzreihen werden nicht
#'   simuliert, sondern aus denselben historischen Zeilen gezogen wie die
#'   Renditen; wie sie in den Pfad und in die Weiterverarbeitung eingehen,
#'   legt \code{aux_type} fest.
#' @param aux_type Optional (Standard \code{NULL} = keine Angabe) benannter
#'   Zeichenvektor: Art je Zusatzreihe, Name aus \code{aux} -> \code{"level"}
#'   oder \code{"rate"}. Ein leerer Vektor (\code{character(0)}) gilt wie
#'   \code{NULL}. Nicht genannte Reihen stehen wie \code{"rate"} mit ihren
#'   Originalwerten im Pfad, behalten aber in der Weiterverarbeitung das
#'   bisherige Verhalten (siehe unten).
#'   \describe{
#'     \item{"level"}{Niveau, z. B. ein Preisindex (CPI). Die Reihe wird in
#'       Zeilenverhaeltnisse zerlegt (Wert je Zeile / Wert der Vorzeile); der
#'       Pfad enthaelt das Niveau, das sich durch Kumulieren der Verhaeltnisse
#'       der gezogenen Zeilen ergibt. Startwert (Pfadzeile 1) ist der Wert der
#'       ersten verwendeten Historienzeile, bei \code{input = "prices"} der
#'       Wert der Zeile davor (Startzeile der Kurse). So entstehen keine
#'       Spruenge an Blockgrenzen. Bei \code{input = "returns"} hat die erste
#'       Historienzeile mangels Vorzeile das Verhaeltnis 1. Die Werte muessen
#'       positiv und endlich sein.}
#'     \item{"rate"}{Rate in Prozent pro Jahr (2 = 2 % p. a.; nicht je
#'       Datenperiode, kein Anteil wie 0.02), z. B. ein Zins oder eine
#'       Inflationsrate: Werte der gezogenen Zeilen unveraendert (keine
#'       Normierung auf 100; Pfadzeile 1 wiederholt den Wert der ersten
#'       gezogenen Zeile). Als Inflation wird die Rate je Pfadzeile ueber die
#'       Kalendertage seit der Vorzeile aufgezinst,
#'       \eqn{\prod (1 + r/100)^{Tage/365.25}}; eine konstante Rate 2 ergibt
#'       damit je Jahr \eqn{1.02^{Tage/365.25}} (1,02 bei 365,25 Tagen), bei
#'       Kalender- wie Handelstagsdaten.}
#'   }
#'   Eine ausdrueckliche Angabe gilt einheitlich in allen Funktionen, die die
#'   Reihe weiterverarbeiten: \code{keep_aux} in [bootstrap_study()],
#'   \code{inflation} in [withdrawal_paths()] und [withdrawal_simulation()]
#'   (\code{"level"} = Preisindex, \code{"rate"} = Inflationsrate in Prozent
#'   p. a.; \code{inflation_type} muss nicht erneut angegeben werden) und
#'   [withdrawal_cohorts()] mit einer Tabelle aus [bootstrap_data()].
#'   Widersprechende Angaben dort (z. B. \code{inflation_type = "level"} bei
#'   \code{"rate"}) sind ein Fehler. Ohne Angabe gilt das bisherige
#'   Verhalten: Originalwerte im Pfad; als Inflation (\code{keep_aux},
#'   [withdrawal_paths()] mit \code{inflation_type = "level"}) dient die
#'   Niveau-Variante (Attribut \code{aux_level}, siehe [bootstrap()]), also
#'   die kumulierten Zeilenverhaeltnisse, als waere die Reihe ein Preisindex;
#'   eine Rate in Prozent p. a. muss dann mit \code{inflation_type =
#'   "rate_pa"} in [withdrawal_paths()] angegeben werden. Der
#'   Finanzierungszins von Hebelprodukten (\code{finance}) ist ebenfalls in
#'   Prozent p. a. (einfache Verzinsung je Zeile ueber \code{rate_basis}) und
#'   darf nicht \code{"level"} sein; ebenso die Tage je Zeile (\code{days},
#'   Werte unveraendert verwendet, am besten ohne Angabe).
#' @param cross Kopplung der Nicht-Referenzindizes bei den Verfahren "garch", "gjr_garch",
#'   "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch" und (seit 1.7.0) "evt": \code{"joint"} (Standard
#'   seit 1.7.0; eigene GARCH(1,1)-Dynamik je Reihe, Kopplung nur ueber das gemeinsame
#'   Residuendatum; bei "evt" die uebrigen Reihen unveraendert aus dem historischen Randtag) oder
#'   \code{"ratio"} (bis 1.6.6 der Standard, bei "evt" immer: GARCH(1,1) auf das Verhaeltnis zur
#'   Referenz bzw. bei "evt" die gezogene Referenzrendite mal dem historischen Verhaeltnis). "ratio"
#'   passt fuer abgeleitete Reihen (derselbe Index in anderer Waehrung, z. B. EUR-Index = USD-Index
#'   x Wechselkurs); bei eigenstaendigen Anlagen verzerrt es Schwankung und Zusammenhang (in Proben
#'   Volatilitaet +18 bis 20 %, eine gegenlaeufige Anleihe fiel bei evt in Krisentagen mit den
#'   Aktien). Bei den uebrigen Verfahren ohne Wirkung.
#' @param input \code{"returns"} (Standard; Brutto-Renditen > 0 je Zeile, wie
#'   im Original) oder \code{"prices"} (Kursniveaus; Renditen werden intern als
#'   Verhaeltnis aufeinanderfolgender Zeilen gebildet, die erste Zeile entfaellt).
#'
#' @return Objekt der Klasse \code{bootstrap_config} (Liste mit
#'   \code{indices}, \code{letfs} (mit allen Standardwerten ergaenzt),
#'   \code{regime_index}, \code{aux}, \code{aux_type} (Art je Zusatzreihe,
#'   vollstaendig), \code{aux_type_set} (Namen der ausdruecklich angegebenen
#'   Arten), \code{cross}, \code{input}, \code{n_indices}, \code{n_letfs},
#'   \code{n_aux}, \code{index_names}, \code{letf_names}, \code{aux_names}).
#' @examples
#' # Spalten mit Brutto-Tagesrenditen (us_ret, eu_ret) und einem Zins in
#' # Prozent p. a. (eu_rate):
#' cfg <- bootstrap_config(
#'   indices = c(us = "us_ret", eu = "eu_ret"), regime_index = "us",
#'   letfs = list(list(base = "eu", leverage = 2, finance = "rate", expense = 0.5)),
#'   aux = c(rate = "eu_rate"))
#' cfg
#' # Kursniveaus als Eingabe, Short-Produkt mit festem Zins:
#' cfg2 <- bootstrap_config(c(akt = "aktien"), input = "prices",
#'   letfs = list(list(base = "akt", leverage = -1, finance = 2, expense = 0.6)))
#' cfg2$letf_names
#' # Preisindex als Niveau (Pfad enthaelt den kumulierten CPI), Zins als Rate:
#' cfg3 <- bootstrap_config(c(us = "us_ret"), aux = c(cpi = "us_cpi", zins = "us_rate"),
#'   aux_type = c(cpi = "level", zins = "rate"))
#' cfg3$aux_type
#' @seealso [bootstrap()], [bootstrap_study()], [bootstrap_block_length()]
#' @export
bootstrap_config <- function(indices, letfs = list(), regime_index = NULL, aux = NULL, aux_type = NULL,
                             cross = c("joint", "ratio"), input = c("returns", "prices")) {
  # seit 1.6.7 Standard "joint" (bis 1.6.6 "ratio")
  .e5_choice(cross, c("joint", "ratio"), "bootstrap_config", "cross")   # seit 1.6.4 Pruefung vor match.arg (Meldung auswahl)
  .e5_choice(input, c("returns", "prices"), "bootstrap_config", "input")
  cross <- match.arg(cross); input <- match.arg(input)
  if (is.null(names(indices)) || any(names(indices) == ""))
    chk_stop("ut2.indices", "bootstrap_config")
  index_names <- names(indices)
  if (anyDuplicated(index_names)) chk_stop("rs.index_doppelt", "bootstrap_config", paste(index_names[duplicated(index_names)], collapse = ", "))
  if (!is.null(aux) && (is.null(names(aux)) || any(names(aux) == ""))) chk_stop("ut2.aux", "bootstrap_config")
  # seit 1.6.4: Spaltenangaben je ein Name (Text); bis 1.6.3 waehlte R bei Faktor bzw. Zahl still die Spalte ueber
  # den Code bzw. die Position
  for (i in seq_along(indices)) chk_name1(indices[[i]], "bootstrap_config", sprintf("indices['%s']", index_names[i]))
  for (i in seq_along(aux)) chk_name1(aux[[i]], "bootstrap_config", sprintf("aux['%s']", names(aux)[i]))
  if (!is.null(letfs) && !is.list(letfs)) chk_stop("liste", "bootstrap_config", "letfs")
  for (i in seq_along(letfs)) if (!is.list(letfs[[i]])) chk_stop("liste", "bootstrap_config", sprintf("letfs[[%d]]", i))
  chk_name1(regime_index, "bootstrap_config", "regime_index", null_ok = TRUE)
  aux_names <- names(aux) %||% character(0)
  if (!is.null(aux_type) && !length(aux_type)) aux_type <- NULL   # character(0) wie NULL (keine Angabe)
  if (!is.null(aux_type)) {
    if (!is.character(aux_type) || is.null(names(aux_type)) || any(names(aux_type) == "") || anyNA(aux_type))
      chk_stop("ut2.aux_type", "bootstrap_config")
    bad <- setdiff(names(aux_type), aux_names)
    if (length(bad)) stop(chk_msg("b1.m_bootstrap_config", paste(bad, collapse = "', '"), if (length(aux_names)) paste(aux_names, collapse = ", ") else "keine"))
    if (anyDuplicated(names(aux_type))) stop(chk_msg("m.bootstrap_config", names(aux_type)[duplicated(names(aux_type))][1]))
    bad <- which(!aux_type %in% c("level", "rate"))
    if (length(bad)) chk_stop("rs.aux_type_wert", "bootstrap_config", names(aux_type)[bad[1]])   # seit 1.6.4 ohne Eingabewert
  }
  aux_type_full <- stats::setNames(rep("rate", length(aux_names)), aux_names)
  aux_type_full[names(aux_type)] <- unname(aux_type)
  is_level <- function(nm) is.character(nm) && isTRUE(aux_type_full[nm] == "level")

  # LETF-Felder (seit 1.6.3 mit Typ und Laenge, in Python und Julia gleich): Zahlen einzeln und endlich, base und name
  # einzelner Text, finance und days Zahl oder Name einer Zusatzreihe; bis 1.6.2 liefen andere Werte (Vektoren, Text,
  # logisch, Faktor, NA) still durch einen Rueckfall in R, base als Faktor mit der falschen Spalte
  txt1 <- function(v) is.character(v) && length(v) == 1L && !is.na(v)
  num1 <- function(v) is.numeric(v) && length(v) == 1L && is.finite(v)
  chk_num <- function(i, v, nm) if (!num1(v)) chk_stop("zahl", "bootstrap_config", sprintf("letfs[[%d]]$%s", i, nm))
  chk_col <- function(i, v, nm) if (!num1(v) && !txt1(v))
    chk_stop("ut2.zahl_oder_aux", "bootstrap_config", sprintf("letfs[[%d]]$%s", i, nm))
  letf_felder <- c("base", "leverage", "finance", "expense", "spread", "days", "rate_basis", "ter_basis", "name")
  letf_list <- lapply(seq_along(letfs), function(i) {
    l <- letfs[[i]]
    # seit 1.6.5: nur die neun Felder, Namen genau (bis 1.6.4 still uebergangen, R nahm
    # ueber $ auch Teilnamen wie leverage_x)
    if (length(l) && (is.null(names(l)) || anyNA(names(l)) || any(names(l) == "")))
      chk_stop("e2.benannt", "bootstrap_config", sprintf("letfs[[%d]]", i))
    bad <- setdiff(names(l), letf_felder)
    if (length(bad)) chk_stop("b1.letf_feld", "bootstrap_config", bad[1], i)
    l <- l[intersect(names(l), letf_felder)]
    if (is.null(l[["base"]])) chk_stop("fehlt", "bootstrap_config", sprintf("letfs[[%d]]$base", i))
    if (!txt1(l[["base"]])) chk_stop("text", "bootstrap_config", sprintf("letfs[[%d]]$base", i))
    if (!l[["base"]] %in% index_names)
      chk_stop("rs.letf_base", "bootstrap_config", sprintf("letfs[[%d]]$base", i), l[["base"]], paste(index_names, collapse = ", "))
    lev <- l[["leverage"]] %||% 2
    chk_num(i, lev, "leverage")
    if (lev == 0) chk_stop("rs.letf_null", "bootstrap_config", sprintf("letfs[[%d]]$leverage", i))
    fin <- l[["finance"]] %||% 3.5
    chk_col(i, fin, "finance")
    if (is.character(fin) && !fin %in% aux_names) chk_stop("rs.letf_aux", "bootstrap_config", sprintf("letfs[[%d]]$finance", i), fin)
    if (is_level(fin)) chk_stop("ut2.finance_level", "bootstrap_config", sprintf("letfs[[%d]]$finance", i), fin)
    if (is.numeric(fin) && fin < 0) warning(chk_msg("m.chk_col", i))
    exp_ <- l[["expense"]] %||% 0.5
    chk_num(i, exp_, "expense")
    if (exp_ < 0) chk_stop("ut2.expense", "bootstrap_config", sprintf("letfs[[%d]]$expense", i))
    # seit 1.6.7 ohne Angabe NULL: Kalendertage der gezogenen Zeile aus data$date, ohne Datum 7/5 je Zeile (Montag bis
    # Freitag; bis 1.6.6 Standard 1)
    days <- l[["days"]]
    if (!is.null(days)) {
      chk_col(i, days, "days")
      if (is.character(days) && !days %in% aux_names) chk_stop("rs.letf_aux", "bootstrap_config", sprintf("letfs[[%d]]$days", i), days)
      if (is_level(days)) chk_stop("rs.letf_days_level", "bootstrap_config", sprintf("letfs[[%d]]$days", i), days)
    }
    spread <- l[["spread"]] %||% 0; rate_basis <- l[["rate_basis"]] %||% 360; ter_basis <- l[["ter_basis"]] %||% 365
    chk_num(i, spread, "spread"); chk_num(i, rate_basis, "rate_basis"); chk_num(i, ter_basis, "ter_basis")
    # seit 1.6.4 Tagesbasis > 0, Tage je Zeile > 0, Spread >= 0 (bis 1.6.3: Basis 0 brach mit falscher Ursache ab,
    # negative Werte kehrten die Kosten still in Ertraege um)
    lw <- sprintf("LETF %d", i)
    chk_num1(rate_basis, lw, "rate_basis", lo = 0, lo_open = TRUE); chk_num1(ter_basis, lw, "ter_basis", lo = 0, lo_open = TRUE)
    if (is.numeric(days)) chk_num1(days, lw, "days", lo = 0, lo_open = TRUE)
    chk_num1(spread, lw, "spread", lo = 0)
    if (!is.null(l[["name"]]) && !txt1(l[["name"]])) chk_stop("text", "bootstrap_config", sprintf("letfs[[%d]]$name", i))
    name <- l[["name"]] %||% (if (lev > 0) paste0(l[["base"]], "_l", lev) else paste0(l[["base"]], "_inv", abs(lev)))
    list(name = name, base = l[["base"]], leverage = lev, finance = fin, expense = exp_,
         spread = spread, days = days, rate_basis = rate_basis, ter_basis = ter_basis)
  })
  letf_names <- vapply(letf_list, function(x) x$name, "")
  if (anyDuplicated(c(index_names, letf_names, aux_names))) chk_stop("rs.namen_eindeutig", "bootstrap_config")

  if (is.null(regime_index)) regime_index <- index_names[1]
  else if (!regime_index %in% index_names) chk_stop("rs.regime_index", "bootstrap_config", regime_index)

  structure(list(
    indices = lapply(index_names, function(nm) list(name = nm, col = indices[[nm]])),
    letfs = letf_list, regime_index = regime_index, aux = aux, aux_type = aux_type_full,
    aux_type_set = names(aux_type) %||% character(0), cross = cross, input = input,
    n_indices = length(index_names), n_letfs = length(letf_list), n_aux = length(aux_names),
    index_names = index_names, letf_names = letf_names, aux_names = aux_names
  ), class = "bootstrap_config")
}

#' @rdname SimLevBootstrap-methods
#' @export
print.bootstrap_config <- function(x, ...) {
  cat("SimLev Bootstrap-Konfiguration\n------------------------------\n")
  cat(sprintf("  Indizes:      %s\n", paste(sprintf("%s=%s", x$index_names, vapply(x$indices, `[[`, "", "col")), collapse = ", ")))
  cat(sprintf("  Referenz:     %s (Kopplung: %s, Eingabe: %s)\n", x$regime_index, x$cross, x$input))
  if (x$n_aux) {
    typ <- ifelse(x$aux_names %in% (x$aux_type_set %||% character(0)), sprintf(" (%s)", x$aux_type[x$aux_names]), "")
    cat(sprintf("  Zusatzreihen: %s\n", paste(sprintf("%s=%s%s", x$aux_names, x$aux, typ), collapse = ", ")))
  }
  for (l in x$letfs) cat(sprintf("  Produkt %-8s Basis %s, L = %g, Zins = %s, TER = %g %%, Spread = %g %%\n",
                                 l$name, l$base, l$leverage, format(l$finance), l$expense, l$spread))
  invisible(x)
}


# ─────────────────────────────────────────────────────────────────────────────
# Interne Daten- und Parameterhelfer
# ─────────────────────────────────────────────────────────────────────────────

.boot_methods <- c("raw", "block", "circular", "stationary", "wild", "regime", "evt",
                   "tails", "reset", "garch", "gjr_garch", "ms_garch",
                   "ms_ar_garch_m", "tvtp_ms_garch")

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
    # Bruttorenditen aus Kursen (seit 1.6.7 ueber die gemeinsame Renditefunktion, core/slc_ret.cpp); seit 1.6.7 keine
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
    aux_ratio <- .Call(C_sl_ret_paar, aux, rbind(prev1, aux[-nrow(aux), , drop = FALSE]), 1L, NULL)   # seit 1.6.7 im Kern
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

#' Standardparameter je Verfahren
#' @keywords internal
#' @noRd
# seit 1.6.5: L und block_length Standard "auto" (bis 1.6.4 fest 20), vol_unit neu
.boot_param_defaults <- list(
    L = "auto", block_length = "auto", wild_type = 0, n_regimes = 2, vol_window = 20, vol_unit = "rows",
    tail_prob = 0.05, both_tails = TRUE, p_break = 0.02, garch_order = c(1, 1), garch_drift = "model",
    ms_n_regimes = 2, ms_garch_model = "gjrGARCH", ms_ar_n_regimes = 2,
    ms_ar_garch_model = "gjrGARCH", tvtp_n_regimes = 2, tvtp_garch_model = "gjrGARCH")
.get_base_params <- function(params) {
  defaults <- .boot_param_defaults
  for (nm in names(defaults)) if (is.null(params[[nm]])) params[[nm]] <- defaults[[nm]]
  params
}

# Parameter, die ein Verfahren verwendet (seit 1.6.5 fuer die Pruefung von ess_grid)
.boot_method_params <- function(method) switch(method,
  block = , circular = "block_length", stationary = "L", wild = "wild_type",
  regime = c("n_regimes", "vol_window", "vol_unit"), evt = c("tail_prob", "both_tails"), tails = "tail_prob",
  garch = , gjr_garch = "garch_drift",
  reset = "p_break", ms_garch = c("ms_n_regimes", "ms_garch_model"),
  ms_ar_garch_m = c("ms_ar_n_regimes", "ms_ar_garch_model"), tvtp_ms_garch = c("tvtp_n_regimes", "tvtp_garch_model"),
  character(0))

# seit 1.6.5: unbekannte Namen in params und ess_grid sind ein Fehler (bis 1.6.4 still
# uebergangen, z. B. params = list(l = 200) ohne Wirkung); in ess_grid auch Namen, die das Verfahren nicht nutzt
# (bis 1.6.4 Kombinationen mit gleicher ESS). params darf Namen anderer Verfahren enthalten (eine Liste fuer mehrere).
.check_param_names <- function(params, ess_grid, method, who) {
  ok <- names(.boot_param_defaults)
  if (length(params) && (is.null(names(params)) || anyNA(names(params)) || any(names(params) == "")))
    chk_stop("e2.benannt", who, "params")
  for (nm in names(params)) if (!nm %in% ok) chk_stop("b1.param_unbekannt", who, nm, "params", paste(ok, collapse = ", "))
  use <- .boot_method_params(method)
  for (nm in names(ess_grid)) {
    if (!nm %in% ok) chk_stop("b1.param_unbekannt", who, nm, "ess_grid", paste(ok, collapse = ", "))
    if (!nm %in% use) chk_stop("b1.gitter_verfahren", who, nm, method, if (length(use)) paste(use, collapse = ", ") else "keine")
  }
  invisible(TRUE)
}

#' Standard-ESS-Gitter je Verfahren
#' @keywords internal
#' @noRd
.get_ess_grid <- function(method, n) {
  grids <- list(
    raw = NULL, stationary = list(L = c(5, 10, 20, 30, 50, 75, 100)),
    block = list(block_length = c(5, 10, 20, 30, 50, 75, 100)),
    circular = list(block_length = c(5, 10, 20, 30, 50, 75, 100)),
    wild = list(wild_type = c(0, 1, 2)), regime = list(n_regimes = c(2, 3, 4)),
    evt = list(tail_prob = c(0.01, 0.025, 0.05, 0.10)),
    tails = list(tail_prob = c(0.01, 0.025, 0.05, 0.10)),
    reset = list(p_break = c(0.01, 0.02, 0.05, 0.10)), garch = NULL, gjr_garch = NULL,
    ms_garch = list(ms_n_regimes = c(2, 3)), ms_ar_garch_m = list(ms_ar_n_regimes = c(2, 3)),
    tvtp_ms_garch = list(tvtp_n_regimes = c(2, 3)))
  g <- grids[[method]]
  for (nm in c("L", "block_length")) if (!is.null(g[[nm]])) {
    g[[nm]] <- g[[nm]][g[[nm]] <= n / 2]
    if (!length(g[[nm]])) g[[nm]] <- min(5, floor(n / 4))
  }
  g
}

#' Effektive Stichprobengroesse je Konfiguration
#' @keywords internal
#' @noRd
# seit 1.6.7 im Kern (research_vec op 42; bis 1.6.6 hier): je Verfahren n bzw. n geteilt durch den Parameter, regime mit
# der Verweildauer der Uebergangsmatrix; mindestens 1
.ess_methods <- c("raw", "wild", "reset", "garch", "gjr_garch", "stationary", "block", "circular", "regime", "evt",
                  "tails", "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch")
.calculate_ess <- function(n, method, params, info = NULL) {
  q <- switch(method, stationary = params$L %||% 20, block = , circular = params$block_length %||% 20,
              regime = params$n_regimes %||% 2, evt = , tails = params$tail_prob %||% 0.05,
              ms_garch = params$ms_n_regimes %||% 2, ms_ar_garch_m = params$ms_ar_n_regimes %||% 2,
              tvtp_ms_garch = params$tvtp_n_regimes %||% 2, numeric(0))
  tr <- method == "regime" && !is.null(info$trans)
  d <- if (tr) diag(info$trans) else numeric(0)
  .research_vec(42L, c(as.double(q), as.double(d)), c(match(method, .ess_methods, 0L), n, length(q), length(d), tr), 1L)
}


# ─────────────────────────────────────────────────────────────────────────────
# Automatische Blocklaenge
# ─────────────────────────────────────────────────────────────────────────────

#' Optimale Blocklaenge nach Politis & White (2004)
#'
#' Schaetzt die optimale (erwartete) Blocklaenge fuer den stationaeren und den
#' zirkulaeren Block-Bootstrap nach Politis & White (2004) mit der Korrektur von
#' Patton, Politis & White (2009) (Flat-Top-Lagfenster, \eqn{c = 2},
#' \eqn{K_N = \max(5, \sqrt{\log_{10} n})}).
#'
#' Hinweis: Das Verfahren optimiert die Varianzschaetzung des Mittelwerts.
#' Fuer taegliche Aktienrenditen ergeben sich oft sehr kurze Bloecke, weil die
#' Renditen kaum autokorreliert sind. Fuer Pfad-Simulationen mit
#' Trendfolge-Signalen ist daher \code{transform = "abs"} (Volatilitaets-
#' Clustering) und eine Sensitivitaetsanalyse ueber mehrere Blocklaengen zu
#' empfehlen; die Blocklaenge sollte die Signal-Lookback-Laenge nicht weit
#' unterschreiten.
#'
#' Mit \code{params = list(L = "auto")} bzw. \code{list(block_length = "auto")}
#' verwenden [bootstrap()] und [bootstrap_study()] diese Schaetzung (Maximum
#' ueber alle Indizes, jeweils fuer Log-Renditen und deren Betraege).
#'
#' Wahl des Lagfensters (Regel von Patton, Politis & White): \eqn{\hat m} ist
#' der kleinste Lag \eqn{k}, ab dem \eqn{\lceil K_N \rceil} aufeinanderfolgende
#' Autokorrelationen (Lags \eqn{k} bis \eqn{k + \lceil K_N \rceil - 1}) dem Betrag
#' nach unter \eqn{c \sqrt{\log_{10} n / n}} liegen; gibt es keinen solchen
#' Lauf, gilt der groesste auffaellige Lag (ohne auffaelligen Lag 1). Das
#' Fenster ist \eqn{M = \min(2 \hat m, \lfloor \lceil \sqrt n \rceil + K_N \rfloor)}.
#' So rechnen Pattons eigener Code und die Pakete np (\code{b.star} mit \code{c = 2}; Standard dort 1,96) und arch
#' (\code{optimal_block_length}). Liest man den Aufsatztext als den Lag vor
#' diesem Lauf (so das R-Paket blocklength), wird die Blocklaenge in
#' Beispielen bis etwa 1 \% kleiner, oft ist sie gleich.
#'
#' @param x Numerischer Vektor oder Matrix (Spalten = Reihen), z. B.
#'   (Log-)Renditen je Zeile. Nicht-endliche Werte werden je Spalte entfernt.
#' @param transform Transformation vor der Schaetzung: \code{"none"}
#'   (Standard, Reihe selbst), \code{"abs"} (\eqn{|x - \bar x|}) oder
#'   \code{"squared"} (\eqn{(x - \bar x)^2}).
#' @return Matrix mit Spalten \code{stationary} (erwartete Blocklaenge fuer den
#'   stationaeren Bootstrap, Parameter \code{L}) und \code{circular} (feste
#'   Blocklaenge fuer den zirkulaeren Block-Bootstrap, Parameter
#'   \code{block_length}), eine Zeile je Reihe (Zeilennamen = Spaltennamen von
#'   \code{x} bzw. V1, V2, ...). Einheit: Zeilen (Beobachtungen) von \code{x};
#'   Werte sind nicht gerundet, mindestens 1 und hoechstens
#'   \eqn{\lceil\min(3\sqrt{n}, n/3)\rceil}; bei weniger als 20 Beobachtungen 1.
#' @references Politis, D.N. & White, H. (2004), Econometric Reviews 23(1);
#'   Patton, A., Politis, D.N. & White, H. (2009), Econometric Reviews 28(4).
#' @examples
#' set.seed(1); x <- arima.sim(list(ar = 0.5), 2000)
#' bootstrap_block_length(x)
#' bootstrap_block_length(x, transform = "abs")
#' @seealso [bootstrap()], [bootstrap_study()]
#' @export
bootstrap_block_length <- function(x, transform = c("none", "abs", "squared")) {
  .e5_choice(transform, c("none", "abs", "squared"), "bootstrap_block_length", "transform")   # seit 1.6.4 Pruefung vor match.arg (Meldung auswahl)
  transform <- match.arg(transform)
  # seit 1.6.4: nur Zahlen (vorher Text still 1; Python rechnete Text wie Zahlen und Kategorien als Codes)
  # Faktor bzw. Faktorspalte mit eigener Meldung
  chk_nofactor(x, "bootstrap_block_length", "x")
  if (is.data.frame(x)) for (k in names(x)) chk_col_nofactor(x, k, "bootstrap_block_length")
  ok <- if (is.data.frame(x)) ncol(x) >= 1L && all(vapply(x, function(v) is.numeric(v) && !is.factor(v), NA))
        else is.numeric(x) && !is.factor(x)
  if (!ok) chk_stop("e2.zahlen_matrix", "bootstrap_block_length", "x")
  x <- as.matrix(x)
  # seit 1.6.7 im Kern (research_vec op 31: je Spalte endliche Werte, Umformung, Politis-White)
  res <- matrix(.research_vec(31L, as.double(x), c(nrow(x), ncol(x), match(transform, c("none", "abs", "squared")) - 1L, 1),
                              2L * ncol(x)), ncol = 2L, byrow = TRUE, dimnames = list(NULL, c("stationary", "circular")))
  rownames(res) <- colnames(x) %||% paste0("V", seq_len(ncol(x)))
  res
}

#' @keywords internal
# seit 1.6.7 im Kern (research_vec op 31; bis 1.6.6 hier): Politis-White mit Flat-Top-Fenster, (1, 1) bei n < 20,
# nicht endlicher oder nicht positiver Varianz bzw. g0 <= 0
.pw_block <- function(x) {
  x <- as.double(x)
  setNames(.research_vec(31L, x, c(length(x), 1, 0, 0), 2L), c("stationary", "circular"))
}

#' "auto"-Parameter aufloesen (L, block_length)
#' @keywords internal
#' @noRd
# seit 1.6.5: ohne Angabe gilt "auto" fuer den Blockparameter des Verfahrens (method; NULL = wie
# bis 1.6.4 nur ausdruecklich angegebene "auto"); skip: Namen, die das ESS-Gitter setzt (dort keine Schaetzung)
.resolve_auto <- function(params, returns, method = NULL, skip = character(0)) {
  if (!is.null(method)) {
    nm <- switch(method, stationary = "L", block = , circular = "block_length", NULL)
    if (!is.null(nm) && is.null(params[[nm]]) && !nm %in% skip) params[[nm]] <- "auto"
  }
  for (nm in setdiff(c("L", "block_length"), skip)) if (identical(params[[nm]], "auto")) {
    # seit 1.6.7 im Kern (research_vec op 56 Art 5): log, Politis-White ohne Umformung und mit Betrag, Maximum ueber
    # Reihen und beide Formen der Spalte stationary bzw. circular, gerundet, mindestens 1
    params[[nm]] <- .research_vec(56L, as.double(returns), c(5, NROW(returns), NCOL(returns), if (nm == "L") 0 else 1), 1L)
    message(sprintf("Automatische Blockl\u00e4nge (%s, Politis-White, max. \u00fcber Reihen und |r|): %d", nm, params[[nm]]))
  }
  params
}


# ─────────────────────────────────────────────────────────────────────────────
# Modellanpassung (GARCH-Familie, Regime, EVT)
# ─────────────────────────────────────────────────────────────────────────────

#' GARCH(1,1) / GJR-GARCH(1,1) schaetzen (ML -> Momente)
#'
#' Seit 1.0.0 mit der C-Bibliothek slc (.sl_fit_garch11, R/slc_models.R):
#' ML-Punktschaetzer unter Normalverteilung (Raster-Starts,
#' BFGS, Umparametrisierung wie MS-GARCH; GJR mit alpha + gamma >= 0, also
#' auch gamma < 0, und BFGS von allen sieben Rasterpunkten), bei Fehlschlag die
#' Momente mit Warnung; Methodenlabel "konstant", "ml" oder "momente". Der
#' fruehere Weg ueber rugarch (mit Rsolnp/gosolnp und dessen Uhrzeit-Seed) und
#' die Nelder-Mead-Stufe entfallen.
#' @keywords internal
#' @noRd
.fit_garch11 <- function(e, gjr = FALSE, quiet = FALSE) .sl_fit_garch11(e, gjr = gjr, quiet = quiet)

#' Nicht-Referenzreihen als GARCH(1,1) modellieren (ratio oder joint)
#' @keywords internal
#' @noRd
# seit 1.6.7 drift = "sample": mu je Reihe = Stichprobenmittel (Kern, research_vec op 56 Art 6) statt ML-mu
.fit_cross <- function(returns, config, base, drift = "model") {
  k <- ncol(returns); others <- setdiff(seq_len(k), base); n <- nrow(returns)
  if (!length(others))
    return(list(cols = integer(0), mu = numeric(0), om = numeric(0), al = numeric(0), be = numeric(0),
                ratio = logical(0), s2 = numeric(0), z = matrix(0, n, 0)))
  ratio <- config$cross == "ratio"
  fits <- lapply(others, function(j) {
    e <- if (ratio) .Call(C_sl_ret_paar, returns[, j], returns[, base], 0L, NULL) else returns[, j] - 1   # Verhaeltnis im Kern
    f <- .fit_garch11(e, gjr = FALSE, quiet = TRUE)
    if (identical(drift, "sample")) f$mu <- .research_vec(56L, as.double(e), 6, 1L)
    message(sprintf("  Kopplung %s (%s): mu=%.2e, omega=%.2e, alpha=%.4f, beta=%.4f [%s]",
                    colnames(returns)[j], config$cross, f$mu, f$omega, f$alpha, f$beta, f$method))
    f
  })
  list(cols = as.integer(others - 1L),
       mu = vapply(fits, `[[`, 0, "mu"), om = vapply(fits, `[[`, 0, "omega"),
       al = vapply(fits, `[[`, 0, "alpha"), be = vapply(fits, `[[`, 0, "beta"),
       ratio = rep(ratio, length(others)), s2 = vapply(fits, `[[`, 0, "s2_init"),
       z = do.call(cbind, lapply(fits, `[[`, "z")))
}

#' Tail-Schaetzung (GPD-ML -> Momente -> empirisch -> Default)
#'
#' Der GPD-Fit nutzt seit 1.0.0 die C-Bibliothek slc (.sl_gpd_fit,
#' ML in (log sigma, xi) mit Startwerten nach Hosking/Wallis 1987).
#' @keywords internal
#' @noRd
# seit 1.6.7 im Kern (sl_bst_fit_tail; bis 1.6.6 hier): Schwelle, Ueberschreitungen, Stufen GPD-ML / Momente /
# empirisch / Standard; Meldungen hier aus den Codes
.fit_tail <- function(base_ret, prob, side) {
  r <- .Call(C_sl_bst_fit_tail, as.double(base_ret), as.double(prob), identical(side, "left"), 0L)
  .tail_fit_list(r$code, r$out, r$method, r$ne, r$mask, prob, side, sys.call())
}
# seit 1.6.7 Code 3 (weniger als 5 Ueberschreitungen) und 4 (alle gleich): Abbruch mit Rat (bis 1.6.6 Standardstufe mit
# Warnung bzw. still empirisch)
.tail_fehler <- function(code, ne = 0L, side = "left", prob = NA) {
  seite <- chk_msg(if (identical(side, "left")) "b2.rand_links" else "b2.rand_rechts")
  if (code == 3L) stop(chk_msg("b2.evt_kurz", seite, as.integer(ne), chk_fmt(prob)), call. = FALSE)
  if (code == 4L) stop(chk_msg("b2.evt_gleich", as.integer(ne), seite), call. = FALSE)
  if (code == 1L) stop(simpleError("missing values and NaN's not allowed if 'na.rm' is FALSE",
                                   quote(quantile.default(base_ret, if (side == "left") prob else 1 - prob))))
  if (code == 2L) stop(simpleError("missing value where TRUE/FALSE needed", quote(if (v > 0 && m > 0) {
    ratio <- m^2/v
    shape <- max(-0.5, min(1, 0.5 * (1 - ratio)))
    scale <- max(0.001, m * (1 - shape))
    method <- "Momente"
  })))
}
# Ergebnis einer Seite; Warnungen mit dem Aufruf von .fit_tail (call)
.tail_fit_list <- function(code, out, method, ne, mask, prob, side, call) {
  .tail_fehler(code, ne, side, prob)
  if (out[3] >= 0.5) warning(simpleWarning(chk_msg("m.fit_tail_2", out[3], side), call))
  list(prob = prob, thresh = out[1], scale = out[2], shape = out[3], pool = which(mask),
       method = c("MLE", "Momente", "empirisch", "Default")[method])
}

#' Regime aus rollierender Volatilitaet
#' @keywords internal
#' @noRd
.prepare_regime_info <- function(base_ret, vol_window, n_regimes, vol_unit = "rows", day = NULL) {
  # seit 1.6.5: Fenster wahlweise in Kalendertagen (vol_unit = "days", Datum der Renditezeilen in day)
  # seit 1.6.7 im Kern (sl_bst_regime_info): Volatilitaet, Schwellen quantile(vol, seq(0, 1, length.out = K + 1)), Regime,
  # Uebergaenge
  dd <- identical(vol_unit, "days")
  r <- .Call(C_sl_bst_regime_info, as.double(base_ret), if (dd) as.double(day) else NULL,
             if (dd) as.double(vol_window) else as.double(as.integer(vol_window)), as.integer(n_regimes))
  list(regimes = r$reg, trans = r$P, vol = r$vol)
}

#' MS-GARCH-Familie vorbereiten (eigene ML-Schaetzung, .ms_garch_fit in R/ms_garch.R)
#' @keywords internal
#' @noRd
.prepare_ms_info <- function(returns, config, base, K, garch_model, ar_gm, tvtp, cores = 1L) {
  .ms_garch_check(K, garch_model)
  ex <- returns[, base] - 1; n <- length(ex)
  fit <- tryCatch(.ms_garch_fit(ex, K, garch_model, cores),   # cores Threads fuer die Starts
                  error = function(e) stop(chk_msg("m.prepare_ms_info", K, garch_model, e$message)))
  om <- fit$omega; al <- fit$alpha; be <- fit$beta; ga <- fit$gamma
  P <- fit$P
  reg <- fit$regimes
  # seit 1.6.7 im Kern (sl_bst_ms_info): Regimemittel, AR-M, Langfrist-Varianz, TVTP, standardisierte Residuen, Pools,
  # stationaere Verteilung; Langfrist-Varianz je Regime aus dem Modell mit parallelen Varianzpfaden (Regel 1, bis 1.6.6
  # die Ein-Regime-Formel)
  r <- .Call(C_sl_bst_ms_info, as.double(ex), as.integer(reg), as.double(fit$s2), as.double(om), as.double(al),
             as.double(be), as.double(ga), as.double(P), c(as.integer(ar_gm), as.integer(tvtp), 1L))
  z <- r$z
  if (!is.null(names(ex))) names(z) <- names(ex)
  pools <- lapply(seq_len(K), function(k) if (r$pool_n[k] == 0L) seq_len(n) else which(reg == k))
  message(sprintf("MS-GARCH(%d, %s%s%s): P(stay) = %s", K, garch_model, if (ar_gm) ", AR-M" else "",
                  if (tvtp) ", TVTP" else "", paste(sprintf("%.3f", diag(P)), collapse = "/")))
  list(K = K, mu = r$mu, omega = om, alpha = al, beta = be, gamma = ga, phi = r$phi, lambda = r$lambda,
       trans = P, delta = r$delta, unc = r$unc, stat = r$stat, pools = lapply(pools, as.integer),
       z = z, regimes = reg, cross = .fit_cross(returns, config, base))
}

#' Verfahrensspezifische Vorberechnung
#' @keywords internal
#' @noRd
.prepare_method_info <- function(returns, config, method, params, cores = 1L, day = NULL) {
  p <- .get_base_params(params)
  base <- which(config$index_names == config$regime_index)
  br <- returns[, base]
  info <- list(base = base)
  if (method == "regime") info <- c(info, .prepare_regime_info(br, p$vol_window, p$n_regimes, p$vol_unit, day))
  # seit 1.6.7 im Kern (sl_bst_tail_info): Raender und Kern von evt bzw. tails
  if (method == "evt") {
    both <- isTRUE(p$both_tails)
    ti <- .Call(C_sl_bst_tail_info, as.double(br), as.double(p$tail_prob), 1L, both, 0L)
    if (ti$code != 0L && ti$seite == 0L) .tail_fehler(ti$code, ti$ne[1L], "left", p$tail_prob)
    info$left <- .tail_fit_list(0L, ti$out_l, ti$method[1L], ti$ne[1L], ti$mask_l, p$tail_prob, "left",
                                quote(.fit_tail(br, p$tail_prob, "left")))
    if (both) info$right <- .tail_fit_list(ti$code, ti$out_r, ti$method[2L], ti$ne[2L], ti$mask_r, p$tail_prob, "right",
                                           quote(.fit_tail(br, p$tail_prob, "right")))
    info$bulk <- which(ti$bulk)
    info$joint <- identical(config$cross, "joint")   # seit 1.6.7: Kopplung auch bei evt
  }
  if (method == "tails") {
    ti <- .Call(C_sl_bst_tail_info, as.double(br), as.double(p$tail_prob), 2L, FALSE, 0L)
    if (ti$code != 0L) stop(simpleError("missing values and NaN's not allowed if 'na.rm' is FALSE",
                                        quote(quantile.default(br, p$tail_prob))))
    info$left <- which(ti$mask_l); info$right <- which(ti$mask_r)
    info$bulk <- which(ti$bulk)
    info$p <- p$tail_prob
  }
  if (method %in% c("garch", "gjr_garch")) {
    f <- .fit_garch11(br - 1, gjr = method == "gjr_garch")
    # seit 1.6.7: Drift wahlweise das Stichprobenmittel (params$garch_drift = "sample"; Standard "model" = ML-mu)
    if (identical(p$garch_drift, "sample")) f$mu <- .research_vec(56L, as.double(br - 1), 6, 1L)
    message(sprintf("%s(1,1) [%s]: mu=%.2e, omega=%.2e, alpha=%.4f, beta=%.4f, gamma=%.4f, Persistenz=%.4f",
                    toupper(method), f$method, f$mu, f$omega, f$alpha, f$beta, f$gamma, f$persistence))
    if (f$persistence >= 0.999) warning(chk_msg("m.prepare_method_info", f$persistence))
    info$garch <- f
    info$cross <- .fit_cross(returns, config, base, p$garch_drift)
  }
  if (method == "ms_garch") info$ms <- .prepare_ms_info(returns, config, base, p$ms_n_regimes, p$ms_garch_model, FALSE, FALSE, cores)
  if (method == "ms_ar_garch_m") info$ms <- .prepare_ms_info(returns, config, base, p$ms_ar_n_regimes, p$ms_ar_garch_model, TRUE, FALSE, cores)
  if (method == "tvtp_ms_garch") info$ms <- .prepare_ms_info(returns, config, base, p$tvtp_n_regimes, p$tvtp_garch_model, TRUE, TRUE, cores)
  info
}


# ─────────────────────────────────────────────────────────────────────────────
# Pfaderzeugung
# ─────────────────────────────────────────────────────────────────────────────

#' Eine Renditematrix samt Quellzeilen erzeugen
#' @keywords internal
#' @noRd
.generate_returns <- function(returns, method, p, info, n_out, stream) {
  n <- nrow(returns); k <- ncol(returns)
  from_idx <- function(idx) list(ret = returns[idx, , drop = FALSE], idx = idx)
  # Ziehungen aus dem Strom des Pfads (Kerne slc_boot)
  g <- switch(method,
    raw        = from_idx(.sl_boot_idx_iid(n, n_out, stream = stream)),
    block      = from_idx(.sl_boot_idx_block(n, n_out, as.integer(p$block_length), FALSE, stream = stream)),
    circular   = from_idx(.sl_boot_idx_block(n, n_out, as.integer(p$block_length), TRUE, stream = stream)),
    stationary = from_idx(.sl_boot_idx_stationary(n, n_out, as.numeric(p$L), stream = stream)),
    regime     = from_idx(.sl_boot_idx_regime(info$regimes, info$trans, n_out, stream = stream)),
    tails      = from_idx(.sl_boot_idx_tails(n_out, info$p, info$p, info$bulk, info$left, info$right, stream = stream)),
    wild       = list(ret = .sl_boot_wild(returns, as.integer(p$wild_type), stream = stream), idx = seq_len(n)),
    reset      = list(ret = .sl_boot_reset(returns, p$p_break, stream = stream), idx = seq_len(n)),
    evt = {
      l <- info$left; r <- info$right
      .sl_boot_evt(returns, info$base - 1L, n_out, l$prob, l$thresh, l$scale, l$shape, as.integer(l$pool),
                   if (is.null(r)) 0 else r$prob, if (is.null(r)) Inf else r$thresh,
                   if (is.null(r)) 0 else r$scale, if (is.null(r)) 0 else r$shape,
                   if (is.null(r)) integer(0) else as.integer(r$pool), as.integer(info$bulk), stream = stream,
                   joint = isTRUE(info$joint))
    },
    garch = , gjr_garch = {
      f <- info$garch; cr <- info$cross
      .sl_boot_garch(n_out, info$base - 1L, k, f$mu, f$omega, f$alpha, f$beta, f$gamma, f$s2_init,
                     f$z, seq_len(n), cr$cols, cr$mu, cr$om, cr$al, cr$be, cr$ratio, cr$s2, cr$z, stream = stream)
    },
    ms_garch = , ms_ar_garch_m = , tvtp_ms_garch = {
      m <- info$ms; cr <- m$cross
      .sl_boot_ms_garch(n_out, info$base - 1L, k, as.integer(m$K), m$mu, m$omega, m$alpha, m$beta, m$gamma,
                        m$phi, m$lambda, m$trans, m$delta, m$unc, m$stat, m$pools, m$z,
                        cr$cols, cr$mu, cr$om, cr$al, cr$be, cr$ratio, cr$s2, cr$z, stream = stream)
    },
    stop(chk_msg("m.from_idx", method)))
  colnames(g$ret) <- colnames(returns)
  g
}

#' Angaben fuer den Kern sl_boot_path (seit 1.6.0) oder NULL (seit 1.6.3 ein interner Fehler in .build_path)
#' @keywords internal
#' @noRd
.boot_path_spec <- function(ret, idx, aux, config, start, aux_ratio, aux_start, fixed = NULL) {
  dbl1 <- function(v) is.double(v) && length(v) == 1L
  n_out <- nrow(ret)
  if (!is.double(ret) || n_out < 1L || ncol(ret) < 1L || !is.null(rownames(ret)) || !dbl1(start) ||
      !is.numeric(idx) || length(idx) != n_out || anyNA(idx)) return(NULL)
  # seit 1.6.5: die je Lauf festen Angaben einmal (.boot_path_fixed in .boot_setup, wie Python/Julia);
  # je Pfad nur Typ und Laenge von ret und der Wertebereich von idx (bis 1.6.4 alles je Pfad, rund 20 % der Laufzeit)
  if (is.null(fixed)) fixed <- .boot_path_fixed(colnames(ret), aux, config, aux_ratio, aux_start)
  if (is.null(fixed) || !identical(colnames(ret), fixed$cn)) return(NULL)
  if (!is.null(aux)) {
    if (!is.integer(idx) && any(idx != trunc(idx))) return(NULL)
    r <- range(idx)
    if (r[1L] < 1 || r[2L] > nrow(aux)) return(NULL)
  }
  list(idx = as.integer(idx), level = fixed$level, letf = fixed$letf, names = fixed$names, tage = fixed$tage)
}

# feste Teile der Angaben fuer sl_boot_path (Namen, Doppelte, Hebelprodukte, Niveau-Merker, Form von aux); NULL = ungueltig
.boot_path_fixed <- function(cn, aux, config, aux_ratio, aux_start, tage = NULL) {
  num1 <- function(v) is.numeric(v) && length(v) == 1L
  if (length(config$index_names) != length(cn)) return(NULL)
  anames <- character(0); level <- logical(0)
  if (!is.null(aux)) {
    if (!is.matrix(aux) || !is.double(aux) || !is.null(rownames(aux)) || is.null(colnames(aux))) return(NULL)
    if (!is.null(aux_ratio) && (!is.matrix(aux_ratio) || !is.double(aux_ratio) || !identical(dim(aux_ratio), dim(aux)) ||
                                !is.null(rownames(aux_ratio)) || !identical(colnames(aux_ratio), colnames(aux)) ||
                                (!is.null(aux_start) && (!is.double(aux_start) || length(aux_start) != ncol(aux)))))
      return(NULL)
    anames <- colnames(aux)
    level <- (config$aux_type %||% character(0))[anames] %in% "level"
  }
  lnames <- if (config$n_letfs) config$letf_names else character(0)
  nms <- c(config$index_names, lnames, anames)
  if (anyDuplicated(nms) || anyNA(nms) || anyDuplicated(cn) || is.null(cn)) return(NULL)
  letf <- matrix(0, length(lnames), 10L)
  for (i in seq_along(lnames)) {
    l <- config$letfs[[i]]
    b <- match(l$base, cn)
    col_or_val <- function(v) {
      if (is.character(v) && length(v) == 1L) { j <- match(v, anames); if (is.na(j)) NA else c(j - 1, 0) }
      else if (num1(v)) c(-1, v) else NA
    }
    # Tage je Zeile: Zusatzreihe, Zahl oder (seit 1.6.7 ohne Angabe) Kalendertage der gezogenen Zeile (-2), ohne
    # Kalender der Daten 7/5 (Montag bis Freitag)
    fi <- col_or_val(l$finance)
    dd <- if (!is.null(l$days)) col_or_val(l$days) else if (!is.null(tage)) c(-2, 0) else c(-1, 7 / 5)
    if (!is.character(l$base) || length(l$base) != 1L || is.na(b) || anyNA(fi) || anyNA(dd) ||
        !all(vapply(list(l$leverage, l$rate_basis, l$ter_basis, l$expense, l$spread), num1, NA))) return(NULL)
    letf[i, ] <- c(b - 1, l$leverage, fi, dd, l$rate_basis, l$ter_basis, l$expense, l$spread)
  }
  list(cn = cn, level = level, letf = letf, names = nms, tage = if (any(letf[, 5L] == -2)) tage)
}

#' Preis-Pfad aus Renditen bauen (Index-Knockout = ungueltig, LETF-Knockout = Totalverlust)
#'
#' Zusatzreihen mit \code{aux_type} "rate" stehen als Originalwerte der
#' gezogenen Zeilen im Pfad, solche mit "level" als Niveau-Variante. Das
#' Attribut \code{aux_level} enthaelt die Niveau-Variante fuer alle
#' Zusatzreihen: \code{aux_start} (erste Historienzeile bzw. Startzeile der
#' Kurse), danach mit den Zeilenverhaeltnissen \code{aux_ratio} der gezogenen
#' Zeilen kumuliert (nur sinnvoll fuer Niveau-Reihen wie einen CPI); fuer
#' "level"-Reihen ist sie identisch mit der Pfadspalte.
#' @keywords internal
#' @noRd
.build_path <- function(g, aux, config, start = 100, aux_ratio = NULL, aux_start = NULL, fixed = NULL) {
  ret <- g$ret; idx <- g$idx
  # seit 1.6.4 ohne die Vorpruefung any(!is.finite(ret)) || any(ret <= 0): der Kern (sl_boot_path) prueft
  # dieselbe Bedingung und liefert dann NULL (gleiches Ergebnis, ein Durchlauf statt drei)
  if (!is.matrix(ret)) return(NULL)
  # seit 1.6.0 im Kern (sl_boot_path: Kurspfade, Hebelprodukte, Zusatzreihen und Niveau-Variante in einem Aufruf)
  sp <- .boot_path_spec(ret, idx, aux, config, start, aux_ratio, aux_start, fixed)
  # bis 1.6.2 rechnete hier ein Rueckfall in R; seit 1.6.3 unerreichbar (bootstrap_config prueft die LETF-Felder,
  # .generate_returns liefert double-Matrizen ohne Zeilennamen und ganzzahlige Zeilen)
  if (is.null(sp)) stop("bootstrap: interner Fehler: Angaben f\u00fcr den Pfadkern unvollst\u00e4ndig (.boot_path_spec)")
  r <- .Call(C_sl_boot_path, ret, sp$idx, aux, if (is.null(aux)) NULL else aux_ratio,
             if (is.null(aux)) NULL else aux_start, sp$level, sp$letf, sp$tage, start)
  if (is.null(r)) return(NULL)
  P <- r[[1L]]
  # eine Zeile: die Hebelrenditen tragen den Namen der Indexspalte (ret[, base] ohne Dimension), daher wie bisher
  # Zeilennamen c("", base) aus vapply
  dimnames(P) <- list(if (nrow(ret) == 1L && nrow(sp$letf)) c("", config$letfs[[1L]]$base), sp$names)
  if (!is.null(r[[2L]])) { lv <- r[[2L]]; dimnames(lv) <- list(NULL, colnames(aux)); attr(P, "aux_level") <- lv }
  P
}

# Kalender der Daten (seit 1.6.7): Spalte date ohne NA und streng steigend (sonst, auch bei einer nicht lesbaren
# Datumsspalte, NULL: Pfadtage dann Montag bis Freitag, Hebelprodukte 7/5 Tage je Zeile). cal = Tage der Renditezeilen
# (Pfadtage ohne dates), tage = Kalendertage je Renditezeile seit der Vorzeile der Daten (Hebelprodukte ohne days; die
# erste Zeile ohne Vorzeile mit dem Abstand zur zweiten)
.boot_kalender <- function(data, ex) {
  if (!is.data.frame(data) || !"date" %in% names(data) || nrow(data) < 2L) return(NULL)
  d <- tryCatch(as.numeric(.to_date(data$date, "data$date")), error = function(e) NULL)
  if (is.null(d) || length(d) != nrow(data)) return(NULL)
  d <- floor(d)
  if (anyNA(d) || any(diff(d) <= 0)) return(NULL)
  r <- ex$src_rows
  list(cal = if (length(r) >= 2L) d[r], tage = d[r] - d[pmax(r - 1L, 1L)] + ifelse(r == 1L, d[2L] - d[1L], 0))
}

# Tage der Pfadzeilen ohne dates (seit 1.6.7 eine Pfadzeile = ein Handelstag; Kern sl_kal_pfadtage): Abstaende der
# Handelstage der Daten ab start (erster Tag mit dem Wochentag des ersten Datentags), ohne Kalender Montag bis Freitag;
# Hinweis mit dem ersten Pfadtag (bis 1.6.6 still Kalendertage ab start)
.pfad_tage <- function(n, start, cal, who) {
  day <- .Call(C_sl_kal_pfadtage, as.double(n), as.numeric(start), if (is.null(cal)) NULL else as.double(cal))
  message(chk_msg(if (is.null(cal)) "kal.pfad_mofr" else "kal.pfad_daten", who,
                  format(structure(day[1L], class = "Date"))))
  day
}

# Pfadtabelle fuer simulation(): jede Pfadzeile ist ein Handelstag (seit 1.6.7 Attribut filled, alle FALSE; ein
# Knock-out eines Hebelprodukts aendert den Kalender nicht)
.pfad_filled <- function(df) {
  cn <- setdiff(names(df), "date")
  attr(df, "filled") <- matrix(FALSE, nrow(df), length(cn), dimnames = list(NULL, cn))
  df
}

# Datum der Renditezeilen als Tage (seit 1.6.5, vol_unit = "days"): Spalte date von data, streng aufsteigend
.boot_days <- function(data, ex, who) {
  if (!is.data.frame(data) || !"date" %in% names(data)) chk_stop("b1.vol_days", who)
  d <- as.numeric(.to_date(data$date, paste0(who, ": data$date")))[ex$src_rows]
  if (anyNA(d) || (length(d) > 1L && any(diff(d) <= 0))) chk_stop("b1.vol_days", who)
  d
}
.span_days <- function(day) if (is.null(day) || !length(day)) NULL else day[length(day)] - day[1L] + 1

# seit 1.6.5: Speicher aller Pfade (n x (path_length + 1) x Spalten x 8 Byte, mit der
# Niveau-Variante der Zusatzreihen) vor dem Ziehen gegen den freien Speicher laut System (unbekannt: keine Pruefung)
.boot_mem_check <- function(setup, config, who) {
  cols <- config$n_indices + config$n_letfs + 2 * config$n_aux
  need <- as.numeric(setup$n_paths) * (setup$n_out + 1) * cols * 8
  avail <- .sl_mem_avail()
  if (avail >= 0 && need > avail) chk_stop("b1.speicher", who, sprintf("%.1f", need / 1e9))
  invisible(need)
}

#' ESS-Design: Simulationsbudget auf Hyperparameter-Kombinationen verteilen
#' @keywords internal
#' @noRd
.ess_design <- function(method, grid, budget, n_obs, params = NULL, base_ret = NULL, who = "bootstrap", day = NULL) {
  if (is.null(grid)) grid <- .get_ess_grid(method, n_obs)
  if (is.null(grid) || !length(grid)) return(NULL)
  ess_params <- c("L", "block_length", "n_regimes", "tail_prob", "ms_n_regimes", "ms_ar_n_regimes", "tvtp_n_regimes")
  non_ess <- c("vol_window", "wild_type", "both_tails", "p_break", "garch_order")   # seit 1.6.4 ohne Textparameter
  nm <- names(grid)
  design <- expand.grid(grid, stringsAsFactors = FALSE, KEEP.OUT.ATTRS = FALSE)
  rows <- lapply(seq_len(nrow(design)), function(i) as.list(design[i, nm, drop = FALSE]))
  # seit 1.6.5: jede Kombination vor der ESS-Rechnung pruefen (bis 1.6.4 rohe Fehler bei 0, NA, NaN)
  if (!is.null(base_ret)) for (r in rows)
    .check_boot_params(method, .get_base_params(utils::modifyList(params %||% list(), r)), n_obs, who, .span_days(day))
  # seit 1.6.5 (P04-R13): "regime" rechnet die ESS mit der Verweildauer der geschaetzten Uebergangsmatrix (bis 1.6.4
  # immer mit Verweildauer 1, der Parameter info war im Paket nie gesetzt)
  infos <- lapply(rows, function(r) if (method == "regime" && !is.null(base_ret)) {
    p <- .get_base_params(utils::modifyList(params %||% list(), r))
    .prepare_regime_info(base_ret, p$vol_window, p$n_regimes, p$vol_unit, day)
  })
  design$ess_per_boot <- vapply(seq_along(rows), function(i) .calculate_ess(n_obs, method, rows[[i]], infos[[i]]), 0)
  grp <- NULL
  if (any(nm %in% non_ess)) {
    ec <- nm[nm %in% ess_params]
    design$ess_group <- if (length(ec)) apply(design[, ec, drop = FALSE], 1, paste, collapse = "_") else "all"
    grp <- match(design$ess_group, unique(design$ess_group))
  }
  # seit 1.6.7 im Kern (sl_bst_ess_alloc): Anteile, Runden, genau budget Pfade (fehlende nach groesstem Bruchteil, bei
  # Gleichstand die erste Kombination), Gewichte
  a <- .Call(C_sl_bst_ess_alloc, as.double(design$ess_per_boot), grp, as.double(budget))
  design$n_variants <- a$n_variants; design$weight_alloc <- a$weight_alloc
  design$n_sims <- a$n_sims
  keep <- a$n_sims > 0
  # Kombinationen ohne Pfad (budget kleiner als ihre Zahl) entfallen vor der Vorberechnung (seit 1.6.5 mit Hinweis)
  if (!all(keep)) {
    message(chk_msg("b1.ess_ohne_pfad", who, sum(!keep), nrow(design), budget))
    design <- design[keep, , drop = FALSE]
    rownames(design) <- NULL
  }
  design$total_ESS <- a$total[keep]
  design$weight <- a$weight[keep]
  attr(design, "param_names") <- nm
  design
}

#' Verfahrensparameter vor dem Ziehen pruefen (klare Meldung statt verworfener Pfade)
#'
#' Seit 1.6.4 vor der Vorberechnung (vorher danach) und ohne Eingabewert in den Meldungen; dazu n_regimes,
#' vol_window (regime), tail_prob (evt, tails), both_tails (evt) und die Obergrenze 64 der MS-GARCH-Regime
#' (der Kern rechnet hoechstens 64; Python/Julia legten vorher K x K-Felder an).
#' @keywords internal
#' @noRd
.check_boot_params <- function(method, p, n_obs, who = "bootstrap", n_days = NULL) {
  num1 <- function(v) is.numeric(v) && length(v) == 1L && is.finite(v)
  if (method == "stationary" && (!num1(p$L) || p$L < 1))
    chk_stop("ut2.param_L", who)
  if (method %in% c("block", "circular")) {
    b <- p$block_length; hi <- if (method == "block") n_obs - 1L else n_obs
    if (!num1(b) || b != round(b) || b < 1 || b > hi)
      chk_stop("ut2.param_block", who, as.integer(hi), as.integer(n_obs),
               if (method == "block") ", sonst g\u00e4be es nur einen Blockstart" else "")
  }
  if (method == "wild" && (!num1(p$wild_type) || !p$wild_type %in% 0:2))
    chk_stop("ut2.param_wild", who)
  if (method == "reset" && (!num1(p$p_break) || p$p_break < 0 || p$p_break > 1))
    chk_stop("ut2.param_p_break", who)
  if (method == "regime") {
    chk_int1(p$n_regimes, who, "params$n_regimes", lo = 1)
    chk_int1(p$vol_window, who, "params$vol_window", lo = 2)
    chk_choice(p$vol_unit, who, "params$vol_unit", c("rows", "days"))
    # seit 1.6.5: Fenster hoechstens so lang wie die Historie (Zeilen bzw. Kalendertage;
    # bis 1.6.4 still gekuerzt) und hoechstens eine Regime je 10 Beobachtungen
    span <- if (identical(p$vol_unit, "days")) n_days else n_obs
    if (!is.null(span) && p$vol_window > span)
      chk_stop("b1.vol_window", who, chk_fmt(span), if (identical(p$vol_unit, "days")) "Kalendertage" else "Zeilen")
    if (p$n_regimes > max(1, n_obs %/% 10)) chk_stop("b1.n_regimes", who, as.integer(max(1, n_obs %/% 10)), as.integer(n_obs))
  }
  if (method %in% c("evt", "tails"))
    chk_num1(p$tail_prob, who, "params$tail_prob", lo = 0, hi = 0.5, lo_open = TRUE, hi_open = TRUE)
  if (method == "evt") chk_bool1(p$both_tails, who, "params$both_tails")
  if (method %in% c("garch", "gjr_garch")) chk_choice(p$garch_drift, who, "params$garch_drift", c("model", "sample"))
  kn <- switch(method, ms_garch = "ms_n_regimes", ms_ar_garch_m = "ms_ar_n_regimes", tvtp_ms_garch = "tvtp_n_regimes", NULL)
  # K < 2, nicht ganz usw. meldet .ms_garch_check (Vorberechnung); hier nur die Obergrenze des Kerns
  if (!is.null(kn) && num1(p[[kn]]) && p[[kn]] > 64) chk_stop("ganz_bis", who, paste0("params$", kn), "2", "64")
  invisible(TRUE)
}

# seit 1.6.7: reset spiegelt um das Spaltenmittel; eine Bruttorendite >= 2 oder ein Spiegelbild <= 0 ist ein Fehler
# (Pruefung im Kern, research_vec op 56 Art 7; Zeile der Daten ueber src_rows)
.reset_pruefen <- function(ex, who) {
  ret <- ex$ret
  r <- .research_vec(56L, as.double(ret), c(7, nrow(ret), ncol(ret)), 3L)
  if (r[1L] != 0)
    chk_stop("b2.reset_wert", who, chk_fmt(ret[r[2L], r[3L]]), as.integer(ex$src_rows[r[2L]]), colnames(ret)[r[3L]],
             chk_msg(if (r[1L] == 1) "b2.reset_ab2" else "b2.reset_spiegel"))
  invisible(TRUE)
}

#' ESS-Gitter pruefen: NULL oder benannte Liste nicht leerer atomarer Vektoren (seit 1.6.4)
#' @keywords internal
#' @noRd
.check_ess_grid <- function(g, who) {
  if (is.null(g)) return(invisible(NULL))
  if (is.list(g) && any(vapply(g, is.factor, NA))) chk_stop("faktor", who, "ess_grid")
  if (!is.list(g) || is.data.frame(g) || !length(g) || is.null(names(g)) || anyNA(names(g)) || any(names(g) == "") ||
      !all(vapply(g, function(v) is.atomic(v) && length(v) > 0L && !is.factor(v), NA)))
    chk_stop("e2.gitter", who)
  if (anyDuplicated(names(g))) chk_stop("e2.doppelt", who, "ess_grid")
  # seit 1.6.4 nur Zahlen (bis 1.6.3 scheiterten Textparameter wie ms_garch_model technisch);
  # Wahrheitswerte (z. B. both_tails) bleiben erlaubt
  if (!all(vapply(g, function(v) is.numeric(v) || is.logical(v), NA))) chk_stop("gitter_zahlen", who)
  if (any(vapply(g, anyNA, NA))) chk_stop("b1.gitter_na", who)   # seit 1.6.5 (bis 1.6.4 Rohfehler)
  invisible(NULL)
}

#' Gemeinsame Vorbereitung fuer bootstrap() und bootstrap_study()
#' @keywords internal
#' @noRd
.boot_setup <- function(data, config, method, n, params, ess, ess_grid, path_length, cores = 1L,
                        max_tries = 10L, progress = TRUE, who = "bootstrap") {
  if (!inherits(config, "bootstrap_config")) chk_stop("klasse", who, "config", "bootstrap_config()")
  # seit 1.6.4: Methode als einzelner Text, n auch NA, Meldungen ohne Eingabewert
  if (!is.character(method) || length(method) != 1L || is.na(method) || !method %in% .boot_methods)
    chk_stop("auswahl", who, "method", paste0('"', .boot_methods, '"', collapse = ", "))
  if (!is.numeric(n) || length(n) != 1 || is.na(n) || n < 1) chk_stop("ut2.n_positiv", who)
  if (!is.null(path_length) && (!is.numeric(path_length) || length(path_length) != 1 || !is.finite(path_length) ||
                                path_length < 1 || path_length != round(path_length)))
    chk_stop("ganz", who, "path_length", "1")
  # einheitliche Eingabepruefung (seit 1.6.4): data wie .extract_returns, dann die uebrigen Argumente vor der Vorberechnung
  .boot_data_check(data, who)
  chk_int1(n, who, "n")
  # seit 1.6.4 Obergrenzen (36 und 46): n <= 10^8, path_length <= 36 600 Tage (100 Jahre)
  chk_max(n, SL_MAX_N, who, "n")
  if (!is.null(path_length)) chk_max(path_length, SL_MAX_TAGE, who, "path_length")
  if (!is.null(params) && !is.list(params)) chk_stop("liste", who, "params")
  chk_bool1(ess, who, "ess")
  .check_ess_grid(ess_grid, who)
  .check_param_names(params, if (isTRUE(ess)) ess_grid, method, who)   # seit 1.6.5
  chk_int1(max_tries, who, "max_tries")
  cores <- chk_cores(cores, who)   # seit 1.6.4 hoechstens Zahl der Prozessoren, mit Hinweis
  chk_bool1(progress, who, "progress")
  .boot_numcols(data, config, who)   # seit 1.6.4 nur Zahlenspalten
  ex <- .extract_returns(data, config, who)
  n_obs <- nrow(ex$ret)
  # seit 1.6.4: ess = TRUE mit dem Standardgitter braucht fuer Blocklaengen mindestens 4 Renditen
  # (bis 1.6.3 R-Rohfehler "missing value where TRUE/FALSE needed", Python ZeroDivisionError)
  if (isTRUE(ess) && is.null(ess_grid) && method %in% c("stationary", "block", "circular") && n_obs < 4L)
    chk_stop("ess_kurz", who, 4L)
  n_out <- as.integer(path_length %||% n_obs)
  # seit 1.6.5: Hinweise bei langen Pfaden und GARCH-Schaetzung auf wenigen Beobachtungen
  if (n_out > 5 * n_obs) message(chk_msg("b1.pfad_lang", who, n_out, n_obs))
  if (method %in% c("garch", "gjr_garch", "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch") && n_obs < 500L)
    message(chk_msg("b1.garch_kurz", who, method, n_obs))
  if (method %in% c("wild", "reset") && n_out != n_obs)
    chk_stop("ut2.chronologie", who, method, as.integer(n_obs))
  # seit 1.6.5: Datum der Renditezeilen nur fuer vol_unit = "days"
  day <- NULL
  if (method == "regime" && (identical(params$vol_unit, "days"))) day <- .boot_days(data, ex, who)
  grid0 <- if (isTRUE(ess)) ess_grid %||% .get_ess_grid(method, n_obs)
  params <- .resolve_auto(params, ex$ret, method, skip = names(grid0))   # seit 1.6.5 Standard "auto"
  design <- if (ess) .ess_design(method, ess_grid, as.integer(n), n_obs, params, ex$ret[, which(config$index_names == config$regime_index)],
                                 who, day) else NULL
  if (ess && is.null(design)) message("Keine Hyperparameter f\u00fcr ESS - nutze Standard-Bootstrap")
  combos <- if (is.null(design)) list(params) else lapply(seq_len(nrow(design)), function(i) {
    gp <- as.list(design[i, attr(design, "param_names"), drop = FALSE])
    utils::modifyList(params, gp)
  })
  combo_of_path <- if (is.null(design)) rep(1L, n) else rep(seq_len(nrow(design)), design$n_sims)
  n_paths <- length(combo_of_path)
  base_p <- lapply(combos, .get_base_params)
  for (bp in base_p) .check_boot_params(method, bp, n_obs, who, .span_days(day))   # seit 1.6.4 vor der Vorberechnung
  if (method == "reset") .reset_pruefen(ex, who)   # seit 1.6.7
  infos <- lapply(combos, function(cp) tryCatch(.prepare_method_info(ex$ret, config, method, cp, cores, day),
                                               error = function(e) stop(chk_msg("m.boot_setup", e$message))))
  weights <- if (is.null(design)) rep(1, n_paths) else design$weight[combo_of_path]
  weights <- .research_vec(56L, as.double(weights), 0, length(weights))   # seit 1.6.7 im Kern (op 56 Art 0)
  kal <- .boot_kalender(data, ex)
  list(ex = ex, n_obs = n_obs, n_out = n_out, design = design, combos = combos, base_p = base_p, cal = kal$cal,
       infos = infos, combo_of_path = combo_of_path, n_paths = n_paths, weights = weights, cores = cores,
       path_fixed = .boot_path_fixed(config$index_names, ex$aux, config, ex$aux_ratio, ex$aux_start, kal$tage))
}

#' Einen gueltigen Pfad mit eigenem Zufallsstrom erzeugen (mit Wiederholungen)
#'
#' \code{stream} ist der SimLev-Strom des Pfads; Wiederholungen ziehen
#' daraus weiter.
#' @keywords internal
#' @noRd
.draw_path <- function(setup, i, stream, config, method, max_tries) {
  c_id <- setup$combo_of_path[i]
  err <- "Pfad ung\u00fcltig (Indexrendite <= 0 oder nicht endlich)"
  for (try in seq_len(max_tries)) {
    g <- tryCatch(.generate_returns(setup$ex$ret, method, setup$base_p[[c_id]], setup$infos[[c_id]], setup$n_out, stream),
                  error = function(e) { err <<- conditionMessage(e); NULL })
    if (!is.null(g)) {
      P <- .build_path(g, setup$ex$aux, config, aux_ratio = setup$ex$aux_ratio, aux_start = setup$ex$aux_start,
                       fixed = setup$path_fixed)
      if (!is.null(P)) return(list(path = P, tries = try))
    }
  }
  list(path = NULL, tries = max_tries, err = err)
}

#' Parallele Ausfuehrung (fork auf Unix, PSOCK auf Windows)
#'
#' Jede Einheit laeuft als parallele Einheit (Merker \code{.sl_state$in_unit}): der globale
#' Zufallszustand von SimLev ist darin gesperrt, auch bei \code{cores = 1}. Zufaellige Einheiten
#' bekommen ihren Strom als Argument (Stroeme je Einheit, R/slc.R); damit
#' haengt das Ergebnis nicht von \code{cores} ab. R's Zufallszustand (\code{.Random.seed})
#' wird weder gelesen noch gesetzt.
#' \itemize{
#'   \item \code{cores = "auto"}: [.par_lapply_auto()].
#'   \item Feste Zahl >= 2 auf Unix: seit 1.6.5 der Hoechstwert der automatischen Wahl
#'     ([.par_lapply_auto()] mit hoechstens \code{cores} Laeufen; misst und plant wie \code{"auto"}). 1.6.4:
#'     [.par_auto_fork()] ueber alle Einheiten mit min(cores, Einheiten) Forks ohne Messung. Ergebnis, Ausgaben, Meldungen, Warnungen und Fehler wie \code{cores = 1}; endet ein Kind
#'     ohne Ergebnis: Fehler. Bis dahin \code{mclapply} ueber hoechstens 4 cores Pakete
#'     (\code{.par_lapply_fork}): Ausgaben und Warnungen der Einheiten gingen verloren, Fehler kamen als
#'     \code{try-error}-Elemente mit Warnung "k function calls resulted in an error" zurueck (Folgefehler oder still
#'     fehlende Zeilen in den Aufrufern), ein abgestuerztes Kind lieferte \code{NULL}.
#'   \item Windows: feste Zahl ueber einen PSOCK-Cluster (\code{parLapplyLB}) wie bis 1.6.3.
#' }
#' @keywords internal
#' @noRd
# Hinweise (message) einer Einheit einer Studie sammeln statt ausgeben (seit 1.6.6): Ergebnis die Liste der Einheit mit
# dem Element hinweise (Texte in der Reihenfolge des Auftretens; eine Einheit ohne Ergebnisliste bleibt unveraendert)
# Mit warnungen = TRUE (seit 1.6.7, Studien ueber simulation()) auch die Warnungen der Einheit: Element warnungen
# (Texte in der Reihenfolge des Auftretens), auch wenn die Einheit danach mit einem Fehler endet
.hinweise_sammeln <- function(expr, warnungen = FALSE) {
  h <- character(); w <- character()
  r <- withCallingHandlers(expr, message = function(m) {
    h <<- c(h, sub("\n$", "", conditionMessage(m))); invokeRestart("muffleMessage") },
    warning = function(cnd) if (warnungen) { w <<- c(w, conditionMessage(cnd)); invokeRestart("muffleWarning") })
  if (is.list(r)) { r$hinweise <- h; if (warnungen) r$warnungen <- w }
  r
}
# gesammelte Hinweise der Einheiten ausgeben: jeder Text einmal in der Reihenfolge des ersten Auftretens, bei mehr als
# einem Auftreten mit der Anzahl
.hinweise_ausgeben <- function(hs) {
  a <- unlist(hs, use.names = FALSE)
  if (!length(a)) return(invisible(NULL))
  u <- unique(a); k <- tabulate(match(a, u), length(u))
  for (j in seq_along(u)) message(if (k[j] > 1L) chk_msg("bs.mehrfach", u[j], k[j]) else u[j])
  invisible(NULL)
}
# Einheit einer Studie ueber simulation() mit gesammelten Hinweisen und Warnungen (seit 1.6.7): list(v = Ergebnis,
# hinweise, warnungen); .laeufe_ausgeben gibt beide nach den Einheiten aus (Hinweise wie .hinweise_ausgeben,
# Warnungen je Text einmal mit Anzahl) und liefert die Tabelle fuer das Attribut warnings
.lauf_sammeln <- function(expr) .hinweise_sammeln(list(v = expr), warnungen = TRUE)
.laeufe_ausgeben <- function(out) {
  .hinweise_ausgeben(lapply(out, `[[`, "hinweise"))
  .warnungen_ausgeben(lapply(out, `[[`, "warnungen"))
}
# gesammelte Warnungen der Einheiten (seit 1.6.7): jeder Text einmal in der Reihenfolge des ersten Auftretens, bei mehr
# als einem Auftreten mit der Anzahl; Ergebnis die Tabelle fuer das Attribut warnings (warning, count) oder NULL
.warnungen_ausgeben <- function(ws) {
  a <- unlist(ws, use.names = FALSE)
  if (!length(a)) return(NULL)
  u <- unique(a); k <- tabulate(match(a, u), length(u))
  for (j in seq_along(u)) warning(if (k[j] > 1L) chk_msg("bs.mehrfach", u[j], k[j]) else u[j], call. = FALSE)
  data.frame(warning = u, count = k, stringsAsFactors = FALSE)
}

.par_lapply <- function(X, FUN, cores) {
  if (identical(cores, "auto")) return(.par_lapply_auto(X, FUN))   # seit 1.6.4: Planer
  if (cores <= 1 || length(X) <= 1) return(.sl_in_unit(lapply(X, FUN)))
  # seit 1.6.5: eine feste Zahl ist der Hoechstwert der automatischen Wahl (Planer mit
  # hoechstens cores Laeufen); bis 1.6.4 immer min(cores, Einheiten) Forks ohne Messung (.par_lapply_fixed)
  if (.Platform$OS.type == "unix") return(.par_lapply_auto(X, FUN, max_runs = as.integer(cores)))
  .sl_nthreads()                                               # Hinweis zu SIMLEV_THREADS hoechstens einmal, hier
  cl <- parallel::makePSOCKcluster(cores)
  on.exit(parallel::stopCluster(cl))
  parallel::clusterEvalQ(cl, { suppressPackageStartupMessages(library(SimLev))
    assign("in_unit", TRUE, envir = SimLev:::.sl_state) })      # Merker "in Einheit": globaler Zustand gesperrt
  # Kern-Threads je Prozess (seit 1.6.4): Prozessoren / Prozesse, mindestens 1
  parallel::clusterCall(cl, function(k) assign("thread_cap", k, envir = get(".sl_state", envir = asNamespace("SimLev"))),
                        .sl_unit_threads(min(as.integer(cores), length(X))))
  parallel::parLapplyLB(cl, X, FUN)
}

#' Parallele Ausfuehrung mit cores = "auto" (seit 1.6.4)
#'
#' Ergebnis, Ausgaben, Meldungen, Warnungen und Fehler wie \code{cores = 1} (\code{lapply} als parallele Einheit):
#' \itemize{
#'   \item Messen: die ersten Einheiten laufen nacheinander im Elternprozess, bis die Startzeit eines weiteren
#'     Laufs (\code{.sl_par_probe}) vergangen ist (mindestens zwei Einheiten); Rechenzeit je Einheit = Mittel ohne
#'     die erste (sie enthaelt Anlaufkosten), bei nur einer Einheit deren Zeit; Ergebnisgroesse je Einheit aus
#'     \code{object.size}.
#'   \item Planen: \code{.sl_par_plan} (Kern sl_par_plan) waehlt Laeufe c und Kern-Threads je Lauf aus der Zahl der
#'     Prozessoren, dem freien Speicher, den restlichen Einheiten und den Kosten; c = 1: der Rest nacheinander.
#'   \item Verteilen (c > 1, nur Unix): Rest in hoechstens 2 c Pakete aufeinanderfolgender Einheiten, je Paket ein
#'     Fork (\code{mcparallel}), hoechstens c gleichzeitig, dynamisch zugeteilt. Im Kind schneidet
#'     \code{.par_rec_unit} Ausgaben, Meldungen und Warnungen jeder Einheit mit (nach dem ersten Fehler eines
#'     Pakets keine weiteren Einheiten); der Elternprozess gibt sie in Einheitenreihenfolge wieder, sobald alle
#'     Einheiten davor fertig sind, und loest den ersten Fehler in Einheitenreihenfolge erneut aus (laufende
#'     Kinder werden beendet). Endet ein Kind ohne Ergebnis: Fehler.
#'   \item Windows (PSOCK, Startkosten hier nicht gemessen) und ein Prozessor: nacheinander.
#'   \item Seit 1.6.5 rechnet auch eine feste Zahl \code{cores} hier, mit hoechstens \code{cores} Laeufen (\code{max_runs}).
#' }
#' @keywords internal
#' @noRd
.par_lapply_auto <- function(X, FUN, max_runs = NULL) {
  if (!is.vector(X) || is.object(X)) X <- as.list(X)              # wie lapply
  FUN <- match.fun(FUN)
  n <- length(X)
  .sl_state$par_last <- c(probed = n, runs = 1L, threads = NA_integer_)   # letzter Plan (intern, fuer Proben)
  if (n <= 1L || .Platform$OS.type != "unix" || .sl_nprocs() < 2L) return(.sl_in_unit(lapply(X, FUN)))
  res <- vector("list", n)
  one <- function(i, ...) FUN(X[[i]], ...)                        # Aufruf wie in lapply: FUN(X[[i]], ...)
  probe <- .sl_par_probe(0L)
  k <- 0L; t_first <- 0; t_rest <- 0
  .sl_in_unit(repeat {
    k <- k + 1L
    t0 <- as.numeric(Sys.time())
    res[k] <- list(one(k))
    dt <- as.numeric(Sys.time()) - t0
    if (k == 1L) t_first <- dt else t_rest <- t_rest + dt
    if (k >= n || (k >= 2L && t_first + t_rest >= probe)) break
  })
  if (k < n) {
    u <- if (k >= 2L) t_rest / (k - 1L) else t_first
    np <- .sl_nprocs()
    pl <- .sl_par_plan(n - k, u, as.numeric(utils::object.size(res[seq_len(k)])) / k, 0L, nprocs = np,
                       max_runs = if (is.null(max_runs)) np else min(np, max_runs))
    .sl_state$par_last <- c(probed = k, runs = pl[1L], threads = pl[2L])
    idx <- (k + 1L):n
    res[idx] <- if (pl[1L] >= 2L) .par_auto_fork(X, idx, FUN, pl[1L], pl[2L])
                else .sl_in_unit(lapply(idx, one))
  }
  names(res) <- names(X)
  res
}

# Eine Einheit im Kind mitschneiden: list(ok, value, ev); ev = Ereignisse in Reihenfolge, je list(art, wert) mit art
# "o" (Ausgabe als Bytes), "m" (Meldung), "w" (Warnung); bei Fehler ok = FALSE und value = Bedingung
.par_rec_unit <- function(X, i, FUN) {
  ev <- list(); pos <- 0L
  rc <- rawConnection(raw(0), open = "w")
  sink(rc)
  flush_out <- function() {
    b <- rawConnectionValue(rc)
    if (length(b) > pos) { ev[[length(ev) + 1L]] <<- list("o", b[(pos + 1L):length(b)]); pos <<- length(b) }
  }
  r <- tryCatch(withCallingHandlers(list(ok = TRUE, value = FUN(X[[i]])),
                                    message = function(m) { flush_out(); ev[[length(ev) + 1L]] <<- list("m", m)
                                                            invokeRestart("muffleMessage") },
                                    warning = function(w) { flush_out(); ev[[length(ev) + 1L]] <<- list("w", w)
                                                            invokeRestart("muffleWarning") }),
                error = function(e) list(ok = FALSE, value = e))
  flush_out()
  sink()
  close(rc)
  r$ev <- ev
  r
}

# Ereignisse einer Einheit im Elternprozess wiedergeben (Meldungen und Warnungen als dieselben Bedingungen; der
# Hinweis zu SIMLEV_THREADS hoechstens einmal je Sitzung wie nacheinander)
.par_replay <- function(ev) {
  hint <- NULL
  for (e in ev) {
    if (e[[1L]] == "o") cat(rawToChar(e[[2L]]))
    else if (e[[1L]] == "m") {
      if (is.null(hint)) hint <- paste0(chk_msg("hinweis.prozessoren", "SIMLEV_THREADS", .sl_nprocs()), "\n")
      if (identical(conditionMessage(e[[2L]]), hint)) {
        if (isTRUE(.sl_state$threads_hint)) next
        assign("threads_hint", TRUE, envir = .sl_state)
      }
      message(e[[2L]])
    } else warning(e[[2L]])
  }
  invisible(NULL)
}

# Rest idx in Paketen auf c Forks (mcparallel), Kern-Threads je Kind cap; Wiedergabe in Einheitenreihenfolge
.par_auto_fork <- function(X, idx, FUN, c, cap) {
  m <- length(idx)
  n_pk <- min(m, 2L * c)                                          # 2 Pakete je Lauf (Kern: packs)
  packs <- unname(split(idx, ((seq_len(m) - 1) * n_pk) %/% m))
  parent <- Sys.getpid()
  run_pack <- function(ii) {
    .Call(C_sl_child_guard, parent)                               # seit 1.6.4: endet mit dem Elternprozess
    .sl_state$in_unit <- TRUE                                     # nur im Kind
    .sl_state$thread_cap <- cap
    out <- vector("list", length(ii))
    for (j in seq_along(ii)) {
      out[[j]] <- .par_rec_unit(X, ii[[j]], FUN)
      if (!out[[j]]$ok) { length(out) <- j; break }
    }
    out
  }
  res <- vector("list", m)
  got <- vector("list", n_pk); have <- logical(n_pk)
  running <- list(); nxt <- 1L; done <- 0L
  # Aufraeumen und Einsammeln ohne die Warnung "k parallel job(s) did not deliver a result" von mccollect (seit 1.6.4):
  # ob ein Kind kein Ergebnis lieferte, prueft die Wiedergabe unten (Fehler)
  on.exit(for (r in running) {
    tools::pskill(r$job$pid); suppressWarnings(parallel::mccollect(r$job, wait = TRUE))
  }, add = TRUE)
  while (done < n_pk) {
    while (length(running) < c && nxt <= n_pk) {
      pk <- packs[[nxt]]
      job <- parallel::mcparallel(run_pack(pk), silent = FALSE)
      running[[as.character(job$pid)]] <- list(job = job, p = nxt)
      nxt <- nxt + 1L
    }
    r <- if (length(running))
      suppressWarnings(parallel::mccollect(lapply(running, `[[`, "job"), wait = FALSE, timeout = 0.02))
    for (pid in names(r)) {
      p <- running[[pid]]$p
      got[p] <- list(r[[pid]]); have[p] <- TRUE
      running[[pid]] <- NULL
    }
    while (done < n_pk && have[done + 1L]) {
      p <- done + 1L; out <- got[[p]]
      # Kind ohne Ergebnis: seit 1.6.4 Baustein ohne Nummer, in R und Python gleich (bis dahin
      # "par_lapply: Prozess endete ohne Ergebnis (Element k)" mit dem ersten Element des Pakets)
      if (!is.list(out) || inherits(out, "try-error")) chk_stop("ut2.prozess", "par_lapply")
      for (j in seq_along(out)) {
        .par_replay(out[[j]]$ev)
        if (!out[[j]]$ok) stop(out[[j]]$value)
        res[match(packs[[p]][j], idx)] <- list(out[[j]]$value)
      }
      got[p] <- list(NULL)
      done <- p
    }
  }
  res
}

# ─────────────────────────────────────────────────────────────────────────────
# Oeffentliche Funktionen
# ─────────────────────────────────────────────────────────────────────────────

#' Bootstrap-Pfade erzeugen
#'
#' Erzeugt \code{n} simulierte Preis-Pfade fuer alle Indizes der Konfiguration,
#' leitet daraus die Hebelprodukte ab und zieht Zusatzreihen mit. Eingabe ist
#' ein Datensatz mit historischen Renditen oder Kursen (Format siehe
#' [bootstrap_config()]); Ergebnis sind Pfadmatrizen im Speicher. Einen
#' einzelnen Pfad macht [bootstrap_data()] zum data.frame fuer [simulation()];
#' [withdrawal_paths()] wandelt alle Pfade in Periodenrenditen fuer
#' [withdrawal_simulation()] um. Fuer Strategievergleiche ueber viele Pfade
#' ohne Speicherung der Pfade dient [bootstrap_study()].
#'
#' @param data data.frame oder Matrix mit den in \code{config} genannten
#'   Spalten (Index-Spalten als Brutto-Renditen je Zeile oder, bei
#'   \code{input = "prices"}, als Kursniveaus; Zusatzreihen beliebig). Jede
#'   Zeile ist ein Simulationsschritt ("Tag"); eine Datumsspalte wird nicht
#'   ausgewertet.
#'   Seit 1.6.4 muessen die Spalten aus config Zahlen enthalten (Text, auch Zahlen als Text, ist ein Fehler).
#' @param config Objekt aus [bootstrap_config()].
#' @param method Verfahren (Standard \code{"stationary"}, seit 1.7.0 auch in \code{bootstrap()}, bis 1.6.6 dort
#'   \code{"raw"}; ebenso in \code{\link[=bootstrap_study]{bootstrap_study()}}). In Klammern die Eintraege von
#'   \code{params}, die das Verfahren verwendet:
#'   \describe{
#'   \item{"raw"}{IID-Zeilen-Bootstrap (Efron 1979); zerstoert Zeitabhaengigkeit (Nullmodell):
#'   ruhige und unruhige Phasen gehen verloren. Keine Parameter. Bis 1.6.6 der Standard von
#'   [bootstrap()].}
#'   \item{"block"}{Moving Block Bootstrap (Kuensch 1989) (\code{block_length})}
#'   \item{"circular"}{Circular Block Bootstrap (Politis & Romano 1992) (\code{block_length})}
#'   \item{"stationary"}{Stationaerer Bootstrap (Politis & Romano 1994), geometrisch verteilte Bloecke (\code{L})}
#'   \item{"wild"}{Wild Bootstrap mit gemeinsamem Gewicht je Zeile fuer alle Reihen (\code{wild_type}); erhaelt die Chronologie}
#'   \item{"regime"}{Volatilitaetsregime-Markov-Bootstrap: Regime aus Quantilen der rollierenden Volatilitaet des Referenzindex (\code{n_regimes}, \code{vol_window})}
#'   \item{"evt"}{GPD-Tails des Referenzindex plus empirischer Bulk (\code{tail_prob},
#'   \code{both_tails}). Rand nach McNeil und Frey (2000) in Stufen: GPD-ML ab 30, Momente ab 20,
#'   empirisch ab 5 Werten jenseits der Schwelle. Mit weniger als 5 Werten (z. B. 60 Monatsrenditen
#'   bei \code{tail_prob = 0.05}) oder lauter gleichen Werten bricht SimLev seit 1.7.0 mit einem Rat
#'   ab (groesseres \code{tail_prob} oder \code{method = "raw"}; bis 1.6.6 sehr breite Ersatzwerte
#'   bzw. eine Grenzloesung mit Warnung). Uebrige Indizes nach \code{cross} in [bootstrap_config()]
#'   (seit 1.7.0; Standard "joint": unveraendert aus dem historischen Randtag, "ratio": ueber das
#'   Verhaeltnis zum Referenzindex, bis 1.6.6 immer so); mit mehreren Indizes ist der Randtag seit
#'   1.7.0 der Tag, dessen Ueberschreitung der gezogenen am naechsten liegt (bis 1.6.6 ein
#'   zufaelliger Tag des Rands)}
#'   \item{"tails"}{Empirische Tail-Schichtung des Referenzindex (\code{tail_prob}): zieht mit
#'   Wahrscheinlichkeit \code{tail_prob} eine Zeile aus dem linken Rand, ebenso aus dem rechten
#'   Rand, sonst aus der Mitte, also mit denselben Anteilen wie die Daten. In der Verteilung ist das
#'   dasselbe wie "raw"; \code{tail_prob} aendert daran nichts (keine Uebergewichtung der Raender).}
#'   \item{"reset"}{Chronologie mit zufaellig gespiegelten Segmenten (\code{p_break}); erhaelt die
#'   Chronologie. Gespiegelt wird je Spalte um das Spaltenmittel mu: aus der Bruttorendite v wird 2
#'   mu - v (seit 1.7.0; bis 1.6.6 um 1, 2 - v, Pfade ohne Drift). Bekannte Einschraenkung: Die
#'   Pfade treffen die mittlere Rendite der Daten nicht ohne Verzerrung; die Abweichung der Drift
#'   haengt am Anfang der Daten (in Messungen je Datensatz bis etwa 8 Standardfehler der
#'   Pfadmittel). Eine Bruttorendite ab 2 (Tagesrendite ab +100 %) oder ein Spiegelbild <=
#'   0 ist seit 1.7.0 ein Fehler (bis 1.6.6 still verworfene Pfade).}
#'   \item{"garch", "gjr_garch"}{(GJR-)GARCH(1,1) mit Filtered Historical Simulation (keine Parameter; Kopplung ueber \code{cross} in \code{\link[=bootstrap_config]{bootstrap_config()}}). Geschaetzt per Maximum Likelihood unter Normalverteilung mit der C-Bibliothek von SimLev (GJR mit \eqn{\alpha + \gamma \ge 0}, also auch \eqn{\gamma < 0}; bis Version 1.0.0 \eqn{\gamma \ge 0}; BFGS von sieben Rasterpunkten), notfalls mit Momentschaetzern; seit 1.6.6 zusaetzlich je ein Lauf von den besten Startpunkten der uebrigen Startfamilien (sGARCH) bzw. von zwei ARCH-artigen Startpunkten (GJR), der nur zaehlt, wenn er die Likelihood um mehr als 1e-10 relativ verbessert: gewoehnliche Daten wie bisher, bei einem extremen Ausreisser das bessere innere Optimum statt der Randloesung ohne Dynamik; die Meldungen nennen den Weg "ml" bzw. "momente" (bis 0.10.0 "rugarch"/"optim").
#'   Seit 1.7.0: Landet die Schaetzung am Rand (omega = 0 oder keine Reaktion auf Schocks,
#'   max(alpha, alpha + gamma) <= 1e-6; auf Reihen ohne Schwankungscluster haeufig), rechnet SimLev
#'   mit konstanter Schwankung (omega = Stichprobenvarianz, alpha = beta = gamma = 0, mu =
#'   Stichprobenmittel; Weg "konstant" mit Hinweis); bis 1.6.6 lief die Randloesung weiter (Abbruch
#'   "omega muss > 0 sein" oder gekoppelte Reihen ohne Streuung). Bei "gjr_garch" rechnen
#'   Persistenz, Startvarianz omega / (1 - Persistenz) und Warnschwelle mit dem Anteil kappa =
#'   mean(z^2 1(z < 0)) der standardisierten Residuen statt 1/2 (Persistenz alpha + beta + kappa
#'   gamma; bis 1.6.6 alpha + gamma/2 + beta, bei schiefen Residuen begannen die Pfade zu ruhig). Ab
#'   einer Persistenz von 0.999 warnt SimLev: Schocks klingen dann kaum ab, und lange Pfade aus
#'   kurzen Historien werden deutlich unruhiger als die Historie (in einer Probe mit 500 Tagen
#'   Historie und 30 Jahren Pfadlaenge im Median rund 74 % mehr Volatilitaet, im 95-%-Quantil rund
#'   das Vierfache); die Schranke alpha + beta <= 1 - 2^-50 bleibt. Die Drift der Pfade ist der
#'   ML-Schaetzwert mu (\code{garch_drift = "model"}, Standard) oder das Stichprobenmittel
#'   (\code{garch_drift = "sample"}); beide liegen meist innerhalb der Schaetzunsicherheit, ueber
#'   lange Pfade aber deutlich auseinander (in einer Probe 4,2 % statt 8,3 % geometrische Rendite p.
#'   a.).}
#'   \item{"ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"}{Markov-Switching-GARCH-Familie: eigene ML-Schaetzung des MS-GARCH-Modells nach Haas, Mittnik und Paolella (2004), Normalverteilung, Varianzmodell "sGARCH" oder "gjrGARCH" je Regime (GJR mit \eqn{\alpha + \gamma \ge 0}, also auch \eqn{\gamma < 0}; BFGS mit analytischem Gradienten von 12 bzw. bei "gjrGARCH" 20 Startpunkten; seit 1.6.6 mit Untergrenze 0,5 der Bleibewahrscheinlichkeit: Hat die beste Loesung ein Regime mit P(bleiben) < 0,5 (ein Sprungzustand, der im Mittel keine zwei Perioden haelt), wird mit dieser Untergrenze neu geschaetzt (das Regime liegt dann meist auf 0,5); bei drei Regimen zusaetzlich zwei Starts aus der Loesung mit zwei Regimen (ein Regime geteilt), die nur bei einer um mehr als 1e-10 relativ besseren Likelihood zaehlen); "ms_ar_garch_m" zusaetzlich mit AR- und GARCH-in-Mean-Termen je Regime, "tvtp_ms_garch" mit zeitvariablen Uebergangswahrscheinlichkeiten (\code{ms_n_regimes}/\code{ms_garch_model}, \code{ms_ar_n_regimes}/\code{ms_ar_garch_model} bzw. \code{tvtp_n_regimes}/\code{tvtp_garch_model}).
#'   Vorgehen in zwei Stufen: zuerst die ML-Schaetzung des MS-GARCH (omega, alpha, beta, gamma je
#'   Regime und die Uebergangsmatrix P), dann je Regime auf dem Viterbi-Pfad das Mittel mu_s, bei
#'   "ms_ar_garch_m" und "tvtp_ms_garch" die AR- und GARCH-in-Mean-Terme phi_s in [-0.5, 0.5] und
#'   lambda_s in [-5, 5] (kleinste Quadrate) und bei "tvtp_ms_garch" die zeitvariablen Uebergaenge
#'   (Logit je Uebergang auf die vorhergesagte Varianz relativ zur Langfrist-Varianz des Regimes
#'   minus 1, delta in [-3, 3]). Simuliert wird seit 1.7.0 das geschaetzte Modell: alle K
#'   Varianzpfade laufen parallel, h_k,t = omega_k + (alpha_k + gamma_k 1(eps_t-1 < 0)) eps_t-1^2 +
#'   beta_k h_k,t-1 fuer jedes Regime k mit demselben Schock; im aktuellen Regime s = s_t ist eps_t
#'   = sqrt(h_s,t) z_t mit z_t aus den standardisierten Residuen des Regimes und die Rendite r_t =
#'   mu_s + phi_s r_t-1 + lambda_s sqrt(h_s,t) + eps_t (phi = lambda = 0 bei "ms_garch"). Die Pfade
#'   starten im stationaeren Zustand: Start-Regime aus der stationaeren Verteilung pi von P, h_k =
#'   E[h_k | s]. Diese Erwartungen und die Langfrist-Varianz je Regime E[h_s | s] folgen aus pi: mit
#'   q_jk = E[h_k 1(s = j)] und a_k = alpha_k + gamma_k / 2 gilt q_.k = (I - beta_k P')^-1 (omega_k
#'   pi + a_k P' d) mit d_j = q_jj, ein lineares Gleichungssystem in d; E[eps^2] = Summe d_j. Ohne
#'   stationaere Loesung gilt je Regime die Stichprobenvarianz. Bis 1.6.6 lief ein einziger
#'   Varianzpfad mit Glaettung 0,5/0,5 beim Regimewechsel und der Ein-Regime-Langfristvarianz omega
#'   / (1 - alpha - beta - gamma/2) (Pfade in Proben bis 271 % zu unruhig).}
#'   }
#'   Bei "wild" und "reset" muss \code{path_length} der Laenge der Historie
#'   entsprechen.
#' @param n Anzahl Pfade (Standard 1000); bei \code{ess = TRUE} das
#'   Gesamtbudget, das auf die Parameterkombinationen verteilt wird.
#'   Pfade, die nach \code{max_tries} Versuchen ungueltig bleiben, fehlen im
#'   Ergebnis.
#'   Seit 1.6.4 hoechstens 10^8.
#' @param params Benannte Liste von Verfahrensparametern; nicht angegebene
#'   Eintraege erhalten den Standardwert (Standard \code{list()} = alle
#'   Standardwerte). Je Verfahren werden nur die oben genannten Eintraege
#'   verwendet:
#'   \describe{
#'     \item{L}{Erwartete Blocklaenge in Zeilen fuer "stationary" (Zahl >= 1)
#'       oder \code{"auto"} (Standard seit 1.6.5, bis 1.6.4 fest 20; [bootstrap_block_length()], Spalte
#'       \code{stationary}); der gewaehlte Wert wird als Meldung ausgegeben.}
#'     \item{block_length}{Feste Blocklaenge in Zeilen fuer "block" und
#'       "circular" (ganze Zahl; bei "block" hoechstens Zeilen der
#'       Historie minus 1, bei "circular" hoechstens Zeilen der Historie) oder
#'       \code{"auto"} (Standard seit 1.6.5, bis 1.6.4 fest 20; [bootstrap_block_length()], Spalte \code{circular}).}
#'     \item{wild_type}{Gewichte beim Wild Bootstrap: 0 = Rademacher
#'       (Standard), 1 = Mammen, 2 = Standardnormal; andere Werte sind ein
#'       Fehler.}
#'     \item{n_regimes}{Anzahl Volatilitaetsregime fuer "regime" (Standard 2).}
#'     \item{vol_window}{Fensterlaenge der rollierenden Volatilitaet fuer "regime"
#'       (Standard 20) in der Einheit von \code{vol_unit}; seit 1.6.5 hoechstens so lang wie die
#'       Historie (bis 1.6.4 still gekuerzt). \code{n_regimes} ist seit 1.6.5 hoechstens
#'       ein Regime je 10 Renditen.}
#'     \item{vol_unit}{Seit 1.6.5, nur "regime": \code{"rows"} (Standard, Fenster in Zeilen wie bis 1.6.4)
#'       oder \code{"days"} (Fenster in Kalendertagen ueber die Spalte \code{date} von \code{data}; Luecken
#'       wie Wochenenden oder Feiertage zaehlen mit, das Fenster enthaelt die Renditen der letzten
#'       \code{vol_window} Kalendertage).}
#'     \item{tail_prob}{Tail-Wahrscheinlichkeit je Seite als Anteil fuer "evt"
#'       und "tails" (Standard 0.05 = 5 Prozent).}
#'     \item{both_tails}{Logisch, nur "evt": auch den rechten Tail mit einer
#'       GPD modellieren (Standard \code{TRUE}).}
#'     \item{p_break}{Wahrscheinlichkeit je Zeile als Anteil (0 bis 1), dass
#'       bei "reset" ein neues Segment beginnt (Standard 0.02).}
#'     \item{garch_drift}{Seit 1.7.0, nur "garch" und "gjr_garch": Drift der Pfade, \code{"model"} (Standard, der
#'       ML-Schaetzwert mu wie bis 1.6.6) oder \code{"sample"} (Stichprobenmittel der Renditen; ebenso fuer die
#'       gekoppelten Reihen).}
#'     \item{ms_n_regimes, ms_ar_n_regimes, tvtp_n_regimes}{Anzahl Regime fuer
#'       "ms_garch", "ms_ar_garch_m" bzw. "tvtp_ms_garch" (Standard je 2). Hat die
#'       Reihe weniger deutlich getrennte Regime als angefordert (z. B. drei Regime
#'       auf einer Reihe mit nur einem oder zwei Volatilitaetszustaenden), kann ein
#'       Regime entarten: Verweilwahrscheinlichkeit nahe 0 (Meldung "P(stay)"),
#'       kaum oder keine Tage im Regimepfad, mitunter Persistenz nahe 1 mit
#'       unplausibel hoher unbedingter Varianz; die Log-Likelihood liegt dann kaum
#'       ueber der mit einem Regime weniger. In diesem Fall die Anzahl Regime
#'       verkleinern.}
#'     \item{ms_garch_model, ms_ar_garch_model, tvtp_garch_model}{Varianzmodell
#'       je Regime: "sGARCH" (GARCH(1,1)) oder "gjrGARCH" (GJR-GARCH(1,1),
#'       Standard je "gjrGARCH"); andere Werte sind ein Fehler.}
#'   }
#'   Der Eintrag \code{garch_order} (Standard \code{c(1, 1)}) ist vorhanden,
#'   aendert aber nichts: die GARCH-Verfahren schaetzen immer GARCH(1,1).
#' @param ess Logisch (Standard \code{FALSE}): ESS-gewichtete Gittersuche
#'   ueber Hyperparameter (wie im Original). Das Budget \code{n} wird invers
#'   zur effektiven Stichprobengroesse (ESS) je Kombination verteilt; die
#'   Pfade erhalten Gewichte (Mittel 1), mit denen [bootstrap_probability()]
#'   und \code{summary()} rechnen. Fuer "raw", "garch" und "gjr_garch" gibt es
#'   kein Standardgitter (dann normaler Bootstrap). Die Gewichte gleichen die ESS aus, nicht den
#'   Anteil der Pfade: Kombinationen mit langen Bloecken (kleine ESS) erhalten mehr Pfade, beim
#'   Standardgitter von "stationary" mit L = 100 rund ein Drittel der Pfade und des Gewichts (in
#'   einer Probe 34,5 %). Die Pfade liegen nach Kombination geordnet; wer nur einen Teil auswertet,
#'   sollte gleichmaessig ueber alle Pfade waehlen (wie seit 1.7.0 [dependence_validate()]).
#'   Seit 1.6.5 ist die Summe der Pfade genau \code{n} (Rest nach groesstem Bruchteil verteilt;
#'   bis 1.6.4 durch Runden etwas mehr oder weniger); Kombinationen ohne Pfad entfallen mit
#'   einem Hinweis. Beim Verfahren "regime" rechnet die ESS mit den tatsaechlich verwendeten
#'   Regimen und dem Fenster der Kombination. Unbekannte Namen in \code{params} und
#'   \code{ess_grid} sind seit 1.6.5 ein Fehler (bis 1.6.4 still ignoriert).
#'   Seit 1.6.4 braucht ess = TRUE mit dem Standardgitter bei stationary, block und circular mindestens 4 Renditen
#'   (sonst Fehler).
#' @param ess_grid Benannte Liste von Wertevektoren je Hyperparameter (z. B.
#'   \code{list(L = c(20, 50, 100))}); \code{NULL} (Standard) = Standardgitter
#'   des Verfahrens (z. B. \code{L} bzw. \code{block_length} 5, 10, 20, 30,
#'   50, 75, 100 Zeilen, begrenzt auf die halbe Historienlaenge). Nur bei
#'   \code{ess = TRUE} verwendet.
#'   Seit 1.6.4 nur Zahlen (und Wahrheitswerte); Text wie ms_garch_model ist ein Fehler.
#' @param progress Logisch: Fortschritts- und Abschlussmeldung per
#'   \code{message()} ausgeben (Standard \code{TRUE}).
#' @param path_length Pfadlaenge in Zeilen (simulierte Schritte, ganze Zahl,
#'   mindestens 1); \code{NULL} (Standard) = Anzahl verwendbarer Zeilen der Historie. Damit lassen sich
#'   z. B. 50-jaehrige Pfade aus 30 Jahren Historie erzeugen. Jeder Pfad hat
#'   \code{path_length + 1} Zeilen (Startzeile plus Schritte).
#'   Seit 1.6.4 hoechstens 36600 (100 Jahre in Tagen).
#' @param seed Ganzzahliger Startwert (\eqn{|seed| < 2^{53}}); \code{NULL} (Standard) = genau
#'   einmal aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]; ganze Zahl von 0
#'   bis \eqn{2^{31} - 1}, im Ergebnis unter \code{seed} gespeichert, damit reproduzierbar).
#'   Jeder Pfad i erhaelt einen eigenen Strom (Sprung um \eqn{2^{128}} Schritte je Pfad), so
#'   dass Pfad i unabhaengig von \code{cores} (und bei [bootstrap_study()] von
#'   \code{chunk_size}) ist und [bootstrap()] und [bootstrap_study()] mit gleichem Seed (und
#'   gleichen Daten, Verfahren, \code{params}, \code{ess} und \code{path_length})
#'   dieselben Pfade erzeugen. Mit angegebenem Seed bleibt der Zufallszustand von SimLev
#'   unveraendert; mit \code{seed = NULL} liefern wiederholte Aufrufe verschiedene Pfade.
#'   \code{set.seed()} wirkt nicht.
#' @param cores Anzahl Prozesse (Fork auf Unix, PSOCK-Cluster auf Windows):
#'   \code{"auto"} (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl >= 1.
#'   Mit \code{"auto"} rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und waehlt
#'   dann die Zahl der Prozesse und der Kern-Threads je Prozess selbst (Planer, gleiche Regel in R,
#'   Python und Julia): hoechstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder hoeherer Prioritaet), so
#'   viele, wie der freie Speicher traegt, und
#'   nur, wenn die Startkosten der Prozesse kleiner sind als der Gewinn (kleine Rechnungen bleiben bei
#'   einem Prozess; unter Windows immer einer). Ausgaben, Meldungen, Warnungen und Fehler der Einheiten
#'   erscheinen dabei wie mit \code{cores = 1}, in Einheitenreihenfolge.
#'   Eine feste Zahl ist seit 1.6.5 der Hoechstwert der automatischen Wahl; hoechstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis
#'   begrenzt.
#'   Das Ergebnis haengt nicht von cores ab.
#'   Je paralleler Einheit rechnen die Kerne mit hoechstens Zahl der Prozessoren / Prozesse Threads (mindestens 1).
#'   Bei den MS-GARCH-Verfahren (\code{ms_garch}, \code{ms_ar_garch_m},
#'   \code{tvtp_ms_garch}) rechnet der Fit seine Startpunkte zudem auf so vielen Threads (mit
#'   \code{"auto"} auf den Kern-Threads: Zahl der Prozessoren bzw. SIMLEV_THREADS); das Ergebnis haengt davon nicht ab.
#' @param max_tries Versuche je Pfad (Standard 10), falls ein Pfad ungueltig
#'   ist (Indexrendite <= 0 oder nicht endlich). Ein Totalverlust eines
#'   Hebelprodukts macht den Pfad nicht ungueltig.
#'
#' @return Objekt der Klasse \code{bootstrap_result}, eine Liste mit
#'   \describe{
#'     \item{paths}{Liste von Matrizen, eine je gueltigem Pfad, mit
#'       \code{path_length + 1} Zeilen: Zeile 1 = Startwert 100 fuer Indizes
#'       und Hebelprodukte, danach je Simulationsschritt. Spalten: Indizes,
#'       Hebelprodukte, Zusatzreihen in dieser Reihenfolge. Keine Datumsspalte.
#'       Zusatzreihen mit \code{aux_type = "rate"} (Prozent p. a.) und ohne
#'       Angabe in \code{aux_type} enthalten die
#'       Originalwerte der gezogenen Zeilen, solche mit \code{"level"} das
#'       kumulierte Niveau (Startwert = erste verwendete Historienzeile bzw.
#'       Startzeile der Kurse, danach die historischen Zeilenverhaeltnisse der
#'       gezogenen Zeilen kumuliert; keine Spruenge an Blockgrenzen). Bei
#'       Zusatzreihen traegt jede Matrix zusaetzlich das Attribut
#'       \code{aux_level}: diese Niveau-Variante fuer alle Zusatzreihen (fuer
#'       \code{"level"}-Reihen identisch mit der Pfadspalte). Ihr Startwert
#'       (Zeile 1) ist die erste Historienzeile (bzw. Startzeile der Kurse) und
#'       damit fuer alle Pfade gleich; frueher war es der Wert der
#'       Historienzeile vor dem ersten gezogenen Schritt (je Pfad verschieden).
#'       Die Zeilenverhaeltnisse sind unveraendert die historischen
#'       Verhaeltnisse der gezogenen Zeilen, koennen aber durch die andere
#'       Startskalierung um 1 ulp von frueheren Laeufen abweichen (beabsichtigt;
#'       betrifft z. B. [withdrawal_paths()] mit \code{inflation_type = "level"}
#'       und \code{keep_aux}). Es dient als Inflation fuer Reihen ohne Angabe
#'       in \code{aux_type} ([withdrawal_paths()] mit \code{inflation_type =
#'       "level"}, \code{keep_aux} in [bootstrap_study()]); fuer Reihen mit
#'       \code{aux_type = "rate"} wird es dort nicht verwendet.}
#'     \item{weights}{Pfadgewichte (Mittel 1; ohne ESS alle 1).}
#'     \item{method, config, seed}{Verfahren, Konfiguration und verwendeter Seed.}
#'     \item{params}{Vollstaendige Parameterliste (bei ESS: der ersten Kombination).}
#'     \item{ess, ess_design}{Logisch, ob ESS verwendet wurde, und das ESS-Design
#'       (data.frame je Kombination mit Parametern, \code{ess_per_boot},
#'       \code{n_sims}, \code{weight} u. a.) bzw. \code{NULL}.}
#'     \item{param_values}{Bei ESS: Parameterliste je Pfad, sonst \code{NULL}.}
#'     \item{knockout_rate}{Anteil der ungueltigen Versuche an allen
#'       Versuchen in Prozent (\code{100 * stats$knockout_rate}).}
#'     \item{stats}{Liste mit \code{attempts} (Versuche gesamt),
#'       \code{success} (gueltige Pfade), \code{null} (Versuche ohne gueltigen
#'       Pfad) und \code{knockout_rate} (\code{null / attempts}, als Anteil).}
#'   }
#' @examples
#' # Brutto-Tagesrenditen zweier Indizes und ein Zins in Prozent p. a.
#' set.seed(2)
#' d <- data.frame(us = 1 + rnorm(1500, 3e-4, 0.01))
#' d$eu <- d$us * (1 + rnorm(1500, 0, 0.004))
#' d$rate <- 2
#' cfg <- bootstrap_config(c(us = "us", eu = "eu"), aux = c(rate = "rate"),
#'   letfs = list(list(base = "eu", leverage = 2, finance = "rate")))
#' b <- bootstrap(d, cfg, "stationary", n = 5, params = list(L = 50), seed = 1)
#' b
#' dim(b$paths[[1]])
#' head(b$paths[[1]], 3)
#'
#' # Kursniveaus, feste Blocklaenge, kuerzere Pfade; Pfad 1 in simulation()
#' set.seed(1); n <- 3 * 365
#' p <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' p$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' cfg2 <- bootstrap_config(c(akt = "aktien"), input = "prices",
#'   letfs = list(list(base = "akt", leverage = 2, finance = 3, expense = 0.6)))
#' b2 <- bootstrap(p, cfg2, "block", n = 3, params = list(block_length = 30),
#'   path_length = 500, seed = 7, progress = FALSE)
#' x <- bootstrap_data(b2, 1, start = "2030-01-01")
#' res <- simulation(x, create_strategy(akt_l2 = asset_config("etf", "bnh", partial_exemption = 30)))
#' res$cagr
#'
#' # CPI als Niveau, Zins als Rate: der Pfad enthaelt den kumulierten CPI
#' set.seed(3)
#' h <- data.frame(us = 100 * cumprod(1 + rnorm(1501, 3e-4, 0.01)),
#'                 cpi = 100 * 1.02^((0:1500) / 365), zins = 2)
#' cfg3 <- bootstrap_config(c(us = "us"), aux = c(cpi = "cpi", zins = "zins"), input = "prices",
#'   aux_type = c(cpi = "level", zins = "rate"))
#' b3 <- bootstrap(h, cfg3, "stationary", n = 2, params = list(L = 50), seed = 1, progress = FALSE)
#' range(diff(log(b3$paths[[1]][, "cpi"])) * 365)   # stets log(1.02): keine Spruenge
#' @references Haas, M., Mittnik, S. & Paolella, M.S. (2004), A New Approach
#'   to Markov-Switching GARCH Models, Journal of Financial Econometrics 2(4)
#'   (Verfahren "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"); Hamilton, J.D.
#'   (1989), Econometrica 57(2) (Filter).
#' @seealso [bootstrap_config()], [bootstrap_data()], [bootstrap_study()],
#'   [withdrawal_paths()]
#' @export
bootstrap <- function(data, config, method = "stationary", n = 1000, params = list(), ess = FALSE,
                      ess_grid = NULL, path_length = NULL, max_tries = 10L, seed = NULL,
                      cores = "auto", progress = TRUE) {
  t0 <- Sys.time()
  setup <- .boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores, max_tries, progress, "bootstrap")
  cores <- setup$cores   # begrenzt
  .boot_mem_check(setup, config, "bootstrap")   # seit 1.6.5
  if (is.null(seed)) seed <- .sl_next_seed() else .sl_check_seed(seed, "bootstrap")   # NULL -> einmal k aus G
  streams <- .sl_streams(seed, setup$n_paths)                 # U_i = J^i(S_0) je Pfad
  res <- .par_lapply(seq_len(setup$n_paths), function(i)
    .draw_path(setup, i, streams[[i]], config, method, max_tries), cores)
  ok <- !vapply(res, function(r) is.null(r$path), TRUE)
  tries <- vapply(res, `[[`, 0, "tries")
  # seit 1.6.7 im Kern (research_vec op 56 Art 1): Versuche, Erfolge, ungueltige, Anteil ungueltiger Versuche, Prozent
  ks <- .research_vec(56L, c(as.double(tries), as.double(ok)), c(1, length(ok)), 5L)
  if (!any(ok)) stop(chk_msg("m.bootstrap", ks[1L], res[[length(res)]]$err %||% "unbekannt"))
  w <- setup$weights[ok]; w <- .research_vec(56L, as.double(w), 0, length(w))   # Gewichte (op 56 Art 0)
  if (progress) message(sprintf("Bootstrap '%s': %d Pfade x %d Tage in %.1f s (Knockout-Rate %.2f %%).",
                                method, as.integer(ks[2L]), setup$n_out, as.numeric(difftime(Sys.time(), t0, units = "secs")),
                                ks[5L]))
  structure(list(
    paths = lapply(res[ok], `[[`, "path"), weights = w, method = method, config = config,
    params = setup$base_p[[1]], ess = !is.null(setup$design), ess_design = setup$design,
    param_values = if (!is.null(setup$design)) setup$combos[setup$combo_of_path[ok]] else NULL,
    seed = seed, knockout_rate = ks[5L],
    stats = list(attempts = ks[1L], success = as.integer(ks[2L]), null = ks[3L], knockout_rate = ks[4L]),
    calendar = setup$cal   # seit 1.6.7: Tage der Renditezeilen der Daten (Pfadtage ohne dates) oder NULL
  ), class = "bootstrap_result")
}

#' @rdname SimLevBootstrap-methods
#' @export
print.bootstrap_result <- function(x, ...) {
  cat(sprintf("SimLev Bootstrap '%s': %d Pfade, je %d Zeilen x %d Spalten (%s)%s\n",
              x$method, length(x$paths), nrow(x$paths[[1]]), ncol(x$paths[[1]]),
              paste(colnames(x$paths[[1]]), collapse = ", "),
              if (isTRUE(x$ess)) sprintf(", ESS-gewichtet (%d Kombinationen)", nrow(x$ess_design)) else ""))
  invisible(x)
}

#' Bootstrap-Ergebnis validieren und bereinigen
#'
#' Entfernt leere, unvollstaendige (\code{NA}) oder nicht endliche Pfade sowie
#' Pfade, deren Zeilenzahl von der haeufigsten Zeilenzahl abweicht, und
#' normiert die Gewichte neu auf Mittel 1 (wie im Original). Nuetzlich vor der
#' Weiterverarbeitung von [bootstrap()]-Ergebnissen, die z. B. von Hand
#' veraendert oder aus mehreren Laeufen zusammengesetzt wurden.
#' Die Funktion prueft nur Form und Gueltigkeit der Pfade, nicht ihre Verteilung (Mittel, Schwankung, Woelbung) gegen
#' die Daten; dafuer [dependence_validate()] oder ein eigener Vergleich.
#'
#' @param result Objekt der Klasse \code{bootstrap_result} aus [bootstrap()].
#' @param min_rows Mindestzeilenzahl je Pfad; \code{NULL} (Standard) = keine
#'   Mindestlaenge.
#' @param verbose Logisch: Anzahl entfernter und gueltiger Pfade ausgeben
#'   (Standard \code{TRUE}).
#' @return Das bereinigte \code{bootstrap_result} (\code{paths},
#'   \code{weights} und \code{param_values} gekuerzt). Bleibt kein Pfad
#'   uebrig, bricht die Funktion mit einem Fehler ab.
#' @examples
#' set.seed(1)
#' d <- data.frame(r = 1 + rnorm(500, 3e-4, 0.01))
#' b <- bootstrap(d, bootstrap_config(c(idx = "r")), "stationary", n = 3,
#'   params = list(L = 20), seed = 1, progress = FALSE)
#' b$paths[[2]][10, 1] <- NA      # einen Pfad beschaedigen
#' b <- bootstrap_validate(b)
#' length(b$paths)
#' @seealso [bootstrap()], [bootstrap_data()]
#' @export
bootstrap_validate <- function(result, min_rows = NULL, verbose = TRUE) {
  if (!inherits(result, "bootstrap_result")) chk_stop("klasse", "bootstrap_validate", "result", "bootstrap()")
  if (!length(result$paths)) chk_stop("rs.keine_pfade", "bootstrap_validate")
  if (!is.null(min_rows)) chk_int1(min_rows, "bootstrap_validate", "min_rows", lo = 0)   # seit 1.6.4
  chk_bool1(verbose, "bootstrap_validate", "verbose")
  P <- result$paths
  ok <- vapply(P, function(p) !is.null(p) && (is.matrix(p) || is.data.frame(p)) && nrow(p) > 0 &&
                 !anyNA(p) && all(is.finite(as.matrix(p))), TRUE)
  if (any(ok)) {
    # seit 1.6.5: Laenge nur fuer Matrizen/Tabellen (bis 1.6.4 Rohfehler bei einem Vektor als Pfad)
    len <- vapply(P, function(p) if (is.matrix(p) || is.data.frame(p)) nrow(p) else NA_integer_, 0L)
    mode_len <- .research_vec(56L, as.double(len[ok]), 2, 1L)   # seit 1.6.7 im Kern (op 56 Art 2): haeufigste Laenge
    ok <- ok & len == mode_len
    if (!is.null(min_rows)) ok <- ok & len >= min_rows
  }
  if (!any(ok)) stop(chk_msg("b1.m_bootstrap_validate"))
  if (verbose && any(!ok)) cat(sprintf("%d von %d Pfaden entfernt\n", sum(!ok), length(ok)))
  result$paths <- P[ok]
  if (!is.null(result$weights)) {   # seit 1.6.7 im Kern (op 56 Art 0)
    w <- result$weights[ok]; w[] <- .research_vec(56L, as.double(w), 0, length(w)); result$weights <- w
  }
  if (!is.null(result$param_values)) result$param_values <- result$param_values[ok]
  if (verbose) cat(sprintf("%d valide Pfade, je %d Zeilen\n", length(result$paths), nrow(result$paths[[1]])))
  result
}

#' Bootstrap-Pfad als data.frame fuer simulation()
#'
#' Wandelt einen Pfad aus [bootstrap()] in einen data.frame mit Datumsspalte
#' um, der direkt an [simulation()] uebergeben werden kann. Die Spaltennamen
#' sind die Pfadnamen aus [bootstrap_config()] (Indizes, Hebelprodukte,
#' Zusatzreihen); die Strategie muss Assets mit diesen Namen verwenden.
#'
#' @param result \code{bootstrap_result} aus [bootstrap()] oder eine einzelne
#'   Pfadmatrix (z. B. \code{result$paths[[i]]}).
#'   Seit 1.6.4 auch wie beschrieben ein einzelner Pfad: Zahlenmatrix (Spalten ohne Namen heissen V1, V2, ...) oder
#'   Tabelle aus Zahlenspalten.
#' @param i Pfadnummer (Standard 1); nur bei \code{bootstrap_result} verwendet.
#' @param dates Datumsvektor mit genau so vielen Elementen wie der Pfad Zeilen
#'   hat (\code{path_length + 1}), z. B. ein Handelstagskalender;
#'   \code{NULL} (Standard) = seit 1.7.0 eine Pfadzeile je Handelstag: ab
#'   \code{start} der erste Tag mit dem Wochentag des ersten Datentags, dann
#'   die Abstaende der Tage in \code{data$date} von [bootstrap()] der Reihe
#'   nach (bei laengeren Pfaden wieder von vorn); ohne Datumsspalte Montag
#'   bis Freitag; mit Hinweis (bis 1.6.6 Kalendertage). Die Tabelle traegt
#'   das Attribut \code{filled} (jede Zeile ein Handelstag).
#' @param start Startdatum fuer \code{dates = NULL} (Zeichenkette oder
#'   Date, Standard "2000-01-01").
#' @return data.frame mit Spalte \code{date} (Klasse Date) und allen
#'   Pfadspalten (Kursniveaus mit Startwert 100; Zusatzreihen mit
#'   \code{aux_type = "rate"} (Prozent p. a.) und ohne Angabe als
#'   Originalwerte der gezogenen Zeilen, mit \code{"level"} als kumuliertes
#'   Niveau, z. B. ein durchgehender CPI ohne Spruenge an Blockgrenzen; siehe
#'   [bootstrap_config()]). Bei einem \code{bootstrap_result}, dessen
#'   Konfiguration Reihen ausdruecklich als \code{aux_type = "rate"}
#'   kennzeichnet, traegt der data.frame das Attribut \code{aux_type} mit
#'   diesen Reihen (z. B. \code{c(infl = "rate")}); [withdrawal_cohorts()]
#'   behandelt sie als Inflationsrate in Prozent p. a. Ohne solche Angabe
#'   entfaellt das Attribut (Ergebnis wie bisher). Umformungen wie
#'   \code{transform()}, \code{merge()}, \code{cbind()} oder CSV-Export
#'   entfernen das Attribut; dann in [withdrawal_cohorts()]
#'   \code{inflation_type = "rate_pa"} angeben.
#' @examples
#' set.seed(1)
#' d <- data.frame(r = 1 + rnorm(800, 3e-4, 0.01))
#' cfg <- bootstrap_config(c(idx = "r"), letfs = list(list(base = "idx", leverage = 2)))
#' b <- bootstrap(d, cfg, "stationary", n = 2, params = list(L = 20),
#'   path_length = 400, seed = 1, progress = FALSE)
#' x <- bootstrap_data(b, i = 2, start = "2030-01-01")
#' head(x, 3)
#' res <- simulation(x, create_strategy(idx_l2 = asset_config("etf", "bnh")))
#' res$cagr
#' @seealso [bootstrap()], [simulation()], [bootstrap_study()]
#' @export
bootstrap_data <- function(result, i = 1L, dates = NULL, start = "2000-01-01") {
  # seit 1.6.4: Pfadnummer als ganze Zahl von 1 bis zur Pfadzahl (vorher z. B. i = 2.5 abgeschnitten), start als Datum
  is_res <- inherits(result, "bootstrap_result")
  if (is_res) chk_int1(i, "bootstrap_data", "i", lo = 1, hi = length(result$paths))
  # seit 1.6.4 wie dokumentiert auch ein einzelner Pfad: Zahlenmatrix oder Tabelle aus Zahlenspalten
  # (bis 1.6.3 "$ operator is invalid for atomic vectors" bei einer Matrix)
  else if (!((is.matrix(result) && is.numeric(result) && ncol(result) >= 1L) ||
             (is.data.frame(result) && ncol(result) >= 1L && all(vapply(result, is.numeric, NA)))))
    chk_stop("pfad", "bootstrap_data")
  chk_date1(start, "bootstrap_data", "start")
  P <- if (is_res) result$paths[[i]] else result
  # seit 1.6.5: eine Pfadspalte 'date' ist ein Fehler (bis 1.6.4 R/Julia zwei Spalten date, Python ueberschrieb)
  if ("date" %in% colnames(P)) chk_stop("b1.pfad_date", "bootstrap_data")
  chk_nofactor(dates, "bootstrap_data", "dates")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
  # seit 1.6.7 Tage der Pfadzeilen aus dem Kern (sl_kal_pfadtage: eine Pfadzeile = ein Handelstag im Kalender der Daten,
  # sonst Montag bis Freitag; bis 1.6.6 Kalendertage ab start)
  if (is.null(dates)) dates <- structure(.pfad_tage(nrow(P), .to_date(start, "start"), if (is_res) result$calendar,
                                                    "bootstrap_data"), class = "Date")
  if (length(dates) != nrow(P)) chk_stop("rs.dates_pfad", "bootstrap_data", length(dates), nrow(P))
  out <- .pfad_filled(data.frame(date = .to_date(dates, "dates"), as.data.frame(P), check.names = FALSE))
  # ausdruecklich als "rate" gekennzeichnete Reihen mitgeben (fuer withdrawal_cohorts); sonst kein Attribut
  set <- if (is_res) result$config$aux_type_set else NULL
  if (length(set)) set <- set[result$config$aux_type[set] %in% "rate"]
  if (length(set)) attr(out, "aux_type") <- result$config$aux_type[set]
  out
}

#' Standard-Kennzahlen fuer bootstrap_study()
#'
#' Fasst ein Ergebnis von [simulation()] zu einem benannten Kennzahlenvektor
#' zusammen. Standardwert des Arguments \code{metrics} von
#' [bootstrap_study()], [sensitivity_grid()], [sensitivity_rebalancing()] und
#' [sensitivity_leverage()]; eigene Kennzahlfunktionen muessen ebenfalls ein
#' \code{SimLevResult} entgegennehmen und einen benannten numerischen Vektor
#' liefern.
#'
#' @param res \code{SimLevResult} aus [simulation()].
#' @return Benannter numerischer Vektor mit
#'   \describe{
#'     \item{cagr, ttwror}{CAGR und annualisierte TTWROR als Anteil (0.05 = 5 Prozent).
#'       Mit Sparplan (Einzahlungen nach dem Starttag, \code{res$external_flows}) ist
#'       \code{cagr} die geldgewichtete Jahresrendite (XIRR, siehe [simulation()]),
#'       \code{ttwror} die zeitgewichtete.}
#'     \item{final_value}{Endwert des Depots (Waehrungseinheiten).}
#'     \item{max_drawdown, avg_drawdown}{Maximaler und mittlerer Drawdown
#'       (Mittel ueber Zeilen mit Drawdown > 0), als positiver Anteil.}
#'     \item{dd_q50, dd_q90}{Median und 90-Prozent-Quantil der Drawdowns ueber alle
#'       Zeilen, als Anteil.}
#'     \item{ulcer_index}{Ulcer Index (Drawdowns als Anteil).}
#'     \item{longest_drawdown}{Laengste Drawdown-Phase in Zeilen der Daten.}
#'     \item{sharpe, sortino, calmar, omega}{Kennzahlen aus
#'       \code{res$statistics}, wie in [simulation()] berechnet.}
#'     \item{mean, sd, skewness, kurtosis, lpm, hpm}{Momente und partielle
#'       Momente der Renditen je Zeile aus \code{res$statistics}.}
#'     \item{taxes}{Gezahlte Steuern gesamt (Waehrungseinheiten; 0 ohne
#'       Steuerbericht).}
#'     \item{trades}{Kaeufe plus Verkaeufe je Jahr, summiert ueber alle Assets.}
#'   }
#' @examples
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' res <- simulation(d, create_strategy(aktien = asset_config("etf", "bnh")))
#' round(bootstrap_study_metrics(res), 4)
#' @seealso [bootstrap_study()], [sensitivity_grid()], [simulation()]
#' @export
bootstrap_study_metrics <- function(res) {
  if (!inherits(res, "SimLevResult")) chk_stop("klasse", "bootstrap_study_metrics", "res", "simulation()")   # seit 1.6.4
  s <- res$statistics
  # seit 1.6.7 im Kern (research_vec op 56 Art 3): Quantile der Drawdowns, Kaeufe plus Verkaeufe
  dd <- as.double(res$drawdowns); b <- as.double(unlist(res$buys, use.names = FALSE))
  sl <- as.double(unlist(res$sells, use.names = FALSE))
  dq <- .research_vec(56L, c(dd, b, sl), c(3, length(dd), length(b), length(sl)), 4L)
  if (dq[4L] != 0) stats::quantile(res$drawdowns, c(0.5, 0.9), names = FALSE)   # NA/NaN: Fehler von quantile wie bisher
  c(cagr = res$cagr, ttwror = res$ttwror, final_value = utils::tail(res$worth, 1),
    max_drawdown = s$max_drawdown, avg_drawdown = s$average_drawdown, dd_q50 = dq[1], dd_q90 = dq[2],
    ulcer_index = s$ulcer_index, longest_drawdown = s$longest_drawdown,
    sharpe = s$sharpe, sortino = s$sortino, calmar = s$calmar, omega = s$omega,
    mean = s$mean, sd = s$sd, skewness = s$skewness, kurtosis = s$kurtosis, lpm = s$lpm, hpm = s$hpm,
    taxes = res$tax_report$total_taxes_paid %||% 0,
    trades = dq[3L])
}

#' Strategien auf Bootstrap-Pfaden auswerten
#'
#' Erzeugt Bootstrap-Pfade wie [bootstrap()], berechnet je Pfad die Signale,
#' simuliert alle Strategien mit [simulation()] auf DEMSELBEN Pfad (Common
#' Random Numbers, gepaarter Vergleich) und speichert nur Kennzahlen. Pfade
#' werden nach der Auswertung verworfen; der Speicherbedarf ist daher
#' unabhaengig von \code{n}. Entspricht der Pipeline aus '06 Bootstraps'
#' (Chunks, Parallelisierung), ohne die Pfade zwischenzuspeichern.
#'
#' Ablauf je Pfad: Pfadmatrix erzeugen, mit \code{dates} zu einem data.frame
#' wie in [bootstrap_data()] machen (Spalte \code{date} plus Pfadspalten aus
#' [bootstrap_config()]), je Strategie optional \code{signal} und \code{map}
#' anwenden, die ersten \code{burn_in} Zeilen verwerfen, [simulation()] mit
#' \code{sim_args} aufrufen und \code{metrics} auswerten. Weiterverarbeitung:
#' \code{summary()} und \code{plot()} (siehe [SimLevBootstrap-methods]),
#' [bootstrap_probability()]; mit \code{keep_returns} zusaetzlich
#' [withdrawal_paths()] bzw. [withdrawal_simulation()] (Entnahmephase auf den
#' simulierten Strategiepfaden).
#'
#' @inheritParams bootstrap
#' @param strategies Benannte, nicht leere Liste. Jedes Element ist entweder
#'   direkt eine Strategie ([create_strategy()]) oder eine Liste mit
#'   \describe{
#'     \item{strategy}{Strategie (Pflicht).}
#'     \item{signal}{Optional Funktion, die den Pfad-data.frame (alle Zeilen
#'       einschliesslich \code{burn_in}) erhaelt und entweder einen data.frame
#'       (ersetzt den Pfad-data.frame) oder eine benannte Liste von Spalten
#'       gleicher Laenge zurueckgibt, z. B. \code{list(buy = ..., sell = ...)};
#'       \code{NA} in logischen Spalten wird zu \code{FALSE}.}
#'     \item{args}{Liste von Argumenten fuer [simulation()], die
#'       \code{sim_args} fuer diese Strategie ueberschreiben.}
#'     \item{map}{Spalten-Aliase als benannter Zeichenvektor Alias ->
#'       Pfadspalte, z. B. \code{c(letf = "eu_l2")}.}
#'   }
#'   Die Asset-Namen der Strategien muessen Spaltennamen des Pfads (bzw.
#'   Aliase aus \code{map}) sein. Schlaegt Signal, Simulation oder
#'   Kennzahlberechnung fuer einen Pfad fehl, fehlt diese Zeile im Ergebnis;
#'   die Funktion warnt mit der Anzahl und der haeufigsten Fehlermeldung
#'   (alle in \code{errors}). Schlagen alle Kombinationen fehl, bricht sie
#'   mit dieser Meldung ab. Warnungen aus Signal, Simulation und Kennzahlen
#'   werden je Pfad gesammelt, dedupliziert und am Ende als eine Warnung
#'   ausgegeben (mit Anzahl der betroffenen Pfade; alle in \code{warnings});
#'   bei \code{cores > 1} ebenso.
#' @param sim_args Benannte Liste gemeinsamer Argumente fuer \code{\link[=simulation]{simulation()}}
#'   (Standard \code{list()}), z. B. \code{list(start_value = 1000,
#'     tax = tax_profile())}: Argumente von \code{\link[=simulation]{simulation()}} ausser \code{data} und \code{strategy},
#'   also auch Bausteine (z. B. \code{dca = dca_plan(100, 1)}, \code{tax = tax_profile()}) und
#'   Pfade zu Parametern der Bausteine (\code{"dca.value"}, siehe
#'   \code{\link{sensitivity_grid}}). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B.
#'   \code{dca_value}) ergeben einen Fehler, der den Baustein nennt.
#' @param dates,start Kalender der Pfade: \code{dates} ist ein
#'   Datumsvektor der Laenge \code{path_length + 1}; \code{NULL} (Standard) =
#'   seit 1.7.0 eine Pfadzeile je Handelstag im Kalender der Daten ab
#'   \code{start} (Standard "2000-01-01"; bis 1.6.6 Kalendertage), siehe
#'   [bootstrap_data()]. Mit \code{keep_returns}
#'   bricht die Studie ab, wenn die Pfadzeilen weiter auseinander liegen als
#'   die Periode.
#' @param burn_in Anzahl Anfangszeilen des Pfads, die nach der
#'   Signalberechnung verworfen werden (Signal-Vorlauf, z. B. 730 Tage fuer
#'   eine 430-Tage-SMA; Standard 0). Muss kleiner als \code{path_length} sein.
#' @param metrics Funktion \code{SimLevResult -> benannter numerischer Vektor}
#'   (Standard [bootstrap_study_metrics()]); die Namen werden zu Spalten von
#'   \code{results}.
#'   Seit 1.6.4 muessen die Namen der Kennzahlen eindeutig und nicht leer sein und duerfen nicht path, weight, combo,
#'   tries oder strategy heissen (sonst Fehler nach dem Rechnen).
#' @param benchmark Name einer Strategie aus \code{strategies} als Vergleich
#'   fuer die gepaarte Auswertung in \code{summary()}; \code{NULL} (Standard)
#'   = keine. Seit 1.7.0 gelten dort sd, lpm und taxes als "kleiner ist besser", Kennzahlen ohne feste
#'   Richtung (skewness, kurtosis, hpm, trades, eigene) als neutral (Anteil mit groesserem Wert; Spalte
#'   \code{direction}), dazu das Wilson-Intervall \code{p_lower}, \code{p_upper}.
#' @param chunk_size Pfade je Arbeitspaket (Standard 25); Einheit der
#'   Parallelisierung und der Zwischenspeicherung.
#' @param chunk_dir Optional (Standard \code{NULL}) Verzeichnis fuer
#'   Zwischenergebnisse je Chunk (Dateien \code{chunk_<Nr>_seed<Seed>_r.rds},
#'   bei \code{keep_returns} mit Frequenz-Suffix, bei \code{keep_paths} > 0 mit
#'   Suffix \code{_keep<k>}, jeweils vor \code{_r.rds}; Python schreibt
#'   \code{_py.pkl}, Julia \code{_jl.bin}). Liegt zu einem Chunk nur eine Datei
#'   einer anderen Sprache oder der Form bis 1.6.2 (\code{chunk_<Nr>_seed<Seed>.rds}),
#'   bricht die Studie mit einer Meldung ab. Vorhandene Dateien werden
#'   gelesen statt neu gerechnet; so wird ein abgebrochener Lauf mit
#'   gleichem Seed fortgesetzt. Die Dateinamen tragen Chunk-Nummer, Seed, \code{keep_returns} und
#'   \code{keep_paths}; seit 1.7.0 enthaelt jede Datei zusaetzlich die Kenndaten des Laufs
#'   (Verfahren, Parameter je Kombination, Zahl der Pfade, \code{chunk_size}, Pfadlaenge, Daten,
#'   Pfade des Chunks mit Kombination und Gewicht, Daten der Pfadzeilen, \code{burn_in},
#'   \code{keep_aux} und Strategien). Eine Datei eines Laufs mit anderen Einstellungen oder ohne
#'   Kenndaten (geschrieben bis 1.6.6) bricht mit einer Meldung ab (bis 1.6.6 still gelesen: z. B.
#'   mit \code{ess = TRUE} und groesserem \code{n} falsche Parameter je Pfad); dann ein eigenes
#'   Verzeichnis verwenden oder die Dateien loeschen.
#'   Seit 1.6.4 werden die Dateien atomar geschrieben (temporaerer Name, dann umbenannt); eine unvollstaendige oder
#'   beschaedigte Datei bricht bei jedem cores mit derselben Meldung ab.
#' @param keep_paths Pfadmatrizen zusaetzlich zurueckgeben (Diagnose):
#'   \code{TRUE} = alle Pfade, \code{FALSE} oder 0 (Standard) = keine, ganze
#'   Zahl k >= 1 = die ersten k Pfade (k groesser als die Pfadzahl: alle);
#'   \code{NA}, Text, Vektoren, negative oder nicht ganze Zahlen ergeben einen
#'   Fehler. Speicherbedarf: Alle behaltenen Pfadmatrizen bleiben im Ergebnis
#'   und gehen bei \code{cores > 1} auch durch die Prozessgrenze, ungefaehr
#'   Pfade x (Pfadlaenge + 1) x Reihen x 8 Byte (z. B. 10 000 Pfade x 7 300
#'   Tage x 3 Reihen x 8 Byte = 1,75 GB).
#' @param keep_returns \code{"none"} (Standard) oder \code{"year"},
#'   \code{"quarter"}, \code{"month"}: speichert je Strategie und Pfad die
#'   zeitgewichteten Brutto-Periodenrenditen (aus [result_index()], Perioden
#'   ab dem ersten Tag nach \code{burn_in}). Die Studie kann dann direkt an
#'   [withdrawal_simulation()] bzw. [withdrawal_paths()] uebergeben werden.
#' @param keep_aux Zeichenvektor mit Namen von Zusatzreihen aus \code{config},
#'   deren Brutto-Inflation je Periode ebenfalls gespeichert wird (Inflation
#'   fuer die Entnahmephase, Argument \code{inflation} von
#'   [withdrawal_paths()]); nur zusammen mit \code{keep_returns} wirksam. Die
#'   Behandlung folgt \code{aux_type} in [bootstrap_config()]:
#'   \code{"level"} (Preisindex) = Periodenverhaeltnisse des kumulierten
#'   Niveaus in der Pfadspalte; ausdruecklich \code{"rate"} = Inflationsrate
#'   in Prozent pro Jahr (2 = 2 % p. a.; nicht je Datenperiode, kein Anteil),
#'   je Pfadzeile ueber die Kalendertage aus \code{dates} aufgezinst,
#'   \eqn{\prod (1 + r/100)^{Tage/365.25}} ueber die Zeilen der Periode
#'   (wie \code{inflation_type = "rate_pa"} in [withdrawal_paths()], das
#'   dann nicht erneut angegeben werden muss). Ohne Angabe in
#'   \code{aux_type} gilt die Reihe wie bisher als Niveau (Niveau-Variante
#'   des Pfads, Attribut \code{aux_level}, siehe [bootstrap()]: Verhaeltnis
#'   der kumulierten Zeilenverhaeltnisse an den Periodenenden), so dass jede
#'   Periode die Inflation der gezogenen Zeilen eines Preisindex enthaelt;
#'   eine Ratenspalte ergibt so keine Inflation in Prozent p. a. Sind gespeicherte Faktoren nicht
#'   endlich oder <= 0 (z. B. eine nicht gekennzeichnete Zinsreihe mit
#'   Vorzeichenwechsel), warnt die Funktion, und [withdrawal_paths()] bricht
#'   mit dieser Reihe als Inflation ab. Standard \code{NULL}.
#' @param cores Anzahl Prozesse; parallelisiert wird ueber Chunks:
#'   \code{"auto"} (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl >= 1.
#'   Mit \code{"auto"} rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und waehlt
#'   dann die Zahl der Prozesse und der Kern-Threads je Prozess selbst (Planer, gleiche Regel in R,
#'   Python und Julia): hoechstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder hoeherer Prioritaet), so
#'   viele, wie der freie Speicher traegt, und
#'   nur, wenn die Startkosten der Prozesse kleiner sind als der Gewinn (kleine Rechnungen bleiben bei
#'   einem Prozess; unter Windows immer einer). Ausgaben, Meldungen, Warnungen und Fehler der Einheiten
#'   erscheinen dabei wie mit \code{cores = 1}, in Einheitenreihenfolge.
#'   Eine feste Zahl ist seit 1.6.5 der Hoechstwert der automatischen Wahl; hoechstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis
#'   begrenzt.
#'   Das Ergebnis haengt nicht von cores ab.
#'   Je paralleler Einheit rechnen die Kerne mit hoechstens Zahl der Prozessoren / Prozesse Threads (mindestens 1).
#'   Der MS-GARCH-Fit der Vorberechnung nutzt ebenso viele Threads (mit \code{"auto"} die Kern-Threads;
#'   Ergebnis unabhaengig davon).
#' @param progress Logisch: Fortschrittsmeldungen per \code{message()}
#'   (Standard \code{TRUE}; Meldung je Chunk nur bei \code{cores = 1} und \code{cores = "auto"}).
#'
#' @return Objekt der Klasse \code{SimLevBootstrapStudy}, eine Liste mit
#'   \describe{
#'     \item{results}{data.frame mit einer Zeile je Pfad und Strategie:
#'       \code{strategy}, \code{path} (Pfadnummer), \code{weight}
#'       (Pfadgewicht), \code{combo} (ESS-Kombination), \code{tries}
#'       (Versuche) und den Kennzahlen aus \code{metrics} (bei
#'       [bootstrap_study_metrics()] z. B. \code{cagr} und \code{max_drawdown} als Anteil).}
#'     \item{method, n_paths, strategies, benchmark, config, params, seed,
#'       burn_in, path_length, elapsed}{Metadaten (\code{elapsed} in Sekunden).}
#'     \item{ess_design, path_weights}{ESS-Design (oder \code{NULL}) und
#'       Gewichte aller Pfade.}
#'     \item{paths}{Liste der mit \code{keep_paths} behaltenen Pfadmatrizen.}
#'     \item{returns, aux_returns}{Bei \code{keep_returns}: je Strategie bzw.
#'       Zusatzreihe eine Matrix (Perioden x Pfade) von Brutto-Periodenrenditen
#'       bzw. Brutto-Inflation (z. B. 1.05 bzw. 1.02), sonst \code{NULL}.}
#'     \item{returns_frequency, returns_dates}{Frequenz und Periodenenden
#'       (Datum) der gespeicherten Renditen.}
#'     \item{errors}{data.frame der Fehler der Einzelsimulationen
#'       (\code{strategy}, \code{stage} = "Signal", "Simulation" oder
#'       "Kennzahlen", \code{message}, \code{n} = Anzahl Pfade,
#'       \code{first_path}), nach Haeufigkeit sortiert; \code{NULL}, wenn
#'       keine.}
#'     \item{warnings}{data.frame der deduplizierten Warnungen
#'       (\code{strategy}, \code{message}, \code{n} = Anzahl Pfade mit
#'       dieser Warnung, \code{first_path}); \code{NULL}, wenn keine.}
#'   }
#' @examples
#' # Kleine Studie: 4 Pfade, 2 Jahre (plus 100 Tage Vorlauf), 2 Strategien
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' d$zins <- 2                                   # Prozent p. a.
#' cfg <- bootstrap_config(c(akt = "aktien"), aux = c(zins = "zins"), input = "prices",
#'   letfs = list(list(base = "akt", leverage = 2, finance = "zins", expense = 0.6)))
#' sma <- function(df, k = 100) {
#'   s <- stats::filter(df$akt_l2, rep(1 / k, k), sides = 1)
#'   list(buy = df$akt_l2 >= s, sell = df$akt_l2 < s)
#' }
#' st <- bootstrap_study(d, cfg, "stationary", n = 4, params = list(L = 30),
#'   path_length = 2 * 365 + 100, burn_in = 100, cores = 1, seed = 1,
#'   progress = FALSE, benchmark = "bnh", keep_returns = "year",
#'   strategies = list(
#'     bnh = create_strategy(akt_l2 = asset_config("etf", "bnh", partial_exemption = 30)),
#'     sma = list(strategy = create_strategy(akt_l2 = asset_config("etf", "signal",
#'                  partial_exemption = 30, signal_buy = "buy", signal_sell = "sell")),
#'                signal = sma)))
#' st$results[, c("strategy", "path", "cagr", "max_drawdown")]
#' bootstrap_probability(st, cagr > 0, joint = cagr > 0 & max_drawdown <= 0.5)
#' wp <- withdrawal_paths(st, strategy = "sma", inflation = 2)
#' dim(wp$returns)                               # Jahre x Pfade
#' \dontrun{
#' # Typische Groessenordnung mit echten Daten (hist: Renditespalten us_ret,
#' # eu_ret und Zins eu_rate in Prozent p. a.)
#' cfg <- bootstrap_config(c(us = "us_ret", eu = "eu_ret"), regime_index = "us",
#'   letfs = list(list(base = "eu", leverage = 2, finance = "rate", expense = 0.5)),
#'   aux = c(rate = "eu_rate"))
#' sma_signal <- function(df, n = 310) {
#'   s <- stats::filter(df$eu, rep(1 / n, n), sides = 1)
#'   list(buy = df$eu >= s, sell = df$eu < s)
#' }
#' st <- bootstrap_study(hist, cfg, "stationary", n = 1000, params = list(L = 250),
#'   strategies = list(
#'     bnh = create_strategy(eu_l2 = asset_config("etf", "bnh", partial_exemption = 30)),
#'     sma = list(strategy = create_strategy(eu_l2 = asset_config("etf", "signal",
#'                  partial_exemption = 30, signal_buy = "buy", signal_sell = "sell")),
#'                signal = sma_signal)),
#'   sim_args = list(start_value = 1000, tax = tax_profile()),
#'   burn_in = 730, benchmark = "bnh", cores = 8, seed = 42)
#' summary(st)
#' bootstrap_probability(st, ttwror >= 0.10 & max_drawdown <= 0.6)
#' }
#' @references Haas, M., Mittnik, S. & Paolella, M.S. (2004), A New Approach
#'   to Markov-Switching GARCH Models, Journal of Financial Econometrics 2(4)
#'   (Verfahren "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"); Hamilton, J.D.
#'   (1989), Econometrica 57(2) (Filter).
#' @seealso [bootstrap()], [bootstrap_probability()], [simulation()],
#'   [withdrawal_paths()]
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Laeufe (Strategie und Pfad) ohne Sharpe Ratio (Pfad ohne Schwankung) nennt ein Sammelhinweis mit ihrer Zahl.
#' @export
bootstrap_study <- function(data, config, method = "stationary", n = 1000, strategies,
                            params = list(), ess = FALSE, ess_grid = NULL, path_length = NULL,
                            dates = NULL, start = "2000-01-01", burn_in = 0L,
                            sim_args = list(), metrics = bootstrap_study_metrics, benchmark = NULL,
                            chunk_dir = NULL, keep_paths = 0L,
                            keep_returns = c("none", "year", "quarter", "month"), keep_aux = NULL,
                            max_tries = 10L, chunk_size = 25L, seed = NULL, cores = "auto", progress = TRUE) {
  own_cache <- .sim_study(); on.exit(.sim_study_end(own_cache), add = TRUE)   # Pruef-Cache je Studie (seit 1.5.1)
  .e5_choice(keep_returns, c("none", "year", "quarter", "month"), "bootstrap_study", "keep_returns")   # seit 1.6.4 Pruefung vor match.arg (Meldung auswahl)
  keep_returns <- match.arg(keep_returns)
  fn <- "bootstrap_study"
  # seit 1.6.4: config vor keep_aux (vorher "$ operator is invalid"), keep_aux nur Text ohne Doppel
  if (!inherits(config, "bootstrap_config")) chk_stop("klasse", "bootstrap_study", "config", "bootstrap_config()")
  if (!is.null(keep_aux) && (!is.character(keep_aux) || !all(keep_aux %in% config$aux_names)))
    chk_stop("ut2.keep_aux", "bootstrap_study")
  if (anyDuplicated(keep_aux)) chk_stop("e2.doppelt", fn, "keep_aux")
  t0 <- Sys.time()
  if (missing(strategies) || !is.list(strategies) || inherits(strategies, "strategy") || !length(strategies) ||
      is.null(names(strategies)) || anyNA(names(strategies)) || any(names(strategies) == ""))
    chk_stop("ut2.strategies", "bootstrap_study")
  if (anyDuplicated(names(strategies))) chk_stop("e2.doppelt", fn, "strategies")   # vorher: R erste, Julia letzte
  specs <- lapply(strategies, function(s) {
    if (is.list(s) && !is.null(s$strategy) && !inherits(s, "strategy")) s else list(strategy = s)
  })
  for (sp in specs) .e2_check_strategy(sp$strategy)   # wie simulation(), vor dem Ziehen (seit 1.6.4)
  if (!is.null(benchmark) && (!is.character(benchmark) || length(benchmark) != 1L || !benchmark %in% names(specs)))
    chk_stop("ut2.benchmark_name", "bootstrap_study")
  if (!is.null(sim_args) && !is.list(sim_args)) chk_stop("liste", fn, "sim_args")
  if (!is.function(metrics)) chk_stop("e2.funktion", fn, "metrics")
  if (!is.null(chunk_dir)) {
    chk_name1(chunk_dir, fn, "chunk_dir")
    if (file.exists(chunk_dir) && !dir.exists(chunk_dir)) chk_stop("e2.verzeichnis", fn, "chunk_dir")
  }
  chk_int1(burn_in, fn, "burn_in", lo = 0)
  chk_int1(chunk_size, fn, "chunk_size")
  chk_date1(start, fn, "start")
  # Argumente fuer simulation() je Strategie einmal aufloesen (Bausteine, Pfade; alte flache Namen: Fehler)
  sim_args <- .sim_args_set(list(), sim_args, "bootstrap_study")
  for (nm in names(specs)) specs[[nm]]$sim <- .sim_args_set(sim_args, specs[[nm]]$args, "bootstrap_study")
  setup <- .boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores, max_tries, progress, fn)
  cores <- setup$cores   # begrenzt
  keep_paths <- .keep_count(keep_paths, setup$n_paths, "bootstrap_study")   # TRUE = alle Pfade
  chk_nofactor(dates, "bootstrap_study", "dates")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
  # seit 1.6.7 Tage der Pfadzeilen aus dem Kern (sl_kal_pfadtage: eine Pfadzeile = ein Handelstag im Kalender der Daten,
  # sonst Montag bis Freitag; bis 1.6.6 Kalendertage ab start)
  if (is.null(dates)) dates <- structure(.pfad_tage(setup$n_out + 1L, .to_date(start, "start"), setup$cal, fn),
                                         class = "Date")
  if (length(dates) != setup$n_out + 1L) chk_stop("rs.dates_studie", fn, setup$n_out + 1L)
  dates <- .to_date(dates, "dates")
  if (burn_in >= setup$n_out) chk_stop("rs.burn_in", fn)
  if (is.null(seed)) seed <- .sl_next_seed() else .sl_check_seed(seed, "bootstrap_study")   # NULL -> einmal k aus G
  streams <- .sl_streams(seed, setup$n_paths)                 # U_i = J^i(S_0) je Pfad
  chunks <- split(seq_len(setup$n_paths), ceiling(seq_len(setup$n_paths) / chunk_size))
  chunk_file <- function(ci) NULL
  cached <- vector("list", length(chunks))
  kenn <- function(ci) .chunk_kenndaten(setup, method, chunks[[ci]], specs, dates, burn_in, keep_returns, keep_paths,
                                        keep_aux, chunk_size)
  if (!is.null(chunk_dir)) {
    dir.create(chunk_dir, showWarnings = FALSE, recursive = TRUE)
    chunk_file <- function(ci) file.path(chunk_dir, paste0(.chunk_stem(ci, seed, keep_returns, keep_paths), "_r.rds"))
    .chunk_pruefen(chunk_dir, length(chunks), seed, keep_returns, keep_paths, "_r.rds")
    .chunk_tmp_weg(chunk_dir, "_r.rds", fn)   # seit 1.6.5
    # seit 1.6.4: vorhandene Zwischendateien vor dem Rechnen lesen; eine unvollstaendige oder
    # beschaedigte Datei bricht bei jedem cores mit derselben Meldung ab (bis 1.6.3 bei cores > 1 nur Warnung und
    # fehlende Pfade)
    # seit 1.6.7 mit Kenndaten des Laufs je Datei (list(kenndaten, ergebnis)); Dateien eines anderen Laufs oder ohne
    # Kenndaten (bis 1.6.6) brechen ab (bis 1.6.6 still gelesen)
    for (ci in seq_along(chunks)) {
      f <- chunk_file(ci)
      if (!file.exists(f)) next
      x <- tryCatch(readRDS(f), error = function(e) NULL)
      if (is.list(x) && is.null(names(x)) && length(x) == length(chunks[[ci]])) chk_stop("b2.chunk_alt", fn, ci)
      if (!is.list(x) || !identical(names(x), c("kenndaten", "ergebnis")) || !is.list(x$ergebnis) ||
          length(x$ergebnis) != length(chunks[[ci]])) chk_stop("chunk_kaputt", fn, ci)
      if (!identical(x$kenndaten, kenn(ci))) chk_stop("b2.chunk_kenndaten", fn, ci)
      cached[ci] <- list(x$ergebnis)
    }
  }
  sim_rows <- (burn_in + 1L):(setup$n_out + 1L)
  ret_ends <- if (keep_returns != "none") .anniv_ends(dates[sim_rows], keep_returns, fn) else NULL
  if (!is.null(ret_ends) && length(ret_ends) < 2) chk_stop("rs.burn_in_kurz", fn)
  per_ret <- function(v) { v <- v[ret_ends]; .Call(C_sl_ret_paar, v[-1], v[-length(v)], 1L, NULL) }   # Quotienten im Kern
  # keep_aux: Inflationsniveau je Pfadzeile. aux_type "rate" (ausdruecklich): Rate in Prozent p. a.
  # ueber die Kalendertage aufgezinst; "level": Pfadspalte (kumuliertes Niveau); ohne Angabe wie
  # bisher die Niveau-Variante (Attribut aux_level), da Originalwerte an Blockgrenzen springen
  rate_aux <- intersect(keep_aux, names(which((config$aux_type %||% character(0))[config$aux_type_set %||% character(0)] == "rate")))
  day_sim <- as.double(dates[sim_rows])
  aux_level_of <- function(P, a) {   # Rate seit 1.6.7 im Kern (research_vec op 56 Art 4)
    if (a %in% rate_aux)
      return(.research_vec(56L, c(as.double(P[sim_rows[-1], a]), day_sim), c(4, length(day_sim) - 1L), length(day_sim)))
    if (isTRUE(config$aux_type[[a]] == "level")) P[sim_rows, a] else attr(P, "aux_level")[sim_rows, a]
  }

  # seit 1.6.6: Hinweise je Pfad gesammelt und nach der Rechnung gleiche nur einmal mit Anzahl ausgegeben
  eval_path <- function(i) .hinweise_sammeln(eval_path0(i))
  eval_path0 <- function(i) {
    dp <- .draw_path(setup, i, streams[[i]], config, method, max_tries)
    if (is.null(dp$path)) return(NULL)
    df0 <- .path_frame(dates, dp$path)
    df_cut <- NULL   # Ausschnitt nach burn_in fuer Strategien ohne signal und map: seit 1.6.3 einmal je Pfad
    rows <- lapply(names(specs), function(nm) {
      sp <- specs[[nm]]; df <- df0; wr <- character()
      # Warnungen je Pfad sammeln (statt verschlucken), Fehler mit Stufe und Meldung zurueckgeben
      catch_w <- function(expr) withCallingHandlers(expr, warning = function(w) { wr <<- c(wr, conditionMessage(w)); invokeRestart("muffleWarning") })
      fail <- function(stage, msg) list(row = NULL, ret = NULL, err = c(stage = stage, message = msg), warn = unique(wr))
      if (!is.null(sp$signal)) {
        sg <- tryCatch(catch_w(sp$signal(df)), error = function(e) e)
        if (inherits(sg, "error")) return(fail("Signal", conditionMessage(sg)))
        if (is.null(sg)) return(fail("Signal", "Signal-Funktion lieferte NULL"))
        if (is.data.frame(sg)) df <- sg else for (k in names(sg)) {
          v <- sg[[k]]; if (is.logical(v)) v[is.na(v)] <- FALSE; df[[k]] <- v }
      }
      if (!is.null(sp$map)) for (a in names(sp$map)) df[[a]] <- df[[sp$map[[a]]]]
      if (burn_in > 0) {
        if (is.null(sp$signal) && is.null(sp$map)) {
          if (is.null(df_cut)) df_cut <<- df0[(burn_in + 1L):nrow(df0), , drop = FALSE]
          df <- df_cut
        } else df <- df[(burn_in + 1L):nrow(df), , drop = FALSE]
      }
      res <- tryCatch(suppressMessages(catch_w(.sim_call(.pfad_filled(df), sp$strategy, sp$sim))), error = function(e) e)
      if (inherits(res, "error")) return(fail("Simulation", conditionMessage(res)))
      m <- tryCatch(catch_w(metrics(res)), error = function(e) e)
      if (inherits(m, "error")) return(fail("Kennzahlen", conditionMessage(m)))
      if (is.null(m)) return(fail("Kennzahlen", "metrics() lieferte NULL"))
      list(row = c(path = i, weight = setup$weights[i], combo = setup$combo_of_path[i], tries = dp$tries, m),
           ret = if (!is.null(ret_ends)) per_ret(result_index(res)$value) else NULL, warn = unique(wr))
    })
    names(rows) <- names(specs)
    aux_ret <- if (!is.null(ret_ends) && length(keep_aux))
      lapply(stats::setNames(keep_aux, keep_aux), function(a) per_ret(aux_level_of(dp$path, a))) else NULL
    list(id = i, rows = rows, aux = aux_ret, path = if (i <= keep_paths) dp$path else NULL)
  }
  run_chunk <- function(ci) {
    if (!is.null(cached[[ci]])) return(cached[[ci]])
    f <- chunk_file(ci)
    out <- lapply(chunks[[ci]], eval_path)
    if (!is.null(f)) {   # seit 1.6.4 atomar: erst unter einem temporaeren Namen, dann umbenennen
      tmp <- paste0(f, ".tmp", Sys.getpid())
      ein <- list(kenndaten = kenn(ci), ergebnis = out)
      saveRDS(ein, tmp)
      if (!file.rename(tmp, f)) { unlink(tmp); saveRDS(ein, f) }
    }
    # seit 1.6.4 bei jedem cores (bis dahin nur bei cores = 1 und "auto")
    if (progress) message(sprintf("  Chunk %d/%d fertig (%.0f s)", ci, length(chunks),
                                  as.numeric(difftime(Sys.time(), t0, units = "secs"))))
    out
  }
  if (progress) message(sprintf("Bootstrap-Studie '%s': %d Pfade x %d Strategien, %d Chunks, %s Kern(e)",
                                method, setup$n_paths, length(specs), length(chunks), format(cores)))
  res <- .par_lapply(seq_along(chunks), run_chunk, cores)
  # seit 1.6.4 (/UT2) ohne die Behandlung von try-error-Chunks ("k Chunks mit Fehler"):
  # loest jeder Weg von .par_lapply den ersten Fehler aus (Unix wie cores = 1, Windows parLapplyLB selbst)
  res <- unlist(res, recursive = FALSE)
  .hinweise_ausgeben(lapply(res, `[[`, "hinweise"))
  # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und keine feste Spalte (bis 1.6.3 je
  # Sprache verschiedene falsche Tabellen); geprueft nach dem Rechnen, bei jedem cores gleich
  # seit 1.6.5: je Strategie dieselben Kennzahlen in jedem Pfad; andere Reihenfolge
  # wird nach Namen eingeordnet (wie Julia), andere Menge ist ein Fehler (bis 1.6.4 R/Python still nach Position)
  ref <- list()
  for (ri in seq_along(res)) for (nm in names(specs)) {
    rw <- res[[ri]]$rows[[nm]]$row
    if (is.null(rw)) next
    mn <- names(rw)[-(1:4)]
    if (anyNA(mn) || any(mn == "") || anyDuplicated(mn) ||
        any(mn %in% c("path", "weight", "combo", "tries", "strategy")))
      chk_stop("kennzahl_namen", fn)
    if (is.null(ref[[nm]])) { ref[[nm]] <- mn; next }
    if (identical(mn, ref[[nm]])) next
    fehlt <- setdiff(ref[[nm]], mn); extra <- setdiff(mn, ref[[nm]])
    if (length(fehlt) || length(extra))
      chk_stop("b1.kennzahl_pfad", fn, as.integer(res[[ri]]$id), nm,
               paste(c(if (length(fehlt)) paste0("fehlt ", paste(fehlt, collapse = ", ")),
                       if (length(extra)) paste0("zus\u00e4tzlich ", paste(extra, collapse = ", "))), collapse = "; "))
    res[[ri]]$rows[[nm]]$row <- rw[c(names(rw)[1:4], ref[[nm]])]
  }
  tab <- do.call(rbind, lapply(names(specs), function(nm) {
    m <- do.call(rbind, lapply(res, function(r) r$rows[[nm]]$row))
    if (is.null(m)) return(NULL)
    data.frame(strategy = nm, m, check.names = FALSE, stringsAsFactors = FALSE)
  }))
  # Fehler und Warnungen der Einzelsimulationen je Strategie zusammenfassen (Anzahl = Pfade)
  # seit 1.6.4 die Teile je Pfad und Strategie in vorab angelegten Listen, am Ende einmal unlist (bis 1.6.3 c()
  # je Eintrag, quadratisch in der Zahl der Eintraege); gleiche Vektoren in gleicher Reihenfolge
  cond_tab <- function(field) {
    m <- length(res) * length(specs)
    stl <- vector("list", m); sgl <- vector("list", m); msl <- vector("list", m); pal <- vector("list", m); j <- 0L
    for (r in res) for (nm in names(specs)) { v <- r$rows[[nm]][[field]]
      if (!length(v)) next
      j <- j + 1L
      if (field == "err") { sgl[j] <- list(v[["stage"]]); v <- v[["message"]] } else sgl[[j]] <- rep(NA_character_, length(v))
      stl[[j]] <- rep(nm, length(v)); msl[j] <- list(v); pal[[j]] <- rep(as.integer(r$id), length(v)) }
    st <- c(character(), unlist(stl)); sg <- c(character(), unlist(sgl)); ms <- c(character(), unlist(msl))
    pa <- c(integer(), unlist(pal))
    if (!length(st)) return(NULL)
    key <- paste(st, sg, ms, sep = "\r"); first <- !duplicated(key)
    out <- data.frame(strategy = st[first], stage = sg[first], message = ms[first], n = as.integer(table(key)[key[first]]),
                      first_path = pa[first], stringsAsFactors = FALSE)
    if (field == "warn") out$stage <- NULL
    out <- out[order(-out$n), , drop = FALSE]; rownames(out) <- NULL; out
  }
  errs <- cond_tab("err"); warns <- cond_tab("warn")
  first_err <- if (!is.null(errs)) sprintf("Strategie '%s', %s, %d-mal: %s", errs$strategy[1], errs$stage[1], errs$n[1], errs$message[1]) else NULL
  if (is.null(tab)) stop(if (is.null(first_err)) chk_msg("m.cond_tab_3")
                         else chk_msg("m.cond_tab_4", setup$n_paths * length(specs), nrow(errs), first_err))
  rownames(tab) <- NULL
  n_fail <- setup$n_paths * length(specs) - nrow(tab)
  if (n_fail > 0) warning(chk_msg("m.cond_tab", n_fail, if (is.null(first_err)) "" else sprintf("; h\u00e4ufigster Fehler (%s); alle Fehler in $errors", first_err)))
  if (!is.null(warns)) {
    k <- min(3L, nrow(warns))
    warning(chk_msg("m.cond_tab_2", nrow(warns), paste(sprintf("[Strategie '%s', %d von %d Pfaden] %s", warns$strategy[1:k], warns$n[1:k], setup$n_paths, warns$message[1:k]), collapse = "; "), if (nrow(warns) > k) sprintf("; ... und %d weitere", nrow(warns) - k) else ""), call. = FALSE)
  }
  # seit 1.6.7: Laeufe ohne Sharpe Ratio (Pfad ohne Schwankung) -> ein Sammelhinweis je Studie
  if ("sharpe" %in% names(tab) && (nna <- sum(is.na(tab$sharpe))) > 0)
    message(chk_msg("k.studie_pfade", "bootstrap_study", nna, nrow(tab)))
  returns <- aux_returns <- NULL
  if (!is.null(ret_ends)) {
    n_per <- length(ret_ends) - 1L
    ids <- vapply(res, function(r) if (is.null(r)) NA_integer_ else as.integer(r$id), 0L)
    fill_mat <- function(get) {
      M <- matrix(NA_real_, n_per, setup$n_paths)
      for (j in seq_along(res)) if (!is.na(ids[j])) { v <- get(res[[j]]); if (!is.null(v)) M[, ids[j]] <- v }
      M
    }
    returns <- lapply(stats::setNames(names(specs), names(specs)), function(nm) fill_mat(function(r) r$rows[[nm]]$ret))
    if (length(keep_aux)) aux_returns <- lapply(stats::setNames(keep_aux, keep_aux), function(a) fill_mat(function(r) r$aux[[a]]))
    for (a in keep_aux) { r <- aux_returns[[a]]; r <- r[!is.na(r)]       # Raten statt Niveaus ergeben unsinnige Faktoren
      if (any(!is.finite(r) | r <= 0))
        warning(chk_msg(if (a %in% rate_aux) "m.keep_aux_rate" else "m.keep_aux_niveau", a,
                        format(r[!is.finite(r) | r <= 0][1], digits = 4))) }
  }
  elapsed <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  if (progress) message(sprintf("Fertig: %d Ergebniszeilen in %.1f s.", nrow(tab), elapsed))
  structure(list(
    results = tab, method = method, n_paths = setup$n_paths, strategies = names(specs),
    benchmark = benchmark, config = config, params = setup$base_p[[1]], ess_design = setup$design,
    seed = seed, burn_in = burn_in, path_length = setup$n_out, elapsed = elapsed,
    paths = Filter(Negate(is.null), lapply(res, `[[`, "path")),
    returns = returns, aux_returns = aux_returns, returns_frequency = if (keep_returns != "none") keep_returns else NULL,
    returns_dates = if (!is.null(ret_ends)) dates[sim_rows][ret_ends] else NULL,
    path_weights = setup$weights, errors = errs, warnings = warns
  ), class = "SimLevBootstrapStudy")
}

#' Pfad als Tabelle fuer simulation(): wie data.frame(date = dates, as.data.frame(P), check.names = FALSE), seit 1.6.5
#' (Studienkern) ohne die Umwege von data.frame() direkt gebaut (gleiches Objekt, identical()), wenn der Pfad
#' keine Zeilennamen und eindeutige, nicht leere Spaltennamen ausser "date" hat; sonst ueber data.frame()
#' @keywords internal
#' @noRd
.path_frame <- function(dates, P) {
  cn <- colnames(P)
  if (!is.null(rownames(P)) || is.null(cn) || anyNA(cn) || any(cn == "") || anyDuplicated(cn) || any(cn == "date") ||
      !is.double(P) || length(dates) != nrow(P))
    return(data.frame(date = dates, as.data.frame(P), check.names = FALSE))
  structure(c(list(date = dates), lapply(seq_len(ncol(P)), function(j) P[, j])), names = c("date", cn),
            row.names = c(NA_integer_, -nrow(P)), class = "data.frame")
}

#' Chunk-Dateien von bootstrap_study(chunk_dir) (seit 1.6.3 je Sprache)
#'
#' Name: <Stamm><Kennung>, Stamm chunk_<Nr>_seed<Seed>[_<keep_returns>][_keep<k>], Kennung je Sprache: R "_r.rds"
#' (saveRDS), Python "_py.pkl" (pickle), Julia "_jl.bin" (eigenes Binaerformat); bis 1.6.2 in allen Sprachen
#' "<Stamm>.rds" mit drei Formaten. .chunk_pruefen bricht ab, wenn zu einem Chunk ohne eigene Datei eine Datei
#' einer anderen Sprache oder der alten Form vorliegt (gleiche Meldung in R, Python und Julia).
#' @keywords internal
#' @noRd
.chunk_stem <- function(ci, seed, keep_returns, keep_paths)
  sprintf("chunk_%05d_seed%.0f%s%s", ci, seed, if (keep_returns != "none") paste0("_", keep_returns) else "",
          if (keep_paths > 0) sprintf("_keep%.0f", keep_paths) else "")
.CHUNK_KENNUNG <- c(".rds", "_r.rds", "_py.pkl", "_jl.bin")
# seit 1.6.7: Kenndaten des Laufs fuer eine Zwischendatei (ein Text): Fassung des Formats, Verfahren, Zahl der Pfade,
# chunk_size, Pfadlaenge, Daten (Groesse, erste und letzte Renditezeile), Parameter je Kombination, Pfade des Chunks mit
# Kombination und Gewicht, Daten der Pfadzeilen, burn_in, keep_returns, keep_paths, keep_aux und Strategien. Zahlen mit
# 17 signifikanten Stellen; je Sprache ein eigenes Format (die Dateien sind je Sprache getrennt).
.chunk_kenndaten <- function(setup, method, ids, specs, dates, burn_in, keep_returns, keep_paths, keep_aux, chunk_size) {
  g <- function(v) paste(sprintf("%.17g", as.double(unlist(v, use.names = FALSE))), collapse = ",")
  ret <- setup$ex$ret
  par <- vapply(setup$base_p, function(p) paste(names(p), vapply(p, function(v)
    if (is.numeric(v) || is.logical(v)) g(v) else paste(as.character(unlist(v)), collapse = ","), ""), sep = "=", collapse = ";"), "")
  paste(c("simlev-chunk-1", method, setup$n_paths, g(chunk_size), setup$n_out, paste(dim(ret), collapse = "x"),
          g(ret[1L, ]), g(ret[nrow(ret), ]), paste(colnames(ret), collapse = ","), par,
          paste(ids, collapse = ","), paste(setup$combo_of_path[ids], collapse = ","), g(setup$weights[ids]),
          g(as.double(dates[c(1L, length(dates))])), burn_in, keep_returns, keep_paths,
          paste(keep_aux, collapse = ","), paste(names(specs), collapse = ",")), collapse = "|")
}
.chunk_meldung <- function(datei) chk_msg("m.chunk_fremd", datei)
.chunk_pruefen <- function(dir, n_chunks, seed, keep_returns, keep_paths, eigen) {
  for (ci in seq_len(n_chunks)) {
    st <- .chunk_stem(ci, seed, keep_returns, keep_paths)
    if (file.exists(file.path(dir, paste0(st, eigen)))) next
    for (k in setdiff(.CHUNK_KENNUNG, eigen))
      if (file.exists(file.path(dir, paste0(st, k)))) stop(.chunk_meldung(paste0(st, k)))
  }
  invisible(NULL)
}

# seit 1.6.5: verwaiste Zwischendateien <Chunk-Datei>.tmp<Prozessnummer> der eigenen Sprache (Abbruch
# waehrend des Schreibens) vor dem Rechnen entfernen, mit Hinweis; bis 1.6.4 blieben sie liegen (nie gelesen)
.chunk_tmp_weg <- function(dir, eigen, fn) {
  pat <- paste0("^chunk_.*", gsub(".", "\\.", eigen, fixed = TRUE), "\\.tmp[0-9]+$")
  f <- list.files(dir, pattern = pat)
  if (!length(f)) return(invisible(0L))
  ok <- file.remove(file.path(dir, f))
  if (any(ok)) message(chk_msg("b1.chunk_tmp", fn, sum(ok)))
  invisible(sum(ok))
}

#' Anzahl behaltener Pfade aus keep_paths
#'
#' Zweck: gemeinsame Pruefung von keep_paths in bootstrap_study() und withdrawal_simulation(): TRUE = alle
#' Pfade, FALSE oder 0 = keine, ganze Zahl k >= 1 = die ersten k Pfade; k > n still alle.
#' Eingabe: x (keep_paths), n (Anzahl Pfade; Inf, wenn noch unbekannt), who (Aufrufer fuer die Meldung).
#' Ausgabe: Anzahl in 0..n (Zahl). Fehler bei NA, Text, Vektor, negativen oder nicht ganzen Zahlen (seit 1.6.4 ohne
#' den Eingabewert in der Meldung).
#' @keywords internal
#' @noRd
.keep_count <- function(x, n, who) {
  if (is.logical(x) && length(x) == 1L && !is.na(x)) return(if (x) n else 0)
  if (!is.numeric(x) || length(x) != 1L || !is.finite(x) || x < 0 || x != round(x))
    chk_stop("ut2.keep_paths", who)   # seit 1.6.4 aus der Tabelle
  min(as.numeric(x), n)
}

#' Gewichtete Quantile (gewichteter Typ 7)
#'
#' Gewichtete Version von Typ 7 nach Hyndman & Fan (1996) in der Form von
#' Akinshin (2023): Jeder sortierte Wert \eqn{x_{(i)}} belegt auf (0, 1) das
#' Intervall \eqn{[S_{i-1}, S_i]} der normierten kumulierten Gewichte; das
#' Quantil ist \eqn{\sum_i x_{(i)} (F(S_i) - F(S_{i-1}))} mit \eqn{F} der
#' Verteilungsfunktion der Gleichverteilung auf
#' \eqn{[(h - 1) / n^*, h / n^*]}, \eqn{h = (n^* - 1) p + 1} und der
#' Kish-Stichprobengroesse \eqn{n^* = (\sum w)^2 / \sum w^2}. Bei gleichen
#' Gewichten ist \eqn{n^* = n}, das Fenster deckt genau die Werte
#' \eqn{\lfloor h \rfloor} und \eqn{\lfloor h \rfloor + 1} mit den
#' Anteilen von Typ 7 ab - das Verfahren ist dann Typ 7 und haengt stetig von
#' den Gewichten ab (kein Wechsel des Verfahrens bei fast gleichen
#' Gewichten). Exakt gleiche Gewichte rechnen ueber
#' [stats::quantile()] (Typ 7, bitgleich). Das Ergebnis ist ein gewichtetes
#' Mittel benachbarter Werte und liegt immer zwischen Minimum und Maximum.
#' Nicht endliche Werte bzw. Gewichte entfallen; Gewichte 0 tragen nicht bei.
#' @references Hyndman, R. J. & Fan, Y. (1996), Sample quantiles in
#'   statistical packages, The American Statistician 50(4); Akinshin, A.
#'   (2023), Weighted quantile estimators, arXiv:2304.07265.
#' @keywords internal
#' @noRd
.wquantile <- function(x, w, probs) {
  # seit 1.6.7 im Kern (research_vec op 32; bis 1.6.6 hier); Rohwarnung und Rohfehler von R aus den Merkern
  np <- length(probs)
  r <- .research_vec(32L, c(as.double(x), as.double(w), as.double(probs)), c(length(x), length(w), np), np + 2L)
  .wq_meldung(r[np + 1L], r[np + 2L])
  r[seq_len(np)]
}
.wq_meldung <- function(code, laenge = 0) {
  if (laenge != 0) warning(simpleWarning("longer object length is not a multiple of shorter object length",
                                         quote(is.finite(x) & is.finite(w))))
  if (code == 1) stop(simpleError("missing value where TRUE/FALSE needed",
                                  quote(if (!(sw > 0)) return(rep(NA_real_, length(probs))))))
  if (code == 2) stop(simpleError("missing values and NaN's not allowed if 'na.rm' is FALSE",
                                  quote(quantile.default(x, probs, names = FALSE, type = 7))))
}
# weighted.mean(x, w, na.rm) (stats); seit 1.6.7 im Kern (research_vec op 34)
.wmean <- function(x, w, na.rm = FALSE) {
  if (length(w) != length(x)) stop("'x' and 'w' must have the same length")
  .research_vec(34L, c(as.double(x), as.double(w)), c(length(x), isTRUE(na.rm)), 1L)
}

#' Wahrscheinlichkeiten aus einer Bootstrap-Studie
#'
#' Wertet beliebige logische Bedingungen je Strategie ueber alle Pfade einer
#' [bootstrap_study()] aus (mit den Pfadgewichten, also ESS-gewichtet), z. B.
#' die gemeinsame Wahrscheinlichkeit, eine Mindestrendite zu erreichen und
#' einen maximalen Drawdown nicht zu ueberschreiten (wie \code{calc_metrics} in
#' '06 Bootstraps').
#'
#' Die Bedingungen werden zeilenweise in \code{study$results} ausgewertet;
#' verwendbar sind dort alle Spalten, also die Kennzahlen aus \code{metrics}
#' (bei [bootstrap_study_metrics()] z. B. \code{cagr}, \code{ttwror},
#' \code{max_drawdown} als Anteil) sowie \code{path}, \code{weight},
#' \code{combo} und \code{tries}. Zeilen mit \code{NA}-Ergebnis zaehlen nicht.
#' Freie Variablen in den Bedingungen (z. B. eine Schwelle \code{thr}) werden
#' in der Umgebung des Aufrufs gesucht (auch lokale Variablen einer
#' aufrufenden Funktion), Spalten von \code{study$results} haben Vorrang.
#'
#' @param study Objekt der Klasse \code{SimLevBootstrapStudy} aus
#'   [bootstrap_study()].
#' @param ... Benannte oder unbenannte Bedingungen in Kennzahlnamen, z. B.
#'   \code{ttwror >= 0.13}, \code{joint = ttwror >= 0.13 & max_drawdown <= 0.95}.
#'   Unbenannte Bedingungen werden nach ihrem Ausdruck benannt.
#' @param thresholds Optional (Standard \code{NULL}) benannte Liste je
#'   Strategiename mit einer benannten Liste von Ausdruecken (\code{quote()}),
#'   z. B. \code{list(sma = list(ziel = quote(cagr >= 0.08)))}. Fuer eine hier
#'   genannte Strategie ersetzen diese Bedingungen die Bedingungen aus
#'   \code{...} (strategiespezifische Schwellen).
#' @return data.frame mit einer Zeile je Strategie und Bedingung:
#'   \code{strategy}, \code{condition} (Name), \code{probability}
#'   (gewichtete Wahrscheinlichkeit als Anteil), \code{se}
#'   (Monte-Carlo-Standardfehler \eqn{\sqrt{p(1-p)/n_{eff}}} mit effektiver
#'   Pfadzahl \eqn{n_{eff} = (\sum w)^2 / \sum w^2}) und \code{n} (Anzahl
#'   ausgewerteter Pfade), seit 1.7.0 dazu \code{lower} und \code{upper}: Wilson-Intervall 95 Prozent
#'   (Wilson 1927) mit der effektiven Pfadzahl, (p + z^2/(2 n) -+ z sqrt(p (1 - p)/n + z^2/(4 n^2))) /
#'   (1 + z^2/n) mit z = qnorm(0.975). Es bleibt auch bei p = 0 oder 1 sinnvoll (bei 1000 Pfaden ohne
#'   Treffer obere Grenze 0,38 Prozent), wo \code{se} 0 ist.
#' @examples
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' cfg <- bootstrap_config(c(akt = "aktien"), input = "prices",
#'   letfs = list(list(base = "akt", leverage = 2, finance = 2)))
#' st <- bootstrap_study(d, cfg, "stationary", n = 5, params = list(L = 30),
#'   path_length = 500, seed = 1, progress = FALSE,
#'   strategies = list(etf = create_strategy(akt = asset_config("etf", "bnh")),
#'                     letf = create_strategy(akt_l2 = asset_config("etf", "bnh"))))
#' bootstrap_probability(st, cagr > 0, joint = cagr > 0.05 & max_drawdown <= 0.3)
#' bootstrap_probability(st, cagr > 0,
#'   thresholds = list(letf = list(ziel = quote(cagr > 0.10))))
#' @seealso [bootstrap_study()], [bootstrap_study_metrics()]
#' @export
bootstrap_probability <- function(study, ..., thresholds = NULL) {
  if (!inherits(study, "SimLevBootstrapStudy")) chk_stop("klasse", "bootstrap_probability", "study", "bootstrap_study()")
  # seit 1.6.4: thresholds als benannte Liste (je Strategie eine benannte Liste von Ausdruecken)
  if (!is.null(thresholds) && (!is.list(thresholds) || is.null(names(thresholds)) || anyNA(names(thresholds)) ||
                               any(names(thresholds) == "") ||
                               !all(vapply(thresholds, function(t) is.list(t) && length(t) > 0L && !is.null(names(t)) &&
                                                           !anyNA(names(t)) && all(names(t) != ""), NA))))
    chk_stop("e2.benannt", "bootstrap_probability", "thresholds")
  env <- parent.frame()                                   # freie Variablen im Aufrufer suchen
  conds <- as.list(substitute(list(...)))[-1]
  if (!length(conds) && is.null(thresholds)) chk_stop("e2.bedingung", "bootstrap_probability")   # seit 1.6.4 (vorher NULL)
  # seit 1.6.5: Name wie eingegeben ohne Umbruch von deparse (bis 1.6.4 mit eingeschobenen Leerzeichen)
  dp <- function(e) paste(deparse(e, width.cutoff = 500L), collapse = " ")
  if (is.null(names(conds))) names(conds) <- vapply(conds, dp, "")
  names(conds)[names(conds) == ""] <- vapply(conds[names(conds) == ""], dp, "")
  tab <- study$results
  out <- do.call(rbind, lapply(unique(tab$strategy), function(s) {
    d <- tab[tab$strategy == s, , drop = FALSE]
    cl <- if (!is.null(thresholds[[s]])) thresholds[[s]] else conds
    do.call(rbind, lapply(names(cl), function(cn) {
      v <- as.logical(eval(cl[[cn]], d, env))
      # seit 1.6.7 im Kern (research_vec op 33): p, effektive Pfadzahl, Standardfehler mit R's Index-Regeln
      # seit 1.6.7 mit Wilson-Intervall 95 % (intervall 1): lower, upper
      r <- .research_vec(33L, c(as.double(v), as.double(d$weight)), c(0, length(v), nrow(d), 0, 1), 8L)
      if (r[6L] != 0) warning(simpleWarning("longer object length is not a multiple of shorter object length",
                                            quote(w[ok] * v[ok])))
      if (r[5L] != 0) warning(simpleWarning("NaNs produced", quote(sqrt(p * (1 - p)/neff))))
      data.frame(strategy = s, condition = cn, probability = r[1L], se = r[3L], n = as.integer(r[4L]),
                 lower = r[7L], upper = r[8L])
    }))
  }))
  rownames(out) <- NULL
  out
}

#' Methoden fuer Bootstrap-Objekte
#'
#' Ausgabe-, Zusammenfassungs- und Grafikmethoden fuer Objekte aus
#' [bootstrap_config()], [bootstrap()] und [bootstrap_study()].
#' \code{summary()} einer Studie liefert je Strategie und Kennzahl den
#' gewichteten Mittelwert und gewichtete Quantile; mit \code{benchmark} in
#' der Studie zusaetzlich einen gepaarten Vergleich auf denselben Pfaden.
#' Die gewichteten Quantile (auch in \code{summary()} und den Faechern von
#' \code{plot()} eines Ergebnisses von [withdrawal_simulation()]) sind die gewichtete Version von Typ 7
#' nach Hyndman & Fan (1996) in der Form von Akinshin (2023) mit der
#' Kish-Stichprobengroesse \eqn{(\sum w)^2 / \sum w^2}: bei gleichen Gewichten
#' (ohne ESS) genau [stats::quantile()] mit \code{type = 7}, sonst eine
#' stetig von den Gewichten abhaengende Interpolation benachbarter Werte.
#' \code{print()} einer Studie gibt eine Kurzinfo und die Zusammenfassung aus.
#' \code{plot()} zeichnet (ungewichtete) Dichten einer Kennzahl je Strategie
#' (Gauss-Kerndichte der C-Bibliothek von SimLev mit Bandbreite nach Silverman,
#' direkt summiert; die Kurven weichen minimal von \code{density()} ab).
#'
#' @param x Ein \code{bootstrap_config}-, \code{bootstrap_result}-,
#'   \code{SimLevBootstrapStudy}- oder \code{summary.SimLevBootstrapStudy}-Objekt.
#' @param object Ein \code{SimLevBootstrapStudy}-Objekt.
#' @param metrics Zeichenvektor der Kennzahlen (Spalten von
#'   \code{object$results}) fuer die Zusammenfassung; nicht vorhandene werden
#'   uebergangen. Standard: "cagr", "ttwror", "max_drawdown", "sharpe",
#'   "ulcer_index", "final_value".
#' @param probs Quantil-Wahrscheinlichkeiten als Anteil (Standard 0.05, 0.25,
#'   0.5, 0.75, 0.95); Spaltennamen q05, q25, ...
#' @param metric Name der Kennzahl (Spalte von \code{x$results}) fuer die
#'   Dichtegrafik (Standard "cagr").
#' @param ... Bei \code{plot()} an \code{plot()} weitergereicht, sonst ohne
#'   Wirkung.
#' @return \code{print()} und \code{plot()}: das Objekt (unsichtbar).
#'   \code{summary()}: Objekt der Klasse \code{summary.SimLevBootstrapStudy}
#'   mit \code{distribution} (data.frame: strategy, metric, mean und
#'   Quantilspalten), \code{paired} (data.frame: strategy, metric, seit 1.7.0 \code{direction}
#'   ("higher", "lower" oder "neutral"), \code{p_better} = gewichteter Anteil der Pfade, auf denen
#'   die Strategie besser als der Benchmark ist: groesserer Wert bei "higher" (cagr, ttwror,
#'   final_value, sharpe, sortino, calmar, omega, mean), kleinerer Wert bei "lower" (max_drawdown,
#'   avg_drawdown, dd_q50, dd_q90, longest_drawdown, ulcer_index und seit 1.7.0 sd, lpm und taxes;
#'   bis 1.6.6 galt dort der groessere Wert als besser); bei "neutral" (Kennzahlen ohne feste
#'   Richtung wie skewness, kurtosis, hpm, trades und eigene Kennzahlen) der Anteil mit groesserem
#'   Wert, im Druck mit Stern. Dazu \code{se}, \code{diff_q05}, \code{diff_median}, \code{diff_q95}
#'   der Differenz Strategie minus Benchmark und seit 1.7.0 \code{p_lower}, \code{p_upper}
#'   (Wilson-Intervall 95 % zu \code{p_better}, wie bei [bootstrap_probability()]); \code{NULL} ohne Benchmark),
#'   \code{n_paths}, \code{method}, \code{benchmark} und \code{path_length}.
#'   Kennzahlen behalten die Einheit aus \code{metrics} (bei
#'   [bootstrap_study_metrics()] z. B. CAGR als Anteil; die Ausgabe zeigt Prozent).
#'   Mit Sparplan ist \code{cagr} geldgewichtet (XIRR); die Ausgabe
#'   kennzeichnet das in der Ueberschrift der Kennzahl.
#' @name SimLevBootstrap-methods
#' @keywords internal
NULL

#' @rdname SimLevBootstrap-methods
#' @export
summary.SimLevBootstrapStudy <- function(object, metrics = c("cagr", "ttwror", "max_drawdown", "sharpe", "ulcer_index", "final_value"),
                                         probs = c(0.05, 0.25, 0.5, 0.75, 0.95), ...) {
  probs <- .check_probs(probs, "summary")   # seit 1.6.5: Pruefung vorab, doppelte Werte einmal
  tab <- object$results
  metrics <- intersect(metrics, names(tab))
  dist <- do.call(rbind, lapply(object$strategies, function(s) {
    d <- tab[tab$strategy == s, , drop = FALSE]
    do.call(rbind, lapply(metrics, function(m) {
      q <- .wquantile(d[[m]], d$weight, probs)
      data.frame(strategy = s, metric = m, mean = .wmean(d[[m]], d$weight, na.rm = TRUE),
                 t(setNames(q, .q_names(probs))), check.names = FALSE)
    }))
  }))
  paired <- NULL
  if (!is.null(object$benchmark)) {
    b <- tab[tab$strategy == object$benchmark, , drop = FALSE]
    richt <- .Call(C_sl_bst_richtung, as.character(metrics), 1L)   # seit 1.6.7: Richtung je Kennzahl aus dem Kern (Regel 1)
    paired <- do.call(rbind, lapply(setdiff(object$strategies, object$benchmark), function(s) {
      d <- tab[tab$strategy == s, , drop = FALSE]
      mm <- merge(d, b, by = "path", suffixes = c("", ".bench"))
      do.call(rbind, lapply(seq_along(metrics), function(k) {
        m <- metrics[k]
        # seit 1.6.7 im Kern (research_vec op 33, art 1): Differenz, Anteil besser, Standardfehler, Quantile der Differenz
        # seit 1.6.7 mit Wilson-Intervall (intervall 1) und Richtung 2 (neutral: Anteil der Pfade mit groesserem Wert)
        r <- .research_vec(33L, c(as.double(mm[[m]]), as.double(mm[[paste0(m, ".bench")]]), as.double(mm$weight)),
                           c(1, nrow(mm), nrow(mm), richt[k], 1), 12L)
        .wq_meldung(r[10L])
        if (r[5L] != 0) warning(simpleWarning("NaNs produced", quote(sqrt(p * (1 - p)/(sum(w[ok])^2/sum(w[ok]^2))))))
        data.frame(strategy = s, metric = m, direction = c("higher", "lower", "neutral")[richt[k] + 1L],
                   p_better = r[1L], se = r[3L], diff_q05 = r[7L], diff_median = r[8L], diff_q95 = r[9L],
                   p_lower = r[11L], p_upper = r[12L])
      }))
    }))
  }
  out <- list(distribution = dist, paired = paired, n_paths = object$n_paths, method = object$method,
              benchmark = object$benchmark, path_length = object$path_length, burn_in = object$burn_in %||% 0)
  class(out) <- "summary.SimLevBootstrapStudy"
  out
}

# Spaltennamen der Quantile (seit 1.6.5): ganze Prozente wie bisher "q05", sonst mit so
# vielen Nachkommastellen wie noetig ("q02.5", "q97.5", "q00.5"); bis 1.6.4 gerundet (2.5 % -> "q02", doppelte Namen)
.q_names <- function(probs) vapply(100 * probs, function(p) {
  if (abs(p - round(p)) < 1e-8) return(sprintf("q%02d", as.integer(round(p))))
  d <- 1L
  while (d < 8L && abs(p - round(p, d)) >= 1e-8) d <- d + 1L
  sprintf(paste0("q%0", d + 3L, ".", d, "f"), p)
}, "")
# probs der Zusammenfassungen: Zahlen von 0 bis 1 ohne NA (seit 1.6.5 vorab; bis 1.6.4 Rohfehler), doppelte einmal
.check_probs <- function(probs, fn) {
  if (!is.numeric(probs) || is.factor(probs) || !length(probs) || anyNA(probs) || any(probs < 0 | probs > 1))
    chk_stop("b1.probs", fn)
  unique(as.numeric(probs))
}

#' @rdname SimLevBootstrap-methods
#' @export
print.summary.SimLevBootstrapStudy <- function(x, ...) {
  fmt <- function(v, m) {
    pct <- m %in% c("cagr", "ttwror", "max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "p_better")
    # seit 1.6.7 Momente der Renditen je Zeile (mean, sd, lpm, hpm) mit 4 gueltigen Stellen (bis 1.6.6 drei
    # Nachkommastellen: 0.001, 0.000, -0.000)
    if (pct) sprintf("%8.2f%%", 100 * v) else if (m %in% c("final_value", "taxes")) sprintf("%10.0f", v)
    else if (m %in% c("mean", "sd", "lpm", "hpm")) sprintf("%9.4g", v) else sprintf("%9.3f", v)
  }
  cat("\n\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  cat("                 SimLev Bootstrap-Studie                       \n")
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  # seit 1.6.7 Zeilen mit Vorlauf (bis 1.6.6 "Tage")
  vl <- if (!is.null(x$burn_in) && x$burn_in > 0) sprintf(" (davon %d Vorlauf)", as.integer(x$burn_in)) else ""
  cat(sprintf("  Verfahren: %s | Pfade: %d | Pfadl\u00e4nge: %d Zeilen%s\n", x$method, x$n_paths, as.integer(x$path_length), vl))
  d <- x$distribution
  qc <- grep("^q[0-9]", names(d), value = TRUE)
  for (m in unique(d$metric)) {
    dm <- d[d$metric == m, , drop = FALSE]
    lab <- if (m == "cagr") "cagr (mit Sparplan geldgewichtet, XIRR)" else m
    cat(sprintf("\n  %s\n  %-14s %10s %s\n", lab, "Strategie", "Mittel", paste(sprintf("%10s", qc), collapse = "")))
    for (i in seq_len(nrow(dm)))
      cat(sprintf("  %-14s %10s %s\n", dm$strategy[i], fmt(dm$mean[i], m),
                  paste(vapply(qc, function(q) sprintf("%10s", fmt(dm[[q]][i], m)), ""), collapse = "")))
  }
  if (!is.null(x$paired)) {
    cat(sprintf("\n  Gepaarter Vergleich gegen '%s' (gleiche Pfade)\n", x$benchmark))
    p <- x$paired
    neutral <- !is.null(p$direction) && any(p$direction == "neutral")
    isn <- if (is.null(p$direction)) rep(FALSE, nrow(p)) else p$direction %in% "neutral"
    lab <- ifelse(isn, paste0(p$metric, "*"), p$metric)
    wk <- max(14L, nchar(lab))   # seit 1.6.7: Spalte Kennzahl so breit wie der laengste Name
    cat(sprintf("  %-14s %-*s %10s %8s %17s %11s %11s %11s\n", "Strategie", wk, "Kennzahl", "P(besser)", "SE", "95%-Intervall",
                "Diff q05", "Diff Median", "Diff q95"))
    for (i in seq_len(nrow(p)))
      cat(sprintf("  %-14s %-*s %9.1f%% %7.1f%%  [%5.1f%%, %5.1f%%] %11s %11s %11s\n", p$strategy[i], wk, lab[i],
                  100 * p$p_better[i], 100 * p$se[i], 100 * p$p_lower[i], 100 * p$p_upper[i],
                  fmt(p$diff_q05[i], p$metric[i]), fmt(p$diff_median[i], p$metric[i]), fmt(p$diff_q95[i], p$metric[i])))
    if (neutral) cat("  * ohne feste Richtung: Anteil der Pfade mit gr\u00f6\u00dferem Wert als der Benchmark\n")
  }
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  invisible(x)
}

#' @rdname SimLevBootstrap-methods
#' @export
print.SimLevBootstrapStudy <- function(x, ...) {
  cat(sprintf("SimLev Bootstrap-Studie '%s': %d Pfade, Strategien: %s, %d Ergebniszeilen, %.1f s\n",
              x$method, x$n_paths, paste(x$strategies, collapse = ", "), nrow(x$results), x$elapsed))
  print(summary(x))
  invisible(x)
}

#' @rdname SimLevBootstrap-methods
#' @export
plot.SimLevBootstrapStudy <- function(x, metric = "cagr", ...) {
  tab <- x$results
  # seit 1.6.5: metric aus den Zahlenspalten von results; Strategien mit weniger als 2 endlichen Werten
  # fehlen mit Hinweis (Legende "(nicht definiert)"), sind es alle: Fehler (bis 1.6.4 innere Meldung von bw.nrd0)
  num <- setdiff(names(tab)[vapply(tab, is.numeric, NA)], c("path", "weight", "combo", "tries"))
  chk_choice(metric, "plot", "metric", num)
  dl <- lapply(x$strategies, function(s) tab[[metric]][tab$strategy == s])
  ok <- vapply(dl, function(v) sum(is.finite(v)) >= 2L, NA)
  if (!any(ok)) chk_stop("b1.plot_keine", "plot", metric)
  if (!all(ok)) message(chk_msg("b1.plot_undef", "plot", metric, paste(x$strategies[!ok], collapse = ", ")))
  rng <- range(unlist(dl[ok]), finite = TRUE)
  cols <- grDevices::hcl.colors(length(dl), "Dark 3")
  dens <- lapply(dl[ok], function(v) .sl_kde(v[is.finite(v)]))   # Gauss-Kerndichte (slc; nur Grafik)
  plot(NULL, xlim = rng, ylim = c(0, max(vapply(dens, function(d) max(d$y), 0))),
       xlab = metric, ylab = "Dichte", main = sprintf("Verteilung %s (%s, %d Pfade)", metric, x$method, x$n_paths), ...)
  for (i in seq_along(dens)) graphics::lines(dens[[i]], col = cols[ok][i], lwd = 1.5)
  graphics::legend("topright", legend = ifelse(ok, x$strategies, paste(x$strategies, "(nicht definiert)")), col = cols,
                   lwd = 1.5, lty = ifelse(ok, 1, 0), bty = "n")
  invisible(x)
}
