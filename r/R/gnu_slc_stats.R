# Huellen der Statistikwege der C-Bibliothek slc (SimLev core) (Teil).
#
# Diese Datei enthaelt:
#   .sl_cor_sym()
#   .sl_st_use
#   .sl_cor()
#   .sl_st_call()
#   .sl_st_stop()
#   .sl_st_true()
#   .sl_corcov()
#   .sl_st_rank()
#   .sl_st_warn()
# .Call-Huellen: src/b_gnu.cpp (C_sl_r_corcov, C_gnu_rank_cols, C_gnu_cor_sym), registriert in src/init.cpp;
#   Rechnung in slc_gnu_rbase.h, slc_gnu_rbase_cov.cpp und slk_gnu_research.h (Kopien von core/).


# untere Haelfte der paarweisen Rangkorrelation spiegeln wie r + t(r) - diag(diag(r)) (seit 1.7.0 im Kern, gnu_cor_sym);
# bei einer Spalte ohne passenden Wert der alte Ausdruck nur fuer den Fehler von diag()
.sl_cor_sym <- function(r) {
  s <- .Call(C_gnu_cor_sym, as.numeric(r), nrow(r), length(r) + 1L)
  if (s[1L] != 0) return(r + t(r) - diag(diag(r)))
  r[] <- s[-1L]
  r
}

.sl_st_use <- c("all.obs", "complete.obs", "pairwise.complete.obs", "everything", "na.or.complete")

#' cor wie stats::cor (Kern sl_r_cov). Gewollte Abweichung von R: bei method = "kendall",
#' use = "everything", ohne y und mit einer Spalte mit NA liest R ein nicht gesetztes Hilfsfeld (cov_na_1) und liefert
#' je nach Speicherinhalt NA mit oder ohne Ruhe-Bit und die Warnung "the standard deviation is zero"; der Kern liefert
#' stilles NA ohne Warnung wie in Python und Julia.
#' @keywords internal
#' @noRd
.sl_cor <- function(x, y = NULL, use = "everything", method = c("pearson", "kendall", "spearman")) {
  call0 <- sys.call(); cl <- function() .sl_st_call(call0, ".sl_cor", quote(stats::cor))
  na.method <- pmatch(use, .sl_st_use)
  if (is.na(na.method)) .sl_st_stop(gettext("invalid 'use' argument", domain = "R-stats"), cl())
  method <- match.arg(method)
  if (is.data.frame(y)) y <- as.matrix(y)
  if (is.data.frame(x)) x <- as.matrix(x)
  if (!is.matrix(x) && is.null(y))
    .sl_st_stop(gettext("supply both 'x' and 'y' or a matrix-like 'x'", domain = "R-stats"), cl())
  if (!(is.numeric(x) || is.logical(x))) .sl_st_stop(gettext("'x' must be numeric", domain = "R-stats"), cl())
  if (!is.atomic(x)) .sl_st_true(FALSE, "is.atomic(x)", cl())
  if (!is.null(y)) {
    if (!(is.numeric(y) || is.logical(y))) .sl_st_stop(gettext("'y' must be numeric", domain = "R-stats"), cl())
    if (!is.atomic(y)) .sl_st_true(FALSE, "is.atomic(y)", cl())
  }
  kendall <- method == "kendall"
  if (method == "pearson")
    .sl_corcov(x, y, na.method, FALSE, TRUE, cl())
  else if (na.method %in% c(2L, 5L)) {
    if (is.null(y)) {
      .sl_corcov(.sl_st_rank(na.omit(x)), NULL, na.method, kendall, TRUE, cl())
    } else {
      nas <- attr(na.omit(cbind(x, y)), "na.action")
      dropNA <- function(x, nas) {
        if (length(nas)) {
          if (is.matrix(x)) x[-nas, , drop = FALSE] else x[-nas]
        } else x
      }
      .sl_corcov(.sl_st_rank(dropNA(x, nas)), .sl_st_rank(dropNA(y, nas)), na.method, kendall, TRUE, cl())
    }
  } else if (na.method != 3L) {
    x <- .sl_st_rank(x)
    if (!is.null(y)) y <- .sl_st_rank(y)
    .sl_corcov(x, y, na.method, kendall, TRUE, cl())
  } else {
    if (is.null(y)) {
      ncy <- ncx <- ncol(x)
      if (ncx == 0) .sl_st_stop(gettext("'x' is empty", domain = "R-stats"), cl())
      r <- matrix(0, nrow = ncx, ncol = ncy)
      for (i in seq_len(ncx)) {
        for (j in seq_len(i)) {
          x2 <- x[, i]
          y2 <- x[, j]
          ok <- complete.cases(x2, y2)
          x2 <- .sl_st_rank(x2[ok])
          y2 <- .sl_st_rank(y2[ok])
          r[i, j] <- if (any(ok)) .sl_corcov(x2, y2, 1L, kendall, TRUE, cl()) else NA
        }
      }
      r <- .sl_cor_sym(r)
      rownames(r) <- colnames(x)
      colnames(r) <- colnames(x)
      r
    } else {
      if (length(x) == 0L || length(y) == 0L)
        .sl_st_stop(gettext("both 'x' and 'y' must be non-empty", domain = "R-stats"), cl())
      matrix_result <- is.matrix(x) || is.matrix(y)
      if (!is.matrix(x)) x <- matrix(x, ncol = 1L)
      if (!is.matrix(y)) y <- matrix(y, ncol = 1L)
      ncx <- ncol(x)
      ncy <- ncol(y)
      r <- matrix(0, nrow = ncx, ncol = ncy)
      for (i in seq_len(ncx)) {
        for (j in seq_len(ncy)) {
          x2 <- x[, i]
          y2 <- y[, j]
          ok <- complete.cases(x2, y2)
          x2 <- .sl_st_rank(x2[ok])
          y2 <- .sl_st_rank(y2[ok])
          r[i, j] <- if (any(ok)) .sl_corcov(x2, y2, 1L, kendall, TRUE, cl()) else NA
        }
      }
      rownames(r) <- colnames(x)
      colnames(r) <- colnames(y)
      if (matrix_result) r else drop(r)
    }
  }
}

# Aufruf fuer Meldungen: wurde die Huelle unter ihrem Namen self gerufen, der Aufruf mit dem Kopf head
# (z. B. stats::cor statt .sl_cor), sonst unveraendert (z. B. FUN(newX[, i], ...) in apply, wie bei R)
.sl_st_call <- function(call, self, head) {
  if (is.call(call) && identical(call[[1L]], as.name(self))) call[[1L]] <- head
  call
}

.sl_st_stop <- function(msg, call) stop(simpleError(msg, call))

# stopifnot(<expr>) mit dem Aufruf call (Meldung wie stopifnot in R 4.3.3: "<expr> is not TRUE")
.sl_st_true <- function(r, txt, call)
  if (!(is.logical(r) && !anyNA(r) && all(r)))
    .sl_st_stop(sprintf(ngettext(length(r), "%s is not TRUE", "%s are not all TRUE", domain = "R-base"), txt), call)

# .Call(C_cor bzw. C_cov, x, y, na.method, kendall) mit dem Kern; Meldungen mit call
.sl_corcov <- function(x, y, na.method, kendall, cor, call) {
  r <- if (is.character(x) || is.complex(x) || is.character(y) || is.complex(y))   # Warnungen der Umwandlung in double
    withCallingHandlers(.Call(C_sl_r_corcov, x, y, na.method, kendall, cor),
                        warning = function(w) { .sl_st_warn(conditionMessage(w), call); invokeRestart("muffleWarning") })
  else .Call(C_sl_r_corcov, x, y, na.method, kendall, cor)
  if (is.character(r)) .sl_st_stop(gettext(r, domain = "stats"), call)
  if (r[[2L]]) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), call)
  r[[1L]]
}

# Rangtransformation wie in cor/cov: je Spalte rank(na.last = "keep") (seit 1.7.0 im Kern, gnu_rank_cols;
# Namen wie apply bzw. rank)
.sl_st_rank <- function(u) {
  if (length(u) == 0L) u
  else if (is.matrix(u)) {
    if (nrow(u) > 1L) {
      r <- matrix(.Call(C_gnu_rank_cols, as.numeric(u), nrow(u), ncol(u), length(u)), nrow(u))
      dimnames(r) <- dimnames(u)
      r
    } else row(u)
  } else {
    r <- .Call(C_gnu_rank_cols, as.numeric(u), length(u), 1L, length(u))
    names(r) <- names(u)
    r
  }
}

.sl_st_warn <- function(msg, call) warning(simpleWarning(msg, call))
