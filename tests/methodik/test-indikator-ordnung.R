# test-indikator-ordnung.R
# indicator_quantile mit großen Fenstern: oberhalb der Schwellen IND_SORT_GRENZE_* (core/slk_ind_stat.h: Median und
# Quantil n > 512, MAD n > 2048, Perzentilrang n > 64) rechnet der Kern über die Ordnungsstruktur ind_ordnung
# (Fenwick-Baum; kth, select, bis, rang_bis, kl_gl) statt über das sortierte Fenster. Sollwerte aus R selbst je Fenster
# (median, quantile Art 7, mad, Perzentilrang nach der Hilfe), Bit für Bit. Reihe ohne Zufall mit vielen gleichen Werten
# (856 verschiedene von 2700).
testthat::local_edition(3)

xl <- round(100 * exp(cumsum(0.01 * sin((1:2700) / 7) + 2e-4)), 1)
je_fenster <- function(n, f) c(rep(NA_real_, n - 1), vapply(n:length(xl), function(t) f(xl[(t - n + 1):t]), 0))
iq <- function(...) as.numeric(indicator_quantile(xl, trading_days = "all", ...))

test_that("Median über die Ordnungsstruktur (n gerade und ungerade) wie R median()", {
  expect_identical(iq(n = 600, stat = "median"), je_fenster(600, median))
  expect_identical(iq(n = 601, stat = "median"), je_fenster(601, median))
})

test_that("Quantil über die Ordnungsstruktur wie R quantile(type = 7)", {
  expect_identical(iq(n = 600, stat = "quantile", prob = 0.3),
                   je_fenster(600, function(w) quantile(w, 0.3, type = 7, names = FALSE)))
})

test_that("MAD über die Ordnungsstruktur wie R mad()", {
  expect_identical(iq(n = 2100, stat = "mad"), je_fenster(2100, function(w) mad(w, constant = 1.4826)))
})

test_that("Perzentilrang über die Ordnungsstruktur nach der Hilfe (ties half, current include)", {
  expect_identical(iq(n = 70, stat = "percent_rank"),
                   je_fenster(70, function(w) { v <- w[length(w)]; 100 * (sum(w < v) + 0.5 * sum(w == v)) / length(w) }))
})
