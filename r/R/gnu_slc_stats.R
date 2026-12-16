# Huellen der Statistikwege der C-Bibliothek slc (SimLev core) (Teil).
#
# Diese Datei enthaelt:
#   .sl_cor_sym()
#   .sl_st_use
#   .sl_cor()


# untere Haelfte der paarweisen Rangkorrelation spiegeln wie r + t(r) - diag(diag(r)) (seit 1.7.0 im Kern, research_vec
# op 63 Art 10); bei einer Spalte ohne passenden Wert der alte Ausdruck nur fuer den Fehler von diag()
.sl_cor_sym <- function(r) {
  s <- .bcs_rv(10, r, nrow(r), length(r) + 1L)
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
