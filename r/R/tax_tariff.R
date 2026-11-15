# =============================================================================
#  tax_tariff.R  —  Einkommensteuertarif und Solidaritaetszuschlag als Datei
# =============================================================================
#  tax_tariff()     liest und prueft eine Tarifdatei (Standard: neueste mitgelieferte
#                        inst/extdata/steuertarif_<VZ>.csv, ab VZ 2026; year = VZ 2000 bis 2026, seit 1.6.6)
#  print()               Formeln wie § 32a EStG, Grundfreibetrag, Spitzensteuersatz, Soli, Beispielwerte (seit 1.6.6)
#  tax_tariff_compare()  Vergleich zweier Tarife (seit 1.6.6)
#  .tariff_income_tax()  tarifliche Einkommensteuer (§ 32a Abs. 1 EStG, Rundung)
#  .tariff_soli()        Solidaritaetszuschlag auf die ESt (§§ 3, 4 SolZG)
#  Verwendet von simulation(tax = tax_profile(income = income_tariff(taxable_income, tariff))).
# =============================================================================

#' Einkommensteuertarif aus einer Datei lesen
#'
#' Liest den Einkommensteuertarif (§ 32a Abs. 1 EStG) und den Solidaritaetszuschlag
#' (§§ 3, 4 SolZG) aus einer CSV-Datei, prueft sie und liefert ein Objekt fuer
#' \code{simulation(tax = tax_profile(income = income_tariff(taxable_income, tariff)))}. Mitgeliefert wird die
#' Rechtslage ab VZ 2026 (Einzelveranlagung, Grundtarif; kein Splitting). Fuer eine
#' kuenftige Rechtslage genuegt es, die Datei auszutauschen bzw. eine eigene Datei
#' anzugeben; der Code bleibt unveraendert.
#'
#' @param file Zeichenkette oder NULL. Pfad der Tarifdatei; NULL = mitgelieferte Datei (year; ohne year die
#'   neueste, seit 1.6.6 \code{steuertarif_<VZ>.csv}; Text der Hilfe in man/tax_tariff.Rd).
#'   Zahlen der Datei seit 1.6.4 auch in R nur mit ASCII-Ziffern und -Leerzeichen, unabhaengig von der
#'   Spracheinstellung (z. B. ein geschuetztes Leerzeichen ist ein Fehler).
#' @param year Ganze Zahl oder NULL (seit 1.6.6). Veranlagungsjahr 2000 bis 2026 (mitgelieferte Datei
#'   steuertarif_<year>.csv); file und year schliessen sich aus.
#'
#' @details
#' Dateiformat (Basis-R lesbar mit \code{read.csv(file, comment.char = "#")}; Komma als
#' Trennzeichen, Punkt als Dezimalzeichen; Zeilen mit \code{#} sind Kommentare, eine
#' Kommentarzeile \code{# Geltung: ...} wird als Geltung angezeigt). Spalten
#' \code{art, ab, bezug, teiler, a, b, c}:
#' \describe{
#'   \item{art = "zone"}{Tarifzone: gilt fuer \eqn{x \ge} \code{ab} (x = zu versteuerndes
#'     Einkommen, auf volle Euro abgerundet); Steuer \eqn{(a u + b) u + c} mit
#'     \eqn{u = (x - bezug) / teiler}, danach auf volle Euro abgerundet. Lineare Zonen:
#'     \code{a = 0, bezug = 0, teiler = 1}, \code{b} = Satz als Anteil, \code{c} = Abzugsbetrag.}
#'   \item{art = "soli"}{genau eine Zeile: \code{ab} = Freigrenze in EUR Einkommensteuer,
#'     \code{a} = Zuschlagsatz in Prozent, \code{b} = Milderungssatz in Prozent.}
#' }
#' Einheiten: \code{ab}, \code{bezug}, \code{teiler} und \code{c} in EUR; bei
#' Progressionszonen (\code{teiler = 10000}, u dimensionslos) auch \code{a}, \code{b} in EUR;
#' bei linearen Zonen (\code{a = 0, bezug = 0, teiler = 1}) ist \code{b} der Grenzsteuersatz
#' als Anteil (\code{0.42} fuer 42 %, nicht 42); die Soli-Saetze dagegen in Prozent
#' (\code{5.5} fuer 5,5 %).
#'
#' Geprueft wird (seit 1.6.4 auch: kein Ordner, Kodierung UTF-8, ein UTF-8-BOM am Anfang wird
#' uebergangen, geschlossene Anfuehrungszeichen, keine Pflichtspalte doppelt, Zahlen nur mit
#' ASCII-Ziffern): Komma als Trennzeichen (wird nur eine Spalte gelesen, z. B. Semikolon-CSV,
#' bzw. hat eine Zeile mehr Felder als die Kopfzeile, z. B. Dezimalkomma: Fehler mit Hinweis),
#' Pflichtspalten vorhanden, \code{art} nur "zone" oder "soli", alle benoetigten Werte
#' numerisch und endlich, \code{teiler > 0}, Zonen streng aufsteigend mit erster Zone ab 0,
#' genau eine soli-Zeile mit Saetzen von 0 bis 100. Plausibilitaet: Der Grenzsteuersatz jeder
#' Zone (Ableitung \eqn{(2 a u + b) / teiler}) muss an beiden Raendern (Zonenbeginn und
#' letzter Euro der Zone; letzte Zone: bei 10 Mio. EUR) zwischen 0 und 1 liegen, und die
#' Steuer darf an diesen Stellen das Einkommen nicht uebersteigen (\eqn{T(x) \le x});
#' sonst Fehler mit Zeile, Wert und Hinweis auf die Einheiten. Springt der Tarif an einer
#' Zonengrenze um mehr als 1 EUR (Formel der vorigen und der neuen Zone an der Grenze), wird
#' gewarnt.
#'
#' Rechenregeln (intern): tarifliche ESt \eqn{T(x)}: x auf volle Euro abrunden (negativ:
#' 0), Formel der Zone mit dem groessten \code{ab <= x}, Ergebnis auf volle Euro abrunden.
#' Soli \eqn{S(E)} auf die ESt E: 0, wenn E die Freigrenze nicht uebersteigt, sonst
#' \eqn{\min(a / 100 \cdot E, b / 100 \cdot (E - Freigrenze))} (Milderungszone), Bruchteile
#' eines Cents bleiben ausser Ansatz.
#'
#' Mitgelieferter Tarif (ab VZ 2026): bis 12 348 EUR 0; 12 349 bis 17 799:
#' (914,51 y + 1 400) y; 17 800 bis 69 878: (173,10 z + 2 397) z + 1 034,87;
#' 69 879 bis 277 825: 0,42 x - 11 135,63; ab 277 826: 0,45 x - 19 470,38 mit
#' y = (x - 12 348) / 10 000, z = (x - 17 799) / 10 000. Soli 5,5 % ueber der
#' Freigrenze 20 350 EUR, hoechstens 11,9 % des Mehrbetrags.
#'
#' @return Objekt der Klasse "SimLevTaxTariff" (Liste) mit \code{zones} (data.frame
#'   ab, bezug, teiler, a, b, c), \code{soli} (Liste freigrenze, satz, milderung; Saetze in
#'   Prozent), \code{geltung} (Text aus der Datei) und \code{file} (Pfad). print() zeigt
#'   Geltung, Zonen und Soli.
#'
#' @examples
#' tt <- tax_tariff()
#' tt
#' # eigene Datei mit geaendertem Tarif
#' f <- tempfile(fileext = ".csv")
#' writeLines(c("# Geltung: Beispiel", "art,ab,bezug,teiler,a,b,c",
#'              "zone,0,0,1,0,0,0", "zone,10001,10000,1,0,0.2,0",
#'              "soli,1e9,,,5.5,11.9,"), f)
#' tax_tariff(f)
#'
#' @encoding UTF-8
#' @seealso \code{\link{income_tariff}} (Argument tariff), \code{\link{tax_profile}} (Argument income)
#' @export
tax_tariff <- function(file = NULL, year = NULL) {
  # seit 1.6.6: year waehlt die mitgelieferte Datei steuertarif_<VZ>.csv; ohne file und year
  # gilt die neueste mitgelieferte Datei (bis 1.6.5 steuertarif.csv, inhaltlich gleich VZ 2026)
  if (!is.null(file) && !is.null(year)) chk_stop("t.file_year")
  if (is.null(file)) return(.tariff_shipped(year))
  .tax_tariff_read(file)
}

# Zwischenspeicher der mitgelieferten Tarife (tax_tariff() ohne Datei): Ordner, Jahre und je Jahr Schluessel und Tarif
.tariff_cache <- new.env(parent = emptyenv())

#' Ordner und Veranlagungsjahre der mitgelieferten Tarifdateien (je Sitzung gemerkt; refresh = neu suchen)
#' @keywords internal
#' @noRd
.tariff_dir <- function(refresh = FALSE) {
  if (refresh || is.null(.tariff_cache$dir)) {
    d <- system.file("extdata", package = "SimLev")
    f <- if (nzchar(d)) list.files(d, pattern = "^steuertarif_[0-9]{4}\\.csv$") else character(0)
    .tariff_cache$dir <- d
    .tariff_cache$years <- sort(as.integer(substr(f, 13L, 16L)))
  }
  .tariff_cache
}

#' Mitgelieferter Tarif eines Veranlagungsjahres (year = NULL: das neueste)
#'
#' Seit 1.6.3 je Sitzung einmal gelesen (simulation() und withdrawal_simulation() mit income_tariff() lasen die Datei
#' je Lauf), seit 1.6.5 der Pfad gemerkt (system.file() kostete je Aufruf rund 0,3 ms), seit 1.6.6 je Jahr; Schluessel
#' Pfad, Groesse und Aenderungszeit, gemerkt nur ohne Warnung. Fehlt die Datei unter dem gemerkten Pfad, wird neu
#' gesucht.
#' @keywords internal
#' @noRd
.tariff_shipped <- function(year) {
  # schneller Weg ohne year: gemerkte neueste Datei unveraendert (Pfad, Groesse, Aenderungszeit)
  if (is.null(year) && !is.null(hit <- .tariff_cache$newest)) {
    fi <- file.info(hit$key[[1]], extra_cols = FALSE)
    if (!is.na(fi$size) && identical(hit$key, list(hit$key[[1]], fi$size, fi$mtime))) return(hit$val)
  }
  td <- .tariff_dir()
  if (!length(td$years)) td <- .tariff_dir(TRUE)
  if (!length(td$years)) chk_stop("t.keine_dateien")
  if (!is.null(year)) chk_int1(year, "tax_tariff", "year", lo = min(td$years), hi = max(td$years))
  y <- if (is.null(year)) max(td$years) else as.integer(year)
  file <- file.path(td$dir, sprintf("steuertarif_%d.csv", y))
  fi <- file.info(file, extra_cols = FALSE)
  if (is.na(fi$size)) {
    td <- .tariff_dir(TRUE)
    if (is.null(year)) {
      if (!length(td$years)) chk_stop("t.keine_dateien")
      y <- max(td$years)
    }
    file <- file.path(td$dir, sprintf("steuertarif_%d.csv", y))
    fi <- file.info(file, extra_cols = FALSE)
    if (is.na(fi$size)) chk_stop("t.jahr_fehlt", y, y)
  }
  key <- list(file, fi$size, fi$mtime)
  hit <- .tariff_cache$val[[as.character(y)]]
  if (!is.null(hit) && identical(hit$key, key)) {
    if (is.null(year)) .tariff_cache$newest <- hit
    return(hit$val)
  }
  warned <- FALSE
  val <- withCallingHandlers(.tax_tariff_read(file), warning = function(w) warned <<- TRUE)
  if (!warned) {
    if (is.null(.tariff_cache$val)) .tariff_cache$val <- list()
    .tariff_cache$val[[as.character(y)]] <- list(key = key, val = val)
    if (is.null(year)) .tariff_cache$newest <- list(key = key, val = val)
  }
  val
}

#' Tarifdatei lesen und pruefen (Rumpf von tax_tariff(); Meldungen wie dort)
#' @keywords internal
#' @noRd
.tax_tariff_read <- function(file) {
  if (!is.character(file) || length(file) != 1L || is.na(file))
    chk_stop("a.m_tax_tariff_read")
  if (!file.exists(file)) chk_stop("a.m_tax_tariff_read_2", file)
  # seit 1.6.4: Ordner, Kodierung und Anfuehrungszeichen vorab mit Meldung (bis 1.6.3 je Sprache
  # verschiedene Abbrueche); ein UTF-8-BOM am Dateianfang (Excel "CSV UTF-8") wird uebergangen
  if (dir.exists(file)) chk_stop("e1.tarif_ordner", "tax_tariff", file)
  # seit 1.6.5: BOM an den ersten drei Bytes erkennen (readLines liefert die erste Zeile unter
  # R 4.3.3 teils schon ohne BOM, read.csv erkannte dann die Kommentarzeile nicht), ein NUL-Byte vorab ablehnen
  # (bis 1.6.4 je Sprache verschiedene Meldungen); die Tabelle kommt aus den schon gelesenen Zeilen
  bytes <- readBin(file, "raw", n = max(0, file.info(file, extra_cols = FALSE)$size))
  if (any(bytes == as.raw(0L))) chk_stop("a.tarif_nul", "tax_tariff", file)
  bom <- length(bytes) >= 3L && identical(bytes[1:3], as.raw(c(0xefL, 0xbbL, 0xbfL)))
  raw <- readLines(file, warn = FALSE, encoding = "UTF-8")
  if (!all(validUTF8(raw))) chk_stop("e1.tarif_utf8", "tax_tariff", file)
  if (bom && length(raw) && startsWith(raw[1], "\ufeff")) raw[1] <- substring(raw[1], 2L)
  gl <- grep("^#\\s*Geltung\\s*:", raw, value = TRUE)
  geltung <- if (length(gl)) trimws(sub("^#\\s*Geltung\\s*:", "", gl[1])) else NA_character_
  # Trennzeichen pruefen: Semikolon-CSV (deutsches Excel) bzw. Dezimalkomma verschieben die Spalten
  body <- trimws(sub("#.*$", "", raw)); body <- body[nzchar(body)]
  if (length(body)) {
    if (any(nchar(gsub("[^\"]", "", body)) %% 2L == 1L)) chk_stop("e1.tarif_quote", "tax_tariff", file)
    nf <- nchar(gsub("[^,]", "", body)) + 1L
    # seit 1.6.4 ohne die Zeileninhalte; die Datenzeile bleibt als Ort
    if (nf[1] == 1L)
      chk_stop("a.m_tax_tariff_read_3", file, if (grepl(";", body[1])) paste0(" ", chk_msg("t.hinweis_semikolon")) else "")
    if (any(nf[-1] != nf[1])) {
      i <- which(nf != nf[1])[1]
      stop(chk_msg("m.tax_tariff_read", file, i - 1L, nf[i], nf[1]), call. = FALSE)
    }
  }
  d <- tryCatch(utils::read.csv(text = raw, comment.char = "#", stringsAsFactors = FALSE, strip.white = TRUE,
                                colClasses = "character", encoding = "UTF-8", check.names = FALSE),
                error = function(e) chk_stop("a.m_tax_tariff_read_4", file, conditionMessage(e)))
  need <- c("art", "ab", "bezug", "teiler", "a", "b", "c")
  # seit 1.6.4: eine Pflichtspalte doppelt ist ein Fehler (bis 1.6.3 nahm R die erste, Python und Julia die
  # letzte)
  dup <- need[need %in% names(d)[duplicated(names(d))]]
  if (length(dup)) chk_stop("e1.tarif_doppelt", "tax_tariff", file, dup[1])
  miss <- setdiff(need, names(d))
  if (length(miss))
    stop(chk_msg("m.tax_tariff_read_2", file, paste(miss, collapse = ", "), paste(need, collapse = ",")), call. = FALSE)
  art <- tolower(d$art)
  # seit 1.6.6 auch waehrung und rundung (Tarifwaehrung, Tabellenstufen)
  bad <- which(!art %in% c("zone", "soli", "waehrung", "rundung"))
  if (length(bad))
    chk_stop("t.art", bad[1])
  num <- function(col, rows) {
    v <- chk_as_num(d[[col]][rows])   # seit 1.6.4 nur ASCII, unabhaengig von der Spracheinstellung
    nb <- which(!is.finite(v))
    if (length(nb))
      stop(chk_msg("m.num", col, rows[nb[1]], art[rows[nb[1]]]), call. = FALSE)
    v
  }
  zr <- which(art == "zone"); sr <- which(art == "soli")
  if (!length(zr)) chk_stop("a.m_num")
  if (length(sr) != 1L)
    stop(chk_msg("m.num_2", length(sr)), call. = FALSE)
  z <- data.frame(ab = num("ab", zr), bezug = num("bezug", zr), teiler = num("teiler", zr),
                  a = num("a", zr), b = num("b", zr), c = num("c", zr))
  if (z$ab[1] != 0) chk_stop("a.m_num_2")
  if (any(diff(z$ab) <= 0)) {
    k <- which(diff(z$ab) <= 0)[1]
    stop(chk_msg("m.num_3", k + 1L), call. = FALSE)
  }
  if (any(z$teiler <= 0)) stop(chk_msg("m.num_4", which(z$teiler <= 0)[1]), call. = FALSE)
  soli <- list(freigrenze = num("ab", sr), satz = num("a", sr), milderung = num("b", sr))
  if (soli$freigrenze < 0) chk_stop("a.m_num_3")
  for (s in c("satz", "milderung")) if (soli[[s]] < 0 || soli[[s]] > 100)
    chk_stop("a.m_num_4", chk_msg(if (s == "satz") "t.soli_zuschlag" else "t.soli_milderung"))
  # seit 1.6.6: Tarifwaehrung (waehrung: ab = Einheiten je EUR) und Tabellenstufen (rundung: ab =
  # Stufe, bezug = Zuschlag, a = Stellen der Horner-Zwischenrundung oder leer), je hoechstens eine Zeile
  wr <- which(art == "waehrung"); rr <- which(art == "rundung")
  kurs <- 1
  if (length(wr) > 1L) chk_stop("t.mehrfach", "waehrung", length(wr))
  if (length(wr)) {
    kurs <- num("ab", wr)
    if (!(kurs > 0)) chk_stop("t.kurs")
  }
  rund <- NULL
  if (length(rr) > 1L) chk_stop("t.mehrfach", "rundung", length(rr))
  if (length(rr)) {
    st <- num("ab", rr)
    if (!(st >= 1 && st == trunc(st))) chk_stop("t.stufe")
    zu <- num("bezug", rr)
    if (!(zu >= 0 && zu == trunc(zu) && zu < st)) chk_stop("t.zuschlag")
    sa <- d$a[rr]
    dz <- if (!is.na(sa) && sa == "") NA_real_ else {
      v <- chk_as_num(sa)
      if (!(is.finite(v) && v == trunc(v) && v >= 0 && v <= 6)) chk_stop("t.stellen")
      v
    }
    rund <- list(stufe = st, zuschlag = zu, stellen = dz)
    if (st > 1) {
      bv <- which(z$ab - floor(z$ab / st) * st != 0)
      if (length(bv)) chk_stop("t.vielfache", format(z$ab[bv[1]], scientific = FALSE), zr[bv[1]], format(st, scientific = FALSE))
    }
  }
  out <- structure(list(zones = z, soli = soli, geltung = geltung, file = normalizePath(file)), class = "SimLevTaxTariff")
  # die Felder waehrung und rundung nur, wenn die Datei die Zeile hat (Tarife aus Dateien ohne sie bleiben wie bisher)
  if (length(wr)) out$waehrung <- kurs
  if (!is.null(rund)) out$rundung <- rund
  cur <- .tt_cur(kurs)
  f <- function(j, x) { u <- (x - z$bezug[j]) / z$teiler[j]; (z$a[j] * u + z$b[j]) * u + z$c[j] }
  # Plausibilitaet je Zone an beiden Raendern: Grenzsteuersatz (2 a u + b) / teiler in [0, 1], T(x) <= x (Betraege in
  # der Tarifwaehrung)
  unit_hint <- chk_msg("t.hinweis_einheiten", cur)
  for (k in seq_len(nrow(z))) {
    x_hi <- if (k < nrow(z)) z$ab[k + 1L] - 1 else max(z$ab[k], 1e7)
    for (x in unique(c(z$ab[k], max(z$ab[k], x_hi)))) {
      u <- (x - z$bezug[k]) / z$teiler[k]
      m <- (2 * z$a[k] * u + z$b[k]) / z$teiler[k]
      fab <- format(z$ab[k], scientific = FALSE); fx <- format(x, scientific = FALSE)
      if (!is.finite(m) || m < -1e-12 || m > 1 + 1e-12)
        stop(if (kurs == 1) chk_msg("m.f", fab, zr[k], format(signif(m, 6)), fx, unit_hint)
             else chk_msg("t.f", fab, cur, zr[k], format(signif(m, 6)), fx, cur, unit_hint), call. = FALSE)
      if (f(k, x) > x + 1e-9)
        stop(if (kurs == 1) chk_msg("m.f_2", fab, zr[k], f(k, x), fx, unit_hint)
             else chk_msg("t.f_2", fab, cur, zr[k], f(k, x), cur, fx, cur, unit_hint), call. = FALSE)
    }
  }
  # Stetigkeit: Formel der vorigen und der neuen Zone an der Zonengrenze vergleichen; seit 1.6.6 bei Tabellenstufen
  # (Stufe > 1) Warnung erst, wenn der Sprung ueber eine Stufe zum Grenzsteuersatz der neuen Zone hinausgeht (an der
  # Grenze springt der Stufentarif um rund Stufe mal Grenzsteuersatz)
  stepped <- !is.null(rund) && rund$stufe > 1
  for (k in seq_len(nrow(z))[-1]) {
    jump <- f(k, z$ab[k]) - f(k - 1L, z$ab[k])
    if (kurs == 1 && !stepped) {
      if (abs(jump) > 1)
        warning(chk_msg("m.f_3", format(z$ab[k], scientific = FALSE), jump, f(k - 1L, z$ab[k]), f(k, z$ab[k])), call. = FALSE)
    } else {
      u <- (z$ab[k] - z$bezug[k]) / z$teiler[k]
      m <- (2 * z$a[k] * u + z$b[k]) / z$teiler[k]
      lim <- if (stepped) 1 + rund$stufe * m else 1
      if (abs(jump) > lim)
        warning(chk_msg("t.sprung", format(z$ab[k], scientific = FALSE), cur, jump, cur, f(k - 1L, z$ab[k]), f(k, z$ab[k]),
                        cur, lim, cur), call. = FALSE)
    }
  }
  out
}

# ── Anzeige (seit 1.6.6): Formeln wie § 32a Abs. 1 EStG, Beispielwerte, Vergleich zweier Tarife ──

#' Waehrungszeichen der Tarifwaehrung (EUR, DM fuer 1.95583, sonst TW)
#' @keywords internal
#' @noRd
.tt_cur <- function(kurs) if (kurs == 1) "EUR" else if (kurs == 1.95583) "DM" else "TW"

#' Zahl mit d Nachkommastellen in deutscher Schreibweise (Komma, Tausender mit Leerzeichen); NA als "-"
#' @keywords internal
#' @noRd
.tt_de <- function(v, d) {
  if (is.na(v)) return("-")
  s <- sprintf(paste0("%.", d, "f"), v)
  neg <- startsWith(s, "-")
  if (neg) s <- substring(s, 2L)
  p <- regexpr(".", s, fixed = TRUE)
  ip <- if (p > 0L) substr(s, 1L, p - 1L) else s
  fp <- if (p > 0L) substring(s, p + 1L) else ""
  g <- character(0)
  while (nchar(ip) > 3L) {
    g <- c(substr(ip, nchar(ip) - 2L, nchar(ip)), g)
    ip <- substr(ip, 1L, nchar(ip) - 3L)
  }
  paste0(if (neg) "-" else "", paste(c(ip, g), collapse = " "), if (nzchar(fp)) paste0(",", fp) else "")
}
# wie .tt_de, Nullen am Ende der Nachkommastellen entfallen (Saetze: 0,42; 48,5; 45)
.tt_trim <- function(v, d) {
  s <- .tt_de(v, d)
  if (grepl(",", s, fixed = TRUE)) s <- sub(",$", "", sub("0+$", "", s))
  s
}
# Betrag: ganze Zahl ohne, sonst mit zwei Nachkommastellen
.tt_amt <- function(v) if (!is.na(v) && v == trunc(v)) .tt_de(v, 0L) else .tt_de(v, 2L)
# Betrag in der Tarifwaehrung, bei DM mit dem Betrag in EUR in Klammern
.tt_amt_cur <- function(v, kurs) {
  cur <- .tt_cur(kurs)
  paste0(.tt_amt(v), " ", cur, if (kurs != 1) paste0(" (", .tt_de(v / kurs, 2L), " EUR)") else "")
}
.tt_pad <- function(s, w, left = TRUE) {
  p <- strrep(" ", pmax(0L, w - nchar(s)))
  if (left) paste0(s, p) else paste0(p, s)
}
# Tabelle: Spalten rechtsbuendig, Breite aus Kopf und Werten, Abstand drei Leerzeichen
.tt_table <- function(hdr, cols, indent = "    ") {
  w <- vapply(seq_along(hdr), function(j) max(nchar(c(hdr[j], cols[[j]]))), 0L)
  row <- function(v) paste0(indent, paste(vapply(seq_along(v), function(j) .tt_pad(v[j], w[j], FALSE), ""), collapse = "   "))
  n <- length(cols[[1]])
  c(row(hdr), vapply(seq_len(n), function(i) row(vapply(cols, function(cl) cl[i], "")), ""))
}

#' Grundfreibetrag, Spitzensteuersatz und Soli-Freigrenze als Text (NA, wenn der Tarif keinen hat)
#' @keywords internal
#' @noRd
.tariff_facts <- function(x) {
  z <- x$zones; nz <- nrow(z); kurs <- x$waehrung %||% 1
  gfb <- if (nz >= 2L && z$a[1] == 0 && z$b[1] == 0 && z$c[1] == 0) .tt_amt_cur(z$ab[2] - 1, kurs) else NA_character_
  top <- if (z$a[nz] == 0) paste0(.tt_trim(z$b[nz] / z$teiler[nz] * 100, 4L), " % ab ", .tt_amt_cur(z$ab[nz], kurs)) else NA_character_
  list(gfb = gfb, top = top, soli = .tt_amt_cur(x$soli$freigrenze, kurs))
}

#' Zeilen der Druckausgabe von tax_tariff()
#' @keywords internal
#' @noRd
.tariff_lines <- function(x, income) {
  z <- x$zones; nz <- nrow(z); kurs <- x$waehrung %||% 1; r <- x$rundung
  cur <- .tt_cur(kurs)
  full <- if (kurs == 1) "Euro" else if (cur == "DM") "Deutsche Mark" else "Einheiten der Tarifw\u00e4hrung"
  out <- c("Einkommensteuertarif (SimLev)",
           sprintf("  Geltung: %s", if (is.na(x$geltung)) "(keine Angabe in der Datei)" else x$geltung),
           sprintf("  Datei:   %s", x$file))
  if (kurs != 1)
    out <- c(out, sprintf("  Tarifw\u00e4hrung: %s (1 EUR = %s %s); das zvE in EUR wird umgerechnet, ESt und Soli in EUR = Betrag / %s (ungerundet)",
                          cur, .tt_trim(kurs, 6L), cur, .tt_trim(kurs, 6L)))
  xr <- if (is.null(r) || r$stufe == 1) sprintf("auf volle %s abgerundet", full)
        else paste0("abgerundet auf ein Vielfaches von ", .tt_amt(r$stufe), " ", cur,
                    if (r$zuschlag > 0) paste0(", dann + ", .tt_amt(r$zuschlag), " ", cur) else "")
  out <- c(out, sprintf("  Tarif (\u00a7 32a Abs. 1 EStG), x = zu versteuerndes Einkommen in %s, %s:", cur, xr))
  lab <- character(nz); fml <- character(nz); defs <- character(0)
  vars <- c("y", "z", "u", "v", "w"); nv <- 0L
  term <- function(v) if (v > 0) paste0(" + ", .tt_amt(v)) else if (v < 0) paste0(" - ", .tt_amt(-v)) else ""
  for (k in seq_len(nz)) {
    lo <- z$ab[k]; hi <- if (k < nz) z$ab[k + 1L] - 1 else NA_real_
    lab[k] <- if (nz == 1L) "alle" else if (k == 1L) paste("bis", .tt_amt(hi), cur)
              else if (k == nz) paste("ab", .tt_amt(lo), cur) else paste(.tt_amt(lo), "bis", .tt_amt(hi), cur)
    a <- z$a[k]; b <- z$b[k]; cc <- z$c[k]
    if (a == 0 && b == 0 && cc == 0) {
      fml[k] <- "0"
    } else if (a == 0 && z$bezug[k] == 0 && z$teiler[k] == 1) {
      fml[k] <- paste0(.tt_trim(b, 6L), " \u00b7 x", term(cc))
    } else {
      if (z$bezug[k] == 0 && z$teiler[k] == 1) vn <- "x" else {
        nv <- nv + 1L
        vn <- if (nv <= length(vars)) vars[nv] else paste0("u", nv)
        defs <- c(defs, paste0(vn, " = (x", term(-z$bezug[k]), ") / ", .tt_amt(z$teiler[k])))
      }
      # ohne quadratischen Teil (a = 0) als b · y + c
      fml[k] <- if (a == 0) paste0(.tt_trim(b, 6L), " \u00b7 ", vn, term(cc))
                else paste0("(", .tt_amt(a), " \u00b7 ", vn, term(b), ") \u00b7 ", vn, term(cc))
    }
  }
  w <- max(nchar(lab))
  out <- c(out, paste0("    ", .tt_pad(lab, w), "   ", fml))
  if (length(defs)) out <- c(out, paste0("    mit ", paste(defs, collapse = ", ")))
  if (!is.null(r) && !is.na(r$stellen))
    out <- c(out, sprintf("    Zwischenergebnisse der Multiplikationen mit %s Dezimalstellen, weitere Stellen fortgelassen (Horner-Schema)",
                          .tt_amt(r$stellen)))
  out <- c(out, sprintf("    Steuer auf volle %s abgerundet", full))
  fa <- .tariff_facts(x)
  ft <- c(if (!is.na(fa$gfb)) paste0("Grundfreibetrag: ", fa$gfb), if (!is.na(fa$top)) paste0("Spitzensteuersatz: ", fa$top))
  if (length(ft)) out <- c(out, paste0("  ", paste(ft, collapse = "; ")))
  out <- c(out, sprintf("  Solidarit\u00e4tszuschlag: %s %% der Einkommensteuer, wenn sie %s \u00fcbersteigt (Freigrenze); h\u00f6chstens %s %% des Betrags \u00fcber der Freigrenze",
                        .tt_trim(x$soli$satz, 4L), fa$soli, .tt_trim(x$soli$milderung, 4L)))
  if (length(income)) {
    ex <- .tariff_examples(x, income)
    out <- c(out, "  Beispielwerte (zvE, ESt und Soli in EUR; S\u00e4tze der Einkommensteuer):",
             .tt_table(c("zvE", "ESt", "Soli", "Durchschnittssteuersatz", "Grenzsteuersatz"),
                       list(vapply(ex$income, .tt_amt, ""), vapply(ex$tax, .tt_de, "", d = 2L), vapply(ex$soli, .tt_de, "", d = 2L),
                            vapply(ex$avg_rate, function(v) if (is.na(v)) "-" else paste(.tt_de(v, 2L), "%"), ""),
                            vapply(ex$marginal_rate, function(v) paste(.tt_de(v, 2L), "%"), ""))))
  }
  out
}

#' Pruefung von income (Beispielwerte): NULL oder endliche Zahlen >= 0
#' @keywords internal
#' @noRd
.tariff_chk_income <- function(income, fn) {
  if (is.null(income)) return(invisible(NULL))
  if (!(is.numeric(income) && all(is.finite(income)) && all(income >= 0))) chk_stop("t.income", fn)
  invisible(NULL)
}

#' Beispielwerte: ESt und Soli (EUR), Durchschnittssteuersatz (ESt / zvE, Prozent; NA bei zvE 0) und
#' Grenzsteuersatz (Ableitung der Zonenformel am gerundeten x, Prozent) je zvE
#' @keywords internal
#' @noRd
.tariff_examples <- function(x, income) {
  income <- as.numeric(income)
  tax <- vapply(income, function(v) .tariff_income_tax(x, v), 0)
  so <- vapply(tax, function(e) .tariff_soli(x, e), 0)
  avg <- vapply(seq_along(income), function(i) if (income[i] > 0) tax[i] / income[i] * 100 else NA_real_, 0)
  mr <- vapply(income, function(v) .tariff_marginal(x, v), 0)
  data.frame(income = income, tax = tax, soli = so, avg_rate = avg, marginal_rate = mr)
}

#' @export
#' @noRd
print.SimLevTaxTariff <- function(x, income = c(20000, 50000, 100000), ...) {
  .tariff_chk_income(income, "print")
  cat(paste0(.tariff_lines(x, income), "\n"), sep = "")
  invisible(x)
}

#' Zwei Einkommensteuertarife vergleichen
#'
#' Stellt zwei Tarife gegenueber (z. B. zwei Veranlagungsjahre): Grundfreibetrag, Spitzensteuersatz,
#' Soli-Freigrenze und fuer einige zu versteuernde Einkommen die Einkommensteuer, den Solidaritaetszuschlag, die
#' Differenz der Einkommensteuer sowie Durchschnitts- und Grenzsteuersatz.
#'
#' @param x,y Tarife: Veranlagungsjahr als ganze Zahl (mitgelieferte Datei, wie \code{tax_tariff(year = )}),
#'   Pfad einer Tarifdatei (wie \code{tax_tariff(file = )}) oder Objekt aus \code{tax_tariff()}.
#' @param income Zahlenvektor. Zu versteuernde Einkommen in EUR (endlich, >= 0) fuer die Beispielwerte; NULL = keine.
#' @return Objekt der Klasse "SimLevTaxTariffCompare" (Liste) mit \code{x}, \code{y} (die Tarife) und \code{table}
#'   (data.frame income, tax_1, tax_2, tax_diff = tax_2 - tax_1, soli_1, soli_2, avg_rate_1, avg_rate_2,
#'   marginal_rate_1, marginal_rate_2; Betraege in EUR, Saetze in Prozent). print() zeigt die Gegenueberstellung.
#' @encoding UTF-8
#' @export
tax_tariff_compare <- function(x, y, income = c(20000, 50000, 100000)) {
  tx <- .tariff_arg(x, "x"); ty <- .tariff_arg(y, "y")
  .tariff_chk_income(income, "tax_tariff_compare")
  ex <- .tariff_examples(tx, if (is.null(income)) numeric(0) else income)
  ey <- .tariff_examples(ty, if (is.null(income)) numeric(0) else income)
  tab <- data.frame(income = ex$income, tax_1 = ex$tax, tax_2 = ey$tax, tax_diff = ey$tax - ex$tax,
                    soli_1 = ex$soli, soli_2 = ey$soli, avg_rate_1 = ex$avg_rate, avg_rate_2 = ey$avg_rate,
                    marginal_rate_1 = ex$marginal_rate, marginal_rate_2 = ey$marginal_rate)
  structure(list(x = tx, y = ty, table = tab), class = "SimLevTaxTariffCompare")
}

#' Tarif aus einem Argument von tax_tariff_compare(): Jahr, Dateipfad oder Objekt
#' @keywords internal
#' @noRd
.tariff_arg <- function(v, arg) {
  if (inherits(v, "SimLevTaxTariff")) return(v)
  if (is.character(v) && length(v) == 1L && !is.na(v)) return(tax_tariff(file = v))
  if (is.numeric(v) && length(v) == 1L && is.finite(v) && v == trunc(v)) return(tax_tariff(year = v))
  chk_stop("t.compare_arg", arg)
}

#' @export
#' @noRd
print.SimLevTaxTariffCompare <- function(x, ...) {
  t1 <- x$x; t2 <- x$y
  gl <- function(t) if (is.na(t$geltung)) "(keine Angabe in der Datei)" else t$geltung
  out <- c("Vergleich zweier Einkommensteuertarife (SimLev)", paste0("  Tarif 1: ", gl(t1)), paste0("  Tarif 2: ", gl(t2)))
  f1 <- .tariff_facts(t1); f2 <- .tariff_facts(t2)
  na_d <- function(v) if (is.na(v)) "-" else v
  rl <- c("", "Grundfreibetrag", "Spitzensteuersatz", "Soli-Freigrenze")
  c1 <- c("Tarif 1", na_d(f1$gfb), na_d(f1$top), f1$soli); c2 <- c("Tarif 2", na_d(f2$gfb), na_d(f2$top), f2$soli)
  w0 <- max(nchar(rl)); w1 <- max(nchar(c1))
  out <- c(out, paste0("  ", .tt_pad(rl, w0), "   ", .tt_pad(c1, w1), "   ", c2))
  tb <- x$table
  if (nrow(tb)) {
    zv <- vapply(tb$income, .tt_amt, ""); e2 <- function(v) vapply(v, .tt_de, "", d = 2L)
    pc <- function(v) vapply(v, function(u) if (is.na(u)) "-" else paste(.tt_de(u, 2L), "%"), "")
    out <- c(out, "  Einkommensteuer und Soli in EUR (zvE in EUR):",
             .tt_table(c("zvE", "ESt 1", "ESt 2", "Differenz", "Soli 1", "Soli 2"),
                       list(zv, e2(tb$tax_1), e2(tb$tax_2), e2(tb$tax_diff), e2(tb$soli_1), e2(tb$soli_2))),
             "  S\u00e4tze der Einkommensteuer:",
             .tt_table(c("zvE", "Durchschnitt 1", "Durchschnitt 2", "Grenzsteuersatz 1", "Grenzsteuersatz 2"),
                       list(zv, pc(tb$avg_rate_1), pc(tb$avg_rate_2), pc(tb$marginal_rate_1), pc(tb$marginal_rate_2))))
  }
  cat(paste0(out, "\n"), sep = "")
  invisible(x)
}

# ── Rechnung (R-Referenz des Tarifkerns core/tariff_core_impl.h) ─────────────────────────────────────────────────

#' x nach § 32a EStG in der Tarifwaehrung: zvE * Kurs auf volle Einheiten abgerundet (negativ: 0), mit Tabellenstufe
#' auf ein Vielfaches der Stufe abgerundet plus Zuschlag (seit 1.6.6)
#' @keywords internal
#' @noRd
.tariff_x <- function(tariff, zve) {
  kurs <- tariff$waehrung %||% 1; r <- tariff$rundung
  zz <- if (kurs != 1) zve * kurs else zve
  x <- max(0, floor(zz + 1e-9))
  if (!is.null(r)) x <- floor(x / r$stufe) * r$stufe + r$zuschlag
  x
}

#' Tarifliche Einkommensteuer T(x) (§ 32a Abs. 1 EStG)
#'
#' Seit 1.6.6 mit Tarifwaehrung und Tabellenstufen: x nach .tariff_x(), Zwischenergebnisse der
#' Multiplikationen nach dem Horner-Schema auf r$stellen Stellen gekuerzt (trunc(round(v 10^d, 6)) / 10^d), Steuer
#' auf volle Einheiten abgerundet, bei DM durch den Kurs geteilt (in EUR ungerundet). Ohne die Zeilen wie bisher.
#' @param tariff Objekt aus tax_tariff()
#' @param zve Zahl. Zu versteuerndes Einkommen in EUR
#' @return ESt in EUR (volle EUR; bei Tarifwaehrung DM volle DM in EUR umgerechnet)
#' @keywords internal
#' @noRd
.tariff_income_tax <- function(tariff, zve) {
  z <- tariff$zones
  if (is.null(tariff$waehrung) && is.null(tariff$rundung)) {   # Datei ohne waehrung und rundung: wie bis 1.6.5
    x <- max(0, floor(zve + 1e-9))                       # auf volle Euro abrunden
    k <- max(which(z$ab <= x))
    u <- (x - z$bezug[k]) / z$teiler[k]
    return(max(0, floor(round((z$a[k] * u + z$b[k]) * u + z$c[k], 6))))   # Steuerbetrag auf volle Euro abrunden
  }
  kurs <- tariff$waehrung %||% 1; r <- tariff$rundung
  x <- .tariff_x(tariff, zve)
  k <- max(which(z$ab <= x))
  u <- (x - z$bezug[k]) / z$teiler[k]
  if (!is.null(r) && !is.na(r$stellen)) {
    s <- 10^r$stellen
    m1 <- trunc(round((z$a[k] * u) * s, 6)) / s
    m2 <- trunc(round(((m1 + z$b[k]) * u) * s, 6)) / s
    v <- m2 + z$c[k]
  } else {
    v <- (z$a[k] * u + z$b[k]) * u + z$c[k]
  }
  e <- max(0, floor(round(v, 6)))
  if (kurs != 1) e / kurs else e
}

#' Solidaritaetszuschlag S(E) auf die Einkommensteuer (§§ 3 Abs. 3, 4 SolZG)
#' @param tariff Objekt aus tax_tariff()
#' @param est Zahl. Einkommensteuer in EUR
#' @return Soli in EUR (Bruchteile eines Cents bzw. bei DM eines Pfennigs bleiben ausser Ansatz; DM in EUR ungerundet)
#' @keywords internal
#' @noRd
.tariff_soli <- function(tariff, est) {
  s <- tariff$soli
  if (!is.null(tariff$waehrung) && tariff$waehrung != 1) {
    kurs <- tariff$waehrung
    e <- est * kurs
    if (!(e > s$freigrenze)) return(0)
    v <- min(s$satz / 100 * e, s$milderung / 100 * (e - s$freigrenze))
    return((floor(round(v * 100, 6)) / 100) / kurs)
  }
  if (!(est > s$freigrenze)) return(0)
  v <- min(s$satz / 100 * est, s$milderung / 100 * (est - s$freigrenze))
  floor(round(v * 100, 6)) / 100
}

#' Grenzsteuersatz in Prozent: Ableitung der Zonenformel (2 a u + b) / teiler am x nach .tariff_x()
#' @keywords internal
#' @noRd
.tariff_marginal <- function(tariff, zve) {
  z <- tariff$zones
  x <- .tariff_x(tariff, zve)
  k <- max(which(z$ab <= x))
  u <- (x - z$bezug[k]) / z$teiler[k]
  (2 * z$a[k] * u + z$b[k]) / z$teiler[k] * 100
}

#' Zusatzwerte des Tarifkerns (seit 1.6.6): Kurs, Stufe (0 = keine), Zuschlag, Stellen (-1 = keine); leer ohne die
#' Zeilen waehrung und rundung (Parameter wie bisher, Laenge 7 + 6 nz). Angehaengt von .wd_tariff_par().
#' @keywords internal
#' @noRd
.tariff_par_ext <- function(tt) {
  kurs <- tt$waehrung %||% 1; r <- tt$rundung
  if (kurs == 1 && is.null(r)) return(numeric(0))
  c(kurs, if (is.null(r)) c(0, 0, -1) else c(r$stufe, r$zuschlag, if (is.na(r$stellen)) -1 else r$stellen))
}
