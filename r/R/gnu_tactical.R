# =============================================================================
#  gnu_tactical.R  —  Taktische Allokation ueber zeitvariable Zielgewichte
# -----------------------------------------------------------------------------
# Diese Datei enthaelt: .e5_rexpr_ops, .e5_rexpr_funs, .e5_rexpr_unsup, .e5_rexpr_cplx(), .e5_rexpr_rw(),
#   .sp_rexpr_depth(), .e5_rexpr_parse(), .e5_parse_ctx(), .sp_rexpr_data(), .sp_rexpr_maxlen, .sp_rexpr_len_stop(),
#   .sp_rexpr_num1(), .sp_rexpr_colon(), .sp_rexpr_rep_len(), .sp_rexpr_rep(), .sp_rexpr_vec(), .sp_rexpr_asdate(),
#   .e5_rexpr_env().
# =============================================================================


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
# as.Date in Regeltexten (seit 1.7.0): %z und %s in UTC wie RExpr in Python und Julia (bis 1.6.6 wie R in der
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
  assign("as.Date", .sp_rexpr_asdate, envir = ev)   # seit 1.7.0 %z/%s in UTC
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
