# test-pruefschalter.R
# Prüfschalter SIMLEV_TEST_PARALLEL (nur für Tests; Kern sl_par_test in core/slc_gpa_prep.cpp): p (1 bis 9 ASCII-Ziffern,
# p >= 1) legt den Plan des parallelen Pfads fest: p Prozessoren, genau zwei gemessene Einheiten, min(p, cores, Rest)
# Forks mit max(1, p %/% Forks) Kern-Threads, Kern-Threads ohne Mindestzahl von Elementen je Thread. Ohne Variable oder mit
# einem anderen Wert keine Wirkung. Sollwerte unabhängig vom Plan: Quadrate, qt(p, 2) = (2p - 1) / sqrt(2p(1 - p))
# (geschlossene Form der t-Verteilung mit 2 Freiheitsgraden) und die Spiegelregel von reset (jeder Pfadtag v_t oder
# 2 mu - v_t); dazu bitgleich mit und ohne Schalter.
testthat::local_edition(3)

local({
mit_schalter <- function(p, expr) {
  alt <- Sys.getenv("SIMLEV_TEST_PARALLEL", unset = NA)
  if (is.na(p)) Sys.unsetenv("SIMLEV_TEST_PARALLEL") else Sys.setenv(SIMLEV_TEST_PARALLEL = p)
  on.exit(if (is.na(alt)) Sys.unsetenv("SIMLEV_TEST_PARALLEL") else Sys.setenv(SIMLEV_TEST_PARALLEL = alt))
  expr
}

test_that("Prüfschalter: nur 1 bis 9 ASCII-Ziffern mit Wert >= 1 wirken", {
  ohne <- mit_schalter(NA, .sl_nprocs())
  expect_identical(mit_schalter("3", .sl_nprocs()), 3L)
  expect_identical(mit_schalter("123456789", .sl_nprocs()), 123456789L)
  for (w in c("", "0", "x", "2.5", "+2", " 2", "1234567890", "２"))
    expect_identical(mit_schalter(w, .sl_nprocs()), ohne, info = w)
})

test_that("Prüfschalter: fester Plan in .par_lapply, Ergebnis und Meldungen wie nacheinander", {
  soll <- as.list((1:6)^2)
  f <- function(i) i^2
  expect_identical(mit_schalter(NA, .par_lapply(1:6, f, 1L)), soll)
  expect_identical(mit_schalter("2", .par_lapply(1:6, f, "auto")), soll)
  pl2 <- .sl_state$par_last
  expect_identical(mit_schalter("3", .par_lapply(1:6, f, 2L)), soll)
  pl3 <- .sl_state$par_last
  if (.Platform$OS.type == "unix") {
    expect_equal(unname(pl2), c(2, 2, 1))     # gemessen 2, Läufe min(2, 2, 4), Threads 2 %/% 2
    expect_equal(unname(pl3), c(2, 2, 1))     # cores = 2 begrenzt die Läufe; Threads 3 %/% 2
  }
  meld <- function(p) {
    m <- character()
    withCallingHandlers(mit_schalter(p, .par_lapply(1:5, function(i) { message("m", i); i }, "auto")),
                        message = function(e) { m <<- c(m, conditionMessage(e)); invokeRestart("muffleMessage") })
    m
  }
  expect_identical(meld("2"), paste0("m", 1:5, "\n"))
  expect_identical(meld(NA), paste0("m", 1:5, "\n"))
})

test_that("Prüfschalter: Kern-Threads ohne Mindestzahl, qt bitgleich und gleich der geschlossenen Form", {
  p <- (seq_len(600) - 0.5) / 600                # 600 < 2 * 512: ohne Schalter ein Thread, mit p = 3 drei
  soll <- (2 * p - 1) / sqrt(2 * p * (1 - p))
  q0 <- mit_schalter(NA, .sl_qt(p, 2))
  q3 <- mit_schalter("3", .sl_qt(p, 2))
  expect_identical(q3, q0)
  expect_lt(max(abs(q3 - soll) / pmax(1, abs(soll))), 1e-12)
})

test_that("Prüfschalter: bootstrap mit cores = 'auto' bitgleich, Spiegelregel von reset", {
  v <- c(1.01, 0.99, 1.02, 1.00, 1.03, 0.98, 1.01, 0.97)
  cfg <- bootstrap_config(c(a = "a"))
  lauf <- function(p) mit_schalter(p, suppressMessages(bootstrap(data.frame(a = v), cfg, "reset", n = 8,
                                                                 params = list(p_break = 1), seed = 1, cores = "auto",
                                                                 progress = FALSE)))
  b0 <- lauf(NA); b2 <- lauf("2")
  expect_identical(b2$paths, b0$paths)
  spalte <- function(P) as.numeric(if (is.data.frame(P)) P[[1L]] else P[, 1L])
  R <- sapply(b2$paths, function(P) { x <- spalte(P); x[-1L] / x[-length(x)] })
  for (t in 1:8) expect_true(all(round(R[t, ], 12) %in% round(c(v[t], 2.0025 - v[t]), 12)), info = t)
})
})
