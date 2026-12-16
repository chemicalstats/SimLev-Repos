# Huellen der Statistikwege der C-Bibliothek slc (SimLev core) (Teil).
#
# Diese Datei enthaelt:
#   .sl_cov()

# ── Meldungen mit dem Aufruf von R's Funktion ────────────────────────────────

# ── cov / cor / var / sd (stats/R/cor.R, sd.R; Kern sl_r_cov) ──────────────────

#' cov wie stats::cov (Kern sl_r_cov)
#' @keywords internal
#' @noRd
.sl_cov <- function(x, y = NULL, use = "everything", method = c("pearson", "kendall", "spearman")) {
  call0 <- sys.call(); cl <- function() .sl_st_call(call0, ".sl_cov", quote(stats::cov))
  na.method <- pmatch(use, .sl_st_use)
  if (is.na(na.method)) .sl_st_stop(gettext("invalid 'use' argument", domain = "R-stats"), cl())
  method <- match.arg(method)
  if (is.data.frame(y)) y <- as.matrix(y)
  if (is.data.frame(x)) x <- as.matrix(x)
  if (!is.matrix(x) && is.null(y))
    .sl_st_stop(gettext("supply both 'x' and 'y' or a matrix-like 'x'", domain = "R-stats"), cl())
  .sl_st_true(is.numeric(x) || is.logical(x), "is.numeric(x) || is.logical(x)", cl())
  .sl_st_true(is.atomic(x), "is.atomic(x)", cl())
  if (!is.null(y)) {
    .sl_st_true(is.numeric(y) || is.logical(y), "is.numeric(y) || is.logical(y)", cl())
    .sl_st_true(is.atomic(y), "is.atomic(y)", cl())
  }
  kendall <- method == "kendall"
  if (method == "pearson")
    .sl_corcov(x, y, na.method, kendall, FALSE, cl())
  else if (na.method %in% c(2L, 5L)) {
    if (is.null(y)) {
      .sl_corcov(.sl_st_rank(na.omit(x)), NULL, na.method, kendall, FALSE, cl())
    } else {
      nas <- attr(na.omit(cbind(x, y)), "na.action")
      dropNA <- function(x, nas) {
        if (length(nas)) {
          if (is.matrix(x)) x[-nas, , drop = FALSE] else x[-nas]
        } else x
      }
      .sl_corcov(.sl_st_rank(dropNA(x, nas)), .sl_st_rank(dropNA(y, nas)), na.method, kendall, FALSE, cl())
    }
  } else if (na.method != 3L) {
    x <- .sl_st_rank(x)
    if (!is.null(y)) y <- .sl_st_rank(y)
    .sl_corcov(x, y, na.method, kendall, FALSE, cl())
  } else
    .sl_st_stop(gettext("cannot handle 'pairwise.complete.obs'", domain = "R-stats"), cl())
}
