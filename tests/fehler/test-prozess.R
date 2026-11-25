# test-prozess.R
# Prozess und Zufall in der R-Hülle (nicht über Python prüfbar):
#   - Zeitlimit (setTimeLimit) während eines Kerns wird ein Fehler, Strg-C bleibt eine Unterbrechung; je ein geteilter
#     Kern (overfit_pbo, Abbruchprüfung über sl::check_interrupt) und ein Kern der C-Bibliothek (Zufallsströme,
#     Rückruf von huelle_r.h). Bis 1.6.6 wurde auch das Zeitlimit eine Unterbrechung.
#   - Kindprozesse (Fork mit parallel): ohne Startwert verschiedene Startwerte je Kind, nach simlev_seed(s) alle Kinder
#     gleich dem Elternprozess, mit seed = s gleiche Ergebnisse.
# Die Kerne laufen ohne Abbruch mehrere Sekunden (overfit_pbo mit S = 20: C(20, 10) = 184756 Aufteilungen; 5e6
# Zufallsströme zu je 2^128 Schritten); Grenze und Signal kommen nach 1 s, die Prüfung verlangt das Ende vor 4 s.
testthat::local_edition(3)

local({
unix <- .Platform$OS.type == "unix"

lang <- function(was) {
  if (was == "pbo") {
    set.seed(1)
    R <- matrix(stats::rnorm(2000 * 200, 0, 0.01), 2000, 200)
    function() overfit_pbo(R, S = 20L, frequency = "day")
  } else {
    st <- .Call(C_sl_rng_seed, 1)
    function() .Call(C_sl_rng_streams, st, 5e6)
  }
}

ausgang <- function(f, signal = FALSE) {
  t0 <- proc.time()[["elapsed"]]
  kind <- NULL
  r <- tryCatch({
    if (signal) {
      ppid <- Sys.getpid()
      kind <- parallel::mcparallel({ Sys.sleep(1); tools::pskill(ppid, tools::SIGINT); NULL })
    } else setTimeLimit(elapsed = 1, transient = TRUE)
    f()
    "fertig"
  }, error = function(e) paste("Fehler:", conditionMessage(e)), interrupt = function(e) "Unterbrechung")
  setTimeLimit()
  if (!is.null(kind)) parallel::mccollect(kind)
  list(r = r, t = proc.time()[["elapsed"]] - t0)
}

for (was in c("pbo", "slc")) {
  test_that(sprintf("Zeitlimit im Kern (%s) wird ein Fehler", was), {
    f <- lang(was)
    a <- ausgang(f)
    expect_match(a$r, "^Fehler: ")
    expect_lt(a$t, 4)
  })
  test_that(sprintf("Strg-C im Kern (%s) bleibt eine Unterbrechung", was), {
    skip_if_not(unix, "Signal an den eigenen Prozess nur unter Unix")
    f <- lang(was)
    a <- ausgang(f, signal = TRUE)
    expect_identical(a$r, "Unterbrechung")
    expect_lt(a$t, 4)
  })
}

test_that("Kindprozesse: ohne Startwert verschieden, nach simlev_seed(s) gleich, mit seed = s gleich", {
  skip_if_not(unix, "Fork nur unter Unix")
  on.exit(simlev_seed(NULL), add = TRUE)
  kinder <- function(f) unlist(parallel::mclapply(1:3, function(i) f(), mc.cores = 3L, mc.preschedule = FALSE))
  simlev_seed(NULL)
  k <- kinder(function() .sl_next_seed())
  expect_length(unique(k), 3L)
  simlev_seed(11)
  k <- kinder(function() .sl_next_seed())
  simlev_seed(11)
  e <- .sl_next_seed()
  expect_identical(k, rep(e, 3L))
  x <- c(0.010, -0.020, 0.015, 0.003, -0.007, 0.012, -0.004, 0.009, 0.002, -0.011, 0.006, 0.001)
  y <- c(0.004, -0.006, 0.011, -0.002, 0.001, 0.008, -0.009, 0.005, 0.003, -0.004, 0.002, 0.000)
  simlev_seed(NULL)
  p <- parallel::mclapply(1:2, function(i) sharpe_test(x, y, method = "bootstrap", B = 50, seed = 5)[["p_value"]],
                          mc.cores = 2L)
  expect_identical(p[[1]], p[[2]])
  expect_identical(p[[1]], sharpe_test(x, y, method = "bootstrap", B = 50, seed = 5)[["p_value"]])
})
})
