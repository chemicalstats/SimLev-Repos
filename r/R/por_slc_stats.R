# Huellen der Statistikwege der C-Bibliothek slc (SimLev core) (Teil).
#
# Diese Datei enthaelt:
#   .sl_st_call()
#   .sl_st_stop()
#   .sl_st_true()
#   .sl_corcov()
#   .sl_st_rank()
#   .sl_cov()
# .Call-Huellen: src/b_gnu.cpp (C_sl_r_corcov), registriert in src/init.cpp; Rechnung in slc_gnu_rbase.h,
#   slc_gnu_rbase_cov.cpp (Kopien von core/).

# ── Meldungen mit dem Aufruf von R's Funktion ────────────────────────────────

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

# ── cov / cor / var / sd (stats/R/cor.R, sd.R; Kern sl_r_cov) ──────────────────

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

# Rangtransformation wie in cor/cov: je Spalte rank(na.last = "keep") (seit 1.7.0 im Kern, research_vec op 63 Art 9;
# Namen wie apply bzw. rank)
.sl_st_rank <- function(u) {
  if (length(u) == 0L) u
  else if (is.matrix(u)) {
    if (nrow(u) > 1L) {
      r <- matrix(.bcs_rv(9, u, dim(u)), nrow(u))
      dimnames(r) <- dimnames(u)
      r
    } else row(u)
  } else {
    r <- .bcs_rv(9, u, c(length(u), 1L))
    names(r) <- names(u)
    r
  }
}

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
