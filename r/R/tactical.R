# =============================================================================
#  tactical.R  —  Taktische Allokation ueber zeitvariable Zielgewichte
# -----------------------------------------------------------------------------
#  Gewichts-Erzeuger (liefern ein SimLevWeights: data.frame(date, Asset...)
#  mit dem Zielgewicht, das nach Schlusskurs des Tages bekannt ist):
#    tactical_rules()     geordnete Bedingungen -> Zielportfolio, Rueckfall
#    tactical_rotation()  Momentum-Rotation: Top-N, Dual Momentum (absoluter
#                         Filter), Canary-/Breitenschutz (Keller & Keuning)
#    tactical_target_volatility()  Zielvolatilitaet: Risikoanteil skalieren, Rest in
#                         eine sichere Anlage (Moreira & Muir 2017)
#    tactical_conditional_volatility() nur in extremen Volatilitaetsphasen skalieren
#                         (Bongaerts, Kang & van Dijk 2020)
#    tactical_glidepath()          Gewichte zeitlich zwischen zwei Allokationen
#    tactical_blend()      Kern-Satellit: Mischung mehrerer Gewichtsreihen
#    signal_state()       Kauf-/Verkaufssignale -> dauerhafter Zustand
#    momentum_score()     Momentum-Score je Anlage
#  Ausfuehrung:
#    tactical_simulation() uebersetzt die Gewichte in event_col/event_weight
#                         von simulation() (Engine unveraendert): Handel an
#                         Wechsel- und Pflegeterminen mit Verzoegerung 'lag',
#                         optionalem Toleranzband, Steuern und Kosten wie immer.
# =============================================================================

#' Gewichts-Frame bauen und pruefen
#' @keywords internal
#' @noRd
.as_weights <- function(dates, W, source = "") {
  # seit 1.6.7 im Kern (sl_tac_weights, core/slc_tac.cpp): nicht endlich und negativ -> 0, Zeilensumme, Teilen
  W <- as.matrix(W)
  if (!is.numeric(W) && !is.logical(W)) { W[!is.finite(W)] <- 0; W[W < 0] <- 0; rowSums(W) }   # Fehler wie bis 1.6.6
  dn <- dimnames(W); storage.mode(W) <- "double"
  r <- .Call(C_sl_tac_weights, W)
  if (r$bad > 0) stop(chk_msg("m.as_weights", as.integer(r$bad)))
  W <- r$W; dimnames(W) <- dn
  out <- data.frame(date = .to_date(dates, "date"), W, check.names = FALSE)
  structure(out, class = c("SimLevWeights", "data.frame"), source = source)
}

# Signal list(buy, sell): Liste mit buy und sell, je logisch oder 0/1 (NA erlaubt), gleich lang (seit 1.6.4;
# bis 1.6.3 recycelte R ungleiche Laengen, initial als Vektor verdoppelte das Ergebnis)
.e5_signal <- function(signal, fn, i = NULL) {
  ok1 <- function(v) (is.logical(v) || (is.numeric(v) && !is.factor(v) && all(is.na(v) | v == 0 | v == 1))) &&
    is.null(dim(v))
  ok <- is.list(signal) && !is.data.frame(signal) && all(c("buy", "sell") %in% names(signal)) &&
    ok1(signal$buy) && ok1(signal$sell) && length(signal$buy) == length(signal$sell)
  if (!ok) {
    if (is.null(i)) chk_stop("e5.signal", fn) else chk_stop("e5.when", fn, i)
  }
  invisible(signal)
}

#' Zeilen am Ende jeder Periode (letzte vorhandene Zeile)
#'
#' Seit 1.6.7 im Kern (sl_kal_period_last, core/slc_kal.cpp; Woche = ISO-Woche). Leere Daten: integer(0) (bis 1.6.6
#' bei Wochen bis Jahren 1).
#' @keywords internal
#' @noRd
# Code der Periode fuer die Kerne (0 Tag, 1 Woche, 2 Monat, 3 Quartal, 4 Jahr)
.tac_unit <- function(every) as.double(match(every, c("day", "week", "month", "quarter", "year")) - 1L)

.period_last <- function(dates, every) {
  u <- if (is.character(every) && length(every) == 1L) match(every, c("day", "week", "month", "quarter", "year"))
  if (!length(u) || is.na(u)) stop(chk_msg("b2b.m_period_last"))
  .Call(C_sl_kal_period_last, as.vector(as.double(unclass(dates))), u - 1L)
}

#' Werte an Entscheidungszeilen bis zur naechsten Entscheidung halten (seit 1.6.7 im Kern sl_kal_hold)
#' @keywords internal
#' @noRd
.hold_rows <- function(n, rows, M) {
  M <- as.matrix(M); storage.mode(M) <- "double"
  out <- .Call(C_sl_kal_hold, as.double(n), as.double(rows), M)
  dimnames(out) <- list(NULL, colnames(M))
  out
}

#' Signale in einen dauerhaften Zustand uebersetzen
#'
#' \code{TRUE} ab einem Kaufsignal bis zum naechsten Verkaufssignal (wie die
#' Ein-/Ausstiegslogik von \code{simulation()}). Zeilen, in denen beide
#' Signale \code{FALSE} sind (z. B. innerhalb eines Hysterese-Bands) oder
#' beide \code{TRUE}, aendern den Zustand nicht. So lassen sich Signale als
#' "investiert ja/nein" auswerten oder als Bedingung in [tactical_rules()]
#' verwenden (dort geschieht die Umwandlung automatisch).
#'
#' @param signal \code{list(buy, sell)} mit logischen Vektoren gleicher
#'   Laenge (z. B. aus [signal_sma()]); NA vorher durch \code{FALSE}
#'   ersetzen (die Signal-Bausteine liefern keine NA).
#'   Seit 1.6.4 nur TRUE/FALSE oder 0/1 (NA erlaubt) und gleiche Laenge, sonst Fehler.
#' @param initial Logischer Zustand vor dem ersten Signal (Standard
#'   \code{FALSE} = nicht investiert).
#' @return Logischer Vektor gleicher Laenge (\code{TRUE} = investiert).
#' @seealso [signals], [tactical_rules()]
#' @examples
#' x <- c(100, 102, 105, 103, 99, 97, 100, 104)
#' signal_state(list(buy = x > 101, sell = x < 98))
#' set.seed(1)
#' p <- 100 * cumprod(1 + rnorm(1000, 2e-4, 0.01))
#' table(signal_state(signal_sma(p, 200, band = 2)))
#' @export
signal_state <- function(signal, initial = FALSE) {
  .e5_signal(signal, "signal_state")                     # seit 1.6.4
  chk_bool1(initial, "signal_state", "initial")
  # seit 1.6.7 im Kern (sl_sig_state, core/slc_sig.cpp; zeilenweise, auch bei Zeitreihen); Attribute wie rep(initial, n)
  st <- rep(initial, length(signal$buy))
  st[] <- .Call(C_sl_sig_state, as.double(signal$buy), as.double(signal$sell), initial)
  st
}

#' Momentum-Score
#'
#' Mittlere Rendite ueber mehrere Rueckblicke (Monate, kalenderbasiert) je
#' Anlage, z. B. der "13612"-Score (1, 3, 6, 12 Monate). Mit
#' \code{type = "13612w"} gewichtet wie bei Keller & Keuning:
#' \eqn{(12 r_1 + 4 r_3 + 2 r_6 + r_{12}) / 4}.
#' Seit 1.6.6 mit eigenen Gewichten je Rueckblick
#' (\code{weights}: Score \eqn{w_1 r_1 + w_2 r_2 + \dots}, Summe von links;
#' \code{weights = c(3, 1, 0.5, 0.25)} zu \code{lookbacks = c(1, 3, 6, 12)}
#' ist bis auf Rundung gleich \code{"13612w"}) und Rueckblicken in Handelstagen
#' (\code{unit = "days"}: Kurs des Handelstags \eqn{d}
#' Handelstage vor dem letzten Handelstag der Zeile; Handelstage je Anlage wie
#' bei den Indikatoren, siehe [series_trading_days()]: Attribut \code{filled}
#' der Tabelle, ohne \code{filled} bei Kalendertagsdaten mit Sonntagszeilen
#' nur Tage mit veraendertem Kurs, Zeilen ohne Kurs zaehlen nicht; das Ergebnis
#' des letzten Handelstags gilt auch fuer die folgenden uebrigen Zeilen).
#'
#' Die Rendite \eqn{r_m} je Zeile ist der aktuelle Kurs geteilt durch den
#' Kurs der letzten Zeile mit Datum am oder vor dem Tag \eqn{m} Monate
#' zuvor, minus 1 (als Anteil, 0.05 = 5 %). Hat der Zielmonat weniger Tage,
#' gilt sein letzter Tag (31.03. minus 1 Monat = 28.02. bzw. 29.02.;
#' in 0.5.0 (Vorfassung vor den Korrekturen) lief der Rueckblick wie bei [seq.Date()] in den Folgemonat
#' ueber, z. B. auf den 02.03.). Luecken in den Kursen werden
#' per LOCF gefuellt; Handels- und Kalendertagsdaten funktionieren
#' gleichermassen. Grundlage fuer [tactical_rotation()].
#'
#' @param data data.frame mit Spalte \code{date} (Klasse Date) und
#'   Kursspalten (Niveaus).
#'   Seit 1.6.4 Datum aufsteigend ohne NA, Kursspalten numerisch (kein Faktor).
#' @param assets Zeichenvektor der Kursspalten.
#' @param lookbacks Rueckblicke in Kalendermonaten (Standard
#'   \code{c(1, 3, 6, 12)}); bei \code{type = "13612w"} ignoriert.
#'   Seit 1.6.4 ganze Zahlen von 1 bis 1200 (kein Blick in die Zukunft);
#'   seit 1.6.6 mit \code{unit = "days"} Handelstage, ganze Zahlen von 1 bis 36525.
#' @param type \code{"average"} (Standard; ungewichtetes Mittel der
#'   Renditen) oder \code{"13612w"} (gewichtet, Rueckblicke fest 1, 3, 6, 12).
#' @param weights Seit 1.6.6: Gewichte je Rueckblick (endliche Zahlen, eine je
#'   Rueckblick; Standard \code{NULL} = wie \code{type}); nicht mit \code{"13612w"}.
#' @param unit Seit 1.6.6: Einheit der Rueckblicke, \code{"months"} (Standard,
#'   Kalendermonate) oder \code{"days"} (Handelstage, ganze Zahlen 1 bis 36525);
#'   \code{"days"} nicht mit \code{"13612w"}.
#' @return Numerische Matrix Zeilen von \code{data} x \code{assets} mit dem
#'   Score als Anteil (NA, solange die Historie fuer den laengsten
#'   Rueckblick zu kurz ist).
#' @seealso [tactical_rotation()], [signal_momentum()]
#' @examples
#' set.seed(1); n <- 2 * 365
#' d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = n),
#'                 aktien = 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)),
#'                 anleihen = 100 * cumprod(1 + rnorm(n, 1e-4, 0.003)))
#' ms <- momentum_score(d, c("aktien", "anleihen"))
#' tail(ms, 3)
#' tail(momentum_score(d, c("aktien", "anleihen"), type = "13612w"), 3)
#' @export
momentum_score <- function(data, assets, lookbacks = c(1, 3, 6, 12), type = c("average", "13612w"), weights = NULL,
                           unit = c("months", "days")) {
  fn <- "momentum_score"
  .e5_choice(type, c("average", "13612w"), fn, "type")   # Pruefung (Meldung auswahl)
  type <- match.arg(type)
  .e5_choice(unit, c("months", "days"), fn, "unit")      # seit 1.6.6
  unit <- match.arg(unit)
  # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
  s <- .sl_sort_rows(data, fn)
  if (!is.null(s$o)) return(.sl_zurueck(momentum_score(s$data, assets, lookbacks, type, weights, unit), s$o))
  d <- .e5_data_dates(data, fn, "momentum_score: data$date"); n <- length(d)   # seit 1.6.4
  .e5_names(assets, fn, "assets")
  if (unit == "months") {
    .e5_lookbacks(lookbacks, fn)                          # seit 1.6.4 ganze Zahlen 1 bis 1200
  } else {
    chk_nofactor(lookbacks, fn, "lookbacks"); chk_intvec(lookbacks, fn, "lookbacks", lo = 1)
    chk_max(lookbacks, 36525, fn, "lookbacks")
  }
  miss <- setdiff(assets, names(data)); if (length(miss)) stop(chk_msg("m.momentum_score", paste(miss, collapse = ", ")))
  .e5_numcols(data, assets, fn)
  if (type == "13612w" && (!is.null(weights) || unit == "days")) chk_stop("i2.typ_13612w", fn)
  if (!is.null(weights)) {
    chk_nofactor(weights, fn, "weights")
    if (!(is.numeric(weights) && is.null(dim(weights)) && length(weights) == length(lookbacks) &&
          all(is.finite(weights)))) chk_stop("i2.weights", fn, length(lookbacks))
    weights <- as.double(weights)
  }
  if (type == "13612w") lookbacks <- c(1, 3, 6, 12)
  styp <- if (!is.null(weights)) 2L else if (type == "13612w") 1L else 0L
  # seit 1.6.0 im Kern (sl_mom_score: Rueckblickzeilen ganzzahlig, LOCF, Renditen, Scores); seit 1.6.7 immer (bis
  # 1.6.6 ausserhalb der Jahre 1000 bis 9000 ein eigener Rueckfallzweig, der jenseits des Jahres 9999 NA bzw. einen
  # Fehler von as.Date lieferte)
  dn <- unclass(d)
  # seit 1.6.6: unit = "days" zaehlt Handelstage je Anlage wie die Indikatoren (Kern
  # trading_mask, Modus "auto": Attribut filled, sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag; Zeilen ohne Kurs zaehlen nicht,
  # seit 1.6.7 Regel "wert" der Maske statt im Kern der Scores)
  hmask <- function(a) .Call(C_ind_mask, as.numeric(data[[a]]), .ind_filled(data, a, as.numeric(dn)), as.numeric(dn),
                             .IND_MASK[["auto"]], .HANDEL[["wert"]])$mask
  X <- vapply(assets, function(a) as.numeric(data[[a]]), numeric(n))
  M <- if (unit == "days") vapply(assets, function(a) as.integer(hmask(a)), integer(n)) else NULL
  S <- .Call(C_sl_mom_score, as.double(dn), as.integer(lookbacks), as.double(X), styp,
             if (unit == "days") 1L else 0L, weights, M)
  # Spaltennamen wie bis 1.6.6 (benannte assets: Namen ab zwei Zeilen, wie vapply im frueheren Rueckfallzweig)
  dimnames(S) <- list(NULL, if (n > 1L && !is.null(names(assets))) names(assets) else unname(assets))
  S
}

# Regeltexte im gemeinsamen RExpr-Umfang (seit 1.6.4): Auswertung in einer Umgebung, die nur
# die Operatoren und Funktionen von RExpr (python/simlev/_r/rexpr.py, julia/src/r/rexpr.jl: _FUNS) sowie Variablen
# und Funktionen der aufrufenden Umgebung bis zur globalen kennt (nicht die Paketfunktionen des Suchpfads, wie
# Python/Julia die Funktionen der Sprache nicht kennen); nicht unterstuetzte Sprachmittel
# melden wie RExpr. Ergebnisse im Umfang unveraendert (dieselben R-Funktionen).
.e5_rexpr_ops <- c("(", "{", "if", "<-", "=", "!", "-", "+", "&&", "||", "&", "|", "==", "!=", "<", ">", "<=",
                   ">=", "*", "/", "^", "%%", "%/%", "%in%", ":", "[", "[[")
.e5_rexpr_funs <- c("logical", "integer", "numeric", "double", "character", "rep", "abs", "sqrt", "exp", "expm1",
                    "log1p", "log2", "log10", "sin", "cos", "tan", "tanh", "atan", "floor", "ceiling", "trunc",
                    "sign", "log", "round", "signif", "is.na", "is.nan", "is.finite", "is.infinite", "ifelse",
                    "pmin", "pmax", "min", "max", "sum", "mean", "median", "var", "sd", "quantile", "any", "all",
                    "length", "c", "nchar", "xor", "isTRUE", "isFALSE", "as.numeric", "as.double", "as.integer",
                    "as.logical", "as.character", "as.Date", "cumsum", "identity",
                    # seit 1.6.5: Reihenfunktionen wie in Python/Julia RExpr
                    "rev", "which", "seq_len", "cumprod", "cummax", "cummin", "diff", "head", "tail")
.e5_rexpr_unsup <- c("function", "for", "while", "repeat", "next", "break", "~", "?", "::", ":::", "<<-")
# Aufruf mit einem Ausdruck statt eines Namens als Funktion (z. B. (function(x) x)(1), stats::sd(x)): wie RExpr
# "attempt to apply non-function" beim Auswerten
.e5_rexpr_cplx <- function(e) is.complex(e) || (is.call(e) && any(vapply(as.list(e), function(z) {
  if (missing(z)) FALSE else .e5_rexpr_cplx(z) }, TRUE)))
.e5_rexpr_rw <- function(e) {
  if (!is.call(e)) return(e)
  if (!is.symbol(e[[1L]])) {
    # seit 1.6.5: 'function'/'\\(' bzw. '::'/':::' im Funktionsteil (ohne Klammern) mit derselben
    # Meldung wie ohne Aufruf (wie Python/Julia), sonst "attempt to apply non-function"
    h <- e[[1L]]
    while (is.call(h) && identical(h[[1L]], as.name("(")) && length(h) > 1L) h <- h[[2L]]
    if (is.call(h) && is.symbol(h[[1L]]) && as.character(h[[1L]]) %in% c("function", "::", ":::"))
      return(call(as.character(h[[1L]])))
    return(quote(.e5_callx()))
  }
  for (i in seq_along(e)[-1L]) if (is.call(e[[i]])) e[[i]] <- .e5_rexpr_rw(e[[i]])
  e
}
# Tiefe des Aufrufbaums (seit 1.6.4): Aufruf 1 + Tiefe des tiefsten Elements (auch der Funktion),
# Namen und Konstanten 0, Paarlisten (Formale) ohne eigene Ebene; bricht ueber 200 ab (gleiche Zaehlung wie RExpr)
.sp_rexpr_depth <- function(e, d = 0L) {
  if (is.call(e)) d <- d + 1L
  else if (!(is.pairlist(e) && !is.null(e))) return(d)
  if (d > 200L) return(d)
  max(d, vapply(as.list(e), function(z) if (missing(z)) 0L else .sp_rexpr_depth(z, d), 0L))
}
.e5_rexpr_parse <- function(w) {
  # seit 1.6.4: hoechstens 200 Ebenen wie RExpr; der Parser von R meldet sehr tiefe Ketten
  # (ab einigen tausend Ebenen) als "out of memory while parsing", RExpr schon ab 201 die Tiefe
  ex <- tryCatch(parse(text = w, keep.source = FALSE), error = function(e) {
    # useBytes: die Meldung von parse() kann ungueltiges UTF-8 enthalten (bis 1.6.4 zusaetzlich die Warnung "input
    # string 1 is invalid in this locale")
    if (grepl("out of memory while parsing", conditionMessage(e), fixed = TRUE, useBytes = TRUE)) chk_stop("sp.rexpr_tiefe", 200L)
    # seit 1.6.6 ohne die Zeilenangabe bei "invalid \u{xxxx} sequence": R 4.3.3 nennt dort eine zufaellige Zahl
    msg <- sub("^(invalid \\\\u\\{xxxx\\} sequence)[[:space:]]*\\(line [^)]*\\)", "\\1", conditionMessage(e),
               useBytes = TRUE)
    e$message <- .e5_parse_ctx(msg, w)
    stop(e)
  })
  if (any(vapply(as.list(ex), function(z) .sp_rexpr_depth(z) > 200L, TRUE))) chk_stop("sp.rexpr_tiefe", 200L)
  # komplexe Zahlen (1i, NA_complex_) wie RExpr schon beim Zerlegen abgelehnt (seit 1.6.4)
  if (any(vapply(as.list(ex), .e5_rexpr_cplx, TRUE)))
    chk_stop("b2b.m_e5_rexpr_parse")
  for (i in seq_along(ex)) ex[[i]] <- .e5_rexpr_rw(ex[[i]])
  ex
}
# Fehler beim Zerlegen oder Auswerten eines Ausdrucks als Text (seit 1.6.7): Paketmeldung mit Funktion, Regelnummer
# (regel_text) bzw. ohne (ausdruck_text), dem Ausdruck (Elemente mit Zeilenumbruch verbunden) und der Ursache; gleiche
# Regel in python/simlev/tactical.py (_regel_fang) und julia/src/tactical.jl (_regel_fang)
.regel_fang <- function(expr, fn, w, i = NULL) {
  tryCatch(expr, error = function(e) {
    txt <- paste(w, collapse = "\n")
    if (is.null(i)) chk_stop("ausdruck_text", fn, txt, conditionMessage(e))
    else chk_stop("regel_text", fn, as.integer(i), txt, conditionMessage(e))
  })
}
# Kontext eines Syntaxfehlers (seit 1.6.6 fuer jede Textlaenge; gleiche Regel in RExpr von Python und Julia): die
# Meldung zeigt die Fehlerzeile bis zur Fehlerstelle, gekuerzt auf die letzten 80 Zeichen (Tabulator als ein
# Leerzeichen), und das Zeichen ^ dahinter; eine Zeile hinter dem Text ist leer. Bis 1.6.5 bei Texten bis 256 Bytes
# der Kontext des Parsers von R (zwei Zeilen, je hoechstens 192 Bytes, Schnitt mitten in einem UTF-8-Zeichen moeglich).
.e5_parse_ctx <- function(msg, w) {
  m <- regmatches(msg, regexec("^<text>:([0-9]+):([0-9]+): ([^\n]*)", msg, useBytes = TRUE))[[1]]
  if (length(m) != 4L) return(msg)
  ln <- as.integer(m[2]); cl <- as.integer(m[3])
  lines <- strsplit(w, "\n", fixed = FALSE)[[1]]
  cur <- if (ln >= 1L && ln <= length(lines)) strsplit(lines[ln], "")[[1]] else character(0)
  col <- 0L; k <- 0L                                   # Spalte wie der Zerleger: +1 je Zeichen, Tabulator auf Vielfache von 8
  while (col < cl && k < length(cur)) { k <- k + 1L; col <- col + 1L; if (cur[k] == "\t") col <- bitwAnd(col + 7L, bitwNot(7L)) }
  pre <- paste(cur[seq_len(k)], collapse = "")
  sh <- gsub("\t", " ", pre); if (nchar(sh) > 80L) sh <- substr(sh, nchar(sh) - 79L, nchar(sh))
  hd <- sprintf("%d: ", ln)
  sprintf("<text>:%d:%d: %s\n%s%s\n%s", ln, cl, m[4], hd, sh, formatC("^", width = nchar(hd) + nchar(sh) + 1L))
}
# Spalten von data fuer Regeltexte (seit 1.6.4): bei gleichem Namen die erste (wie eval mit einem data.frame);
# Listen- und komplexe Spalten kann RExpr nicht darstellen, ihr Zugriff ist in allen drei Sprachen ein Fehler
.sp_rexpr_data <- function(data, rx) {
  data <- data[!duplicated(names(data))]
  bad <- vapply(data, function(v) is.list(v) || is.complex(v), TRUE)
  if (!any(bad)) return(data)
  e <- list2env(as.list(data)[!bad], parent = rx)
  for (nm in names(data)[bad])
    makeActiveBinding(nm, local({ k <- nm; function() chk_stop("sp.rexpr_spalte", k) }), e)
  e
}
# Vektorlängen in Regeltexten höchstens 1e8 wie RExpr (seit 1.6.4): ":", rep() und
# logical()/integer()/numeric()/double()/character() prüfen die Ergebnislänge vor dem Aufruf der Basisfunktion; Fälle,
# die R selbst ablehnt (NA, Inf, negative Werte, falsche Längen), gehen unverändert an R
.sp_rexpr_maxlen <- 1e8
.sp_rexpr_len_stop <- function() chk_stop("sp.rexpr_laenge", "100000000")
.sp_rexpr_num1 <- function(v) if ((is.numeric(v) || is.logical(v) || is.character(v)) && length(v) >= 1L && !is.object(v))
  suppressWarnings(as.numeric(v[[1L]])) else NA_real_
.sp_rexpr_colon <- function(e1, e2) {
  a <- .sp_rexpr_num1(e1); b <- .sp_rexpr_num1(e2)
  if (is.finite(a) && is.finite(b) && abs(b - a) < 4.503599627370496e15 &&
      floor(abs(b - a) + 1 + 1.1920928955078125e-07) > .sp_rexpr_maxlen) .sp_rexpr_len_stop()
  .Primitive(":")(e1, e2)
}
.sp_rexpr_rep_len <- function(lx, times = 1, length.out = NA, each = 1) {
  num <- function(v) if ((is.numeric(v) || is.logical(v) || is.character(v)) && length(v) && !is.object(v))
                       suppressWarnings(as.numeric(v)) else NA_real_
  lo <- num(length.out)[1L]
  if (is.finite(lo)) return(max(trunc(lo), 0))
  e <- num(each)[1L]
  e <- if (is.finite(e)) trunc(e) else 1
  if (e < 0) return(0)
  t <- num(times)
  if (!length(t) || anyNA(t) || !all(t > -1 & t < 4503599627370497)) return(0)
  if (length(t) == 1L) lx * e * trunc(t) else if (length(t) == lx * e) sum(trunc(t)) else 0
}
.sp_rexpr_rep <- function(x, ...) {
  n <- tryCatch(.sp_rexpr_rep_len(length(x), ...), error = function(e) 0)
  if (n > .sp_rexpr_maxlen) .sp_rexpr_len_stop()
  .Primitive("rep")(x, ...)
}
.sp_rexpr_vec <- function(f) {
  force(f)
  function(length = 0L) {
    n <- .sp_rexpr_num1(length)
    if (base::length(length) == 1L && is.finite(n) && n >= 0 && trunc(n) > .sp_rexpr_maxlen) .sp_rexpr_len_stop()
    f(length)
  }
}
# as.Date in Regeltexten (seit 1.6.7): %z und %s in UTC wie RExpr in Python und Julia (bis 1.6.6 wie R in der
# Systemzeitzone); die Zeitzone gilt nur waehrend des Aufrufs
.sp_rexpr_asdate <- function(x, ...) {
  alt <- Sys.getenv("TZ", unset = NA)
  Sys.setenv(TZ = "UTC")
  on.exit(if (is.na(alt)) Sys.unsetenv("TZ") else Sys.setenv(TZ = alt), add = TRUE)
  as.Date(x, ...)
}
.e5_rexpr_env <- function(env) {
  ev <- new.env(parent = emptyenv())
  e <- env
  repeat {                                   # aufrufende Umgebung bis einschliesslich der globalen
    if (identical(e, emptyenv()) || isNamespace(e) || identical(e, baseenv())) break
    for (nm in ls(e, all.names = TRUE)) if (!exists(nm, envir = ev, inherits = FALSE)) {
      v <- tryCatch(get(nm, envir = e), error = function(err) NULL)   # auch selbst zugewiesene Funktionen
      if (!is.null(v)) assign(nm, v, envir = ev)
    }
    if (identical(e, globalenv())) break
    e <- parent.env(e)
  }
  for (nm in c("T", "F", "pi", "letters", "LETTERS", "month.name", "month.abb"))
    if (!exists(nm, envir = ev, inherits = FALSE)) assign(nm, get(nm, envir = baseenv()), envir = ev)
  for (nm in c(.e5_rexpr_ops, .e5_rexpr_funs))
    assign(nm, if (nm %in% c("median", "var", "sd", "quantile")) getExportedValue("stats", nm)
               else if (nm %in% c("head", "tail")) getExportedValue("utils", nm) else get(nm, envir = baseenv()),
           envir = ev)
  # seq_len mit der Längengrenze 1e8 wie RExpr (seit 1.6.5; Argumentabgleich der Primitive bleibt)
  assign("seq_len", function(...) {
    a <- list(...)
    if (length(a) == 1L) { n <- .sp_rexpr_num1(a[[1L]])
      if (is.finite(n) && n >= 0 && trunc(n) > .sp_rexpr_maxlen) .sp_rexpr_len_stop() }
    .Primitive("seq_len")(...)
  }, envir = ev)
  assign(":", .sp_rexpr_colon, envir = ev)   # seit 1.6.4 mit Längengrenze
  assign("as.Date", .sp_rexpr_asdate, envir = ev)   # seit 1.6.7 %z/%s in UTC
  assign("rep", .sp_rexpr_rep, envir = ev)
  for (nm in c("logical", "integer", "numeric", "double", "character"))
    assign(nm, .sp_rexpr_vec(get(nm, envir = baseenv())), envir = ev)
  for (nm in .e5_rexpr_unsup)
    assign(nm, local({ f <- nm; function(...) chk_stop("b2b.m_e5_rexpr_env", f) }),
           envir = ev)
  assign(".e5_callx", function() stop("attempt to apply non-function", call. = FALSE), envir = ev)
  assign("$", function(x, name) {   # seit 1.6.4 wie R und RExpr: NULL$x ist NULL
    if (is.null(x)) return(NULL)
    stop("$ operator is invalid for atomic vectors", call. = FALSE) }, envir = ev)
  assign("@", function(object, name) stop(sprintf("no applicable method for `@` applied to an object of class \"%s\"",
                                                  class(object)[1]), call. = FALSE), envir = ev)
  ev
}

# Regeltexte und Handelstage (seit 1.6.6): reine Vergleiche und elementweise Rechnungen gelten Zeile fuer Zeile (wie bis
# 1.6.5); nur Teilausdruecke, die ueber mehrere Zeilen rechnen (Lauf-, Fenster- und Sammelfunktionen wie cummax,
# cumsum, mean, diff, Indizes wie A[-length(A)], eigene Funktionen), laufen auf den gemeinsamen Handelstagen der
# Zahlenspalten, die in ihnen stehen (Kern trading_mask, Modus "auto", wie .dep_trading); ihr Ergebnis gilt bis zum
# naechsten dieser Handelstage fort (vor dem ersten NA). Gleiche Regel in python/simlev/tactical.py und
# julia/src/tactical.jl.
.rule_ew <- c("(", "{", "if", "<-", "=", "!", "-", "+", "&&", "||", "&", "|", "==", "!=", "<", ">", "<=", ">=", "*",
              "/", "^", "%%", "%/%", "%in%", "abs", "sqrt", "exp", "expm1", "log1p", "log2", "log10", "sin", "cos",
              "tan", "tanh", "atan", "floor", "ceiling", "trunc", "sign", "log", "round", "signif", "is.na", "is.nan",
              "is.finite", "is.infinite", "ifelse", "pmin", "pmax", "nchar", "xor", "isTRUE", "isFALSE", "as.numeric",
              "as.double", "as.integer", "as.logical", "as.character", "as.Date", "identity")
# Sammelfunktionen eines Regeltexts: ihr Ergebnis gilt als ein Wert fuer alle Zeilen (seit 1.6.7 auch bei genau einem
# Handelstag; bis 1.6.6 dort als Wert je Tag ab diesem Tag)
.rule_sammel <- c("sum", "mean", "median", "var", "sd", "min", "max", "quantile", "any", "all", "length")
# Teilausdruck e[[1]] auf den Zeilen K: Spalten vs (aktueller Wert der Auswertung, Laenge n) auf K beschraenkt; Ergebnis
# der Laenge sum(K) auf alle Zeilen fortgeschrieben (nicht bei einer Sammelfunktion)
.rule_win <- function(e, K, vs, n) {
  pf <- parent.frame()
  ev <- new.env(parent = pf)
  for (v in vs) {
    x <- get(v, envir = pf)
    if (length(x) == n && is.null(dim(x))) assign(v, x[K], envir = ev)
  }
  r <- eval(e[[1L]], ev)
  if (is.call(e[[1L]]) && is.symbol(e[[1L]][[1L]]) && as.character(e[[1L]][[1L]]) %in% .rule_sammel) return(r)
  # seit 1.6.7 Zahl der Zeilen und Zeile je Tag im Kern (research_vec op 62 Art 2: cumsum(K), 0 als NA)
  o <- .tsp_rv(2, K, NULL, n + 1L)
  if (o[1L] < n && length(r) == o[1L]) r <- r[o[-1L]]
  r
}
# Ausdruck vorbereiten: Teilausdruecke ueber mehrere Zeilen mit .rule_win umhuellen; Ergebnis list(ex, K) mit K =
# Handelstage des ganzen Ausdrucks, wenn er selbst so ein Teilausdruck ist (fuer die Laengenmeldung), sonst NULL
.rule_prep <- function(data, ex) {
  n <- nrow(data)
  cols <- unique(names(data))
  num <- setdiff(cols, "date")
  num <- num[vapply(num, function(v) { z <- data[[v]]; is.numeric(z) && is.null(dim(z)) }, TRUE)]
  if (!n || !length(num)) return(list(ex = ex, K = NULL))
  day <- NULL; cache <- list()
  maske <- function(vs) {
    key <- paste(sort(vs), collapse = "\r")
    if (is.null(cache[[key]])) {
      if (is.null(day)) day <<- as.numeric(.to_date(data$date, "date"))
      cache[[key]] <<- list(K = .dep_trading(data, vs, day))
    }
    cache[[key]]$K
  }
  top <- NULL
  walk <- function(e, oben) {
    if (!is.call(e)) return(e)
    h <- e[[1L]]
    if (is.symbol(h) && as.character(h) %in% .rule_ew) {
      nm <- as.character(h)
      idx <- seq_along(e)[-1L]
      if (nm %in% c("<-", "=")) idx <- idx[-1L]               # Ziel einer Zuweisung bleibt
      for (i in idx) if (!is.symbol(e[[i]]) && is.call(e[[i]])) e[[i]] <- walk(e[[i]], FALSE)
      return(e)
    }
    av <- all.vars(e)
    vs <- intersect(av, num)
    if (!length(vs)) return(e)
    K <- maske(vs)
    if (all(K)) return(e)
    if (oben) top <<- K
    as.call(list(.rule_win, list(e), K, intersect(av, cols), n))   # Ausdruck als Listenelement (kein quote im RExpr-Umfang)
  }
  ex <- walk(ex, TRUE)
  list(ex = ex, K = top)
}

#' Regelbasierte taktische Allokation
#'
#' Geordnete Bedingungen waehlen je Tag ein Zielportfolio; die erste
#' zutreffende Regel gewinnt, sonst gilt \code{default}. Bedingungen sind
#' logische Vektoren, Ausdruecke als Zeichenkette (ausgewertet in
#' \code{data}, z. B. \code{"inflation > 3"}) oder Signale aus den
#' Signal-Bausteinen (\code{list(buy, sell)}, als Zustand mit Hysterese).
#'
#' Entschieden wird in jeder Zeile (kein Rhythmus); das Zielgewicht gilt als
#' nach Schluss des Tages bekannt. Gehandelt wird erst in
#' [tactical_simulation()], dort mit Verzoegerung \code{lag} und optionalem
#' Pflegerhythmus \code{rebalance}. Gewichte werden je Zeile auf die Summe 1
#' normiert (negative Werte als 0); Anlagen, die nur in anderen Regeln
#' vorkommen, erhalten 0.
#'
#' @param data data.frame mit Spalte \code{date} (und den in Bedingungen
#'   verwendeten Spalten, z. B. aus [series_align_macro()]).
#' @param rules Liste von Regeln \code{list(when = ..., weights = c(A = 0.6,
#'   B = 0.4))}, in Prioritaetsreihenfolge. \code{when}: logischer Vektor
#'   der Laenge \code{nrow(data)}, Zeichenkette mit einem R-Ausdruck
#'   (ausgewertet in \code{data}, dann in der aufrufenden Umgebung) oder
#'   \code{list(buy, sell)} (wird mit [signal_state()] in einen Zustand
#'   uebersetzt); NA gilt als \code{FALSE}. \code{weights}: benannter
#'   Vektor Kursspalte -> Gewicht als Anteil.
#'   Seit 1.6.4 je Regel nur die Felder when und weights; Gewichte endlich und >= 0.
#'   Seit 1.6.4 ist \code{when} auch eine Funktion von \code{data} (Ergebnis logischer Vektor
#'   der Laenge \code{nrow(data)}), und Regeltexte gelten in R, Python und Julia gleich im
#'   gemeinsamen Umfang: Spalten von \code{data}, Variablen und eigene Funktionen der aufrufenden
#'   Umgebung (bis zur globalen, nicht die Funktionen geladener Pakete), Operatoren, \code{if} und
#'   die Funktionen abs, all, any, as.character, as.Date, as.double, as.integer, as.logical,
#'   as.numeric, atan, c, ceiling, character, cos, cumsum, double, exp, expm1, floor, identity,
#'   ifelse, integer, is.finite, is.infinite, is.na, is.nan, isFALSE, isTRUE, length, log, log10,
#'   log1p, log2, logical, max, mean, median, min, nchar, numeric, pmax, pmin, quantile, rep, round,
#'   sd, sign, signif, sin, sqrt, sum, tan, tanh, trunc, var, xor; anderes (z. B. \code{function},
#'   \code{::}, Paketfunktionen) ist ein Fehler.
#'   Fehlende Werte sind ein Zustand: Ergebnisse von SimLev enthalten NA, nie NaN; \code{is.nan()} ist dafuer
#'   FALSE und unterscheidet nicht mehr zwischen NA und NaN (bis 1.6.6 schon), \code{is.na()} erkennt jeden fehlenden Wert.
#'   Eine Sammelfunktion (mean, median, sd, var, quantile, min, max, sum, any, all, length) ergibt
#'   seit 1.7.0 einen Wert fuer alle Zeilen, auch wenn ihre Spalten genau einen Handelstag haben
#'   (bis 1.6.6 galt er dann erst ab diesem Tag, davor NA). Seit 1.7.0 nennt ein Fehler beim
#'   Zerlegen oder Auswerten eines Regeltexts Funktion, Regelnummer und Ausdruck
#'   (\dQuote{tactical_rules: Regel 2, Ausdruck 'Z > 1': object 'Z' not found}).
#' @param default Benannter Gewichtsvektor (Anteile) fuer Zeilen, in denen
#'   keine Regel zutrifft.
#' @return \code{SimLevWeights}: data.frame mit \code{date} und je Anlage
#'   einer Spalte Zielgewicht (Anteil, Zeilensumme 1), mit Attributen
#'   \code{regime} (Nummer der aktiven Regel je Zeile, 0 = \code{default})
#'   und \code{source}. \code{print()} zeigt Mittel, Minimum, Maximum und
#'   letztes Gewicht in Prozent sowie die Zahl der Wechsel, \code{plot()}
#'   die Gewichte als gestapelte Flaechen.
#' @seealso [tactical_simulation()], [signals], [series_align_macro()],
#'   [tactical_blend()]
#' @examples
#' set.seed(1)
#' d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = 500))
#' d$A <- 100 * cumprod(1 + rnorm(500, 3e-4, 0.01)); d$B <- 100 * cumprod(1 + rnorm(500, 1e-4, 0.003))
#' w <- tactical_rules(d, list(list(when = signal_sma(d$A, 200), weights = c(A = 1))),
#'                     default = c(B = 1))
#' table(attr(w, "regime"))
#' @export
tactical_rules <- function(data, rules, default) {
  fn <- "tactical_rules"
  data <- .sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
  .e5_data_dates(data, fn, "date")                        # seit 1.6.4
  n <- nrow(data); env <- parent.frame()
  if (!is.list(rules) || is.data.frame(rules)) chk_stop("liste", fn, "rules")   # leere Liste: nur default
  for (i in seq_along(rules)) {
    r <- rules[[i]]
    if (!is.list(r) || is.data.frame(r) || is.null(names(r)) || !all(c("when", "weights") %in% names(r))) chk_stop("e5.regel", fn, i)
    bad <- setdiff(names(r), c("when", "weights"))
    if (length(bad)) chk_stop("e5.regel_feld", fn, bad[1], i)
    .e5_weights(r$weights, fn, sprintf("rules[[%d]]$weights", i))
    w <- r$when
    if (is.list(w)) .e5_signal(w, fn, i)
    else if (!(is.function(w) ||                          # Funktion von data (seit 1.6.4)
               (is.character(w) && length(w) >= 1L) ||   # Text: je Element ein Ausdruck (seit 1.6.3)
               ((is.logical(w) || (is.numeric(w) && !is.factor(w) && all(is.na(w) | w == 0 | w == 1))) && is.null(dim(w)))))
      chk_stop("e5.when", fn, i)
  }
  .e5_weights(default, fn, "default")
  assets <- unique(c(unlist(lapply(rules, function(r) names(r$weights))), names(default)))
  rx <- if (any(vapply(rules, function(r) is.character(r$when), TRUE))) .e5_rexpr_env(env)
  # seit 1.6.5: je Regel genau ein Ausdruck (bis 1.6.4 galt still der letzte); das
  # Ergebnis eines Ausdrucks oder einer Funktion wird wie ein Vektor geprueft (logisch oder 0/1, NA erlaubt; bis 1.6.4
  # zaehlte jede Zahl ungleich 0 als wahr und Text als falsch); Laengenmeldung mit Regel und beiden Laengen
  cond <- vapply(seq_along(rules), function(i) {
    w <- rules[[i]]$when
    K <- NULL
    v <- if (is.character(w)) {
           # seit 1.6.7: Fehler beim Zerlegen und Auswerten mit Funktion, Regel und Ausdruck (Meldung regel_text)
           ex <- .regel_fang(.e5_rexpr_parse(w), fn, w, i)
           if (length(ex) != 1L) chk_stop("b2.when_mehrere", fn, i)
           # seit 1.6.6: Teilausdruecke ueber mehrere Zeilen auf Handelstagen (.rule_prep), Vergleiche zeilenweise
           .regel_fang({
             pr <- .rule_prep(data, ex[[1L]])
             K <- pr$K
             eval(pr$ex, .sp_rexpr_data(data, rx), rx)   # RExpr-Umfang (seit 1.6.4)
           }, fn, w, i)
         } else if (is.function(w)) w(data)
         else if (is.list(w) && !is.null(w$buy)) signal_state(w) else w
    if (is.character(w) || is.function(w)) {
      if (!((is.logical(v) || (is.numeric(v) && !is.factor(v) && all(is.na(v) | v == 0 | v == 1))) && is.null(dim(v))))
        chk_stop("e5.when", fn, i)
    }
    v <- as.logical(v); v[is.na(v)] <- FALSE
    # Laengenmeldung: rechnet der ganze Ausdruck ueber mehrere Zeilen auf Handelstagen, mit deren Zahl
    if (length(v) != n) chk_stop(if (is.null(K)) "b2.when_laenge" else "m2.when_laenge_hdl", fn, i, length(v),
                                 if (is.null(K)) n else sum(K))
    v
  }, logical(n))
  if (!is.matrix(cond)) cond <- matrix(cond, nrow = n)
  # erste Regel mit TRUE je Zeile, sonst 0; seit 1.6.7 im Kern (sl_tac_regime, core/slc_tac.cpp)
  vec <- function(w) { v <- stats::setNames(rep(0, length(assets)), assets); v[names(w)] <- w; v }
  P <- rbind(vec(default), do.call(rbind, lapply(rules, function(r) vec(r$weights))))
  storage.mode(cond) <- "double"; storage.mode(P) <- "double"
  r <- .Call(C_sl_tac_regime, cond, P)
  W <- r$W; colnames(W) <- colnames(P)
  out <- .as_weights(data$date, W, "rules")
  attr(out, "regime") <- r$regime
  out
}

# Schwankung einer Anlage fuer tactical_rotation(weighting = "inverse_vol") (seit 1.6.6): Wurzel des
# Mittels der quadrierten Log-Renditen der letzten n Handelstage, je Zeile (Nicht-Handelstage mit dem Vorwert, vor dem
# ersten vollen Fenster NA); mindestens sqrt(1e-12). Handelstage wie die Indikatoren (Kern trading_mask, Modus "auto":
# Attribut filled der Tabelle, sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag) mit endlichem Log-Kurs; Rendite = Log-Kurs minus Log-Kurs
# des vorigen solchen Tages; Fenster ueber die Renditen im Kern der Indikatoren (indicator_rolling, stat = "mean").
# Seit 1.6.7 "endlicher Log-Kurs" als Regel "positiv" der Maske (Kurs endlich und > 0) und die Rechnung im Kern (rot_vol,
# core/indicator_signal.h); die Warnung von log() bei negativem Kurs aus dem Zaehler des Kerns
.rot_vol <- function(data, a, day, n) {
  x <- as.numeric(data[[a]])
  mk <- .Call(C_ind_mask, x, .ind_filled(data, a, day), day, .IND_MASK[["auto"]], .HANDEL[["positiv"]])
  r <- .Call(C_ind_rotvol, x, mk$mask, as.integer(n))
  if (r$neg > 0) warning(simpleWarning("NaNs produced", quote(log(x))))
  r$vol
}

#' Momentum-Rotation, Dual Momentum und Canary-Schutz
#'
#' An jedem Entscheidungstermin (Periodenende) werden die Anlagen nach ihrem
#' Momentum-Score sortiert und die besten \code{top} gehalten.
#' \itemize{
#'   \item \strong{Absolutes Momentum} (\code{absolute = TRUE}, Dual Momentum
#'     angelehnt an Antonacci): Ein gewaehlter Platz mit negativem Score geht an
#'     die beste sichere Anlage aus \code{safe}. Der Filter prueft Score < 0,
#'     also die Rendite gegen null; bei Antonacci ist es die Ueberrendite ueber
#'     Treasury Bills.
#'   \item \strong{Canary/Breite} (\code{canary}, Keller & Keuning): Bei
#'     \eqn{b} Canary-Anlagen mit negativem Score geht der Anteil
#'     \eqn{\min(1, b / B)} an die sichere Anlage (\eqn{B} = \code{breadth}).
#' }
#'
#' Entscheidungstermine sind (seit 1.7.0) die letzten Handelstage, an denen mindestens eine Anlage aus
#' \code{assets}, \code{safe} und \code{canary} handelt (bis 1.6.6 die letzten Zeilen, in
#' Kalendertabellen oft ein Wochenende), jeder Periode
#' von \code{every}, ab dem ersten Termin, an dem mindestens \code{top}
#' Anlagen einen Score haben. Das Zielgewicht gilt ab dem Termin bis zum
#' naechsten; davor liegt alles in \code{safe[1]} (ohne \code{safe} in
#' \code{assets[1]}). \code{every} legt nur den Entscheidungsrhythmus fest;
#' gehandelt wird in [tactical_simulation()] (Verzoegerung \code{lag},
#' Pflegerhythmus \code{rebalance}). Die Rueckblicke der Scores zaehlen Kalendermonate vom
#' Entscheidungstag zum selben Monatstag (wie [momentum_score()]), nicht von Monatsende zu
#' Monatsende: ein Termin am Freitag, dem 29., blickt auf den 29. des Vormonats.
#'
#' @param data data.frame mit Spalte \code{date} (Klasse Date) und
#'   Kursspalten (Niveaus) aller Anlagen aus \code{assets}, \code{safe} und
#'   \code{canary}.
#' @param assets Zeichenvektor der Risikoanlagen fuer die Rotation.
#' @param top Anzahl gehaltener Anlagen (Standard 1; 1 bis Anzahl
#'   \code{assets}).
#'   Seit 1.6.4 ganze Zahl ohne Abschneiden.
#' @param safe Zeichenvektor der sicheren Anlage(n); bei mehreren wird die
#'   mit dem besten Score gewaehlt. Pflicht, wenn \code{absolute = TRUE}
#'   (Standard) oder \code{canary} gesetzt ist (sonst Fehler).
#' @param absolute Logisch: absoluten Momentum-Filter anwenden (Standard
#'   \code{TRUE}; Score < 0 => sichere Anlage).
#' @param canary Optional Zeichenvektor der Canary-Anlagen (Standard
#'   \code{NULL} = kein Canary-Schutz).
#' @param breadth Schutzschwelle \eqn{B} als Anzahl Anlagen (mindestens 1;
#'   Standard \code{NULL} = Anzahl Canary-Anlagen).
#'   Seit 1.6.4 ganze Zahl.
#' @param lookbacks,type Siehe [momentum_score()] (Rueckblicke in Monaten;
#'   \code{"average"} oder \code{"13612w"}).
#' @param every Entscheidungsrhythmus: \code{"month"} (Standard),
#'   \code{"week"} (ISO-Woche) oder \code{"quarter"}.
#' @param weighting Gewichtung der gewaehlten Anlagen: \code{"equal"}
#'   (Standard) oder \code{"inverse_vol"} (umgekehrt proportional zur
#'   Wurzel der mittleren quadrierten Log-Renditen der letzten \code{vol_window}
#'   Handelstage der Anlage). Seit 1.6.6 zaehlen nur Handelstage
#'   je Anlage wie bei den Indikatoren (siehe \code{series_trading_days}):
#'   aufgefuellte Tage (Attribut \code{filled} der Tabelle aus
#'   \code{series_align}; ohne \code{filled} bei Kalendertagsdaten mit
#'   Sonntagszeilen Tage mit unveraendertem Kurs) und fehlende Kurse gehen nicht in
#'   die Schwankung ein; die Rendite eines Handelstags reicht bis zum vorigen
#'   Handelstag der Anlage. Die Termine liegen erst dort, wo jede gewaehlte Anlage
#'   ein volles Fenster hat; an anderen Zeilen gilt der Wert des letzten
#'   Handelstags. Bis 1.6.5 waren es die letzten 63 bzw. \code{vol_window} Zeilen
#'   mit Nullrenditen an aufgefuellten Tagen (bei Kalendertagsdaten eine um rund
#'   15 bis 20 Prozent zu kleine Schwankung) und Termine ab Zeile
#'   \code{vol_window}; bis 1.6.3 brach jeder Termin vor Zeile 63 ab.
#'   Die Schwankung ist hier eine realisierte Schwankung ohne Mittelwertabzug
#'   (Mittelwert 0 wie bei RiskMetrics) aus Log-Renditen eines kurzen Fensters je
#'   Anlage. \code{portfolio_optimize(method = "inverse_vol")} nimmt dagegen die
#'   Standardabweichung der einfachen Periodenrenditen mit Mittelwertabzug (die
#'   Diagonale der Kovarianz nach \code{cov}) ueber das ganze Fenster. Im
#'   Normalfall unterscheiden sich die Gewichte kaum (in Beispielen um weniger
#'   als einen Prozentpunkt); bei einer Anlage mit starkem Trend zaehlt der
#'   Trend hier als Schwankung, ihr Gewicht faellt dann deutlich kleiner aus.
#' @param vol_window Seit 1.6.5: Fenster der Schwankung fuer
#'   \code{weighting = "inverse_vol"} (ganze Zahl >= 2, Standard 63); seit 1.6.6
#'   in Handelstagsrenditen je Anlage (bis 1.6.5 in Zeilen).
#' @return \code{SimLevWeights} (data.frame mit \code{date} und
#'   Zielgewichten je Anlage aus \code{assets} und \code{safe}, Anteile) mit
#'   Attributen \code{scores} (Matrix der Momentum-Scores aller Anlagen je
#'   Zeile) und \code{decision_rows} (Zeilennummern der
#'   Entscheidungstermine).
#' @seealso [momentum_score()], [tactical_simulation()], [tactical_blend()]
#' @examples
#' set.seed(1); n <- 4 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' d$anleihen <- 100 * cumprod(1 + rnorm(n, 1e-4, 0.003))
#' d$geld <- 100 * cumprod(rep(1 + 0.01 / 365, n))
#' w <- tactical_rotation(d, assets = c("aktien", "anleihen"), safe = "geld")
#' w
#' head(attr(w, "scores")[attr(w, "decision_rows"), ], 3)
#' @references Antonacci, G. (2014), Dual Momentum Investing; Keller, W. J. &
#'   Keuning, J. W. (2018), Breadth Momentum and the Canary Universe: Defensive
#'   Asset Allocation (DAA), SSRN 3212862.
#' @section Canary-Anlagen ohne Score (seit 1.7.0):
#'   Eine Canary-Anlage ohne Score an einem Termin (etwa vor ihrem Kursbeginn oder vor dem laengsten Rueckblick)
#'   zaehlt dort als nicht negativ, also nicht als Warnsignal; eine Warnung nennt die Zahl solcher Termine und den
#'   ersten. Eine Canary-Spalte ganz ohne Kurs (kein endlicher Wert) ist ein Fehler.
#' @export
tactical_rotation <- function(data, assets, top = 1L, safe = NULL, absolute = TRUE, canary = NULL, breadth = NULL,
                              lookbacks = c(1, 3, 6, 12), type = c("average", "13612w"),
                              every = c("month", "week", "quarter"), weighting = c("equal", "inverse_vol"),
                              vol_window = 63L) {
  fn <- "tactical_rotation"
  .e5_choice(type, c("average", "13612w"), fn, "type")   # Pruefung (Meldung auswahl)
  type <- match.arg(type)
  .e5_choice(every, c("month", "week", "quarter"), fn, "every")   # Pruefung (Meldung auswahl)
  every <- match.arg(every)
  .e5_choice(weighting, c("equal", "inverse_vol"), fn, "weighting")   # Pruefung (Meldung auswahl)
  weighting <- match.arg(weighting)
  # seit 1.6.4: Datum, Namen, Wahrheitswert, ganze Zahlen; Meldungen ohne Eingabewert
  data <- .sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
  .e5_data_dates(data, fn, "momentum_score: data$date")
  .e5_names(assets, fn, "assets")
  .e5_names(safe, fn, "safe", null_ok = TRUE)
  .e5_names(canary, fn, "canary", null_ok = TRUE)
  chk_bool1(absolute, fn, "absolute")
  .e5_lookbacks(lookbacks, fn)
  if ((absolute || length(canary)) && !length(safe)) stop(chk_msg("m.tactical_rotation"))
  chk_int1(top, fn, "top", lo = 1)
  top <- as.integer(top)
  if (length(top) != 1L || is.na(top) || top < 1L || top > length(assets))
    stop(chk_msg("m.tactical_rotation_2", length(assets)))
  if (!is.null(breadth)) chk_int1(breadth, fn, "breadth", lo = 1)
  chk_int1(vol_window, fn, "vol_window", lo = 2, hi = 2147483647)   # seit 1.6.5
  vol_window <- as.integer(vol_window)
  if (length(canary) && !is.null(breadth) && (length(breadth) != 1L || is.na(breadth) || breadth < 1))
    stop(chk_msg("b2b.m_tactical_rotation"))
  allc <- unique(c(assets, safe, canary))
  # seit 1.6.7: eine Canary-Spalte ganz ohne Kurs ist ein Fehler (bis 1.6.6 zaehlte sie still als nicht negativ)
  leer <- canary[vapply(canary, function(a) a %in% names(data) && !any(is.finite(as.numeric(data[[a]]))), NA)]
  if (length(leer)) chk_stop("k.canary_leer", paste0("'", leer, "'", collapse = ", "))
  S <- momentum_score(data, allc, lookbacks, type)
  d <- .to_date(data$date, "data$date"); n <- length(d)
  # inverse_vol: Schwankung je Anlage ueber die letzten vol_window Handelstagsrenditen (seit 1.6.6;
  # bis 1.6.5 vol_window Zeilen mit Nullrenditen an aufgefuellten Tagen); Termine erst, wenn jede gewaehlte Anlage
  # ein volles Fenster hat (bis 1.6.5 ab Zeile vol_window; bis 1.6.3 Abbruch bei jedem frueheren Termin)
  vol <- NULL
  if (weighting == "inverse_vol") {
    day <- as.numeric(d)
    vol <- matrix(vapply(assets, function(a) .rot_vol(data, a, day, vol_window), numeric(n)), nrow = n,
                  dimnames = list(NULL, assets))
  }
  # seit 1.6.7 im Kern (sl_tac_rotation, core/slc_tac.cpp): Termine (letzte Zeile je Periode mit mindestens top
  # Scores), Auswahl stabil absteigend, Gewichte je Termin, Halten; seit 1.6.6 eigene Meldung, wenn kein Termin bleibt,
  # und Hinweis auf Termine, die nach dem ersten entfallen (dort gelten die Gewichte des vorigen Termins)
  out_assets <- unique(c(assets, safe))
  Sm <- as.matrix(S); storage.mode(Sm) <- "double"
  r <- .Call(C_sl_tac_rotation, as.numeric(d), .tac_unit(every), Sm, match(assets, allc), match(safe, allc),
             match(canary, allc), as.double(top), absolute, if (is.null(breadth)) NaN else as.double(breadth), vol,
             match(assets, out_assets), match(safe, out_assets), as.double(length(out_assets)),
             .tac_tage(data, allc, as.numeric(d)))   # seit 1.6.7 Termine am letzten Handelstag der Periode
  if (r$code == 1L) chk_stop("bs.rot_kein_termin", fn, vol_window, assets[r$los_asset])
  if (r$aus_n > 0) message(chk_msg("bs.rot_ausgelassen", fn, as.integer(r$aus_n), vol_window, format(d[r$aus_row]),
                                   assets[r$aus_asset]))
  if (r$code == 2L) stop(chk_msg("b2b.m_tactical_rotation_2"))
  # seit 1.6.7: Termine, an denen eine Canary-Anlage keinen Score hat (zaehlt dort als nicht negativ), mit Warnung
  if (r$can_n > 0) warning(chk_msg("k.canary_ohne", as.integer(r$can_n), length(r$rows), format(d[r$can_row])),
                           call. = FALSE)
  rows <- as.integer(r$rows)
  H <- r$H; colnames(H) <- out_assets
  out <- .as_weights(d, H, "rotation")
  attr(out, "scores") <- S; attr(out, "decision_rows") <- rows
  out
}

#' Zielvolatilitaet
#'
#' Skaliert den Risikoteil einer Gewichtsreihe so, dass die geschaetzte
#' Volatilitaet des Risikoportfolios dem Ziel entspricht; der Rest geht in
#' die sichere Anlage. Die Volatilitaet wird aus den Tagesrenditen der
#' Risikoanlagen mit den aktuellen Gewichten (seit 1.6.5 je Zeile mit den Gewichten dieser Zeile; Teiler n - 1) ueber \code{window} Zeilen mit
#' Kursbewegung geschaetzt (Tage ohne Bewegung, etwa Wochenenden, zaehlen
#' nicht).
#'
#' Der Risikoanteil (Exposure) ist \code{min(max_exposure, (target / 100) /
#' vol)} mit der geschaetzten Volatilitaet \code{vol} als Anteil p. a.; er
#' wird an den Terminen von \code{every} (seit 1.7.0 der letzte Handelstag der Periode, an dem eine
#' der Risikoanlagen oder \code{safe} handelt; bis 1.6.6 die letzte Zeile) neu gesetzt und bis zum
#' naechsten Termin gehalten. Vor dem
#' ersten Termin mit vollem Fenster ist der Risikoanteil 0 (alles in
#' \code{safe}); anders als bei [tactical_conditional_volatility()], wo vorher der
#' Grundanteil \code{base} gilt (hier gibt es keinen Grundanteil). \code{every} legt nur den Anpassungsrhythmus der
#' Zielgewichte fest; gehandelt wird in [tactical_simulation()].
#'
#' @param data data.frame mit Spalte \code{date} (Klasse Date) und
#'   Kursspalten (Niveaus) der Risikoanlagen und der sicheren Anlage.
#' @param weights Gewichte des Risikoportfolios: \code{SimLevWeights} (z. B.
#'   aus [tactical_rotation()]) oder benannter Gewichtsvektor (Anteile,
#'   statisch). Eine darin enthaltene sichere Anlage zaehlt nicht zum
#'   Risikoteil.
#' @param safe Name der Kursspalte der sicheren Anlage (Zeichenkette).
#' @param target Zielvolatilitaet in Prozent p. a. (10 = 10 %; Standard 10).
#'   Werte unter 1 ergeben eine Warnung (vermutlich als Anteil angegeben).
#' @param window Fensterlaenge der Volatilitaetsschaetzung in Zeilen mit
#'   Kursbewegung (Standard 63).
#'   Seit 1.6.4 ganze Zahl >= 2.
#' @param max_exposure Hoechster Risikoanteil als Anteil (Standard 1 = ohne
#'   Hebel; Werte > 1 sind nicht erlaubt, da die Engine keinen Kredit
#'   kennt).
#' @param every Anpassungsrhythmus des Risikoanteils: \code{"month"}
#'   (Standard), \code{"week"}, \code{"day"} oder \code{"quarter"}.
#' @param ppy Tage mit Kursbewegung je Jahr fuer die Annualisierung (seit 1.6.5 auch
#'   \code{"rolling"}: Tage mit Bewegung der letzten 365.25 Kalendertage je Zeile,
#'   im ersten Jahr der Daten deren Dichte).
#'   Standard \code{NULL} = aus den Daten ermittelt (Zahl der Tage mit
#'   Bewegung geteilt durch die Laenge des Zeitraums in Jahren, z. B. rund
#'   252 bei Boersentagen, 365 bei
#'   einem Index, der auch am Wochenende notiert).
#' @param risk Seit 1.6.5: Risikomass je Zeile, annualisiert
#'   mit \eqn{\sqrt{ppy}}: \code{"sd"} (Standard, Standardabweichung mit Teiler
#'   \eqn{n - 1}), \code{"downside"} (Abwaertsschwankung, Wurzel des mittleren
#'   quadrierten negativen Teils), \code{"lpm"} (unteres partielles Moment der Ordnung
#'   \code{lpm_order}, \eqn{(E[\max(-r, 0)^q])^{1/q}}), \code{"var"} (Value at Risk:
#'   \eqn{-r_{(k)}}, \eqn{k = \max(1, \lfloor\alpha w\rfloor)}) oder \code{"es"} (Expected
#'   Shortfall, EWMA-gefiltert: Residuen \eqn{z_s = r_s / \sigma_{s|s-1}} der letzten
#'   \code{window} Bewegungstage, Mittel der \eqn{k} kleinsten mal der aktuellen
#'   EWMA-Schwankung). \code{target} gilt dann fuer dieses Mass.
#' @param estimator \code{"window"} (Standard): die letzten \code{window} Tage mit
#'   Kursbewegung; \code{"ewma"}: exponentiell gewichtet mit \code{lambda}, Start mit
#'   dem Mittel der ersten 21 Bewegungstage, Mittelwert 0 (RiskMetrics); bei
#'   \code{risk = "var"} dann ebenfalls gefiltert wie \code{"es"}.
#' @param alpha Wahrscheinlichkeit fuer VaR und ES (Standard 0.05).
#' @param lpm_order Ordnung des unteren partiellen Moments (1 bis 4, Standard 1).
#' @param lambda Abklingfaktor der EWMA-Schaetzung (zwischen 0 und 1, Standard 0.94).
#' @param exponent Exponent \eqn{p} der Potenzregel
#'   \eqn{k = \min(k_{max}, \max(k_{min}, (\rho_0 / \rho)^p))} (Standard 1 wie bisher). \code{exponent = 2} entspricht der Hauptregel von Moreira & Muir (2017) (inverse Varianz, c / \eqn{\sigma^2}); der Standard 1 (inverse Volatilitaet, uebliches Volatilitaetsziel) ist deren Variante.
#' @param min_exposure Kleinster Risikoanteil (Standard 0; hoechstens
#'   \code{max_exposure}). Die Untergrenze gilt vor dem Polster
#'   \code{cushion} (das Polster kann den Anteil bis 0 senken) und erst ab dem
#'   ersten Termin.
#' @param risk_floor Boden der Risikoschaetzung als Anteil der Referenz
#'   \eqn{\rho_0} (z. B. 0.75: \eqn{\rho} zaehlt hoechstens bis \eqn{0.75 \rho_0} nach
#'   unten); \code{NULL} (Standard) = ohne.
#' @param reference Referenz \eqn{\rho_0}: \code{"fixed"} (Standard) =
#'   \code{target / 100}; \code{"median"} = Median der eigenen bisherigen Risikowerte
#'   je Zeile (expandierend, ab 63 Werten; \code{target} wird dann nicht
#'   verwendet).
#' @param cushion Drawdown-Polster: Tiefe \eqn{D} in Prozent (z. B. 30); der
#'   Risikoanteil wird mit \eqn{m = \min(1, \max(0, (D - DD)/(D (1 - DD))))}
#'   multipliziert, \eqn{DD} = Drawdown des Index des Risikoportfolios gegen sein Hoch
#'   der letzten \code{cushion_window} Bewegungstage. Das Polster wirkt nach
#'   \code{min_exposure} und kann den Anteil bis 0 senken. \code{NULL}
#'   (Standard) = ohne.
#' @param cushion_window Fenster des Hochs fuer \code{cushion} in Tagen mit
#'   Kursbewegung (Standard 252).
#' @param scope Seit 1.7.0: wofuer \code{target} gilt. \code{"risky"} (Standard, wie bisher) = fuer den Risikoteil (ein Anteil
#'   der sicheren Anlage in \code{weights} bleibt zusaetzlich in ihr); \code{"portfolio"} = fuer das Depot (Risikoteil
#'   je Zeile auf Summe 1, Risikoanteil \code{exposure}, Rest in \code{safe}).
#' @return \code{SimLevWeights} (data.frame mit \code{date} und
#'   Zielgewichten der Risikoanlagen und von \code{safe}, Anteile) mit
#'   Attributen \code{exposure} (Risikoanteil je Zeile, Anteil) und
#'   \code{volatility} (geschaetzte Volatilitaet des Risikoportfolios je
#'   Zeile, Anteil p. a., 0.15 = 15 %).
#' @seealso [tactical_conditional_volatility()], [tactical_simulation()],
#'   [tactical_blend()]
#' @examples
#' set.seed(1); n <- 4 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' d$anleihen <- 100 * cumprod(1 + rnorm(n, 1e-4, 0.003))
#' d$geld <- 100 * cumprod(rep(1 + 0.01 / 365, n))
#' tv <- tactical_target_volatility(d, c(aktien = 0.8, anleihen = 0.2), safe = "geld", target = 8)
#' tv
#' summary(attr(tv, "exposure"))
#' @references Moreira, A. & Muir, T. (2017), Volatility-Managed Portfolios,
#'   Journal of Finance 72(4).
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Risikoanlage ohne Schwankung (Standardabweichung der Renditen hoechstens 1e-10 je Periode, z. B. konstanter
#'   Kurs oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab; die sichere Anlage darf ohne Schwankung
#'   sein.
#' @section Ziel fuer den Risikoteil oder das Depot (seit 1.7.0):
#'   Das Ziel gilt standardmaessig (\code{scope = "risky"}) fuer den Risikoteil: Enthaelt \code{weights} einen Anteil
#'   der sicheren Anlage (z. B. 40 Prozent Geld), bleibt dieser Anteil dort, und die Volatilitaet des Depots liegt um
#'   ihn unter dem Ziel (mit 40 Prozent Geld etwa 6 statt 10 Prozent); bei einem festen Gewichtsvektor mit sicherer
#'   Anlage gibt es dazu einen Hinweis. Ebenso bei Gewichten aus \code{tactical_rotation()}, deren Plaetze teils in
#'   der sicheren Anlage liegen. Mit \code{scope = "portfolio"} gilt das Ziel fuer das Depot: der Risikoteil wird je
#'   Zeile auf die Summe 1 gebracht und mit dem Risikoanteil skaliert, die sichere Anlage erhaelt den Rest;
#'   \code{exposure} ist dann der Risikoanteil des Depots.
#' @export
tactical_target_volatility <- function(data, weights, safe, target = 10, window = 63L, max_exposure = 1,
                              every = c("month", "week", "day", "quarter"), ppy = NULL,
                              risk = c("sd", "downside", "es", "var", "lpm"), estimator = c("window", "ewma"),
                              alpha = 0.05, lpm_order = 1, lambda = 0.94, exponent = 1, min_exposure = 0,
                              risk_floor = NULL, reference = c("fixed", "median"), cushion = NULL,
                              cushion_window = 252L, scope = c("risky", "portfolio")) {
  fn <- "tactical_target_volatility"
  .e5_choice(every, c("month", "week", "day", "quarter"), fn, "every")   # Pruefung (Meldung auswahl)
  every <- match.arg(every)
  .e5_choice(scope, c("risky", "portfolio"), fn, "scope"); scope <- match.arg(scope)   # seit 1.6.7
  # seit 1.6.5: Risikomass, Schaetzer, Exponent, Boeden, Referenz, Polster
  .e5_choice(risk, c("sd", "downside", "es", "var", "lpm"), fn, "risk"); risk <- match.arg(risk)
  .e5_choice(estimator, c("window", "ewma"), fn, "estimator"); estimator <- match.arg(estimator)
  .e5_choice(reference, c("fixed", "median"), fn, "reference"); reference <- match.arg(reference)
  rolling <- identical(ppy, "rolling")
  data <- .sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
  .e5_risk_check(fn, data, weights, safe, window, if (rolling) NULL else ppy)    # seit 1.6.4
  chk_num1(target, fn, "target", lo = 0, lo_open = TRUE)
  chk_num1(max_exposure, fn, "max_exposure", lo = 0)
  if (max_exposure > 1) stop(chk_msg("b2b.m_tactical_target_volatili"))
  chk_num1(alpha, fn, "alpha", lo = 0, hi = 0.5, lo_open = TRUE)
  chk_num1(lpm_order, fn, "lpm_order", lo = 1, hi = 4)
  chk_num1(lambda, fn, "lambda", lo = 0, hi = 1, lo_open = TRUE, hi_open = TRUE)
  chk_num1(exponent, fn, "exponent", lo = 0)
  chk_num1(min_exposure, fn, "min_exposure", lo = 0, hi = max_exposure)
  chk_num1(risk_floor, fn, "risk_floor", lo = 0, lo_open = TRUE, null_ok = TRUE)
  chk_num1(cushion, fn, "cushion", lo = 0, hi = 100, lo_open = TRUE, hi_open = TRUE, null_ok = TRUE)
  chk_int1(cushion_window, fn, "cushion_window", lo = 1)
  chk_max(cushion_window, 2147483647, fn, "cushion_window")
  if (reference == "fixed" && target < 1)
    warning(chk_msg("m.target_klein", sprintf("%g", target)))
  # seit 1.6.7: fester Gewichtsvektor mit Anteil der sicheren Anlage -> Hinweis, dass das Ziel fuer den Risikoteil gilt
  if (scope == "risky" && !inherits(weights, "SimLevWeights") && safe %in% names(weights) && weights[[safe]] > 0)
    message(chk_msg("k.tv_safe", safe, chk_fmt(weights[[safe]])))
  meas <- switch(risk, sd = 0L, downside = 2L, lpm = 2L, var = 3L, es = 4L)
  q <- if (risk == "downside") 2 else lpm_order
  rv <- .risk_vol(data, weights, safe, window, if (rolling) "rolling" else ppy, meas, q, alpha,
                  if (estimator == "ewma") 1L else 0L, lambda)
  vol <- rv$vol
  # seit 1.6.7 im Kern (sl_tac_exposure_tv, core/slc_tac.cpp): Referenz rho0 fest target / 100 oder (reference =
  # "median") der expandierende Median der eigenen bisherigen Risikowerte je Zeile (ab 63 Werten), Termine, Potenzregel,
  # Grenzen, Drawdown-Polster am Index des Risikoportfolios, Halten (vor dem ersten Termin 0)
  r <- .Call(C_sl_tac_exposure_tv, as.numeric(rv$d), .tac_unit(every), vol, if (reference == "fixed") 0 else 1,
             as.double(target), as.double(rv$pr), if (is.null(cushion)) NaN else as.double(cushion),
             as.double(cushion_window), as.double(max_exposure), as.double(min_exposure), as.double(exponent),
             if (is.null(risk_floor)) NaN else as.double(risk_floor),
             .tac_tage(data, c(rv$risky, safe), as.numeric(rv$d)))   # seit 1.6.7 Termine am letzten Handelstag
  if (r$code == 1L) stop(chk_msg("b2b.m_tactical_target_volatili_2"))
  expo <- r$expo; ref <- r$ref; cm <- r$cm
  out <- .risk_weights(rv, expo, safe, "target_volatility", if (scope == "portfolio") 1L else 0L)
  attr(out, "exposure") <- expo; attr(out, "volatility") <- vol
  if (reference == "median") attr(out, "reference") <- ref
  if (!is.null(cm)) attr(out, "cushion") <- cm
  out
}

# Gemeinsame Pruefung der Volatilitaetssteuerung (seit 1.6.4): data mit Datum, weights (SimLevWeights oder
# benannte Gewichte), safe (eine Kursspalte), window ganze Zahl >= 2, ppy NULL oder Zahl > 0, Kursspalten numerisch
.e5_risk_check <- function(fn, data, weights, safe, window, ppy) {
  .e5_data_dates(data, fn, "data$date")
  if (!inherits(weights, "SimLevWeights")) {
    if (!is.numeric(weights) || is.null(names(weights))) stop(chk_msg("b2b.m_e5_risk_check"))
    .e5_weights(weights, fn, "weights")
  }
  chk_name1(safe, fn, "safe")
  chk_int1(window, fn, "window", lo = 2, hi = 2147483647)   # seit 1.6.5 mit Obergrenze
  chk_num1(ppy, fn, "ppy", lo = 0, lo_open = TRUE, null_ok = TRUE)
  .e5_numcols(data, intersect(c(setdiff(names(weights), "date"), safe), names(data)), fn)
  # seit 1.6.7: eine Risikoanlage ohne Schwankung (konstanter Kurs, Geldmarkt mit festem Zins) bricht mit dem
  # Spaltennamen ab; die sichere Anlage darf ohne Schwankung sein
  rk <- intersect(setdiff(names(weights), c("date", safe)), names(data))
  if (length(rk)) .flach_stop(fn, matrix(unlist(lapply(rk, function(a) as.numeric(data[[a]])), use.names = FALSE),
                                         nrow = nrow(data)), rk, kurse = TRUE)
  invisible(NULL)
}

#' Volatilitaet des Risikoportfolios (gemeinsam fuer Zielvolatilitaet und
#' bedingte Volatilitaetssteuerung)
#' @keywords internal
#' @noRd
# Seit 1.6.5: die Schaetzung jeder Zeile nutzt die Gewichte dieser
# Zeile ueber die letzten window Bewegungstage (bis 1.6.4 die Renditen des frueher gehaltenen Portfolios), sd mit
# Teiler n - 1 (bis 1.6.4 n); Rechnung im Kern (research_vec op 3). risk: Risikomass (Code des Kerns), est: 0 Fenster,
# 1 EWMA; ppy = "rolling": gleitende Annualisierung (Bewegungstage der letzten 365.25 Tage).
.risk_vol <- function(data, weights, safe, window, ppy, measure = 0L, q = 2, alpha = 0.05, est = 0L, lambda = 0.94) {
  d <- .to_date(data$date, "data$date"); n <- length(d)
  if (!inherits(weights, "SimLevWeights")) {
    if (!is.numeric(weights) || is.null(names(weights))) stop(chk_msg("b2b.m_e5_risk_check"))
    weights <- .as_weights(d, matrix(weights, n, length(weights), byrow = TRUE, dimnames = list(NULL, names(weights))), "static")
  }
  if (!safe %in% names(data)) stop(chk_msg("b2b.m_risk_vol", safe))
  risky <- setdiff(names(weights)[-1], safe)
  miss <- setdiff(risky, names(data))
  if (length(miss)) stop(chk_msg("m.risk_vol", paste(miss, collapse = ", ")))
  if (nrow(weights) != n || !identical(as.numeric(weights$date), as.numeric(d)))
    stop(chk_msg("b2b.m_risk_vol_2"))
  Wr <- as.matrix(weights[, risky, drop = FALSE])
  storage.mode(Wr) <- "double"
  rolling <- identical(ppy, "rolling")
  # seit 1.6.7 im Kern (sl_tac_risk_vol, core/slc_tac.cpp): Kurse fortgeschrieben (fuehrende NA bleiben), Renditen,
  # Gewichte je Zeile normiert, Portfoliorendite mit den Gewichten des Vortags, Bewegungstage (move), ppy aus den
  # Bewegungstagen, Risikomass je Zeile mit den Gewichten der Zeile (NA vor vollem Fenster)
  # seit 1.6.7 ppy aus den Handelstagen der Risikoanlagen (bis 1.6.6 aus den Bewegungstagen des gehaltenen Portfolios)
  r <- .Call(C_sl_tac_risk_vol, lapply(risky, function(a) as.numeric(data[[a]])), Wr, as.numeric(d), as.double(window),
             if (rolling) 2 else if (is.null(ppy)) 1 else 0, if (is.null(ppy) || rolling) NaN else as.double(ppy),
             as.double(measure), as.double(q), as.double(alpha), as.double(est), as.double(lambda),
             .tac_handel(data, risky, as.numeric(d)))
  if (r$code == 1L) stop("research_vec: Abmessungen passen nicht (op 3)", call. = FALSE)   # wie bis 1.6.6
  rs <- r$rs; pr <- r$pr; move <- r$move; ppy <- r$ppy; vol <- r$vol; vm <- r$vol_move
  if (!is.null(rn <- rownames(Wr))) { names(rs) <- rn; names(pr) <- names(move) <- c("", rn[-n]) }   # wie bis 1.6.6
  list(d = d, n = n, risky = risky, Wr = Wr, rs = rs, move = move, ppy = ppy, pr = pr,
       vol_move = vm, vol = vol)
}

# Handelstage der Taktik (seit 1.6.7; Termine, Entscheidungen und lag): eine Zeile zaehlt, wenn mindestens eine der
# Anlagen handelt (wie die Tage, an denen simulation() handelt; .tac_handel). Ohne Anlage in data NULL (alle Zeilen)
.tac_tage <- function(data, assets, day) {
  assets <- intersect(assets, names(data))
  if (!is.data.frame(data) || !length(assets)) return(NULL)
  .tac_handel(data, assets, day)
}

# Handelstage der Risikoanlagen (seit 1.6.7; Kern trading_mask: Attribut filled der Spalte, sonst Regel auto, Zeilen ohne
# Kurs zaehlen nicht): eine Zeile zaehlt, wenn mindestens eine Risikoanlage handelt
.tac_handel <- function(data, risky, day) {
  fm <- attr(data, "filled"); hd <- rep(FALSE, length(day))
  for (a in risky) {
    x <- as.numeric(data[[a]])
    f <- if (is.matrix(fm) && nrow(fm) == length(x) && a %in% colnames(fm)) as.logical(fm[, a]) %in% TRUE
    hd <- hd | as.logical(.Call(C_ind_mask, x, f, if (is.null(f)) day, .IND_MASK[[if (is.null(f)) "auto" else "filled"]],
                                .HANDEL[["wert"]])$mask)
  }
  hd
}

#' Risikoteil mit Exposure skalieren, Rest in die sichere Anlage
#' @keywords internal
#' @noRd
.risk_weights <- function(rv, expo, safe, source, regel = 0L) {
  Wr <- rv$Wr; storage.mode(Wr) <- "double"
  # seit 1.6.7 im Kern; regel 1 (scope = "portfolio"): Risikoteil je Zeile auf Summe 1, expo = Risikoanteil des Depots
  W <- .Call(C_sl_tac_risk_weights, Wr, as.double(rv$rs), as.double(expo), as.double(regel))
  dimnames(W) <- list(rownames(rv$Wr), c(rv$risky, safe))
  .as_weights(rv$d, W, source)
}

#' Bedingte Volatilitaetssteuerung
#'
#' Wie [tactical_target_volatility()], aber nur in extremen Volatilitaetsphasen: Liegt
#' die geschaetzte Volatilitaet des Risikoportfolios ueber ihrem
#' \code{upper}-Quantil, wird der Risikoanteil gesenkt, liegt sie unter dem
#' \code{lower}-Quantil, wird er erhoeht; dazwischen bleibt er beim
#' Grundanteil \code{base}. Das spart die meisten Umschichtungen (und damit
#' Steuern und Kosten) der staendigen Steuerung (Bongaerts, Kang & van Dijk
#' 2020).
#'
#' Die Quantile und der langfristige Vergleichswert werden nur aus der
#' Volatilitaet bis zum jeweiligen Tag berechnet (expandierendes Fenster,
#' monatlich aktualisiert) – ohne Blick in die Zukunft. Vor
#' \code{min_history} Jahren Historie gilt der Grundanteil.
#'
#' In einer extremen Phase ist der Risikoanteil
#' \code{base * target / vol}, oben hoechstens \code{base}, unten mindestens
#' \code{base}, begrenzt auf \code{[min_exposure, max_exposure]}. Weil die
#' Engine keinen Kredit kennt, ist \code{max_exposure} hoechstens 1;
#' Hochskalieren setzt daher \code{base < max_exposure} voraus.
#'
#' Einheiten: \code{base}, \code{min_exposure}, \code{max_exposure},
#' \code{high_exposure} und \code{low_exposure} sind Anteile des Depots
#' (0.8 = 80 %), \code{upper} und \code{lower} Quantil-Wahrscheinlichkeiten
#' (0 bis 1), \code{target} Prozent p. a. (10 = 10 %). Die geschaetzte
#' Volatilitaet und die Schwellen in \code{thresholds} sind Anteile p. a.
#' (0.15 = 15 %). Termine und die Monatsenden der Schwellen sind seit 1.7.0 der letzte Handelstag
#' der Periode bzw. des Monats, an dem eine der Risikoanlagen oder \code{safe} handelt (bis 1.6.6 die
#' letzte Zeile). Vor dem ersten Termin von \code{every} gilt der
#' Grundanteil \code{base}.
#'
#' @inheritParams tactical_target_volatility
#' @param base Grundanteil des Risikoportfolios in normalen Phasen als
#'   Anteil (0 bis \code{max_exposure}; Standard 1).
#' @param upper Quantil-Wahrscheinlichkeit (zwischen 0 und 1), ab der die
#'   Volatilitaet als hoch gilt (Standard 0.8 = oberstes Fuenftel der
#'   bisherigen Werte).
#' @param lower Quantil-Wahrscheinlichkeit (zwischen 0 und \code{upper}),
#'   unter der sie als niedrig gilt (Standard 0.2); \code{NULL} schaltet das
#'   Hochskalieren ab.
#' @param target Vergleichsvolatilitaet in Prozent p. a. (10 = 10 %);
#'   Standard \code{NULL} = Mittel der bisherigen Volatilitaet
#'   (expandierend, monatlich aktualisiert).
#' @param min_exposure,max_exposure Untere und obere Grenze des
#'   Risikoanteils als Anteil (Standard 0 und 1; \code{min_exposure} hoechstens
#'   \code{base}, \code{max_exposure} hoechstens 1).
#' @param min_history Mindesthistorie der Volatilitaetsschaetzung in Jahren
#'   (Standard 3), bevor gesteuert wird. Ist sie laenger als die vorhandene
#'   Historie, wird nie gesteuert (mit Warnung).
#'   Seit 1.6.4 hoechstens 100 Jahre.
#' @param scaling \code{"inverse"} (Standard): Anteil
#'   \code{base * target / vol}; \code{"fixed"}: feste Anteile
#'   \code{high_exposure} und \code{low_exposure}.
#' @param high_exposure,low_exposure Feste Risikoanteile (Anteile) fuer
#'   \code{scaling = "fixed"} in hohen bzw. niedrigen Phasen;
#'   \code{high_exposure} hoechstens \code{base}, \code{low_exposure}
#'   zwischen \code{base} und \code{max_exposure} (Pflicht, wenn
#'   \code{lower} gesetzt ist).
#' @return \code{SimLevWeights} (data.frame mit \code{date} und
#'   Zielgewichten, Anteile) mit Attributen \code{exposure} (Risikoanteil je
#'   Zeile, Anteil), \code{volatility} (geschaetzte Volatilitaet, Anteil
#'   p. a.), \code{state} (Phase am letzten Anpassungstermin, je Zeile
#'   fortgeschrieben: -1 niedrig, 0 normal, 1 hoch) und \code{thresholds}
#'   (data.frame mit \code{date}, \code{lower}, \code{upper} und
#'   \code{target} als Anteile p. a., wie sie zum jeweiligen Monatsende
#'   bekannt waren; NA vor \code{min_history}).
#' @seealso [tactical_target_volatility()], [tactical_simulation()]
#' @references Bongaerts, D., Kang, X. & van Dijk, M. (2020), Conditional
#'   Volatility Targeting, Financial Analysts Journal 76(4), 54-71.
#' @examples
#' set.seed(1); n <- 365 * 12
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n),
#'                 aktien = 100 * exp(cumsum(rnorm(n, 0.0002, 0.01 * exp(sin(seq_len(n) / 300))))),
#'                 geld = 100 * cumprod(rep(1 + 0.01 / 365, n)))
#' cv <- tactical_conditional_volatility(d, c(aktien = 1), safe = "geld", base = 0.8)
#' cv
#' table(attr(cv, "state"))
#' @encoding UTF-8
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Risikoanlage ohne Schwankung (Standardabweichung der Renditen hoechstens 1e-10 je Periode, z. B. konstanter
#'   Kurs oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab; die sichere Anlage darf ohne Schwankung
#'   sein.
#' @export
tactical_conditional_volatility <- function(data, weights, safe, base = 1, upper = 0.8, lower = 0.2, target = NULL,
                                   window = 63L, min_exposure = 0, max_exposure = 1, min_history = 3,
                                   scaling = c("inverse", "fixed"), high_exposure = NULL, low_exposure = NULL,
                                   every = c("month", "week", "day", "quarter"), ppy = NULL) {
  fn <- "tactical_conditional_volatility"
  .e5_choice(every, c("month", "week", "day", "quarter"), fn, "every")   # Pruefung (Meldung auswahl)
  every <- match.arg(every)
  .e5_choice(scaling, c("inverse", "fixed"), fn, "scaling")   # Pruefung (Meldung auswahl)
  scaling <- match.arg(scaling)
  # seit 1.6.4: einzelne endliche Zahlen vor den Bereichspruefungen (NA lief in Python/Julia still)
  data <- .sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
  .e5_risk_check(fn, data, weights, safe, window, ppy)
  for (a in c("base", "upper", "min_exposure", "max_exposure")) chk_num1(get(a), fn, a)
  for (a in c("lower", "target", "high_exposure", "low_exposure")) chk_num1(get(a), fn, a, null_ok = TRUE)
  if (!is.null(target)) chk_num1(target, fn, "target", lo = 0, lo_open = TRUE)
  chk_num1(min_history, fn, "min_history", lo = 0)
  chk_max(min_history, 100, fn, "min_history")
  if (max_exposure > 1) stop(chk_msg("b2b.m_tactical_target_volatili"))
  if (base < 0 || base > max_exposure) stop(chk_msg("b2b.m_tactical_conditional_vol"))
  if (min_exposure < 0 || min_exposure > base) stop(chk_msg("b2b.m_tactical_conditional_vol_2"))
  if (!(upper > 0 && upper < 1)) stop(chk_msg("b2b.m_tactical_conditional_vol_3"))
  if (!is.null(lower) && !(lower > 0 && lower < upper)) stop(chk_msg("b2b.m_tactical_conditional_vol_4"))
  if (scaling == "fixed") {
    if (is.null(high_exposure) || (!is.null(lower) && is.null(low_exposure)))
      stop(chk_msg("b2b.m_tactical_conditional_vol_5"))
    if (high_exposure > base) stop(chk_msg("b2b.m_tactical_conditional_vol_6"))
    if (!is.null(lower) && (low_exposure < base || low_exposure > max_exposure)) stop(chk_msg("b2b.m_tactical_conditional_vol_7"))
  }
  if (!is.null(target) && target < 1) warning(chk_msg("m.target_klein", sprintf("%g", target)))
  if (!is.null(lower) && base >= max_exposure)
    message("Hinweis: base = max_exposure; in ruhigen Phasen kann nicht hochskaliert werden (ohne Kredit). base < max_exposure w\u00e4hlen oder lower = NULL setzen.")
  rv <- .risk_vol(data, weights, safe, window, ppy)
  d <- rv$d; vol <- rv$vol
  # seit 1.6.7 im Kern (sl_tac_exposure_cv, core/slc_tac.cpp): Schwellen und Vergleichswert je Monatsende nur aus
  # bisherigen Werten (beide Quantile in einem Aufruf, seit 1.6.3), Zustand je Zeile, Termine, Risikoanteil, Halten
  r <- .Call(C_sl_tac_exposure_cv, as.numeric(d), .tac_unit(every), vol, rv$vol_move,
             as.double(c(base, upper, lower %||% NaN, target %||% NaN, min_history, min_exposure, max_exposure,
                         high_exposure %||% NaN, low_exposure %||% NaN, 0)), scaling == "fixed",
             .tac_tage(data, c(rv$risky, safe), as.numeric(d)))   # seit 1.6.7 Termine am letzten Handelstag
  th <- r$th
  thresholds <- data.frame(date = d[as.integer(r$grid)], lower = th[, 1], upper = th[, 2], target = th[, 3])
  if (bitwAnd(r$code, 1L)) warning(chk_msg("m.tactical_conditional_volatil", min_history, r$jahre))
  if (bitwAnd(r$code, 2L)) stop(chk_msg("b2b.m_tactical_target_volatili_2"))
  expo <- r$expo
  out <- .risk_weights(rv, expo, safe, "conditional_volatility")
  attr(out, "exposure") <- expo; attr(out, "volatility") <- vol
  attr(out, "state") <- r$state
  attr(out, "thresholds") <- thresholds
  out
}

#' Glidepath zwischen zwei Allokationen
#'
#' Erzeugt Zielgewichte, die sich stufenweise linear von \code{from} nach
#' \code{to} bewegen, z. B. von aktienlastig zu anleihenlastig bis zum
#' Rentenbeginn. Eine Stufe beginnt in der ersten Zeile und an der letzten
#' vorhandenen Zeile jeder Periode von \code{every}; ihr Gewicht ist
#' \eqn{(1 - p) \cdot from + p \cdot to} mit dem Zeitanteil \eqn{p} des
#' Datums zwischen \code{start} (0) und \code{end} (1), begrenzt auf 0 bis 1.
#' Vor \code{start} gilt \code{from}, nach \code{end} gilt \code{to}; bei
#' \code{start = end} wechselt die erste Stufe an oder nach diesem Datum
#' direkt auf \code{to}, \code{end} vor \code{start} ist ein Fehler. Das
#' Ergebnis geht in [tactical_simulation()] oder als Kern in
#' [tactical_blend()].
#'
#' @param data data.frame mit Spalte \code{date} (z. B. der Datensatz fuer
#'   [simulation()]) oder Datumsvektor.
#' @param from,to Benannte Gewichtsvektoren (Anteile) am Anfang und Ende;
#'   Anlagen, die nur in einem vorkommen, erhalten im anderen 0. Je Zeile auf
#'   Summe 1 normiert.
#' @param start,end Beginn und Ende des Uebergangs (Date oder
#'   \code{"JJJJ-MM-TT"}; Standard \code{NULL} = erstes bzw. letztes Datum).
#'   Seit 1.6.4 keine Zahl.
#' @param every Rhythmus der Stufen: \code{"year"} (Standard), \code{"quarter"} oder \code{"month"}.
#'   Seit 1.7.0 liegt eine Stufe am letzten Handelstag der Periode, wenn \code{data} Kursspalten der
#'   Anlagen hat (wie die Termine von [tactical_rotation()]); sonst an der letzten Zeile.
#' @return \code{SimLevWeights} (data.frame mit \code{date} und
#'   Zielgewichten je Anlage, Anteile).
#' @seealso [tactical_blend()], [tactical_simulation()]
#' @examples
#' gp <- tactical_glidepath(seq.Date(as.Date("2025-01-01"), as.Date("2045-12-31"), by = "day"),
#'                 from = c(aktien = 0.9, anleihen = 0.1), to = c(aktien = 0.4, anleihen = 0.6))
#' gp[c(1, 3653, 7670), ]
#' @export
tactical_glidepath <- function(data, from, to, start = NULL, end = NULL, every = c("year", "quarter", "month")) {
  fn <- "tactical_glidepath"
  .e5_choice(every, c("year", "quarter", "month"), fn, "every")   # Pruefung (Meldung auswahl)
  every <- match.arg(every)
  # seit 1.6.4: Datum ohne NA und aufsteigend, Gewichte benannt endlich >= 0, start/end Datum
  if (is.data.frame(data)) {
    data <- .sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
    d <- .e5_data_dates(data, fn, "tactical_glidepath: Datum")
  }
  else {
    chk_nofactor(data, fn, "data")
    if (!length(data)) chk_stop("zeilen_keine", fn, "data")
    d <- .to_date(data, "tactical_glidepath: Datum")
    if (anyNA(d) || is.unsorted(d)) chk_stop("e5.datum_vektor", fn, "data")
  }
  .e5_weights(from, fn, "from"); .e5_weights(to, fn, "to")
  start <- chk_date1(start, fn, "start", null_ok = TRUE); end <- chk_date1(end, fn, "end", null_ok = TRUE)
  a <- unique(c(names(from), names(to)))
  f <- stats::setNames(rep(0, length(a)), a); f[names(from)] <- from
  t <- stats::setNames(rep(0, length(a)), a); t[names(to)] <- to
  s <- .to_date(start %||% d[1], "start"); e <- .to_date(end %||% d[length(d)], "end")
  if (e < s) stop(chk_msg("b2b.m_tactical_glidepath"))
  # seit 1.6.7 im Kern (sl_tac_glide, core/slc_tac.cpp): Stufen an Zeile 1 und den Periodenenden, Anteil der Zeit
  # zwischen start und end (start = end: Sprung von from auf to), Halten
  # seit 1.6.7 Stufen am letzten Handelstag der Periode, wenn data Kursspalten der Anlagen hat (sonst letzte Zeile)
  H <- .Call(C_sl_tac_glide, as.numeric(d), .tac_unit(every), as.double(f), as.double(t), as.numeric(s), as.numeric(e),
             if (is.data.frame(data)) .tac_tage(data, a, as.numeric(d)))
  colnames(H) <- a
  .as_weights(d, H, "glidepath")
}

#' Gewichtsreihen mischen (Kern-Satellit)
#'
#' Mischt mehrere Zielgewichtsreihen zu einer, z. B. einen statischen Kern
#' oder [tactical_glidepath()] mit einem taktischen Satelliten aus
#' [tactical_rotation()]: Je Zeile und Anlage ist das Gewicht
#' \eqn{\sum_k shares_k \cdot w_k}, anschliessend auf Summe 1 normiert.
#' Anlagen, die in einer Reihe fehlen, zaehlen dort mit 0. Alle Reihen
#' muessen dieselben Daten haben (z. B. aus demselben Datensatz erzeugt).
#'
#' @param ... \code{SimLevWeights} (in der Regel zwei oder mehr) mit identischer Spalte
#'   \code{date} (Namen werden nicht verwendet).
#' @param shares Numerischer Vektor der Anteile je Reihe in der Reihenfolge
#'   von \code{...} (z. B. \code{c(0.7, 0.3)}; genau ein nichtnegativer Wert
#'   je Reihe); Standard \code{NULL} = gleiche Anteile.
#' @return \code{SimLevWeights} (data.frame mit \code{date} und
#'   Zielgewichten aller Anlagen, Anteile) fuer [tactical_simulation()].
#' @seealso [tactical_glidepath()], [tactical_rotation()], [tactical_target_volatility()],
#'   [tactical_simulation()]
#' @examples
#' set.seed(1); n <- 4 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' d$anleihen <- 100 * cumprod(1 + rnorm(n, 1e-4, 0.003))
#' d$geld <- 100 * cumprod(rep(1 + 0.01 / 365, n))
#' kern <- tactical_glidepath(d, from = c(aktien = 0.8, anleihen = 0.2), to = c(aktien = 0.5, anleihen = 0.5))
#' satellit <- tactical_rotation(d, c("aktien", "anleihen"), safe = "geld")
#' tactical_blend(kern, satellit, shares = c(0.7, 0.3))
#' @export
tactical_blend <- function(..., shares = NULL) {
  ws <- list(...)
  if (!length(ws) || !all(vapply(ws, inherits, TRUE, "SimLevWeights"))) stop(chk_msg("b2b.m_tactical_blend"))
  shares <- shares %||% .tsp_rv(3, NULL, length(ws), length(ws))   # seit 1.6.7 im Kern: gleiche Anteile
  if (!is.numeric(shares) || is.factor(shares) || length(shares) != length(ws) || !all(is.finite(shares)) ||
      any(shares < 0) || sum(shares) <= 0)                 # seit 1.6.4 ohne Eingabewert, endlich
    stop(chk_msg("m.tactical_blend", length(ws)))
  d <- ws[[1]]$date
  if (!all(vapply(ws, function(w) identical(as.numeric(w$date), as.numeric(d)), TRUE))) stop(chk_msg("m.tactical_blend_2"))
  a <- unique(unlist(lapply(ws, function(w) names(w)[-1])))
  # seit 1.6.7 im Kern (sl_tac_blend, core/slc_tac.cpp): Summanden in dieser Reihenfolge (Reihen aussen, Spalten innen)
  col <- integer(0); sh <- numeric(0); ww <- list()
  for (k in seq_along(ws)) for (nm in names(ws[[k]])[-1]) {
    col <- c(col, match(nm, a)); sh <- c(sh, shares[k]); ww[[length(ww) + 1L]] <- as.double(ws[[k]][[nm]])
  }
  W <- .Call(C_sl_tac_blend, as.double(length(d)), as.double(length(a)), col, as.double(sh), ww)
  colnames(W) <- a
  .as_weights(d, W, "blend")
}

#' @export
print.SimLevWeights <- function(x, ...) {
  # seit 1.6.5: ohne Spalte date oder ohne Zeilen der Tabellendruck wie in Python (bis 1.6.4 "NULL bis NULL"
  # ohne erste Gewichtsspalte bzw. Inf/-Inf mit Warnungen)
  if (!"date" %in% names(x) || !nrow(x)) { print(as.data.frame(unclass(x), stringsAsFactors = FALSE)); return(invisible(x)) }
  W <- as.matrix(x[, -1, drop = FALSE])
  ch <- rowSums(abs(W[-1, , drop = FALSE] - W[-nrow(W), , drop = FALSE])) > 1e-9
  cat(sprintf("SimLev-Zielgewichte (%s): %d Tage, %s bis %s, %d Wechsel\n", attr(x, "source") %||% "",
              nrow(x), format(x$date[1]), format(x$date[nrow(x)]), sum(ch)))
  m <- rbind(Mittel = colMeans(W), Min = apply(W, 2, min), Max = apply(W, 2, max), Zuletzt = W[nrow(W), ])
  print(round(100 * m, 1))
  st <- attr(x, "state")
  if (!is.null(st)) cat(sprintf("\nVolatilit\u00e4tsphasen (Anteil der Tage): niedrig %.0f %%, normal %.0f %%, hoch %.0f %%\n",
                                100 * mean(st == -1L), 100 * mean(st == 0L), 100 * mean(st == 1L)))
  invisible(x)
}

#' @export
plot.SimLevWeights <- function(x, main = "Zielgewichte", ...) {
  W <- as.matrix(x[, -1, drop = FALSE]); d <- x$date
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(3.6, 4.2, 2.6, 7), mgp = c(2.4, 0.6, 0), las = 1, cex.axis = 0.85, xpd = FALSE)
  cols <- grDevices::colorRampPalette(c("#2C6E9B", "#3E8E5A", "#C49A2C", "#B5562B", "#8A5BA8", "#4A4A4A"))(ncol(W))
  graphics::plot(range(d), c(0, 1), type = "n", xlab = "", ylab = "Gewicht", main = main, ...)
  cum <- cbind(0, matrix(t(apply(W, 1, cumsum)), nrow = nrow(W)))   # seit 1.6.5: auch bei einer Spalte
  for (j in seq_len(ncol(W)))
    graphics::polygon(c(d, rev(d)), c(cum[, j + 1], rev(cum[, j])), col = cols[j], border = NA)
  graphics::par(xpd = TRUE)
  graphics::legend(graphics::par("usr")[2], 1, colnames(W), fill = cols, bty = "n", cex = 0.8, border = NA)
  invisible(x)
}

#' Taktische Allokation simulieren
#'
#' Uebersetzt eine Zielgewichtsreihe in Ereignis-Rebalancing von
#' [simulation()]: An Wechselterminen (Zielgewicht aendert sich) und an
#' optionalen Pflegeterminen wird auf die Zielgewichte umgeschichtet, mit
#' Steuern, Spreads und allen weiteren Einstellungen der Engine. Die Engine
#' selbst bleibt unveraendert (\code{event_col}, \code{event_mode =
#' "replace"}, \code{event_weight}).
#'
#' \itemize{
#'   \item \code{every} vs. \code{rebalance}: Das Argument \code{every} der
#'     Gewichts-Erzeuger ([tactical_rotation()], [tactical_target_volatility()],
#'     [tactical_glidepath()] usw.) bestimmt, wann sich das Zielgewicht aendern kann.
#'     \code{rebalance} hier bestimmt, wann zusaetzlich ohne Zielwechsel auf
#'     die aktuellen Zielgewichte zurueckgefuehrt wird. Gehandelt wird an
#'     jedem Wechsel (nach \code{lag}) und an den Pflegeterminen.
#'   \item \code{lag}: Ein Zielgewicht, das nach Schluss von Tag t bekannt ist, wird am
#'     \code{lag}-ten Handelstag danach gehandelt (Standard 1 = naechster Handelstag; 0 = am selben
#'     Schlusskurs, wie bei vielen Online-Backtestern). Seit 1.7.0 gilt das in jeder Tabellenform
#'     (Handelstagstabelle, Kalendertabelle mit oder ohne Attribut \code{filled}, Tabelle mit NA an
#'     Tagen ohne Kurs): Handelstage sind wie in [simulation()] die Zeilen, in denen mindestens eine
#'     Anlage der Gewichte handelt (Attribut \code{filled} aus [series_align()], sonst die Regel der
#'     Indikatoren; Zeilen ohne Kurs zaehlen nicht). Ein Signal vom Freitag wird mit \code{lag = 1}
#'     am Montag gehandelt, nicht am Samstag zum Freitagskurs, und ein Zielgewicht gilt erst ab
#'     einem Handelstag (an einem Tag ohne Handel gilt das des letzten Handelstags). Bis 1.6.6
#'     zaehlte \code{lag} ohne Attribut \code{filled} Zeilen und mit \code{filled} nur Zeilen, in
#'     denen alle Anlagen der Gewichte echte Kurse hatten. Das Attribut wird an [simulation()]
#'     weitergereicht.
#'   \item \code{rebalance}: \code{"switch"} (Standard; nur bei Wechseln)
#'     oder ein Rhythmus (\code{"month"}, \code{"quarter"}, \code{"year"};
#'     jeweils letzter Handelstag der Periode, seit 1.7.0 auch in Kalendertabellen; Sparplantage
#'     gelten am naechsten Handelstag), zu dem zusaetzlich auf
#'     die aktuellen Zielgewichte zurueckgefuehrt wird.
#'   \item \code{tolerance}: Toleranzband in Prozent (wird als
#'     \code{rebalance_plan(thresh = tolerance)} an [simulation()] uebergeben); an Terminen, an
#'     denen keine Anlage staerker als das Band vom Ziel abweicht, wird nicht
#'     gehandelt. Gilt auch fuer Wechseltermine.
#'   \item Umschichtungen rechnen wie [rebalance_plan()] mit den Gewichten
#'     zum Tageskurs vor dem Handel und handeln zum selben Kurs.
#'   \item Sparplaene (\code{dca = dca_plan(...)}) zahlen nach den Startgewichten ein; der
#'     Sparplantag wird zum Rebalancing-Termin, so dass die Rate sofort auf die
#'     aktuellen Zielgewichte verteilt wird.
#'   \item Startgewichte unter 1e-9 (auch 0) hebt SimLev fuer den Start der Simulation auf 1e-9 an und normiert danach
#'     (die Engine legt jede Anlage mit einem Anteil > 0 an); eine Anlage mit Startgewicht 0 beginnt daher mit einem
#'     vernachlaessigbaren Bestand (rund 1e-9 des Depots) und erhaelt ihr Zielgewicht am ersten Wechseltermin.
#' }
#'
#' @param data data.frame mit Spalte \code{date} (Klasse Date) und
#'   Kursspalten (Niveaus) aller Anlagen der Gewichte (z. B. mit
#'   [series_align()] vorbereitet). Fehlende Kalendertage fuellt
#'   [simulation()] selbst.
#' @param weights \code{SimLevWeights} (aus [tactical_rules()],
#'   [tactical_rotation()], [tactical_target_volatility()], [tactical_conditional_volatility()], [tactical_glidepath()],
#'   [tactical_blend()] oder [portfolio_rolling()]). Daten von
#'   \code{data}, die in \code{weights} fehlen, uebernehmen das letzte
#'   bekannte Zielgewicht; Zeilen vor dem ersten Datum der Gewichte erhalten das erste Zielgewicht
#'   (seit 1.7.0 mit Warnung).
#' @param rebalance Pflegerhythmus: \code{"switch"} (Standard; nur bei
#'   Wechseln), \code{"month"}, \code{"quarter"} oder \code{"year"}.
#' @param tolerance Toleranzband in Prozent (5 = 5 %; Standard \code{NULL} =
#'   an jedem Termin handeln).
#' @param tolerance_type Messung der Abweichung fuer \code{tolerance}:
#'   \code{"absolute"} (Standard; Prozentpunkte des Gewichts: bei 5 und
#'   Ziel 40 % wird gehandelt, wenn eine Anlage unter 35 % oder ueber 45 %
#'   liegt) oder \code{"relative"} (Prozent des Zielgewichts).
#' @param lag Verzoegerung in Zeilen von \code{data} (ganze Zahl >= 0,
#'   Standard 1); mit Attribut \code{filled} in Zeilen mit echten Kursen.
#'   Seit 1.6.4 ohne Abschneiden (1.5 und Text sind ein Fehler).
#' @param asset_args Liste von Argumenten fuer [asset_config()] (ueber
#'   [strategy_from_weights()]), z. B.
#'   \code{list(spread = 0.1, partial_exemption = c(aktien = 30, geld = 0))}.
#'   Ein unbenannter einzelner Wert gilt fuer alle Anlagen; benannte Vektoren
#'   werden je Anlage zugeordnet (auch mit einem Element, siehe
#'   [strategy_from_weights()]).
#' @param ... Weitere Argumente fuer \code{\link[=simulation]{simulation()}} (z. B.
#'   \code{tax = tax_profile()}, \code{start_value}, \code{dca = dca_plan(...)}). Das
#'   Rebalancing (\code{rebalance_plan(event_col, event_mode = "replace", skip = TRUE,
#' event_weight, thresh = tolerance, thresh_type = tolerance_type)}) steuert die Funktion
#'   selbst; Pfade \code{"rebalance.*"} und die alten \code{event_col}, \code{event_mode},
#'   \code{event_weight}, \code{balance_mode}, \code{balance_thresh} sind ein Fehler.
#' @return \code{SimLevResult} wie von [simulation()] mit zusaetzlichem
#'   Element \code{tactical}, einer Liste mit \code{weights} (gehandelte,
#'   um \code{lag} verschobene Zielgewichte als \code{SimLevWeights}),
#'   \code{events} (Daten der Umschichtungstermine aus Wechseln, Pflege und
#'   Sparplan, vor Anwendung von \code{tolerance}), \code{switches} (Zahl der
#'   Zielwechsel), \code{lag} und \code{rebalance}. Das Ergebnis laesst sich
#'   mit [result_analysis()] oder [result_index()] weiterverarbeiten.
#' @seealso [simulation()], [result_analysis()], [tactical_rules()],
#'   [tactical_rotation()]
#' @examples
#' set.seed(1); n <- 4 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' d$geld <- 100 * cumprod(rep(1 + 0.01 / 365, n))
#' w <- tactical_rules(d, list(list(when = signal_sma(d$aktien, 200, band = 1),
#'                                  weights = c(aktien = 1))), default = c(geld = 1))
#' res <- tactical_simulation(d, w, rebalance = "switch", lag = 1,
#'                            asset_args = list(partial_exemption = c(aktien = 30, geld = 0)))
#' res$tactical$switches
#' # Zielvolatilitaet, vierteljaehrliche Pflege mit 5-Prozentpunkte-Band
#' res2 <- tactical_simulation(d, tactical_target_volatility(d, c(aktien = 1), safe = "geld", target = 10),
#'                             rebalance = "quarter", tolerance = 5)
#' result_analysis(list(Regel = res, Zielvola = res2))$metrics[c("cagr", "max_drawdown"), ]
#' @export
tactical_simulation <- function(data, weights, rebalance = c("switch", "month", "quarter", "year"),
                                tolerance = NULL, tolerance_type = c("absolute", "relative"), lag = 1L,
                                asset_args = list(), ...) {
  fn <- "tactical_simulation"
  .e5_choice(rebalance, c("switch", "month", "quarter", "year"), fn, "rebalance")   # Pruefung (Meldung auswahl)
  rebalance <- match.arg(rebalance)
  .e5_choice(tolerance_type, c("absolute", "relative"), fn, "tolerance_type")   # Pruefung (Meldung auswahl)
  tolerance_type <- match.arg(tolerance_type)
  data <- .sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
  .e5_data_dates(data, fn, "data$date")                   # seit 1.6.4
  if (!inherits(weights, "SimLevWeights")) stop(chk_msg("b2b.m_tactical_simulation"))
  chk_int1(lag, fn, "lag", lo = 0)                       # seit 1.6.4 ohne Abschneiden
  if (!is.list(asset_args) || is.data.frame(asset_args)) chk_stop("liste", fn, "asset_args")
  sim_args <- list(...)
  nm <- names(sim_args) %||% character(0)
  bad <- nm[nm %in% c("event_col", "event_mode", "event_weight", "balance_mode", "balance_thresh") | startsWith(nm, "rebalance.")]
  if (length(bad)) stop(chk_msg("m.tactical_simulation", paste(bad, collapse = ", ")))
  sim_args <- .sim_args_set(list(), sim_args, "tactical_simulation")
  assets <- names(weights)[-1]
  miss <- setdiff(assets, names(data)); if (length(miss)) stop(chk_msg("m.tactical_simulation_2", paste(miss, collapse = ", ")))
  d <- .to_date(data$date, "data$date"); n <- length(d)
  lag <- as.integer(lag)
  # Verzoegerung in Zeilen mit echten Kursen: Mit Attribut 'filled' (series_align) zaehlen per LOCF
  # gefuellte Zeilen (Wochenenden, Feiertage) einer der Anlagen nicht (sonst Handel zum alten Kurs); NA zaehlt als
  # gefuellt. Seit 1.6.7 im Kern: Handelstage ueber die Mehrspaltenmaske (Modus "filled"), alles Weitere in
  # sl_tac_lag (core/slc_tac.cpp): Zielgewicht je Tag (match, fortgeschrieben), Handelszeile des nach Schluss von t
  # bekannten Ziels (sl_kal_termin; ohne Handelstag alle Zeilen, nach dem Ende n + 1), Wechsel, Termine aus Wechseln,
  # Pflege und Sparplan (Kalendertag auf die naechste Zeile), Startgewichte
  # seit 1.6.7 in jeder Tabellenform ueber die Handelstage der Anlagen (.tac_tage; bis 1.6.6 nur mit Attribut filled,
  # sonst Zeilen): lag in Handelstagen, ein Zielgewicht gilt erst ab einem Handelstag (an Tagen ohne Handel das des
  # letzten Handelstags), Pflegetermine am letzten Handelstag der Periode, Sparplantage am naechsten Handelstag
  hd <- .tac_tage(data, assets, as.numeric(d))
  # Zeilen vor dem ersten Datum der Gewichte erhalten das erste Zielgewicht (seit 1.6.7 mit Warnung)
  if (n && nrow(weights) && any(vor <- d < min(weights$date)))
    warning(chk_msg("kal.tac_vor_gewichten", fn, sum(vor), format(min(weights$date))), call. = FALSE)
  dca_day <- NULL
  if (!is.null(dp <- sim_args$dca)) {
    cal <- seq.Date(d[1], d[n], by = "day")
    fl <- calculate_dates_flags(mode = TRUE, span = dp$span, unit = dp$unit, days = dp$days, dates = cal,
                                value = dp$value, anchor = dp$anchor, start_date = dp$start,
                                skip_start = dp$skip, liquidate = sim_args$liquidate %||% FALSE)
    dca_day <- as.numeric(cal[fl])
  }
  Wall <- as.matrix(weights[, assets, drop = FALSE]); rn <- rownames(Wall); storage.mode(Wall) <- "double"
  r <- .Call(C_sl_tac_lag, as.numeric(d), as.numeric(weights$date), Wall, hd, as.double(lag),
             if (rebalance == "switch") -1 else .tac_unit(rebalance), dca_day, 1)
  W <- r$W
  # Zeilennamen wie bis 1.6.6 (Name der Gewichtszeile, aus der der Wert der ersten Anlage stammt; bei einer Zeile keine)
  dimnames(W) <- list(if (!is.null(rn) && n > 1L) rn[ifelse(r$src > 0, r$src, NA)], assets)
  change <- r$change; ev <- r$ev
  df <- data
  attr(df, "filled") <- attr(data, "filled")                   # fuer simulation(): gefuellte Tage kennzeichnen
  wcols <- paste0(".tw_", assets)
  for (j in seq_along(assets)) df[[wcols[j]]] <- W[, j]
  df$.tev <- ev
  st <- do.call(strategy_from_weights, c(list(weights = stats::setNames(r$w0, assets)), asset_args))
  # Ereignis-Rebalancing nur an den Terminen, ohne Umschichten am ersten Tag (skip = TRUE)
  rb <- rebalance_plan(event_col = ".tev", event_mode = "replace", skip = TRUE,
                       event_weight = stats::setNames(as.list(wcols), assets), thresh = tolerance,
                       thresh_type = tolerance_type)
  res <- .sim_call(df, st, c(list(rebalance = rb), sim_args))
  res$tactical <- list(weights = .as_weights(d, W, attr(weights, "source")), events = d[ev], switches = r$switches, lag = lag,
                       rebalance = rebalance)
  res
}
