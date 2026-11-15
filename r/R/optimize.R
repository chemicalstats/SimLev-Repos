# =============================================================================
#  optimize.R  —  Portfolio-Optimierung und Risikozerlegung
# -----------------------------------------------------------------------------
#  portfolio_optimize()    Minimum-Varianz, Mean-Variance, maximale Sharpe
#                          Ratio, maximale Diversifikation, Risikoparitaet
#                          (Risikobudgets), Hierarchical Risk Parity, minimaler
#                          CVaR, inverse Volatilitaet, Gleichgewichtung; Box-
#                          Grenzen, Ledoit-Wolf-Schaetzer, Resampling (Michaud)
#  portfolio_frontier()    Effizienzgrenze unter denselben Grenzen
#  portfolio_rolling()  Optimierung in rollierenden Fenstern -> Zielgewichte
#                          fuer tactical_simulation() (out of sample)
#  portfolio_risk_contributions()    Euler-Zerlegung von Volatilitaet bzw. CVaR
#
#  Alle Loeser ohne Zusatzpakete: beschleunigter projizierter Gradient (FISTA)
#  auf {sum w = 1, lower <= w <= upper}, gedaempftes Newton-Verfahren fuer die
#  Risikoparitaet (Spinu 2013), Glaettung fuer CVaR (Rockafellar & Uryasev
#  2000), Clusterbaum aus stats::hclust fuer HRP (Lopez de Prado 2016).
# =============================================================================

#' Periodenrenditen fuer die Optimierung (einfache Renditen)
#' @keywords internal
#' @noRd
.opt_returns <- function(x, assets = NULL, frequency = "week") {
  if (inherits(x, "SimLevOptReturns")) {                        # intern (portfolio_cpcv): Renditen mit ppy
    R <- x$R; if (!is.null(assets)) R <- R[, assets, drop = FALSE]
    return(list(R = R, ppy = x$ppy, dates = NULL))
  }
  if (is.data.frame(x) && "date" %in% names(x)) {
    assets <- assets %||% setdiff(names(x)[vapply(x, is.numeric, TRUE)], "date")
    rd <- .dep_returns(x, assets, NULL, frequency)
    # seit 1.6.5: ist der letzte Abstand der Periodenenden kuerzer als die
    # Haelfte des mittleren Abstands (angebrochene letzte Woche bzw. letzter Monat), faellt diese Periode aus ppy,
    # Mittelwert und Kovarianz; Daten bis zum Periodenende bleiben bitgleich
    if (nrow(rd) >= 3L) {
      g <- as.numeric(diff(rd$date))
      if (g[length(g)] < 0.5 * mean(g)) rd <- rd[-nrow(rd), , drop = FALSE]
    }
    R <- expm1(as.matrix(rd[, assets, drop = FALSE]))
    ppy <- (nrow(rd) - 1) / (as.numeric(rd$date[nrow(rd)] - rd$date[1]) / 365.25)
    return(list(R = R, ppy = ppy, dates = rd$date))
  }
  R <- as.matrix(x)
  if (is.null(colnames(R))) colnames(R) <- paste0("A", seq_len(ncol(R)))
  if (!is.null(assets)) {
    miss <- setdiff(assets, colnames(R))
    if (length(miss)) stop(chk_msg("m.dep_returns", paste(miss, collapse = ", ")))
    R <- R[, assets, drop = FALSE]
  }
  if (!is.numeric(R)) stop(chk_msg("c.m_opt_returns"))
  .opt_check_finite(R)
  list(R = R[stats::complete.cases(R), , drop = FALSE], ppy = switch(frequency, day = 252, week = 52, month = 12), dates = NULL)
}

# Eingabe x und assets der Optimierungsfunktionen (seit 1.6.4): assets NULL oder Namen ohne NA, doppelte und
# 'date'; bei Kursdaten (Tabelle mit 'date') Datumsspalte kein Faktor und die Anlagen als Zahlenspalten
# (keine Wahrheitswerte). Renditematrizen prueft .opt_returns.
.opt_check_x <- function(x, assets, fn) {
  .e4_names(assets, fn, "assets", null_ok = TRUE)
  if (is.data.frame(x) && "date" %in% names(x)) {
    chk_col_nofactor(x, "date", fn)
    if (!is.null(assets)) { chk_cols(x, assets, fn); for (a in assets) .e4_numcol(x, a, fn) }
  } else if (is.data.frame(x)) {                                  # Renditetabelle: nur Zahlenspalten
    for (a in intersect(assets %||% names(x), names(x))) .e4_numcol(x, a, fn)
  }
  invisible(x)
}

#' Unendliche Renditen (Inf, -Inf) einer Renditematrix mit Spalte und Zeile melden
#' (Kursdaten prueft bereits .dep_returns())
#' @keywords internal
#' @noRd
.opt_check_finite <- function(R) {
  bad <- which(is.infinite(R), arr.ind = TRUE)
  if (!nrow(bad)) return(invisible())
  cols <- unique(colnames(R)[bad[, 2]])
  stop(chk_msg("m.opt_check_finite", paste0("'", cols, "'", collapse = ", "), nrow(bad), min(bad[bad[, 2] == bad[1, 2], 1])))
}

#' alpha pruefen: Tail-Wahrscheinlichkeit als Anteil in (0, 0.5]
#' @keywords internal
#' @noRd
.opt_check_alpha <- function(alpha, fn) {
  if (is.numeric(alpha) && length(alpha) == 1 && is.finite(alpha) && alpha > 0 && alpha <= 0.5) return(invisible())
  # seit 1.6.4 ohne den Wert, Hinweise wertfrei (wie 12)
  hint <- if (!is.factor(alpha) && is.numeric(alpha) && length(alpha) == 1 && is.finite(alpha)) {
    if (alpha >= 1) " - als Anteil angeben (Prozentangaben durch 100 teilen)"
    else if (alpha > 0.5) " - gemeint ist der Tail-Anteil, nicht das Konfidenzniveau (alpha = 1 - Konfidenzniveau)"
    else "" } else ""
  stop(chk_msg("e.alpha_anteil", fn, hint))   # seit 1.6.5 aus der Tabelle
}

# Je Zeile t von X: sum((x_t x_t' - S1)^2) / N wie nrm(.sl_tcrossprod(X[t, ]) - S1) (seit 1.6.3 blockweise ohne Schleife je
# Zeile): rowSums addiert je Zeile in long double in derselben Folge (spaltenweise ueber die N x N Elemente) wie sum(),
# x_i x_j ist ein einzelnes Produkt
.opt_lw_rows <- function(X, S1) {
  Tn <- nrow(X); N <- ncol(X); out <- numeric(Tn)
  ii <- rep(seq_len(N), times = N); jj <- rep(seq_len(N), each = N); s1 <- as.vector(S1)
  step <- max(1L, as.integer(2^20 %/% (N * N)))
  for (a in seq(1L, Tn, by = step)) {
    r <- a:min(Tn, a + step - 1L); Xb <- X[r, , drop = FALSE]
    A <- Xb[, ii, drop = FALSE] * Xb[, jj, drop = FALSE] - rep(s1, each = length(r))
    out[r] <- rowSums(A^2) / N
  }
  out
}

# Merker fuer .opt_cov innerhalb von portfolio_optimize (seit 1.6.3): on, R, type, val
.opt_cov_memo <- new.env(parent = emptyenv())
.opt_cov_memo$on <- FALSE

#' Kovarianzschaetzer
#'
#' sample: Stichprobe; ledoit_wolf: Schrumpfung auf skalierte Einheitsmatrix
#' (Ledoit & Wolf 2004); ewma: exponentiell gewichtet (Halbwertszeit ein
#' Viertel der Stichprobe, hoechstens 52 Perioden); denoise: Eigenwerte der
#' Korrelationsmatrix unterhalb der Marchenko-Pastur-Grenze gemittelt (Laloux
#' et al. 1999; Lopez de Prado 2020); gerber: Gerber-Statistik (Gerber et al.
#' 2022), robust gegen kleine Bewegungen und Ausreisser.
#' @keywords internal
#' @noRd
.opt_cov <- function(R, type = c("sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1")) {
  type <- match.arg(type)
  m <- .opt_cov_memo
  if (isTRUE(m$on) && identical(m$type, type) && identical(m$R, R)) {
    if (!is.null(m$val)) return(m$val)
    quiet <- TRUE; m$on <- FALSE                                # Rechnung wie ohne Merker (auch innere Aufrufe)
    val <- withCallingHandlers(.opt_cov(R, type), warning = function(w) quiet <<- FALSE)
    m$on <- TRUE
    if (quiet) m$val <- val
    return(val)
  }
  S <- .sl_cov(R); N <- ncol(R); Tn <- nrow(R)
  if (type == "sample" || N < 2) return(S)
  psd <- function(M) { e <- .sl_eigen_sym(M); M2 <- e$vectors %m% diag(pmax(e$values, 1e-12), N) %m% t(e$vectors)
                       dimnames(M2) <- dimnames(S); (M2 + t(M2)) / 2 }
  if (type == "ledoit_wolf") {
    X <- sweep(R, 2, colMeans(R))
    S1 <- .sl_crossprod(X) / Tn
    m <- sum(diag(S1)) / N
    nrm <- function(A) sum(A^2) / N
    d2 <- nrm(S1 - diag(m, N))
    b2 <- min(d2, sum(.opt_lw_rows(X, S1)) / Tn^2)
    a2 <- d2 - b2
    if (!isTRUE(d2 > 0)) chk_stop("e4.lw")                        # keine neue Rechnung
    Sh <- (b2 / d2) * diag(m, N) + (a2 / d2) * S1
    dimnames(Sh) <- dimnames(S)
    return(Sh * Tn / (Tn - 1))
  }
  if (type == "ewma") {
    hl <- min(52, max(5, Tn / 4)); lam <- 0.5^(1 / hl)
    w <- lam^((Tn - 1):0); w <- w / sum(w)
    mu <- colSums(R * w); X <- sweep(R, 2, mu)
    return(psd(.sl_crossprod(X * sqrt(w)) / (1 - sum(w^2))))
  }
  sd <- sqrt(diag(S))
  if (type == "denoise") {
    pos <- sd > 0
    if (!all(pos)) {                                 # Anlagen ohne Schwankung: Kovarianz 0, Rest entrauschen
      out <- S * 0
      if (sum(pos) > 0) out[pos, pos] <- .opt_cov(R[, pos, drop = FALSE], "denoise")
      return(out)
    }
    C <- stats::cov2cor(S); e <- .sl_eigen_sym(C)
    lmax <- (1 + sqrt(N / Tn))^2
    noise <- e$values < lmax
    if (sum(noise) > 1) e$values[noise] <- mean(e$values[noise])
    C2 <- e$vectors %m% diag(e$values, N) %m% t(e$vectors); C2 <- stats::cov2cor(C2)
    return(psd(C2 * outer(sd, sd)))
  }
  # Gerber-Statistik: Schwelle H = sd / 2, n_c konkordante, n_d diskordante Perioden (beide ueber bzw. unter der
  # Schwelle). Seit 1.6.6 "gerber" wie im Aufsatz verwendet (Gerber et al. 2022,
  # Gleichung A-3): (n_c - n_d) / (T - n_NN), n_NN = Perioden, in denen beide Renditen innerhalb der Schwelle liegen;
  # positiv semidefinit, die Eigenwertkorrektur greift nur noch als Sicherung (kleinster Eigenwert unter 1e-12).
  # "gerber_a1": bisherige Form (Gleichung A-1/3) (n_c - n_d) / (n_c + n_d) mit Eigenwertkorrektur (bis 1.6.5 "gerber").
  H <- 0.5 * sd
  Up <- sweep(R, 2, H, ">="); Dn <- sweep(R, 2, -H, "<=")
  Uu <- .sl_crossprod(Up * 1); Dd <- .sl_crossprod(Dn * 1); Ud <- .sl_crossprod(Up * 1, Dn * 1)
  nc <- Uu + Dd; nd <- Ud + t(Ud)
  if (type == "gerber_a1") {
    G <- ifelse(nc + nd > 0, (nc - nd) / (nc + nd), 0); diag(G) <- 1
    return(psd(G * outer(sd, sd)))
  }
  den <- Tn - .sl_crossprod((!(Up | Dn)) * 1)
  G <- ifelse(den > 0, (nc - nd) / den, 0); diag(G) <- 1
  M <- G * outer(sd, sd); dimnames(M) <- dimnames(S)
  ev <- .sl_eigen_sym(M, only.values = TRUE)$values
  if (anyNA(ev) || min(ev) < 1e-12) psd(M) else M
}

#' Projektion auf {sum w = 1, lo <= w <= hi}
#' @keywords internal
#' @noRd
.proj_capped_simplex <- function(v, lo, hi) .proj_box_simplex(as.numeric(v), as.numeric(lo), as.numeric(hi))

#' min 0.5 w'Qw + c'w auf dem beschraenkten Simplex (Kern in C++: .qp_box_simplex). Seit 1.6.6
#' mit L = NaN: duales Verfahren der aktiven Menge nach Goldfarb & Idnani (1983) im Kern;
#' nur wenn Q nicht positiv definit ist, FISTA mit adaptivem Neustart wie bisher (w0, maxit, tol; L = groesster
#' Eigenwert, im Kern bestimmt)
#' @keywords internal
#' @noRd
.qp_simplex <- function(Q, cvec, lo, hi, w0 = NULL, maxit = 20000L, tol = 1e-12) {
  N <- ncol(Q); Q <- as.matrix(Q); storage.mode(Q) <- "double"
  .qp_box_simplex(Q, as.numeric(cvec), as.numeric(lo), as.numeric(hi), as.numeric(w0 %||% rep(1 / N, N)),
                  NaN, as.integer(maxit), tol)
}

#' Risikoparitaet mit Risikobudgets (Spinu 2013, gedaempftes Newton)
#' @keywords internal
#' @noRd
.risk_parity <- function(S, b) {
  N <- ncol(S); y <- 1 / sqrt(diag(S)); y <- y / sum(y)
  f <- function(y) 0.5 * drop(t(y) %m% S %m% y) - sum(b * log(y))
  for (it in 1:200) {
    g <- drop(S %m% y) - b / y
    H <- S + diag(b / y^2, N)
    dx <- .sl_solve_spd(H, g)                         # H symmetrisch positiv definit (Cholesky, slc)
    step <- 1
    # seit 1.6.4 f(y) einmal je Schritt, wenn y > 0 (dann ohne Meldung); sonst wie bisher je Pruefung
    fy <- if (isTRUE(all(y > 0))) f(y)
    while (any(y - step * dx <= 0) || f(y - step * dx) > (if (is.null(fy)) f(y) else fy) - 1e-4 * step * sum(g * dx)) {
      step <- step / 2; if (step < 1e-12) break }
    y <- y - step * dx
    if (max(abs(dx * step)) < 1e-14) break
  }
  y / sum(y)
}

#' Hierarchical Risk Parity (Lopez de Prado 2016)
#' @keywords internal
#' @noRd
.hrp <- function(S) {
  N <- ncol(S); if (N == 1) return(1)
  C <- stats::cov2cor(S)
  Dm <- (1 - C) / 2; Dm[Dm < 0] <- 0
  # seit 1.6.5 wie Lopez de Prado (2016), Stufe 1: Baum auf dem euklidischen Abstand der
  # Spalten der Abstandsmatrix d = sqrt((1 - rho) / 2) (bis 1.6.4 direkt auf d)
  D <- .sl_dist(sqrt(Dm))
  ord <- .sl_hclust(D, method = "single")$order
  w <- rep(1, N)
  clusters <- list(ord)
  while (length(clusters)) {
    nxt <- list()
    for (cl in clusters) if (length(cl) > 1) {
      h <- floor(length(cl) / 2); c1 <- cl[1:h]; c2 <- cl[(h + 1):length(cl)]
      cv <- function(ix) { s <- S[ix, ix, drop = FALSE]; iv <- 1 / diag(s); iv <- iv / sum(iv); drop(t(iv) %m% s %m% iv) }
      v1 <- cv(c1); v2 <- cv(c2); a <- 1 - v1 / (v1 + v2)
      w[c1] <- w[c1] * a; w[c2] <- w[c2] * (1 - a)
      nxt <- c(nxt, list(c1), list(c2))
    }
    clusters <- nxt
  }
  w / sum(w)
}

#' Minimaler CVaR: seit 1.6.6 exaktes lineares Programm im Kern; nur im Rueckfall die geglaettete
#' Rockafellar-Uryasev-Formulierung (FISTA mit Schrittweitensuche und Neustart)
#' @keywords internal
#' @noRd
.min_cvar <- function(R, alpha, lo, hi, coarse = TRUE) {
  N <- ncol(R); R <- as.matrix(R); storage.mode(R) <- "double"; sc <- .sl_sd(as.vector(R))
  w <- .proj_capped_simplex(rep(1 / N, N), lo, hi)
  zeta <- stats::quantile(-drop(R %m% w), 1 - alpha, names = FALSE)
  # seit 1.6.5: ohne die grobe Vorstufe (cvar_coarse = FALSE) nur die feine Glaettung 0,005 sd; der Kern
  # meldet als letzten Wert, ob die letzte Stufe die Schrittgrenze erreicht hat (dann immer eine Warnung)
  x <- .min_cvar_core(R, alpha, as.numeric(lo), as.numeric(hi), w, zeta, sc * (if (coarse) c(0.05, 0.005) else 0.005), 2000L)
  if (x[N + 1L] != 0) warning(chk_msg("c.cvar_grenze", "min_cvar", 2000L), call. = FALSE)
  x[seq_len(N)]
}

#' Conditional Drawdown at Risk (Mittel der schlechtesten alpha-Anteile der
#' Drawdowns der kumulierten, nicht aufgezinsten Rendite; Chekhlov et al. 2005)
#' @keywords internal
#' @noRd
.cdar_hist <- function(r, alpha) {
  C <- c(0, cumsum(r)); D <- cummax(C) - C; D <- D[-1]
  v <- stats::quantile(D, 1 - alpha, names = FALSE); mean(D[D >= v])
}

#' Minimaler CDaR: seit 1.6.6 exaktes lineares Programm im Kern; nur im Rueckfall projizierter Subgradient
#' mit Mittelung
#' @keywords internal
#' @noRd
.min_cdar <- function(R, alpha, lo, hi, iters = 3000L) {
  R <- as.matrix(R); storage.mode(R) <- "double"
  .min_cdar_core(R, alpha, as.numeric(lo), as.numeric(hi), as.integer(iters))
}

#' Historischer CVaR (erwarteter Verlust jenseits des VaR, positiv)
#' @keywords internal
#' @noRd
.cvar_hist <- function(r, alpha) { L <- -r; v <- stats::quantile(L, 1 - alpha, names = FALSE); mean(L[L >= v]) }

#' Grenzen auf Anlagen abbilden: Skalar, benannter Vektor (nicht genannte
#' Anlagen = default) oder unbenannter Vektor mit einem Wert je Anlage
#' (positionsweise)
#' @keywords internal
#' @noRd
.opt_bounds <- function(b, nm, default, what = "upper") {
  if (is.factor(b) || !is.numeric(b) || !is.null(dim(b)) || !length(b) || anyNA(b))   # seit 1.6.4 ohne Wert
    stop(chk_msg("c.m_opt_bounds", what))
  if (is.null(names(b))) {
    if (length(b) == 1) return(rep(as.numeric(b), length(nm)))
    if (length(b) == length(nm)) return(as.numeric(b))
    stop(chk_msg("m.opt_bounds", what, length(b), length(nm)))
  }
  unk <- setdiff(names(b), nm)
  if (length(unk)) stop(chk_msg("m.opt_bounds_2", what, paste0("'", unk, "'", collapse = ", "), paste(nm, collapse = ", ")))
  v <- stats::setNames(rep(default, length(nm)), nm); v[names(b)] <- b; unname(v)
}

#' Unter- und Obergrenzen pruefen (Long-only, erfuellbar)
#' @keywords internal
#' @noRd
.opt_check_bounds <- function(lower, upper, nm) {
  lo <- .opt_bounds(lower, nm, 0, "lower"); hi <- .opt_bounds(upper, nm, 1, "upper")
  hi[hi == Inf] <- 1                                # Inf = keine Obergrenze; bei Long-only mit Summe 1 gleichwertig zu 1
  if (any(hi > 1)) {                                # vermutlich Prozent statt Anteil (26 statt 0.26)
    big <- which(hi > 1)
    w <- simpleWarning(chk_msg("m.opt_check_bounds_2",   # seit 1.6.6 aus der Tabelle
                               paste(sprintf("%s = %s", nm[big], format(hi[big])), collapse = ", ")))
    class(w) <- c("SimLevBoundsPercent", class(w)); warning(w)
  }
  if (any(lo < 0)) stop(chk_msg("c.m_opt_check_bounds"))   # seit 1.6.4 ohne Wert
  if (sum(lo) > 1 + 1e-12 || sum(hi) < 1 - 1e-12 || any(lo > hi))
    stop(chk_msg("m.opt_check_bounds", sum(lo), sum(hi)))
  list(lo = lo, hi = hi)
}

#' Anlagen ohne Schwankung (Volatilitaet 0, z. B. Geldmarkt mit festem Zins)
#' @keywords internal
#' @noRd
.opt_flat <- function(S, nm) nm[sqrt(pmax(diag(S), 0)) <= 1e-10]

# Kovarianz nicht darstellbar (endliche Renditen mit Ueberlauf, z. B. um 1e160): klare Meldung statt Rohfehler bzw.
# stiller Gewichte (seit 1.6.5)
.opt_check_cov <- function(S, nm) {
  if (all(is.finite(S))) return(invisible())
  bad <- nm[vapply(seq_along(nm), function(j) !all(is.finite(S[, j])), TRUE)]
  chk_stop("c.cov_ueberlauf", "x", paste0("'", bad, "'", collapse = ", "))
}

# Hinweis zu cov = "ledoit_wolf" bei sehr verschiedenen Varianzen (seit 1.6.5): groesste
# zu kleinster Stichprobenvarianz ueber 100
.opt_lw_hint <- function(R, fn) {
  if (ncol(R) < 2L || nrow(R) < 2L) return(invisible())
  v <- diag(.sl_cov(R))
  if (all(is.finite(v)) && max(v) > 100 * min(v)) message(chk_msg("c.lw_hinweis", fn))
  invisible()
}

# Punkt "Max. Sharpe" der Effizienzgrenze (seit 1.6.5): unter den Punkten mit Sharpe Ratio innerhalb relativ
# 1e-9 des Maximums der mit der hoechsten Rendite (sonst hinge die Wahl bei gleicher Sharpe Ratio an der letzten Stelle)
.front_best <- function(f) {
  sh <- f$sharpe
  if (!any(!is.na(sh))) return(which.max(sh))
  mx <- max(sh, na.rm = TRUE)
  cand <- which(!is.na(sh) & sh >= mx - 1e-9 * abs(mx))
  cand[which.max(f$expected_return[cand])]
}
.front_flat <- function(f) {
  sh <- f$sharpe[!is.na(f$sharpe)]
  length(sh) > 1L && all(sh >= max(sh) - 1e-9 * abs(max(sh)))
}

#' Ein Optimierungsschritt auf einer Renditematrix
#' @keywords internal
#' @noRd
.opt_core <- function(R, method, lo, hi, cov_type, mu, risk_free, risk_aversion, budget, alpha, ppy, cvar_coarse = TRUE) {
  nm <- colnames(R); N <- ncol(R)
  S <- .opt_cov(R, cov_type) * ppy
  .opt_check_cov(S, nm)
  m <- if (is.null(mu)) colMeans(R) * ppy else { v <- stats::setNames(rep(NA_real_, N), nm); v[names(mu)] <- mu / 100; v }
  mu_miss <- function() if (anyNA(m))
    stop(chk_msg("c.m_mu_miss", method, paste0("'", nm[is.na(m)], "'", collapse = ", ")))
  rf <- risk_free / 100
  sharpe_of <- function(w, mm) (sum(w * mm) - rf) / sqrt(drop(t(w) %m% S %m% w))
  # seit 1.6.6 ein quadratisches Programm nach Cornuejols & Tuetuencue (2007) im Kern (.qp_max_ratio): exaktes
  # Optimum; nur wenn es nicht loesbar ist (keine Ueberrendite > 0 auf der zulaessigen Menge) oder die Kovarianz nicht
  # positiv definit ist, die Suche entlang der Effizienzgrenze wie bis 1.6.5 (samt Hinweis c.sharpe_rand)
  best_sharpe <- function(mm) {
    w <- .qp_max_ratio(S, as.numeric(mm), rf, lo, hi)
    if (!anyNA(w)) return(w)
    lg <- seq(log(500), log(0.05), length.out = 30)
    ws <- vector("list", length(lg)); prev <- NULL
    for (k in seq_along(lg)) { ws[[k]] <- .qp_simplex(exp(lg[k]) * S, -mm, lo, hi, prev, tol = 1e-10); prev <- ws[[k]] }
    sh <- vapply(ws, sharpe_of, 0, mm = mm); k <- which.max(sh)
    # seit 1.6.5 (a): liegt das beste Rasterelement am Rand, das Raster in diese Richtung je Faktor 10
    # verlaengern, bis die Sharpe Ratio nicht mehr steigt oder lambda * max(diag S) ausserhalb [1e-12, 1e12] liegt
    # (dann Hinweis); sonst unveraendert
    if (k == 1L || k == length(lg)) {
      md <- max(diag(S)); up <- k == 1L
      repeat {
        x <- if (up) lg[1L] + log(10) else lg[length(lg)] - log(10)
        if (!is.finite(md) || exp(x) * md > 1e12 || exp(x) * md < 1e-12) {
          warning(chk_msg("c.sharpe_rand", method), call. = FALSE); break }
        w0 <- if (up) ws[[1L]] else ws[[length(ws)]]
        wn <- .qp_simplex(exp(x) * S, -mm, lo, hi, w0, tol = 1e-10); sn <- sharpe_of(wn, mm)
        s0 <- if (up) sh[1L] else sh[length(sh)]
        if (up) { lg <- c(x, lg); ws <- c(list(wn), ws); sh <- c(sn, sh) }
        else { lg <- c(lg, x); ws <- c(ws, list(wn)); sh <- c(sh, sn) }
        if (!isTRUE(sn > s0)) break
      }
      k <- which.max(sh)
    }
    a <- lg[min(length(lg), k + 1)]; b <- lg[max(1, k - 1)]; w0 <- ws[[k]]
    fx <- function(x) { w <- .qp_simplex(exp(x) * S, -mm, lo, hi, w0, tol = 1e-11); list(w = w, s = sharpe_of(w, mm)) }
    gr <- (sqrt(5) - 1) / 2
    x1 <- b - gr * (b - a); x2 <- a + gr * (b - a); f1 <- fx(x1); f2 <- fx(x2)
    for (i in 1:25) {
      if (f1$s > f2$s) { b <- x2; x2 <- x1; f2 <- f1; x1 <- b - gr * (b - a); f1 <- fx(x1) }
      else { a <- x1; x1 <- x2; f1 <- f2; x2 <- a + gr * (b - a); f2 <- fx(x2) }
    }
    best <- list(ws[[k]], f1$w, f2$w)[[which.max(c(sh[k], f1$s, f2$s))]]
    best
  }
  default_bounds <- all(lo == 0) && all(hi == 1)
  if (method %in% c("inverse_vol", "risk_parity", "hrp") && N > 1 && length(fl <- .opt_flat(S, nm)))
    stop(chk_msg("c.m_fx", method, paste0("'", fl, "'", collapse = ", ")))
  w <- switch(method,
    equal = { if (!default_bounds) warning(chk_msg("c.m_fx_2")); rep(1 / N, N) },
    inverse_vol = { if (!default_bounds) warning(chk_msg("c.m_fx_3"))
                    if (N == 1L) 1 else { v <- 1 / sqrt(diag(S)); v / sum(v) } },   # seit 1.6.5 eine Anlage: 1
    min_variance = .qp_simplex(S, rep(0, N), lo, hi),
    mean_variance = { mu_miss(); .qp_simplex(risk_aversion * S, -m, lo, hi) },
    max_sharpe = { mu_miss(); best_sharpe(m) },
    max_diversification = { rf <- 0; best_sharpe(sqrt(diag(S))) },
    risk_parity = { if (!default_bounds) warning(chk_msg("c.m_fx_4"))
                    b <- if (is.null(budget)) rep(1 / N, N) else {
                      v <- .opt_bounds(budget, nm, 0, "budget")
                      if (any(v < 0) || sum(v) <= 0) stop(chk_msg("c.m_fx_5"))
                      v / sum(v) }
                    # seit 1.6.5: eine Anlage Gewicht 1; Budget 0 = Gewicht 0, Risikoparitaet nur ueber die
                    # Anlagen mit Budget > 0
                    if (N == 1L) 1 else if (all(b > 0)) .risk_parity(S, b) else {
                      pos <- b > 0; wr <- numeric(N)
                      wr[pos] <- if (sum(pos) == 1L) 1 else .risk_parity(S[pos, pos, drop = FALSE], b[pos] / sum(b[pos]))
                      wr } },
    hrp = { if (!default_bounds) warning(chk_msg("c.m_fx_6")); .hrp(S) },
    min_cvar = .min_cvar(R, alpha, lo, hi, cvar_coarse),
    min_cdar = .min_cdar(R, alpha, lo, hi),
    stop(chk_msg("m.fx", method)))
  w[abs(w) < 1e-12] <- 0
  stats::setNames(w / sum(w), nm)
}

#' Portfolio optimieren
#'
#' Bestimmt Gewichte fuer ein Long-only-Portfolio (Summe 1) mit optionalen
#' Grenzen je Anlage aus historischen Periodenrenditen. Eingabe ist entweder
#' ein data.frame mit Kursen oder eine fertige Renditematrix; Ergebnis sind
#' Gewichte, Kennzahlen und Risikobeitraege.
#'
#' Renditen: Bei einem data.frame mit Spalte \code{date} werden die Kurse
#' wie in [dependence_analysis()] aufbereitet (Fortschreiben fehlender Werte,
#' letzte Zeile je ISO-Woche bzw. Kalendermonat, bei \code{"day"} jede Zeile
#' ausser Tagen, an denen sich keine Anlage bewegt) und in einfache Renditen
#' \eqn{P_t / P_{t-1} - 1} (Anteile) umgerechnet; die Perioden je Jahr
#' werden aus den Daten ermittelt. Seit 1.6.5 entfaellt eine angebrochene
#' letzte Periode: ist der Abstand der letzten beiden Periodenenden kuerzer
#' als die Haelfte des mittleren Abstands (z. B. Daten bis Montag bei
#' Wochenrenditen), zaehlt diese Periode weder in den Perioden je Jahr noch
#' in Mittelwert und Kovarianz (Daten bis zum Periodenende unveraendert;
#' \code{portfolio_rolling()} rechnet seine Fenster wie bisher). Jede andere Eingabe wird als Matrix
#' einfacher Periodenrenditen als Anteil (0.01 = 1 %) behandelt; Zeilen mit
#' fehlenden Werten entfallen, unendliche Renditen (\code{Inf}) sind ein
#' Fehler (mit Spalte und Zeile), die Perioden je Jahr sind dann fest 252
#' (\code{"day"}), 52 (\code{"week"}) bzw. 12 (\code{"month"}). Erwartete
#' Renditen und Kovarianz werden mit diesen Perioden je Jahr annualisiert.
#'
#' \tabular{ll}{
#'   \code{min_variance} \tab minimale Varianz \cr
#'   \code{mean_variance} \tab \eqn{\max \mu'w - \frac{\gamma}{2} w'\Sigma w} mit Risikoaversion \code{risk_aversion} \cr
#'   \code{max_sharpe} \tab maximale Sharpe Ratio (seit 1.6.6 exaktes Optimum als ein quadratisches Programm nach Cornuejols & Tuetuencue 2007; bis 1.6.5 Suche entlang der Effizienzgrenze) \cr
#'   \code{max_diversification} \tab maximales Diversifikationsverhaeltnis \eqn{w'\sigma / \sqrt{w'\Sigma w}} (Choueifaty & Coignard 2008; seit 1.6.6 exaktes Optimum wie \code{max_sharpe}) \cr
#'   \code{risk_parity} \tab gleiche (oder vorgegebene, \code{budget}) Risikobeitraege (Spinu 2013) \cr
#'   \code{hrp} \tab Hierarchical Risk Parity (Lopez de Prado 2016; Clusterbaum seit 1.6.5 wie dort auf dem euklidischen Abstand der Spalten von \eqn{d = \sqrt{(1 - \rho)/2}}) \cr
#'   \code{min_cvar} \tab minimaler historischer CVaR (Rockafellar & Uryasev 2000; seit 1.6.6 exakt als lineares Programm, bis 1.6.5 geglaettet) \cr
#'   \code{min_cdar} \tab minimaler Conditional Drawdown at Risk (Chekhlov, Uryasev & Zabarankin 2005; seit 1.6.6 exakt als lineares Programm) \cr
#'   \code{inverse_vol}, \code{equal} \tab einfache Heuristiken (\code{inverse_vol}: Gewichte proportional zu \eqn{1/\sigma_i}, \eqn{\sigma_i^2} aus der Diagonale der Kovarianz nach \code{cov}, also mit Mittelwertabzug; die Rotation \code{tactical_rotation(weighting = "inverse_vol")} rechnet ohne Mittelwertabzug, siehe dort)
#' }
#'
#' Die quadratischen Programme (\code{min_variance}, \code{mean_variance}, \code{max_sharpe},
#' \code{max_diversification}, [portfolio_frontier()]) loest SimLev seit 1.6.6
#' mit dem dualen Verfahren der aktiven Menge nach Goldfarb & Idnani (1983) wie R quadprog, nur bei
#' nicht positiv definiter Kovarianz (z. B. mehr Anlagen als Perioden) wie bis 1.6.5 mit FISTA; die
#' Gewichte aendern sich dadurch nur in den letzten Stellen. \code{min_cvar} und \code{min_cdar}
#' loesen seit 1.6.6 das lineare Programm von Rockafellar & Uryasev (2000) bzw. Chekhlov, Uryasev &
#' Zabarankin (2005) exakt (Simplex-Verfahren); bis 1.6.5 lagen die Ergebnisse der Glaettung bzw.
#' des Subgradientenverfahrens bis rund 0,3 \% ueber dem Optimum (Gewichte bis rund 4 Prozentpunkte
#' daneben).
#' Das lineare Programm minimiert den CVaR nach Rockafellar & Uryasev: das
#' Mittel ueber genau die Masse \code{alpha} der schlechtesten Perioden, die
#' Grenzperiode anteilig (wie \code{\link[=scenario_risk]{scenario_risk()}}). Die ausgewiesene Kennzahl
#' \code{cvar} ist dagegen der historische CVaR wie in \code{\link[=result_analysis]{result_analysis()}} (Mittel
#' aller Verluste ab dem Quantil nach Typ 7, wie PerformanceAnalytics). Bei
#' ganzzahligem \code{alpha} mal Periodenzahl und ohne gleiche Werte stimmen
#' beide ueberein, sonst unterscheiden sie sich leicht.
#'
#' \code{max_sharpe} und \code{max_diversification} loesen seit 1.6.6 ein einziges quadratisches
#' Programm und liefern das exakte Optimum (Cornuejols & Tuetuencue 2007, Abschnitt 8.2): mit
#' \eqn{y = \kappa w} (\eqn{\kappa > 0}) wird \eqn{y'\Sigma y} minimiert unter
#' \eqn{(\mu - r_f)'y = 1} und \eqn{lower_i \sum_j y_j \le y_i \le upper_i \sum_j y_j}; die
#' Gewichte sind \eqn{w = y / \sum_j y_j} (\code{max_diversification}: Volatilitaeten \eqn{\sigma}
#' statt \eqn{\mu - r_f}). Bis 1.6.5 suchte SimLev die beste Sharpe Ratio entlang der
#' Effizienzgrenze (rund 55 Teilprobleme); die Gewichte lagen meist um 1e-8 neben dem Optimum, mit
#' Grenzen in Einzelfaellen bis rund 1e-3. Hat kein zulaessiges Portfolio eine erwartete Rendite ueber
#' \code{risk_free} (dann ist das Programm nicht loesbar) oder ist die Kovarianz nicht positiv
#' definit, sucht SimLev wie bisher entlang der Effizienzgrenze, mit einem Hinweis, wenn das beste
#' Portfolio am Rand des Suchbereichs liegt.
#'
#' Erwartete Renditen aus der Historie sind sehr unsicher; Verfahren, die sie
#' nutzen (\code{max_sharpe}, \code{mean_variance}), reagieren stark auf
#' Schaetzfehler. \code{resample} mittelt die Gewichte ueber Block-Bootstrap-
#' Stichproben der Historie (Michaud-Resampling) und glaettet diese
#' Abhaengigkeit.
#'
#' @param x data.frame mit Spalte \code{date} (Date) und Kursspalten
#'   (Kursniveaus, keine Renditen) oder numerische Matrix bzw. data.frame
#'   ohne \code{date} mit einfachen Periodenrenditen als Anteil (Zeilen =
#'   Perioden, Spalten = Anlagen; ohne Spaltennamen \code{A1}, \code{A2},
#'   ...).
#' @param assets Zeichenvektor der zu verwendenden Spalten. \code{NULL}
#'   (Standard) = alle numerischen Spalten ausser \code{date} bzw. alle
#'   Spalten der Matrix.
#' @param method Verfahren (siehe Tabelle oben): \code{"min_variance"}
#'   (Standard), \code{"max_sharpe"}, \code{"mean_variance"},
#'   \code{"max_diversification"}, \code{"risk_parity"}, \code{"hrp"},
#'   \code{"min_cvar"}, \code{"min_cdar"}, \code{"inverse_vol"} oder
#'   \code{"equal"}. \code{risk_parity}, \code{hrp}, \code{inverse_vol} und
#'   \code{equal} ignorieren \code{lower}/\code{upper} (mit Warnung, wenn
#'   andere als die Standardgrenzen angegeben sind). \code{risk_parity},
#'   \code{hrp} und \code{inverse_vol} brechen bei Anlagen ohne Schwankung
#'   (Volatilitaet 0, z. B. Geldmarkt mit festem Zins) mit Fehler ab; seit
#'   1.6.5 erhaelt eine einzige Anlage in allen Verfahren das Gewicht 1 (ohne
#'   Schwankung mit dem Hinweis "Portfolio ohne Schwankung"). Suchen
#'   \code{max_sharpe} und \code{max_diversification} entlang der
#'   Effizienzgrenze (seit 1.6.6 nur noch, wenn ihr quadratisches Programm nicht
#'   loesbar ist), wird der Suchbereich der Risikoaversion (0,05 bis 500) seit
#'   1.6.5 verlaengert, wenn das Optimum am Rand liegt (sehr ruhige Anlagen,
#'   sehr kleine Praemie).
#' @param lower,upper Unter- und Obergrenzen der Gewichte als Anteil (0.6 =
#'   60 %): Skalar fuer alle Anlagen, benannter Vektor (nicht genannte
#'   Anlagen erhalten 0 bzw. 1; unbekannte Namen sind ein Fehler) oder
#'   unbenannter Vektor mit genau einem Wert je Anlage (in der Reihenfolge
#'   der Spalten; andere Laengen sind ein Fehler). Standard 0 und 1. Keine
#'   NA; \code{lower} >= 0 (Long-only). Erforderlich ist
#'   sum(lower) <= 1 <= sum(upper) und lower <= upper. \code{Inf} in
#'   \code{upper} bedeutet keine Obergrenze und wird als 1 gefuehrt (auch in
#'   \code{bounds}); andere Obergrenzen > 1 wirken ebenfalls wie 1, erzeugen
#'   aber eine Warnung (vermutlich Prozent statt Anteil, z. B. 26 statt
#'   0.26).
#' @param cov Kovarianzschaetzer: \code{"sample"} (Standard, Stichprobe),
#'   \code{"ledoit_wolf"} (Schrumpfung auf skalierte Einheitsmatrix, Ledoit &
#'   Wolf 2004), \code{"ewma"} (exponentiell gewichtet, Halbwertszeit ein
#'   Viertel der Stichprobe, 5 bis 52 Perioden), \code{"denoise"}
#'   (Marchenko-Pastur-Rauschfilter, Laloux et al. 1999) oder
#'   \code{"gerber"} (Gerber-Statistik, Gerber et al. 2022) oder \code{"gerber_a1"}
#'   (seit 1.6.6; bis 1.6.5 \code{"gerber"}).
#'   \code{"ledoit_wolf"} rechnet wie Ledoit & Wolf (2004) und bezieht die
#'   geschrumpfte Matrix auf den Teiler \eqn{T - 1} der Stichprobenkovarianz, also
#'   mit dem Faktor \eqn{T/(T - 1)} gegenueber der Form mit Teiler \eqn{T} (etwa in
#'   scikit-learn); bei \eqn{T = 104} sind die Varianzen so rund 1 \% groesser.
#'   Die Gewichte von \code{min_variance}, \code{max_sharpe} und
#'   \code{risk_parity} haengen davon nicht ab, \code{mean_variance} und die
#'   ausgewiesene Volatilitaet leicht.
#'   \code{"ledoit_wolf"} eignet sich fuer Anlagen aehnlicher Schwankung: das
#'   Ziel (mittlere Varianz mal Einheitsmatrix) hebt die Varianz ruhiger
#'   Anlagen an (z. B. Geldmarkt neben Aktien) und verschiebt die Gewichte;
#'   unterscheiden sich die Stichprobenvarianzen um mehr als das 100-Fache,
#'   kommt ein Hinweis. \code{"gerber"} zaehlt gemeinsame Bewegungen ueber der
#'   Schwelle 0,5 Standardabweichungen; die Schwelle haengt an der
#'   gewoehnlichen Standardabweichung, ein einzelner grosser Ausreisser kann
#'   die Korrelation einer Anlage deshalb stark verzerren (robust nur gegen
#'   kleine Bewegungen). Seit 1.6.6 rechnet \code{"gerber"} die Form, die die Autoren verwenden (Gleichung A-3): (n_c -
#'   n_d) / (T - n_NN) mit n_NN = Perioden, in denen beide Renditen innerhalb der Schwelle liegen;
#'   sie ist positiv semidefinit. Die bisherige Form (n_c - n_d) / (n_c + n_d) (Gleichung A-1)
#'   bleibt als \code{"gerber_a1"} waehlbar; sie ist bei vielen Anlagen oft nicht positiv
#'   semidefinit, und ihre Eigenwertkorrektur kann die Matrix deutlich verschieben
#'   (min_variance-Gewichte bis 14 Prozentpunkte anders als mit A-3). \code{"denoise"} setzt alle Eigenwerte unter der
#'   Marchenko-Pastur-Grenze \eqn{(1 + \sqrt{N/T})^2} gleich; die Grenze gilt
#'   fuer viele Anlagen, bei wenigen Anlagen (z. B. 2 oder 3) loescht sie auch
#'   echte Korrelationen (bei N = 2 gilt jede Korrelation mit |r| < 0,275 als
#'   Rauschen, wenn T = 120). \code{"ewma"}, \code{"denoise"} und
#'   \code{"gerber_a1"} heben Eigenwerte unter 1e-12 auf 1e-12 an, \code{"gerber"} nur,
#'   wenn ein Eigenwert darunter liegt (Renditen in sehr kleiner Einheit vorher
#'   skalieren).
#' @param mu Optional erwartete Renditen in Prozent p. a. (5 = 5 %), endlich,
#'   ohne NA: benannter Vektor (unbekannte Namen sind ein Fehler), unbenannter
#'   Vektor mit genau einem Wert je Anlage (in der Reihenfolge der Spalten)
#'   oder Skalar (fuer alle Anlagen gleich); nur fuer \code{max_sharpe} und
#'   \code{mean_variance} verwendet (fehlt dort eine Anlage im benannten
#'   Vektor, bricht die Funktion mit ihrem Namen ab). \code{NULL} (Standard) =
#'   historisches arithmetisches Mittel, annualisiert.
#' @param risk_free Risikoloser Zins in Prozent p. a. (Standard 0) fuer
#'   \code{max_sharpe} und die ausgewiesene Sharpe Ratio.
#' @param risk_aversion Risikoaversion \eqn{\gamma} fuer
#'   \code{mean_variance} (Standard 4), bezogen auf Rendite und Varianz als
#'   Anteil p. a.
#' @param budget Risikobudgets fuer \code{risk_parity}: Skalar (gleiche
#'   Budgets), benannter Vektor (nicht genannte Anlagen 0) oder unbenannter
#'   Vektor mit einem Wert je Anlage (Spaltenreihenfolge); Werte >= 0, wird
#'   auf Summe 1 normiert. \code{NULL} (Standard) = gleiche Risikobeitraege.
#'   Anlagen mit Budget 0 erhalten seit 1.6.5 das Gewicht 0, die Risikoparitaet
#'   gilt dann fuer die Anlagen mit Budget > 0 (bis 1.6.4 erfuellte das Ergebnis
#'   die Budgets nicht).
#' @param alpha Tail-Wahrscheinlichkeit als Anteil fuer CVaR und CDaR
#'   (Standard 0.05 = schlechteste 5 % der Perioden bzw. Drawdowns), im
#'   Bereich (0, 0.5]; nicht das Konfidenzniveau (0.95) und nicht in Prozent
#'   (5) - beides ist ein Fehler. Wirkt auf \code{min_cvar},
#'   \code{min_cdar} und die ausgewiesenen Kennzahlen.
#' @param frequency Renditefrequenz: \code{"week"} (Standard), \code{"day"}
#'   oder \code{"month"}. Bei Kursdaten Aggregation (ISO-Woche,
#'   Kalendermonat); bei einer Renditematrix nur die Perioden je Jahr (52,
#'   252, 12).
#' @param resample Anzahl Block-Bootstrap-Stichproben fuer das
#'   Michaud-Resampling (ganze Zahl, Standard 0 = aus); die Gewichte sind
#'   dann das Mittel der Einzeloptimierungen.
#'   Seit 1.6.4 hoechstens 10^8.
#' @param block Mittlere Blocklaenge des stationaeren Bootstraps fuer das
#'   Resampling in Perioden. \code{NULL} (Standard) = \eqn{T^{1/3}} gerundet,
#'   mindestens 2 (T = Anzahl Perioden).
#' @param seed Startwert fuer das Resampling. Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @param cvar_coarse Nur \code{min_cvar}: \code{TRUE} (Standard) glaettet in
#'   zwei Stufen (0,05 und 0,005 Standardabweichungen der Renditen),
#'   \code{FALSE} nur in der feinen Stufe - je nach Daten bis rund 40 % schneller, die Gewichte
#'   aendern sich etwa in der 5. Nachkommastelle (seit 1.6.5). Erreicht die
#'   letzte Stufe die Schrittgrenze (2000 Schritte), warnt die Funktion.
#'   Seit 1.6.6 ohne Wirkung, solange das lineare Programm loest (Regelfall); Glaettung und Warnung
#'   gelten nur im Rueckfall.
#' @return Objekt der Klasse \code{SimLevOptimization}, eine Liste mit
#'   \describe{
#'     \item{weights}{Benannter Gewichtsvektor (Anteile, Summe 1).}
#'     \item{stats}{Benannter Vektor: \code{expected_return} (historisches
#'       Mittel, annualisiert, Anteil p. a.; auch wenn \code{mu} angegeben
#'       ist), \code{volatility} (Anteil p. a.), \code{sharpe} (bei
#'       Volatilitaet 0 wie auch \code{diversification_ratio},
#'       \code{effective_n_risk} und \code{risk_share} \code{NA}, mit Warnung),
#'       \code{cvar} (historischer CVaR je Periode, Verlust positiv, Anteil),
#'       \code{cdar} (CDaR der kumulierten, nicht aufgezinsten Rendite,
#'       Anteil), \code{diversification_ratio}, \code{effective_n}
#'       (\eqn{1 / \sum w^2}), \code{effective_n_risk} (dasselbe fuer die
#'       Risikoanteile).}
#'     \item{risk}{data.frame je Anlage: \code{asset}, \code{weight},
#'       \code{volatility_contribution} (Anteil p. a., Summe =
#'       Volatilitaet), \code{risk_share} (Anteil an der Volatilitaet).}
#'   }
#'   sowie \code{alpha}, \code{method}, \code{bounds} (Matrix der Grenzen),
#'   \code{resampled} (Gewichte je Stichprobe oder \code{NULL}),
#'   \code{cov_type}, \code{frequency}, \code{n_obs} (Anzahl Perioden).
#'   Methoden \code{print} und \code{plot}.
#' @seealso [portfolio_frontier()], [portfolio_risk_contributions()],
#'   [portfolio_rolling()] (Zielgewichte fuer [tactical_simulation()]),
#'   [portfolio_cpcv()].
#' @references Ledoit, O. & Wolf, M. (2004), Journal of Multivariate Analysis
#'   88(2); Spinu, F. (2013), SSRN 2297383; Lopez de Prado, M. (2016), Journal
#'   of Portfolio Management 42(4); Rockafellar, R. T. & Uryasev, S. (2000),
#'   Journal of Risk 2(3); Michaud, R. (1998), Efficient Asset Management;
#'   Choueifaty, Y. & Coignard, Y. (2008), Journal of Portfolio Management 35(1);
#'   Goldfarb, D. & Idnani, A. (1983), Mathematical Programming 27(1);
#'   Cornuejols, G. & Tuetuencue, R. (2007), Optimization Methods in Finance,
#'   Cambridge University Press.
#' @examples
#' set.seed(1); R <- matrix(rnorm(520 * 3, c(0.002, 0.001, 0.0005), c(0.03, 0.02, 0.01)), 520, byrow = TRUE)
#' colnames(R) <- c("aktien", "reits", "anleihen")
#' portfolio_optimize(R, method = "risk_parity")
#' portfolio_optimize(R, method = "min_variance", upper = 0.6)
#' @export
portfolio_optimize <- function(x, assets = NULL,
                               method = c("min_variance", "max_sharpe", "mean_variance", "max_diversification",
                                          "risk_parity", "hrp", "min_cvar", "min_cdar", "inverse_vol", "equal"),
                               lower = 0, upper = 1, cov = c("sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1"), mu = NULL, risk_free = 0,
                               risk_aversion = 4, budget = NULL, alpha = 0.05, frequency = c("week", "day", "month"),
                               resample = 0L, block = NULL, seed = NULL, cvar_coarse = TRUE) {
  method <- match.arg(method); cov <- match.arg(cov); frequency <- match.arg(frequency)
  fn <- "portfolio_optimize"                                      # seit 1.6.4 vor der Rechnung
  chk_bool1(cvar_coarse, fn, "cvar_coarse")                       # seit 1.6.5
  .opt_check_x(x, assets, fn)
  chk_num1(risk_free, fn, "risk_free")
  chk_num1(risk_aversion, fn, "risk_aversion", lo = 0)
  .e4_count(resample, fn, "resample", lo = 0)
  if (!is.null(block)) chk_num1(block, fn, "block", lo = 1)
  rr <- .opt_returns(x, assets, frequency); R <- rr$R; nm <- colnames(R); N <- ncol(R)
  if (nrow(R) < N + 5) stop(chk_msg("m.portfolio_optimize", nrow(R), N, N + 5))
  b <- .opt_check_bounds(lower, upper, nm); lo <- b$lo; hi <- b$hi
  .opt_check_alpha(alpha, "portfolio_optimize")
  if (!is.null(mu)) {                               # wie lower/upper: Skalar, benannt (Namen pruefen) oder ein Wert je Spalte
    mu <- stats::setNames(.opt_bounds(mu, nm, NA_real_, "mu"), nm)
    if (any(is.infinite(mu))) stop(chk_msg("c.m_portfolio_optimize"))   # seit 1.6.4 ohne Wert
  }
  core <- function(Rx) .opt_core(Rx, method, lo, hi, cov, mu, risk_free, risk_aversion, budget, alpha, rr$ppy, cvar_coarse)
  # Kovarianz von R seit 1.6.3 einmal fuer Optimierung (.opt_core) und Kennzahlen (.opt_summary): .opt_cov merkt
  # sich das Ergebnis fuer genau dieses R, wenn seine Rechnung ohne Warnung blieb (sonst wie bisher zweimal)
  memo_alt <- mget(c("on", "R", "type", "val", "wo"), envir = .opt_cov_memo, ifnotfound = list(NULL))
  on.exit(list2env(memo_alt, .opt_cov_memo), add = TRUE)
  .opt_cov_memo$on <- TRUE; .opt_cov_memo$R <- R; .opt_cov_memo$type <- cov; .opt_cov_memo$val <- NULL
  # nur die Gewichte (portfolio_rolling, seit 1.6.4): .opt_summary prueft nur die Volatilitaet mit ihrer Warnung
  wo <- inherits(x, "SimLevOptReturns") && isTRUE(x$weights_only); .opt_cov_memo$wo <- wo
  if (cov == "ledoit_wolf" && !wo) .opt_lw_hint(R, fn)
  w <- core(R)
  wb <- NULL
  if (resample > 0) {
    block <- block %||% max(2, round(nrow(R)^(1 / 3)))
    S <- .sl_main_stream(seed, "portfolio_optimize")                                  # Hauptstrom
    wb <- matrix(vapply(seq_len(resample), function(b) core(R[.sl_boot_idx_stationary(nrow(R), nrow(R), block, stream = S), , drop = FALSE]), numeric(N)),
                 ncol = N, byrow = TRUE)
    colnames(wb) <- nm
    w <- colMeans(wb); w <- w / sum(w)
  }
  out <- .opt_summary(w, R, rr$ppy, cov, risk_free, alpha)
  if (wo) return(out)
  structure(c(out, list(method = method, bounds = rbind(lower = lo, upper = hi), resampled = wb, cov_type = cov,
                        frequency = frequency, n_obs = nrow(R))), class = "SimLevOptimization")
}

#' Kennzahlen eines Gewichtsvektors
#' @keywords internal
#' @noRd
.opt_summary <- function(w, R, ppy, cov_type, risk_free, alpha) {
  wo <- isTRUE(.opt_cov_memo$wo)                    # nur Gewichte (portfolio_rolling, seit 1.6.4): wie Python _opt_vol
  S <- .opt_cov(R, cov_type) * ppy; if (!wo) m <- colMeans(R) * ppy
  vol <- sqrt(max(drop(t(w) %m% S %m% w), 0)); if (!wo) { ret <- sum(w * m); rp <- drop(R %m% w) }
  if (vol <= 1e-10) {                               # Portfolio ohne Schwankung: Quotienten nicht definiert
    warning(chk_msg("c.m_opt_summary"))
    vol <- 0; vq <- NA_real_
  } else vq <- vol
  if (wo) return(list(weights = w))
  rc <- w * drop(S %m% w) / vq
  list(weights = w,
       stats = c(expected_return = ret, volatility = vol, sharpe = (ret - risk_free / 100) / vq,
                 cvar = .cvar_hist(rp, alpha), cdar = .cdar_hist(rp, alpha), diversification_ratio = sum(w * sqrt(diag(S))) / vq,
                 effective_n = 1 / sum(w^2), effective_n_risk = 1 / sum((rc / vq)^2)),
       risk = data.frame(asset = names(w), weight = w, volatility_contribution = if (is.na(vq)) rep(0, length(w)) else rc, risk_share = rc / vq,
                         row.names = NULL, stringsAsFactors = FALSE),
       alpha = alpha)
}

#' @export
print.SimLevOptimization <- function(x, ...) {
  cat(sprintf("SimLev-Optimierung: %s%s (%d Perioden, %s, Kovarianz %s)\n\n", x$method,
              if (!is.null(x$resampled)) sprintf(", Resampling %d", nrow(x$resampled)) else "", x$n_obs, x$frequency, x$cov_type))
  r <- x$risk
  print(data.frame(Anlage = r$asset, Gewicht = sprintf("%.1f %%", 100 * r$weight),
                   Risikoanteil = sprintf("%.1f %%", 100 * r$risk_share), check.names = FALSE), row.names = FALSE)
  s <- x$stats
  cat(sprintf("\nErwartete Rendite %.2f %% p. a. (historisch), Volatilit\u00e4t %.2f %%, Sharpe %.3f\nCVaR(%g) %.2f %% je Periode, CDaR(%g) %.2f %% (kumuliert)\n",
              100 * s["expected_return"], 100 * s["volatility"], s["sharpe"], x$alpha, 100 * s["cvar"], x$alpha, 100 * s["cdar"]))
  cat(sprintf("Diversifikationsverh\u00e4ltnis %.2f, effektive Anzahl: Gewichte %.1f, Risiko %.1f\n",
              s["diversification_ratio"], s["effective_n"], s["effective_n_risk"]))
  invisible(x)
}

#' @export
plot.SimLevOptimization <- function(x, ...) {
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(4, 4.2, 2.6, 1), mgp = c(2.5, 0.6, 0), las = 1, cex.axis = 0.85)
  M <- rbind(Gewicht = x$risk$weight, Risiko = x$risk$risk_share); colnames(M) <- x$risk$asset
  graphics::barplot(100 * M, beside = TRUE, col = c("#2C6E9B", "#B5562B"), border = NA, ylab = "%",
                    main = sprintf("Gewichte und Risikoanteile (%s)", x$method), legend.text = c("Gewicht", "Risikoanteil"),
                    args.legend = list(bty = "n", cex = 0.8))
  invisible(x)
}

#' Effizienzgrenze
#'
#' Berechnet Mean-Variance-effiziente Long-only-Portfolios unter denselben
#' Grenzen wie [portfolio_optimize()]: Fuer \code{n} Risikoaversionen
#' \eqn{\gamma} von 1e4 bis 0.02 (logarithmisch gestuft) wird
#' \eqn{\max \mu'w - \frac{\gamma}{2} w'\Sigma w} geloest, mit
#' historischen Mitteln und Kovarianz (annualisiert). Eingabe und
#' Renditeberechnung wie bei [portfolio_optimize()] (Kurs-data.frame mit
#' \code{date} oder Matrix einfacher Periodenrenditen als Anteil); die Grenzen
#' werden ebenso geprueft (unerfuellbare Grenzen sind ein Fehler).
#' \code{print} zeigt den Punkt mit der kleinsten Volatilitaet
#' ("Minimum-Varianz") und den mit der hoechsten Sharpe Ratio, \code{plot}
#' zeichnet die Grenze mit den Einzelanlagen und markiert den Punkt mit der
#' hoechsten Sharpe Ratio.
#'
#' @inheritParams portfolio_optimize
#' @param n Anzahl der Risikoaversionen (ganze Zahl, Standard 40). Punkte mit
#'   (auf 6 Stellen) gleicher Rendite und Volatilitaet werden nur einmal
#'   behalten; das Ergebnis kann daher weniger Zeilen haben.
#'   Seit 1.6.4 hoechstens 10^6.
#' @return Objekt der Klasse \code{SimLevFrontier} mit \code{frontier}
#'   (data.frame je Punkt: \code{expected_return}, \code{volatility} als
#'   Anteil p. a., \code{sharpe} mit \code{risk_free} (\code{NA} bei
#'   Volatilitaet 0), dann je Anlage eine
#'   Gewichtsspalte), \code{assets} (data.frame der Einzelanlagen:
#'   \code{asset}, \code{expected_return}, \code{volatility}, Anteil p. a.),
#'   \code{risk_free} und \code{frequency}. Methoden \code{print} und
#'   \code{plot}.
#' @seealso [portfolio_optimize()], [portfolio_risk_contributions()].
#' @examples
#' set.seed(1); R <- matrix(rnorm(520 * 3, c(0.002, 0.001, 0.0005), c(0.03, 0.02, 0.01)), 520, byrow = TRUE)
#' colnames(R) <- c("aktien", "reits", "anleihen")
#' ef <- portfolio_frontier(R, n = 20, upper = 0.7)
#' ef
#' head(ef$frontier, 3)
#' @export
portfolio_frontier <- function(x, assets = NULL, n = 40L, lower = 0, upper = 1, cov = c("sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1"),
                               risk_free = 0, frequency = c("week", "day", "month")) {
  cov <- match.arg(cov); frequency <- match.arg(frequency)
  fn <- "portfolio_frontier"                                      # seit 1.6.4 vor der Rechnung
  .opt_check_x(x, assets, fn)
  .e4_count(n, fn, "n", hi = SL_MAX_GITTER)       # Obergrenze wie n_grid
  chk_num1(risk_free, fn, "risk_free")
  rr <- .opt_returns(x, assets, frequency); R <- rr$R; nm <- colnames(R)
  b <- .opt_check_bounds(lower, upper, nm); lo <- b$lo; hi <- b$hi
  if (cov == "ledoit_wolf") .opt_lw_hint(R, fn)
  S <- .opt_cov(R, cov) * rr$ppy; m <- colMeans(R) * rr$ppy
  .opt_check_cov(S, nm)
  W <- matrix(vapply(exp(seq(log(1e4), log(0.02), length.out = n)), function(g) .qp_simplex(g * S, -m, lo, hi), numeric(length(nm))),
              ncol = length(nm), byrow = TRUE)
  colnames(W) <- nm
  ret <- drop(W %m% m); vol <- sqrt(pmax(rowSums((W %m% S) * W), 0))
  keep <- !duplicated(round(cbind(ret, vol), 6))
  sh <- ifelse(vol > 1e-10, (ret - risk_free / 100) / vol, NA_real_)       # Volatilitaet 0: Sharpe nicht definiert
  fr <- data.frame(expected_return = ret, volatility = vol, sharpe = sh, W, check.names = FALSE)[keep, , drop = FALSE]
  structure(list(frontier = fr, assets = data.frame(asset = nm, expected_return = m, volatility = sqrt(diag(S))),
                 risk_free = risk_free, frequency = frequency), class = "SimLevFrontier")
}

#' @export
print.SimLevFrontier <- function(x, ...) {
  f <- x$frontier; k <- .front_best(f); j <- which.min(f$volatility)
  cat(sprintf("Effizienzgrenze: %d Punkte\n", nrow(f)))
  show <- f[unique(c(j, k)), , drop = FALSE]; rownames(show) <- c("Minimum-Varianz", "Max. Sharpe")[seq_len(nrow(show))]
  print(round(show, 4))
  if (.front_flat(f)) cat(chk_msg("c.front_flach"), "\n", sep = "")
  invisible(x)
}

#' @export
plot.SimLevFrontier <- function(x, ...) {
  f <- x$frontier; a <- x$assets
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(4, 4.4, 2.6, 1), mgp = c(2.5, 0.6, 0), las = 1, cex.axis = 0.85)
  graphics::plot(100 * f$volatility, 100 * f$expected_return, type = "l", lwd = 2, col = "#2C6E9B",
                 xlim = c(0, 1.18 * max(100 * c(f$volatility, a$volatility))),
                 ylim = range(100 * c(f$expected_return, a$expected_return)) + c(-0.3, 0.3),
                 xlab = "Volatilit\u00e4t (% p. a.)", ylab = "Rendite (% p. a., historisch)", main = "Effizienzgrenze", ...)
  graphics::points(100 * a$volatility, 100 * a$expected_return, pch = 19, col = "#B5562B")
  pos <- ifelse(rank(a$expected_return) %% 2 == 0, 3, 1)
  graphics::text(100 * a$volatility, 100 * a$expected_return, a$asset, pos = pos, cex = 0.75, offset = 0.4)
  k <- .front_best(f)
  graphics::points(100 * f$volatility[k], 100 * f$expected_return[k], pch = 17, cex = 1.3, col = "#3E8E5A")
  graphics::grid(col = "grey90")
  invisible(x)
}

#' Rollierende Optimierung (Zielgewichte ausserhalb der Stichprobe)
#'
#' Optimiert an jedem Entscheidungstermin auf den Renditen des
#' zurueckliegenden Fensters und haelt die Gewichte bis zum naechsten Termin.
#' Das Ergebnis ist eine Zielgewichtsreihe fuer [tactical_simulation()]; jede
#' Entscheidung nutzt nur Daten bis einschliesslich des Entscheidungstags
#' (gehandelt wird in [tactical_simulation()] mit dessen \code{lag}).
#'
#' Entscheidungstermine sind die letzten Zeilen jedes Monats, Quartals bzw.
#' Jahres, deren Datum mindestens \code{window} Jahre (\code{window * 365.25}
#' Tage, gerundet) nach dem ersten Datum liegt. Das Fenster umfasst die
#' Zeilen mit Datum im Zeitraum (Termin - \code{window * 365.25} Tage,
#' Termin]. Seit 1.6.6 mit \code{periods}: Das Fenster umfasst die letzten
#' \code{periods} Renditen der Haeufigkeit \code{frequency}, also die Zeilen
#' vom \code{periods}-ten Periodenende vor dem Termin bis zum Termin
#' (Periodenende = letzte Zeile einer ISO-Woche bzw. eines Monats, bei
#' \code{"day"} jede Zeile; der Termin zaehlt als letztes Ende);
#' Entscheidungstermine sind die Termine, vor denen es mindestens
#' \code{periods} Periodenenden gibt. Argumentfehler (unbekanntes \code{method}, unbekannte
#' Argumente in \code{...}, unerfuellbare Grenzen) brechen sofort ab.
#' Schlaegt eine Optimierung an einem Termin fehl (z. B. zu wenige Perioden
#' im Fenster), gilt dort Gleichgewichtung; die Funktion warnt mit der Anzahl
#' und der ersten Fehlermeldung. Die Zeilen von \code{data} werden nach
#' \code{date} sortiert (mit Hinweis, falls noetig).
#'
#' @param data data.frame mit Spalte \code{date} (Date) und Kursspalten
#'   (Kursniveaus, keine Renditen), z. B. aus [series_align()]. Eine
#'   Renditematrix ist hier nicht moeglich.
#' @param assets Zeichenvektor der Kursspalten (Pflicht).
#' @param method Verfahren wie in [portfolio_optimize()] (Zeichenkette,
#'   Standard \code{"min_variance"}).
#' @param window Fensterlaenge in Jahren (Standard 3).
#'   Seit 1.6.4 eine ganze Zahl von 1 bis 100 (Jahre).
#' @param every Entscheidungsrhythmus: \code{"month"} (Standard),
#'   \code{"quarter"} oder \code{"year"}.
#' @param frequency Renditefrequenz innerhalb des Fensters: \code{"week"}
#'   (Standard, ISO-Woche), \code{"day"} oder \code{"month"}.
#' @param periods Seit 1.6.6: Fensterlaenge als Zahl der Perioden von
#'   \code{frequency} (ganze Zahl >= 2, z. B. 26 Wochen oder 18 Monate)
#'   statt in Jahren; schliesst \code{window} aus (\code{window} dann nur mit
#'   dem Standardwert 3). \code{NULL} (Standard) = Fenster aus \code{window}.
#' @param ... Weitere Argumente fuer [portfolio_optimize()] (\code{lower},
#'   \code{upper}, \code{cov}, \code{mu}, \code{risk_free}, \code{budget},
#'   \code{alpha}, \code{resample}, ...).
#' @return Objekt der Klasse \code{SimLevWeights} (data.frame mit
#'   \code{date} und einer Gewichtsspalte je Anlage, Anteile mit
#'   Zeilensumme 1, eine Zeile je Zeile von \code{data}); vor dem ersten
#'   Entscheidungstermin gleich gewichtet. Attribute \code{source}
#'   (\code{"rolling <method>"}), \code{decision_rows} (Zeilennummern der
#'   Entscheidungstermine), \code{failed_dates} (Date-Vektor der Termine
#'   mit fehlgeschlagener Optimierung, dort Gleichgewichtung; leer, wenn
#'   keine) und seit 1.6.5 \code{turnover} (Umschlag je Entscheidungstermin,
#'   Summe der Betraege der Aenderungen der Zielgewichte gegenueber dem
#'   vorigen Termin, am ersten Termin gegenueber der Gleichgewichtung; der
#'   einseitige Umschlag ist die Haelfte).
#' @seealso [portfolio_optimize()], [tactical_simulation()],
#'   [tactical_blend()], [portfolio_cpcv()].
#' @examples
#' set.seed(1); n <- 5 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' d$anleihen <- 100 * cumprod(1 + rnorm(n, 1e-4, 0.003))
#' w <- portfolio_rolling(d, c("aktien", "anleihen"), window = 2, every = "quarter")
#' w
#' @export
portfolio_rolling <- function(data, assets, method = "min_variance", window = 3, every = c("month", "quarter", "year"),
                                 frequency = c("week", "day", "month"), periods = NULL, ...) {
  every <- match.arg(every); frequency <- match.arg(frequency)
  fn <- "portfolio_rolling"
  # Argumentfehler sofort melden (sonst schluege jeder Termin fehl)
  allowed <- eval(formals(portfolio_optimize)$method)
  if (!is.character(method) || length(method) != 1 || !method %in% allowed)   # seit 1.6.4 ohne Wert
    stop(chk_msg("m.portfolio_rolling", paste(allowed, collapse = ", ")))
  dots <- list(...)
  if ((length(dots) && is.null(names(dots))) || any(names(dots) == ""))
    stop(chk_msg("c.m_portfolio_rolling"))
  # seit 1.6.4 einheitlich; x und assets setzt portfolio_rolling selbst
  chk_dots(names(dots), setdiff(names(formals(portfolio_optimize)), c("x", "assets", "method", "frequency")), fn,
           taken = c("x", "assets", "method", "frequency"))
  chk_jahre(window, fn, "window")                                 # (ganze Jahre 1 bis 100)
  # seit 1.6.6: Fenster wahlweise als Zahl der Perioden von frequency (periods, ganze Zahl >= 2
  # wie vol_window in tactical_rotation); schliesst window aus (window dann nur mit dem Standardwert 3)
  if (!is.null(periods)) {
    chk_int1(periods, fn, "periods", lo = 2, hi = 2147483647)
    if (!identical(as.numeric(window), 3)) chk_stop("m.window_periods", fn)
    periods <- as.integer(periods)
  }
  .e4_names(assets, fn, "assets")
  if (!is.data.frame(data) || !"date" %in% names(data)) stop(chk_msg("c.m_portfolio_rolling_2"))
  miss <- setdiff(assets, names(data)); if (length(miss)) stop(chk_msg("m.dep_returns", paste(miss, collapse = ", ")))
  chk_col_nofactor(data, "date", fn); for (a in assets) .e4_numcol(data, a, fn)
  .opt_check_bounds(dots$lower %||% 0, dots$upper %||% 1, assets)
  .opt_check_alpha(dots$alpha %||% 0.05, "portfolio_rolling")
  if (!is.null(dots$mu)) .opt_bounds(dots$mu, assets, NA_real_, "mu")
  data <- .dep_sort_dates(data, "data")
  d <- data$date; n <- length(d); N <- length(assets)
  rows <- .period_last(d, every)
  if (is.null(periods)) {
    first_ok <- d[1] + round(window * 365.25)
    rows <- rows[d[rows] >= first_ok]
  } else {
    pre <- .roll_prep(data, d, assets, frequency)
    lo_p <- .roll_lo_periods(rows, pre$brk, periods, frequency, pre$kidx)
    rows <- rows[!is.na(lo_p)]; lo_p <- lo_p[!is.na(lo_p)]
  }
  if (!length(rows)) stop(chk_msg("c.m_portfolio_rolling_3"))
  msg <- character(length(rows))
  # seit 1.6.4 wie Python: Kurse, Logarithmen und Periodenwechsel einmal vorab, je Termin nur die Renditen des
  # Fensters und die Gewichte (ohne die verworfenen Kennzahlen); gleiche Bits und Meldungen wie je Fenster
  if (is.null(periods)) {
    pre <- .roll_prep(data, d, assets, frequency)
    lo_all <- findInterval(as.numeric(d[rows] - round(window * 365.25)), as.numeric(d)) + 1L   # erste Zeile mit d > d[i] - Fenster
  } else lo_all <- lo_p
  M <- matrix(vapply(seq_along(rows), function(k) {
    i <- rows[k]
    w <- tryCatch(withCallingHandlers({
                                        sub <- .roll_returns(pre, lo_all[k], i, assets, frequency)
                                        portfolio_optimize(sub, assets, method = method, frequency = frequency, ...)$weights },
                                      SimLevBoundsPercent = function(w) invokeRestart("muffleWarning")),   # schon vorab gewarnt
                  error = function(e) { msg[k] <<- conditionMessage(e); rep(NA_real_, N) })
    if (anyNA(w)) { if (!nzchar(msg[k])) msg[k] <<- "Gewichte NA"; rep(1 / N, N) } else w
  }, numeric(N)), ncol = N, byrow = TRUE)
  colnames(M) <- assets
  failed <- which(nzchar(msg))
  if (length(failed)) warning(chk_msg("m.portfolio_rolling_2", length(failed), length(rows), format(d[rows[failed[1]]]), msg[failed[1]]))
  H <- .hold_rows(n, rows, M); H[seq_len(rows[1] - 1L), ] <- 1 / N
  out <- .as_weights(d, H, paste("rolling", method))
  attr(out, "decision_rows") <- rows
  attr(out, "failed_dates") <- d[rows[failed]]
  # seit 1.6.5: Umschlag je Termin, Summe |w_neu - w_vorher| der Zielgewichte (vor dem ersten Termin gleich
  # gewichtet)
  attr(out, "turnover") <- rowSums(abs(M - rbind(rep(1 / N, N), M[-length(rows), , drop = FALSE])))
  out
}

# Fensteranfang je Termin bei portfolio_rolling(periods = ) (seit 1.6.6; Gegenstuecke Python
# _roll_lo_periods, Julia _roll_lo_periods): das Fenster reicht ueber die letzten periods + 1 Periodenenden bis zum Termin
# (Ende = letzte Zeile einer ISO-Woche bzw. eines Monats, der Termin selbst ist das letzte Ende; bei "day" jede Zeile),
# also periods Renditen; NA, wenn es vor dem Termin weniger Enden gibt (kein Termin)
.roll_lo_periods <- function(rows, brk, periods, frequency, kidx = NULL) {
  if (frequency == "day") {
    # seit 1.6.6: periods gemeinsame Handelstage (kidx, .dep_trading) bis zum Termin; bis 1.6.5
    # periods Zeilen (rows - periods)
    k <- findInterval(rows, kidx) + 1L - periods - 1L
    lo <- rep(NA_integer_, length(rows))
    lo[k >= 1L] <- kidx[k[k >= 1L]]
  } else {
    ends <- if (is.null(brk)) integer(0) else which(brk)
    k <- findInterval(rows - 1L, ends) + 1L - periods
    lo <- rep(NA_integer_, length(rows))
    lo[k >= 1L] <- ends[k[k >= 1L]]
  }
  lo[lo < 1L] <- NA_integer_
  lo
}

# Vorabrechnung fuer portfolio_rolling (seit 1.6.4; Gegenstueck Python _roll_prep, seit 1.5.1): Kurse je
# Spalte, unzulaessige Kurse (kumuliert), letzte vorhandene Zeile je Tag (Fortschreiben), Logarithmen (unzulaessige
# Kurse als NA, sie gehen nur in Fenster ein, die .dep_check_prices ablehnt) und Periodenwechsel (ISO-Woche bzw. Monat)
.roll_prep <- function(data, d, assets, frequency) {
  n <- length(d); N <- length(assets)
  V <- matrix(vapply(assets, function(a) as.numeric(data[[a]]), numeric(n)), nrow = n, dimnames = list(NULL, assets))
  okv <- !is.na(V)
  bad <- okv & (!is.finite(V) | V <= 0)
  nbad <- rbind(0L, matrix(apply(bad, 2L, cumsum), nrow = n))
  idx <- matrix(apply(okv * row(V), 2L, cummax), nrow = n)       # letzte Zeile mit Kurs bis i, 0 = keine
  Lf <- V; Lf[bad] <- NA_real_
  lv <- matrix(Lf[cbind(c(pmax(idx, 1L)), rep(seq_len(N), each = n))], nrow = n, dimnames = list(NULL, assets))
  lv[idx == 0L] <- NA_real_
  lv <- log(lv)
  brk <- NULL
  if (frequency != "day" && n > 1L) {
    key <- .date_key(d, frequency)
    if (is.null(key)) key <- if (frequency == "week") format(d, "%G-%V") else format(d, "%Y-%m")
    brk <- key[-1] != key[-n]
  }
  kidx <- if (frequency == "day") which(.dep_trading(data, assets, as.numeric(d)))   # seit 1.6.6
  list(V = V, nbad = nbad, idx = idx, lv = lv, brk = brk, d = d, kidx = kidx)
}

# Renditen des Fensters lo..hi wie .opt_returns(.dep_returns(Fenster)): Pruefung der Kurse, Fortschreiben nur im
# Fenster (fuehrende Luecken bleiben), letzte Zeile je Periode, Log-Differenzen, Zeilen mit NA entfallen (bei "day"
# auch Tage ohne Bewegung), einfache Renditen und ppy; Ergebnis fuer portfolio_optimize mit weights_only
.roll_returns <- function(pre, lo, hi, assets, frequency) {
  for (j in seq_along(assets)) if (pre$nbad[hi + 1L, j] > pre$nbad[lo, j])
    .dep_check_prices(pre$V[lo:hi, j], assets[j], pre$d[lo:hi])  # meldet wie je Fenster
  # "day" seit 1.6.6: gemeinsame Handelstage im Fenster, Basis der ersten Rendite der letzte
  # solche Tag bis lo (wie bisher der fortgeschriebene Kurs in Zeile lo); bis 1.6.5 alle Zeilen lo..hi
  e <- if (frequency == "day") {
    j <- findInterval(c(lo, hi), pre$kidx)
    if (j[2L] >= 1L) pre$kidx[max(j[1L], 1L):j[2L]] else integer(0)
  } else if (hi == lo) lo:hi else c(lo - 1L + which(pre$brk[lo:(hi - 1L)]), hi)
  L <- pre$lv[e, , drop = FALSE]
  if (frequency != "day") L[pre$idx[e, , drop = FALSE] < lo] <- NA_real_   # "day": nur Tage mit Kurs (Handelstage)
  R <- if (length(e) > 1L) diff(L) else L[0L, , drop = FALSE]
  ok <- stats::complete.cases(R)
  if (frequency == "day") ok <- ok & rowSums(abs(R) > 0) > 0
  R <- R[ok, , drop = FALSE]; dd <- pre$d[e][-1L][ok]; nr <- nrow(R)
  structure(list(R = expm1(R), ppy = (nr - 1) / (as.numeric(dd[nr] - dd[1]) / 365.25), weights_only = TRUE),
            class = "SimLevOptReturns")
}

#' Risikobeitraege (Euler-Zerlegung)
#'
#' Zerlegt Volatilitaet oder historischen CVaR eines Portfolios additiv auf
#' die Anlagen: \eqn{RC_i = w_i \partial \rho / \partial w_i},
#' \eqn{\sum_i RC_i = \rho}. Fuer die Volatilitaet
#' \eqn{RC_i = w_i (\Sigma w)_i / \sigma_p}, fuer den CVaR der mittlere
#' Verlustbeitrag der Anlage in den Perioden jenseits des VaR
#' (historische Perioden, in denen der Portfolioverlust mindestens das
#' (1 - \code{alpha})-Quantil der Verluste erreicht). Eingabe und
#' Renditeberechnung wie bei [portfolio_optimize()].
#'
#' @param x data.frame mit Spalte \code{date} (Date) und Kursspalten
#'   (Kursniveaus) oder Matrix einfacher Periodenrenditen als Anteil (siehe
#'   [portfolio_optimize()]).
#' @param weights Benannter Gewichtsvektor (Anteile; Namen = Spalten von
#'   \code{x}, nur diese Anlagen gehen ein; wird nicht normiert; unbenannte
#'   Vektoren oder unbekannte Namen sind ein Fehler) oder Objekt
#'   der Klasse \code{SimLevOptimization} (dessen \code{weights}).
#' @param measure Risikomass: \code{"volatility"} (Standard, annualisiert)
#'   oder \code{"cvar"} (historischer CVaR je Periode).
#' @param alpha Tail-Wahrscheinlichkeit als Anteil fuer den CVaR (Standard
#'   0.05 = schlechteste 5 % der Perioden), im Bereich (0, 0.5].
#' @param frequency,cov Siehe [portfolio_optimize()] (\code{cov} nur fuer
#'   \code{measure = "volatility"}).
#' @return data.frame je Anlage: \code{asset}, \code{weight},
#'   \code{contribution} (Beitrag \eqn{RC_i}; bei \code{"volatility"} als
#'   Anteil p. a., bei \code{"cvar"} als Anteil je Periode, Verlust
#'   positiv), \code{share} (Anteil am Gesamtrisiko), \code{marginal}
#'   (marginaler Beitrag \eqn{\partial \rho / \partial w_i}, bei
#'   \code{"cvar"} der mittlere Verlust der Anlage in den Tail-Perioden, also
#'   \code{contribution / weight}, auch fuer Gewicht 0 definiert). Attribute \code{total}
#'   (Gesamtrisiko in derselben Einheit), \code{measure},
#'   \code{effective_n} (\eqn{1 / \sum share^2}) und nur bei
#'   \code{"volatility"} \code{diversification_ratio}.
#' @seealso [portfolio_optimize()] (enthaelt die Volatilitaetsbeitraege der
#'   optimierten Gewichte), [portfolio_frontier()], [tail_covar()].
#' @examples
#' set.seed(1); R <- matrix(rnorm(520 * 3, c(0.002, 0.001, 0.0005), c(0.03, 0.02, 0.01)), 520, byrow = TRUE)
#' colnames(R) <- c("aktien", "reits", "anleihen")
#' w <- c(aktien = 0.5, reits = 0.2, anleihen = 0.3)
#' portfolio_risk_contributions(R, w)
#' portfolio_risk_contributions(R, w, measure = "cvar", alpha = 0.05)
#' @export
portfolio_risk_contributions <- function(x, weights, measure = c("volatility", "cvar"), alpha = 0.05,
                               frequency = c("week", "day", "month"), cov = c("sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1")) {
  measure <- match.arg(measure); frequency <- match.arg(frequency); cov <- match.arg(cov)
  fn <- "portfolio_risk_contributions"
  .opt_check_alpha(alpha, "portfolio_risk_contributions")
  if (inherits(weights, "SimLevOptimization")) weights <- weights$weights
  # seit 1.6.4 auch ohne Inf, Faktor und Matrix
  if (is.factor(weights) || !is.numeric(weights) || !is.null(dim(weights)) || is.null(names(weights)) || any(names(weights) == "") ||
      any(!is.finite(weights)))
    stop(chk_msg("c.m_portfolio_risk_contribut"))
  if (anyDuplicated(names(weights))) chk_stop("e2.doppelt", fn, "weights")
  if ("date" %in% names(weights)) chk_stop("e4.date", fn, "weights")
  avail <- if (is.data.frame(x) && "date" %in% names(x)) setdiff(names(x), "date") else colnames(as.matrix(x)) %||% paste0("A", seq_len(NCOL(x)))
  unk <- setdiff(names(weights), avail)
  if (length(unk)) stop(chk_msg("m.portfolio_risk_contributions", paste0("'", unk, "'", collapse = ", "), paste(setdiff(avail, "date"), collapse = ", ")))
  .opt_check_x(x, names(weights), fn)
  rr <- .opt_returns(x, names(weights), frequency); R <- rr$R; w <- weights[colnames(R)]
  if (measure == "volatility") {
    # seit 1.6.4 S auch fuer das Diversifikationsverhaeltnis, wenn .opt_cov ohne Warnung blieb
    quiet <- TRUE
    S <- withCallingHandlers(.opt_cov(R, cov), warning = function(w) quiet <<- FALSE) * rr$ppy
    tot <- sqrt(drop(t(w) %m% S %m% w))
    if (!isTRUE(abs(tot) > 0)) chk_stop("e4.risiko0", fn)
    mc <- drop(S %m% w) / tot; rc <- w * mc
  } else {
    rp <- drop(R %m% w); L <- -rp; v <- stats::quantile(L, 1 - alpha, names = FALSE); tail <- L >= v
    mc <- colMeans(-R[tail, , drop = FALSE]); rc <- mc * w; tot <- sum(rc)   # Grenzbeitrag auch fuer Gewicht 0
    if (!isTRUE(abs(tot) > 0)) chk_stop("e4.risiko0", fn)
  }
  out <- data.frame(asset = names(w), weight = unname(w), contribution = unname(rc), share = unname(rc / tot),
                    marginal = unname(mc), stringsAsFactors = FALSE)
  attr(out, "total") <- tot; attr(out, "measure") <- measure
  attr(out, "effective_n") <- 1 / sum((rc / tot)^2)
  if (measure == "volatility")
    attr(out, "diversification_ratio") <- sum(w * sqrt(diag(if (quiet) S else .opt_cov(R, cov) * rr$ppy))) / tot
  out
}

#' Kombinatorische Kreuzvalidierung von Optimierungsverfahren (CPCV)
#'
#' Teilt die Historie in \code{n_groups} zeitlich zusammenhaengende Gruppen
#' und bildet alle Kombinationen von \code{test_groups} Testgruppen. Je
#' Aufteilung wird auf den uebrigen Gruppen optimiert - mit einer Sperrzone
#' (\code{purge}) von Perioden an den Grenzen zu den Testgruppen und einem
#' \code{embargo} danach, damit sich Trainings- und Testdaten nicht ueber
#' Autokorrelation beeinflussen - und das Ergebnis auf den Testgruppen
#' bewertet. Statt eines einzelnen Backtests entsteht so eine Verteilung der
#' Out-of-Sample-Kennzahlen je Verfahren (Lopez de Prado 2018, Kap. 12).
#'
#' Eingabe und Renditeberechnung wie bei [portfolio_optimize()]; die
#' Gruppen sind etwa gleich lange, zusammenhaengende Abschnitte der
#' Periodenrenditen. Konkret werden vor jeder Testgruppe \code{purge}
#' Trainingsperioden entfernt und nach jeder Testgruppe
#' \code{max(purge, embargo)} Perioden (Sperrzone und Embargo beginnen beide
#' direkt nach dem Testende; bei 0 entfaellt die jeweilige Sperrzone). Trainiert
#' wird mit denselben Perioden je Jahr wie die Bewertung (bei Kursdaten aus
#' den Daten geschaetzt). Die Testgruppen einer
#' Aufteilung werden fuer die Kennzahlen aneinandergehaengt. Unbekannte
#' Verfahren oder Argumente sind sofort ein Fehler; Verfahren, deren
#' Optimierung in einer Aufteilung fehlschlaegt, fehlen dort (mit Warnung,
#' Einzelheiten in \code{failed}); schlagen alle fehl, bricht die Funktion
#' mit der ersten Fehlermeldung ab.
#'
#' @param x data.frame mit Spalte \code{date} (Date) und Kursspalten
#'   (Kursniveaus) oder Matrix einfacher Periodenrenditen als Anteil (siehe
#'   [portfolio_optimize()]).
#' @param assets Zeichenvektor der Spalten. \code{NULL} (Standard) = alle
#'   numerischen Spalten ausser \code{date} bzw. alle Spalten der Matrix.
#' @param methods Zeichenvektor von Verfahren aus [portfolio_optimize()]
#'   (Standard \code{c("equal", "inverse_vol", "min_variance",
#'   "risk_parity", "max_sharpe")}) oder benannte Liste von Argumentlisten
#'   fuer [portfolio_optimize()] (z. B.
#'   \code{list(mv = list(method = "min_variance", cov = "ledoit_wolf"))}).
#' @param n_groups Anzahl Gruppen insgesamt (ganze Zahl >= 2, Standard 6).
#'   Seit 1.6.4 hoechstens 10^8.
#' @param test_groups Anzahl Testgruppen je Aufteilung (ganze Zahl, Standard
#'   2, kleiner als \code{n_groups}); es gibt choose(n_groups, test_groups)
#'   Aufteilungen.
#' @param purge,embargo Sperrzone und Embargo in Perioden der gewaehlten
#'   Frequenz (Zeilen der Renditen, ganze Zahlen >= 0, je Standard 2).
#'   Seit 1.6.4 hoechstens 10^8.
#' @param frequency Siehe [portfolio_optimize()].
#' @return Objekt der Klasse \code{SimLevCPCV} mit
#'   \describe{
#'     \item{splits}{data.frame je Verfahren und Aufteilung: \code{method},
#'       \code{split}, \code{return} (arithmetisches Mittel, annualisiert,
#'       Anteil p. a.), \code{volatility} (Anteil p. a.), \code{sharpe}
#'       (annualisiert, ohne risikolosen Zins), \code{cdar} (CDaR bei 5 %
#'       der kumulierten, nicht aufgezinsten Testrenditen, Anteil).}
#'     \item{summary}{data.frame je Verfahren, absteigend nach mittlerer
#'       Sharpe Ratio: \code{method}, \code{mean}, \code{sd}, \code{q10},
#'       \code{q50}, \code{q90} (der Sharpe Ratio ueber die Aufteilungen),
#'       \code{volatility}, \code{cdar} (Mittel), \code{best_share} (Anteil
#'       der Aufteilungen, in denen das Verfahren die hoechste Sharpe Ratio
#'       hat, 0 bis 1).}
#'   }
#'   sowie \code{n_splits}, \code{n_groups}, \code{test_groups},
#'   \code{frequency} und \code{failed} (data.frame der fehlgeschlagenen
#'   Optimierungen mit \code{method}, \code{split}, \code{message} oder
#'   \code{NULL}). Methode \code{print}.
#' @seealso [portfolio_optimize()], [portfolio_rolling()],
#'   [overfit_walk_forward()], [overfit_pbo()].
#' @examples
#' set.seed(1); R <- matrix(rnorm(520 * 3, c(0.002, 0.001, 0.0005), c(0.03, 0.02, 0.01)), 520, byrow = TRUE)
#' colnames(R) <- c("aktien", "reits", "anleihen")
#' cp <- portfolio_cpcv(R, methods = c("equal", "inverse_vol", "min_variance"),
#'                      n_groups = 5, test_groups = 2)
#' cp
#' @references Lopez de Prado, M. (2018), Advances in Financial Machine
#'   Learning, Wiley, Kap. 7 und 12.
#' @export
portfolio_cpcv <- function(x, assets = NULL, methods = c("equal", "inverse_vol", "min_variance", "risk_parity", "max_sharpe"),
                           n_groups = 6L, test_groups = 2L, purge = 2L, embargo = 2L,
                           frequency = c("week", "day", "month")) {
  frequency <- match.arg(frequency)
  fn <- "portfolio_cpcv"                                          # seit 1.6.4 vor der Rechnung
  .opt_check_x(x, assets, fn)
  # seit 1.6.4 Bausteine der Tabelle eingabe (ohne Wert); Obergrenze
  .e4_count(n_groups, fn, "n_groups", lo = 2); .e4_count(test_groups, fn, "test_groups")
  .e4_count(purge, fn, "purge", lo = 0); .e4_count(embargo, fn, "embargo", lo = 0)
  if (test_groups >= n_groups) stop(chk_msg("c.m_portfolio_cpcv"))
  if (is.character(methods)) .e4_names(methods, fn, "methods", no_date = FALSE)
  rr <- .opt_returns(x, assets, frequency); R <- rr$R; Tn <- nrow(R)
  specs <- if (is.character(methods)) stats::setNames(lapply(methods, function(m) list(method = m)), methods) else methods
  if (!is.list(specs) || !length(specs) || is.null(names(specs)) || any(names(specs) == ""))
    stop(chk_msg("c.m_portfolio_cpcv_2"))
  allowed <- eval(formals(portfolio_optimize)$method)
  for (nm in names(specs)) {
    sp <- specs[[nm]]
    if (!is.list(sp) || (length(sp) && (is.null(names(sp)) || any(names(sp) == ""))))
      stop(chk_msg("c.m_portfolio_cpcv_3", nm))
    if (!is.null(sp$method) && !(is.character(sp$method) && length(sp$method) == 1L && !is.na(sp$method)))
      chk_stop("text", fn, sprintf("methods$%s$method", nm))     # seit 1.6.4
    if (!is.null(sp$method) && !sp$method %in% allowed)
      stop(chk_msg("m.portfolio_cpcv", sp$method, paste(allowed, collapse = ", ")))
    bad <- setdiff(names(sp), setdiff(names(formals(portfolio_optimize)), c("x", "assets", "frequency")))
    if (length(bad)) stop(chk_msg("c.m_portfolio_cpcv_4", nm, paste0("'", bad, "'", collapse = ", ")))
  }
  grp <- cut(seq_len(Tn), n_groups, labels = FALSE)
  combos <- utils::combn(n_groups, test_groups)
  rows <- list(); fails <- list(); warned <- character()
  for (cidx in seq_len(ncol(combos))) {
    test <- grp %in% combos[, cidx]
    train <- !test
    drop_rows <- function(a, b) { a <- max(1L, a); b <- min(Tn, b); if (b >= a) train[a:b] <<- FALSE }
    for (s0 in which(diff(c(FALSE, test)) == 1)) drop_rows(s0 - purge, s0 - 1L)                  # Sperrzone vor dem Test
    for (e in which(diff(c(test, FALSE)) == -1)) drop_rows(e + 1L, e + max(purge, embargo))     # Sperrzone/Embargo danach
    Rtr <- structure(list(R = R[train, , drop = FALSE], ppy = rr$ppy), class = "SimLevOptReturns")   # Training mit rr$ppy
    Rte <- R[test, , drop = FALSE]
    for (nm in names(specs)) {
      w <- tryCatch(withCallingHandlers(do.call(portfolio_optimize, c(list(x = Rtr, frequency = frequency), specs[[nm]]))$weights,
                                        SimLevBoundsPercent = function(w) { if (nm %in% warned) invokeRestart("muffleWarning"); warned <<- c(warned, nm) }),
                    error = function(e) { fails[[length(fails) + 1L]] <<- data.frame(method = nm, split = cidx, message = conditionMessage(e),
                                                                                      stringsAsFactors = FALSE); NULL })
      if (is.null(w)) next
      r <- drop(Rte %m% w[colnames(R)])
      rows[[length(rows) + 1L]] <- data.frame(method = nm, split = cidx, return = mean(r) * rr$ppy,
                                              volatility = .sl_sd(r) * sqrt(rr$ppy),
                                              sharpe = mean(r) / .sl_sd(r) * sqrt(rr$ppy),
                                              cdar = .cdar_hist(r, 0.05), stringsAsFactors = FALSE)
    }
  }
  fl <- if (length(fails)) do.call(rbind, fails) else NULL
  if (!length(rows)) stop(chk_msg("m.drop_rows", fl$method[1], fl$split[1], fl$message[1]))
  if (!is.null(fl)) warning(chk_msg("m.drop_rows_2", nrow(fl), ncol(combos) * length(specs), fl$method[1], fl$split[1], fl$message[1]))
  sp <- do.call(rbind, rows)
  agg <- function(v) c(mean = mean(v), sd = .sl_sd(v), q10 = stats::quantile(v, 0.1, names = FALSE),
                       q50 = stats::median(v), q90 = stats::quantile(v, 0.9, names = FALSE))
  summ <- do.call(rbind, lapply(split(sp, sp$method), function(z)
    data.frame(method = z$method[1], t(agg(z$sharpe)), volatility = mean(z$volatility), cdar = mean(z$cdar),
               best_share = NA_real_, check.names = FALSE)))
  best <- tapply(seq_len(nrow(sp)), sp$split, function(i) sp$method[i][which.max(sp$sharpe[i])])
  summ$best_share <- vapply(summ$method, function(m) mean(best == m), 0)
  rownames(summ) <- NULL
  structure(list(splits = sp, summary = summ[order(-summ$mean), ], n_splits = ncol(combos), n_groups = n_groups,
                 test_groups = test_groups, frequency = frequency, failed = fl), class = "SimLevCPCV")
}

#' @export
print.SimLevCPCV <- function(x, ...) {
  cat(sprintf("CPCV: %d Gruppen, je %d Testgruppen, %d Aufteilungen (%s)\n\n", x$n_groups, x$test_groups, x$n_splits, x$frequency))
  s <- x$summary
  print(data.frame(Verfahren = s$method, `Sharpe Mittel` = sprintf("%.3f", s$mean), `Sharpe Sd` = sprintf("%.3f", s$sd),
                   `10 %` = sprintf("%.3f", s$q10), `90 %` = sprintf("%.3f", s$q90),
                   `Vola` = sprintf("%.2f %%", 100 * s$volatility), `CDaR` = sprintf("%.2f %%", 100 * s$cdar),
                   `bestes Verfahren` = sprintf("%.0f %%", 100 * s$best_share), check.names = FALSE), row.names = FALSE)
  invisible(x)
}
