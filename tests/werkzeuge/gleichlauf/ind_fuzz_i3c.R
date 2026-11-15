# tests/werkzeuge/gleichlauf/ind_fuzz_i3c.R – Zufallsfamilie ind, Teil Persistenz (seit 1.6.6; eingebunden am Ende
# von ind_fuzz.R, nutzt dessen Hilfen lit, argtxt, reihe, datum und N, seed0): Kennungen l00001 … (k… haben die Ehlers-Funktionen) mit
# indicator_persistence (hurst, peng), indicator_variance_ratio und indicator_turbulence (Tabelle: alle Spalten in einem
# Aufruf, gemeinsame Handelstage). Kurse meist > 0 (sonst Meldungen), Fenster klein bis zu den Standards (504, 252,
# 2520), gelegentlich ungültige Argumente; Aufbau der Fälle wie der Hauptteil, eigene Startwerte (seed0 + 700000 + k).

argumente_i3c <- function(n_len, spalten = NULL) {
  fn <- pick(c("indicator_persistence", "indicator_persistence", "indicator_variance_ratio", "indicator_turbulence"))
  a <- list()
  if (fn == "indicator_persistence") {
    peng <- coin(0.5)
    if (peng || coin(0.3)) a$method <- if (peng) "peng" else "hurst"
    if (coin(0.85)) a$n <- pick(list(8, 12, 16, 20, 30, 50, 64, 100, 200, 504, max(8, n_len - 1), n_len + 1))
    if (peng) {
      if (coin(0.4)) a$order <- pick(list(1, 2, 3))
      if (coin(0.4)) a$scales <- pick(list(3, 4, 5, 7, 10))
    } else if (coin(0.8) || (!is.null(a$n) && a$n < 200 && coin(0.9))) a$scales <- pick(list(2, 3, 4, 5, 10, 20, 50))
  } else if (fn == "indicator_variance_ratio") {
    if (coin(0.8)) a$n <- pick(list(3, 5, 10, 30, 100, 252, max(3, n_len), n_len + 1))
    if (coin(0.7)) a$q <- pick(list(2, 3, 4, 8, 16))
    if (coin(0.6)) a$output <- pick(c("ratio", "z", "z_homo"))
  } else {
    if (coin(0.9)) a$n <- pick(list(2, 3, 5, 10, 30, 100, 400, 2520, n_len + 1))
    if (coin(0.3)) a$per_asset <- coin(0.5)
  }
  if (length(a) && coin(0.04)) a[[pick(names(a))]] <- pick(list(0, -1, 2.5, "x", TRUE, 1))
  list(fn = fn, a = a)
}
kurse_i3c <- function(v) if (coin(0.85)) abs(v) + 0.5 else v

for (kk in seq_len(N)) {
  set.seed(seed0 + 700000L + kk)
  if (coin(0.55)) {
    m <- pick(c(0, 1, 2, 7, 30, 100, 400, 1500, 3000))
    x <- kurse_i3c(reihe(m))
    g <- argumente_i3c(m)
    tr <- if (m > 0 && coin(0.25)) sample(c(TRUE, TRUE, TRUE, FALSE), m, TRUE) else NULL
    if (coin(0.1)) g$a$trading_days <- pick(c("all", "auto"))
    inp <- c(list(x = x), if (!is.null(tr)) list(trading = tr))
    ta_r <- if (!is.null(tr)) ", trading = trading" else ""
    ta_p <- if (!is.null(tr)) ", trading=np.atleast_1d(np.asarray(trading, dtype=bool))" else ""
    ta_j <- if (!is.null(tr)) "trading = Bool.(trading)" else ""
    cr <- sprintf("%s(x%s%s)", g$fn, argtxt(g$a, "r"), ta_r)
    cp <- sprintf("simlev.%s(x%s%s)", g$fn, argtxt(g$a, "py"), ta_p)
    kw_j <- c(argtxt(g$a, "jl"), ta_j); kw_j <- kw_j[nzchar(kw_j)]
    cj <- sprintf("SL.%s(x%s)", g$fn, if (length(kw_j)) paste0("; ", paste(kw_j, collapse = ", ")) else "")
  } else {
    m <- pick(c(1, 3, 20, 120, 600, 2700))
    d <- data.frame(date = datum(m))
    k <- pick(1:3); nm <- c("spx", "dax", "gld")[seq_len(k)]
    for (s in nm) d[[s]] <- kurse_i3c(reihe(m))
    if (coin(0.3) && m > 2) for (s in nm) { w <- as.integer(format(d$date, "%u")) >= 6; for (i in which(w)[which(w) > 1]) d[[s]][i] <- d[[s]][i - 1] }
    fl <- if (coin(0.35)) sample(c(FALSE, FALSE, FALSE, TRUE), m, TRUE) else NULL
    g <- argumente_i3c(m, nm)
    if (coin(0.4)) g$a$trading_days <- pick(c("auto", "filled", "all"))
    inp <- c(list(d = d), if (!is.null(fl)) list(fl = fl))
    cols_r <- sprintf("c(%s)", paste0("'", nm, "'", collapse = ", ")); cols_p <- sprintf("[%s]", paste0("'", nm, "'", collapse = ", "))
    cols_j <- sprintf("[%s]", paste0("\"", nm, "\"", collapse = ", "))
    pre_r <- if (!is.null(fl)) sprintf("attr(d, 'filled') <- matrix(rep(fl, %d), ncol = %d, dimnames = list(NULL, %s))\n", k, k, cols_r) else ""
    pre_p <- if (!is.null(fl)) sprintf("d = d.copy()\nd.attrs['filled'] = pd.DataFrame({c: np.atleast_1d(np.asarray(fl, dtype=bool)) for c in %s})\n", cols_p) else ""
    pre_j <- if (!is.null(fl)) sprintf("d = deepcopy(d)\nSL.attrs(d)[\"filled\"] = SL.RFrame(%s...)\n", sprintf("[c => Bool.(fl) for c in %s]", cols_j)) else ""
    cr <- sprintf("%sr <- %s(d%s, columns = %s); list(r, as.data.frame(attr(r, 'filled')))", pre_r, g$fn, argtxt(g$a, "r"), cols_r)
    cp <- sprintf("%sr = simlev.%s(d%s, columns=%s); r = [r, r.attrs['filled']]", pre_p, g$fn, argtxt(g$a, "py"), cols_p)
    kw_t <- c(argtxt(g$a, "jl"), sprintf("columns = %s", cols_j)); kw_t <- kw_t[nzchar(kw_t)]
    cj <- sprintf("%sr = SL.%s(d; %s); r = Any[r, SL.attrs(r)[\"filled\"]]", pre_j, g$fn, paste(kw_t, collapse = ", "))
  }
  # Ergebnis mit den Hinweisen (message) als Zeilen (wie der Hauptteil)
  if (!grepl("^r <-|\nr <-", cr) && !grepl("; list\\(r", cr)) cr <- paste0("r <- ", cr)
  rr <- sprintf("m <- character(0)\nr <- withCallingHandlers({%s}, message = function(e) { m <<- c(m, sub('\\n$', '', conditionMessage(e))); invokeRestart('muffleMessage') })\nlist(r, m)", cr)
  pz <- strsplit(cp, "\n", fixed = TRUE)[[1]]; lz <- pz[length(pz)]; pz <- pz[-length(pz)]
  if (!grepl("^r = ", lz)) lz <- paste0("r = ", lz)
  rp <- paste0("import io, contextlib\nimport numpy as np\nimport pandas as pd\n", paste0(pz, "\n", collapse = ""),
               "buf = io.StringIO()\nwith contextlib.redirect_stderr(buf):\n    ", gsub("; ", "\n    ", lz, fixed = TRUE),
               "\nresult = [r, buf.getvalue().splitlines()]")
  jz <- strsplit(cj, "\n", fixed = TRUE)[[1]]; lj <- jz[length(jz)]; jz <- jz[-length(jz)]
  if (!grepl("^r = ", lj)) lj <- paste0("r = ", lj)
  rj <- paste0(paste0(jz, "\n", collapse = ""), "m = mktemp() do path, io\n    redirect_stderr(io) do\n        global ",
               gsub("; r = ", "\n        global r = ", lj, fixed = TRUE),
               "\n    end\n    flush(io)\n    s = read(path, String)\n    isempty(s) ? String[] : String.(split(chomp(s), \"\\n\"))\nend\nresult = Any[r, m]")
  fuzz_case(sprintf("l%05d", kk), r = rr, py = rp, jl = rj, inputs = inp)
}
