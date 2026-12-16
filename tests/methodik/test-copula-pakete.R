# test-copula-pakete.R
# Copula- und Vine-Wahl gegen rvinecopulib 1.0.0.1.0 und VineCopula 2.6.1 (seit 1.7.1): feste Faelle aus einem Abgleich
# mit simulierten Daten, je Zelle die erste Wiederholung. Paar: zehn wahre Modelle (gaussian, t mit nu 4 und 10, clayton,
# gumbel, frank, joe, clayton_90, gumbel_180, joe_270) x Kendalls Tau 0,1/0,3/0,6 und unabhaengige Reihen, je n = 250,
# 1000, 2500 (93 Faelle); Vine: C-Vines mit 3, 4, 5 Reihen, eine D-Vine-Form mit 4 und eine R-Vine mit 5 Reihen, je
# n = 500 und 2000, Struktur gewaehlt (C-Vines als cvine, sonst rvine; rvinecopulib nur rvine) und fest vorgegeben (C als
# cvine mit Wurzelfolge, D als dvine mit Pfad; die R-Vine-Matrix laesst sich SimLev nicht vorgeben).
# Daten: copula_pakete_daten.tsv.gz, je Fall und Spalte die Raenge (erzeugt mit rvinecopulib::rbicop bzw.
# VineCopula::RVineSim; nur die Raenge zaehlen). Sollwerte: copula_pakete_soll.tsv, Pakete mit Kriterium AIC, ohne
# Vorauswahl (presel = FALSE), Schaetzung mle, dieselben sechs Familien mit Drehungen (Vine dazu die Unabhaengigkeit).
# Erwartung fuer SimLev mit criterion = "aic" (Paketwahl): Familie bzw. Struktur und Familie je Kante gleich, Parameter
# relativ <= 2e-4 (Betrag; t auch nu), Zahl der Parameter gleich; Log-Likelihood nicht mehr als 1e-3 unter einem Paket
# und hoechstens 1e-3 vom naechsten Paket entfernt (SimLev liegt bei t teils hoeher, weil nu bis 500 statt 50 bzw. 30
# laufen darf). Dazu die Wahl bis 1.7.0 (criterion = "aic" mit den 15 frueheren Namen; Sollwerte von SimLev 1.7.0,
# Namen seit 1.7.1: tawn1_90/_270 und tawn2_90/_270 getauscht) mit denselben Grenzen.
testthat::local_edition(3)

cp_lies <- function() {
  zz <- gzfile(testthat::test_path("copula_pakete_daten.tsv.gz")); on.exit(close(zz))
  z <- strsplit(readLines(zz, encoding = "UTF-8")[-1], "\t", fixed = TRUE)
  d <- list()
  for (x in z) d[[x[1]]][[as.integer(x[2])]] <- as.numeric(strsplit(x[3], " ", fixed = TRUE)[[1]])
  s <- utils::read.delim(testthat::test_path("copula_pakete_soll.tsv"), stringsAsFactors = FALSE, na.strings = "NA",
                         colClasses = c(kante = "character", modus = "character", struktur = "character", reihenfolge = "character"))
  list(d = d, s = s)
}
cp_par <- function(a, b) (is.na(a) && is.na(b)) || (!is.na(a) && !is.na(b) && abs(a / b - 1) <= 2e-4)
cp_ll <- function(ll, soll) all(ll >= soll - 1e-3) && min(abs(ll - soll)) <= 1e-3
cp_alt15 <- function(tau) {
  a <- c("clayton", "gumbel", "joe", "galambos", "tawn1", "tawn2")
  c("gaussian", "t", "frank", if (tau >= 0) c(a, paste0(a, "_180")) else c(paste0(a, "_90"), paste0(a, "_270")))
}
# Kanten in fester Schreibweise: "Baum:i,j|Bedingung" mit i < j; bei vertauschter Reihenfolge Drehung 90 <-> 270
cp_kanten <- function(v) {
  p <- v$pairs; ix <- function(z) as.integer(sub("V", "", z, fixed = TRUE))
  x <- ix(p$var1); y <- ix(p$var2)
  g <- vapply(p$given, function(s) if (s == "") "" else paste(sort(ix(strsplit(s, ", ", fixed = TRUE)[[1]])), collapse = ","), "")
  f <- p$family; f[f == "independence"] <- "indep"
  w <- x > y; f[w] <- sub("_X$", "_270", sub("_270$", "_90", sub("_90$", "_X", f[w])))
  data.frame(key = sprintf("%d:%d,%d|%s", p$tree, pmin(x, y), pmax(x, y), g), fam = f, par1 = ifelse(f == "indep", NA, abs(p$par1)),
             par2 = ifelse(sub("_.*$", "", f) == "t", p$par2, NA), stringsAsFactors = FALSE)
}

test_that("copula_fit mit criterion = \"aic\" waehlt wie rvinecopulib und VineCopula (93 Paare, seit 1.7.1)", {
  cp <- cp_lies(); s <- cp$s[cp$s$art == "paar", ]
  falsch <- character(0)
  for (id in unique(s$fall)) {
    u <- cp$d[[id]]; q <- s[s$fall == id, ]
    f <- suppressMessages(copula_fit(u[[1]], u[[2]], criterion = "aic"))
    o <- suppressMessages(copula_fit(u[[1]], u[[2]], families = cp_alt15(attr(f, "tau")), criterion = "aic"))
    for (pk in c("RV", "VC", "bis170")) {
      r <- q[q$paket == pk, ]; g <- if (pk == "bis170") o else f
      ok <- g$family[1] == r$wahl && cp_par(abs(g$par1[1]), r$par1) && cp_par(g$par2[1], r$par2)
      if (!ok) falsch <- c(falsch, sprintf("%s %s: %s %.8g %.8g statt %s %.8g %.8g", id, pk, g$family[1], g$par1[1], g$par2[1],
                                           r$wahl, r$par1, r$par2))
    }
    p <- q[q$paket != "bis170", ]
    if (!cp_ll(f$loglik[1], p$loglik)) falsch <- c(falsch, sprintf("%s: loglik %.10g gegen %s", id, f$loglik[1], paste(p$loglik, collapse = "/")))
    r <- q[q$paket == "bis170", ]
    if (!cp_ll(o$loglik[1], r$loglik)) falsch <- c(falsch, sprintf("%s: loglik bis 1.7.0 %.10g gegen %.10g", id, o$loglik[1], r$loglik))
  }
  expect_identical(falsch, character(0))
  expect_identical(length(unique(s$fall)), 93L)
})

test_that("copula_vine_fit mit criterion = \"aic\": Struktur und Familie je Kante wie die Pakete (seit 1.7.1)", {
  cp <- cp_lies(); s <- cp$s[cp$s$art == "vine", ]; k <- cp$s[cp$s$art == "kante", ]
  falsch <- character(0); n_kanten <- 0L
  for (fm in unique(paste(s$fall, s$modus))) {
    q <- s[paste(s$fall, s$modus) == fm, ]; id <- q$fall[1]; mo <- q$modus[1]
    X <- as.data.frame(cp$d[[id]]); names(X) <- paste0("V", seq_along(X))
    v <- if (mo == "sel") suppressMessages(copula_vine_fit(X, structure = q$struktur[1], criterion = "aic")) else
      suppressMessages(copula_vine_fit(X, structure = q$struktur[1], order = strsplit(q$reihenfolge[1], ",", fixed = TRUE)[[1]],
                                       criterion = "aic"))
    E <- cp_kanten(v)
    for (pk in q$paket) {
      e <- k[k$fall == id & k$modus == mo & k$paket == pk, ]; m <- match(e$kante, E$key)
      ok <- nrow(e) == nrow(E) && !anyNA(m) && identical(E$fam[m], e$wahl) &&
        all(mapply(cp_par, E$par1[m], e$par1)) && all(mapply(cp_par, E$par2[m], e$par2)) && v$npar == q$npar[q$paket == pk]
      if (!ok) falsch <- c(falsch, paste(fm, pk))
      n_kanten <- n_kanten + nrow(e)
    }
    if (!cp_ll(v$loglik, q$loglik)) falsch <- c(falsch, sprintf("%s: loglik %.10g gegen %s", fm, v$loglik, paste(q$loglik, collapse = "/")))
  }
  expect_identical(falsch, character(0))
  expect_identical(c(nrow(s), n_kanten), c(30L, 202L))
})
