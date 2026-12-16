# tests/gleichlauf/erzeugen/vine.R – Bereich vine (seit 1.6.6): Vine-Copulas im Kern (core/slc_abh_vine.cpp),
# copula_vine_fit() und scenario_copula() mit families, structure, copula (Skizze CO §8.3).
#   Modul vine: je Fall ein Aufruf (Kennungen in erzeugen/auswahl.txt), Fehler und Hinweise als Meldungen.
#   - Anpassungen: R-, C-, D-Vine (mit und ohne order), Kürzung, Unabhängigkeitstest, BIC, Namen mit und ohne
#     Rotation, zwei Reihen, Kursdaten (Woche, Monat), D-Vine mit 16 Reihen (genäherter Pfad, Hinweis), Randhinweis
#   - Ziehreihenfolge mit Stress-Mengen (sl_vine_order), Ziehungen im Kern (sl_vine_sim)
#   - scenario_copula neu: Paar, Vine, copula = <SimLevVine>, eine/zwei/drei Stress-Reihen, Band am Rand,
#     Hinweis Trefferquote; alter Weg mit den neuen Argumenten NULL
#   - Druck: print/summary von SimLevVine, print von SimLevScenarios (neuer Weg)
#   - Meldungen (Gruppe fehler): alle neuen Schlüssel co2.* außer co2.vine_umkehr (nicht auslösbar)
# Herkunft der Erwartung: R. Aufruf (Repo-Wurzel): LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek mit SimLev> Rscript
# tests/gleichlauf/erzeugen/vine.R; Ausgabe tests/{gleichlauf,fehler,ausgabe}/faelle/vine.jsonl.gz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
ref_bereich("vine")
Sys.setenv(SIMLEV_GEN_SUBSET = "1")   # klein: immer alle Fälle
ref_init("vine")

# ── Daten ───────────────────────────────────────────────────────────────────
I <- list()
set.seed(11); n <- 400; f <- rnorm(n); g <- rt(n, 3)
I$d6 <- data.frame(a = f + rnorm(n), b = 0.6 * f + 0.5 * g + rnorm(n), c = rt(n, 4), e = -f + 0.6 * rnorm(n),
                   h = exp(0.5 * g) + rnorm(n, 0, 0.3), k = round(f + rnorm(n), 1))           # Bindungen in k
I$d4 <- I$d6[1:250, c("a", "b", "e", "h")]
set.seed(12); n3 <- 160; z <- rnorm(n3)
I$p3 <- data.frame(date = as.Date("2018-01-05") + 7 * (0:(n3 - 1)))
for (k in c("x", "y", "w")) I$p3[[k]] <- round(100 * cumprod(1 + 0.01 * (0.7 * z + 0.7 * rt(n3, 5) / sqrt(5 / 3))), 4)
set.seed(13); n16 <- 60; q <- rnorm(n16)
I$d16 <- as.data.frame(sapply(1:16, function(j) (j %% 4) * 0.3 * q + rnorm(n16))); names(I$d16) <- sprintf("r%02d", 1:16)
set.seed(14); r1 <- rnorm(300); I$dk <- data.frame(a = r1, b = r1 + 1e-9 * rnorm(300), c = rnorm(300))   # fast komonoton
set.seed(15); I$du <- data.frame(a = rnorm(400), b = rnorm(400), c = rnorm(400))                        # unabhängig

# ── Code je Sprache ─────────────────────────────────────────────────────────
PY <- "import io, contextlib\nimport numpy as np\nimport simlev\nfrom simlev import _pz_abh as V\n"
JL <- "VN = SL.Vine\n"
# exp = TRUE (seit 1.7.1): Hinweise "experimentell" vorher wie in einer neuen Sitzung (jeder Fall zeigt den Hinweis)
fall <- function(id, r, py, jl, ein, exp = FALSE) {
  rr <- sprintf("%sm <- character(0)\nr <- withCallingHandlers(%s, message = function(e) { m <<- c(m, sub('\\n$', '', conditionMessage(e))); invokeRestart('muffleMessage') })\nlist(r, m)",
                if (exp) "SimLev:::.sl_experimentell_neu()\n" else "", r)
  rp <- sprintf("%s%sbuf = io.StringIO()\nwith contextlib.redirect_stderr(buf):\n    r = %s\nresult = [r, buf.getvalue().splitlines()]", PY,
                if (exp) "simlev._pz_ipr._experimentell_neu()\n" else "", py)
  rj <- sprintf("%s%sm = mktemp() do path, io\n    global r = redirect_stderr(io) do\n        %s\n    end\n    flush(io)\n    s = read(path, String)\n    isempty(s) ? String[] : String.(split(chomp(s), \"\\n\"))\nend\nresult = Any[r, m]", JL,
                if (exp) "SL._experimentell_neu()\n" else "", jl)
  ref_case(id, r = rr, py = rp, jl = rj, inputs = I[ein])
}
# Druckausgabe (Gruppe ausgabe): R capture.output, Python str bzw. Ausgabe von summary, Julia show bzw. summary
druck <- function(id, r, py, jl, ein, summ = FALSE) {
  rr <- sprintf("suppressMessages(o <- %s)\ncapture.output(%s(o))", r, if (summ) "summary" else "print")
  rp <- if (summ) sprintf("%sbuf = io.StringIO()\nwith contextlib.redirect_stderr(io.StringIO()):\n    o = %s\nwith contextlib.redirect_stdout(buf):\n    simlev.summary(o)\nresult = buf.getvalue().rstrip('\\n').split('\\n')", PY, py)
        else sprintf("%swith contextlib.redirect_stderr(io.StringIO()):\n    o = %s\nresult = str(o).split('\\n')", PY, py)
  rj <- sprintf("%so = redirect_stderr(devnull) do\n    %s\nend\nresult = String.(split(chomp(%s), \"\\n\"))", JL, jl,
                if (summ) "sprint(io -> SL.r_summary(o; io = io))" else "sprint(show, MIME\"text/plain\"(), o)")
  ref_case(id, r = rr, py = rp, jl = rj, inputs = I[ein])
}
q3 <- function(x) list(r = sprintf("c(%s)", paste0("'", x, "'", collapse = ", ")), py = sprintf("[%s]", paste0("'", x, "'", collapse = ", ")),
                       jl = sprintf("[%s]", paste0("\"", x, "\"", collapse = ", ")))
# Argumente: Liste von Paaren name = c(r, py, jl)
args3 <- function(a) {
  if (!length(a)) return(list(r = "", py = "", jl = ""))
  list(r = paste0(", ", paste(sprintf("%s = %s", names(a), vapply(a, `[`, "", 1)), collapse = ", ")),
       py = paste0(", ", paste(sprintf("%s=%s", names(a), vapply(a, `[`, "", 2)), collapse = ", ")),
       jl = paste0("; ", paste(sprintf("%s = %s", names(a), vapply(a, `[`, "", 3)), collapse = ", ")))
}
chr <- function(x) c(sprintf("'%s'", x), sprintf("'%s'", x), sprintf("\"%s\"", x))
num <- function(x) rep(as.character(x), 3)
vec <- function(x) { q <- q3(x); c(q$r, q$py, q$jl) }
cvf <- function(id, dat, a = list(), druck_ = FALSE, summ = FALSE, exp = FALSE) {
  s <- args3(a)
  r <- sprintf("copula_vine_fit(%s%s)", dat, s$r); py <- sprintf("simlev.copula_vine_fit(%s%s)", dat, s$py)
  jl <- sprintf("SL.copula_vine_fit(%s%s)", dat, s$jl)
  if (druck_) druck(id, r, py, jl, dat, summ) else fall(id, r, py, jl, dat, exp = exp)
}

# ── Anpassungen ─────────────────────────────────────────────────────────────
cvf("fit_rvine", "d6")
cvf("fit_cvine_bic", "d6", list(structure = chr("cvine"), criterion = chr("bic")))
cvf("fit_dvine", "d6", list(structure = chr("dvine")))
cvf("fit_dvine_order", "d4", list(structure = chr("dvine"), order = vec(c("h", "a", "e", "b"))))
cvf("fit_cvine_order", "d4", list(structure = chr("cvine"), order = vec(c("e", "b", "h", "a"))))
cvf("fit_trunc2", "d6", list(truncation = num(2)))
cvf("fit_trunc1_dvine", "d6", list(truncation = num(1), structure = chr("dvine")))
cvf("fit_indep", "d6", list(independence = num(0.05)))
cvf("fit_namen", "d4", list(families = vec(c("clayton", "gumbel_90", "joe_0", "t", "tawn2_270"))), exp = TRUE)
cvf("fit_zwei", "d6", list(assets = vec(c("a", "e")), families = vec(c("t", "galambos"))), exp = TRUE)
# seit 1.7.1: Standard bic_aic gegen criterion = "aic" (unabhängige Reihen) und bic_aic mit eigener Liste
cvf("fit_du_aic", "du", list(criterion = chr("aic")))
cvf("fit_d6_bicaic_namen", "d6", list(families = vec(c("gaussian", "clayton", "frank")), criterion = chr("bic_aic")))
cvf("fit_preise_woche", "p3")
cvf("fit_preise_monat", "p3", list(frequency = chr("month"), families = vec(c("gaussian", "frank"))))
cvf("fit_d16_dvine", "d16", list(structure = chr("dvine"), families = vec(c("gaussian", "frank"))))
cvf("fit_d16_rvine_trunc", "d16", list(truncation = num(3), families = vec("gaussian"), criterion = chr("bic")))
cvf("fit_komonoton", "dk", list(families = vec(c("gaussian", "clayton"))))
cvf("fit_unabh", "du")

# ── Ziehreihenfolge und Ziehungen im Kern ───────────────────────────────────
st <- list(list(), list(c = c(0, 0.1)), list(b = c(0.2, 0.3), e = c(0, 0.05)), list(a = c(0.9, 1), k = c(0, 0.5), h = c(0.4, 0.6)),
           list(a = c(0, 0.2), b = c(0, 0.2), c = c(0, 0.2), e = c(0, 0.2), h = c(0, 0.2), k = c(0, 0.2)))
lr <- function(s) if (!length(s)) "NULL" else sprintf("list(%s)", paste(sprintf("%s = c(%.17g, %.17g)", names(s), vapply(s, `[`, 0, 1), vapply(s, `[`, 0, 2)), collapse = ", "))
lp <- function(s) if (!length(s)) "None" else sprintf("{%s}", paste(sprintf("'%s': [%.17g, %.17g]", names(s), vapply(s, `[`, 0, 1), vapply(s, `[`, 0, 2)), collapse = ", "))
lj <- function(s) if (!length(s)) "nothing" else sprintf("[%s]", paste(sprintf("\"%s\" => [%.17g, %.17g]", names(s), vapply(s, `[`, 0, 1), vapply(s, `[`, 0, 2)), collapse = ", "))
for (ty in c("rvine", "cvine", "dvine")) {
  fall(paste0("order_", ty),
       sprintf("{ v <- copula_vine_fit(d6, structure = '%s', families = c('gaussian', 'frank')); lapply(list(%s), function(s) SimLev:::.vine_order_core(v, s)) }", ty, paste(vapply(st, lr, ""), collapse = ", ")),
       sprintf("(lambda v: [V._vine_order_core(v, s) for s in [%s]])(simlev.copula_vine_fit(d6, structure='%s', families=['gaussian', 'frank']))", paste(vapply(st, lp, ""), collapse = ", "), ty),
       sprintf("(v -> Any[VN._vine_order_core(v, s) for s in Any[%s]])(SL.copula_vine_fit(d6; structure = \"%s\", families = [\"gaussian\", \"frank\"]))", paste(vapply(st, lj, ""), collapse = ", "), ty), "d6")
}
fall("sim_kern",
     sprintf("{ v <- copula_vine_fit(d4); lapply(list(%s), function(s) SimLev:::.vine_sim_u(v, 300, s, seed = 3)) }", paste(vapply(list(list(), list(a = c(0, 0.1)), list(b = c(0.1, 0.4), e = c(0.6, 0.9))), lr, ""), collapse = ", ")),
     sprintf("(lambda v: [V._vine_sim_u(v, 300, s, seed=3) for s in [%s]])(simlev.copula_vine_fit(d4))", paste(vapply(list(list(), list(a = c(0, 0.1)), list(b = c(0.1, 0.4), e = c(0.6, 0.9))), lp, ""), collapse = ", ")),
     sprintf("(v -> Any[VN._vine_sim_u(v, 300, s; seed = 3) for s in Any[%s]])(SL.copula_vine_fit(d4))", paste(vapply(list(list(), list(a = c(0, 0.1)), list(b = c(0.1, 0.4), e = c(0.6, 0.9))), lj, ""), collapse = ", ")), "d4")

# ── scenario_copula (neuer Weg) ─────────────────────────────────────────────
sc <- function(id, dat, assets, a = list(), druck_ = FALSE) {
  s <- args3(a)
  r <- sprintf("scenario_copula(%s, %s%s)", dat, q3(assets)$r, s$r)
  py <- sprintf("simlev.scenario_copula(%s, %s%s)", dat, q3(assets)$py, s$py)
  jl <- sprintf("SL.scenario_copula(%s, %s%s)", dat, q3(assets)$jl, s$jl)
  if (druck_) druck(id, r, py, jl, dat) else fall(id, r, py, jl, dat)
}
A6 <- c("a", "b", "c", "e", "h", "k")
sc("szen_vine", "d6", A6, list(n = num(300), families = chr("all"), seed = num(1)))
sc("szen_paar", "d6", c("a", "e"), list(n = num(300), families = vec(c("clayton", "gumbel", "t")), stress = c("list(a = c(0.05, 0.2))", "{'a': [0.05, 0.2]}", "[\"a\" => [0.05, 0.2]]"), seed = num(2)))
sc("szen_cvine_stress1", "d6", A6, list(n = num(300), structure = chr("cvine"), stress = c("list(h = c(0, 0.05))", "{'h': [0, 0.05]}", "[\"h\" => [0, 0.05]]"), seed = num(3)))
sc("szen_dvine_stress2", "d6", A6, list(n = num(300), structure = chr("dvine"), truncation = num(2), stress = c("list(e = c(0.9, 1), b = c(0, 0.3))", "{'e': [0.9, 1], 'b': [0, 0.3]}", "[\"e\" => [0.9, 1], \"b\" => [0, 0.3]]"), seed = num(4)))
sc("szen_stress3_bic", "d6", A6, list(n = num(200), families = vec(c("gaussian", "t", "clayton")), criterion = chr("bic"), independence = num(0.1), stress = c("list(a = c(0, 0.3), c = c(0.5, 1), k = c(0.2, 0.8))", "{'a': [0, 0.3], 'c': [0.5, 1], 'k': [0.2, 0.8]}", "[\"a\" => [0, 0.3], \"c\" => [0.5, 1], \"k\" => [0.2, 0.8]]"), seed = num(5)))
sc("szen_treffer", "du", c("a", "b", "c"), list(n = num(60), families = chr("gaussian"), stress = c("list(a = c(0, 0.03), b = c(0.97, 1))", "{'a': [0, 0.03], 'b': [0.97, 1]}", "[\"a\" => [0, 0.03], \"b\" => [0.97, 1]]"), seed = num(6)))
sc("szen_preise", "p3", c("x", "y", "w"), list(n = num(250), structure = chr("rvine"), frequency = chr("month"), seed = num(7)))
fall("szen_copula", "{ v <- copula_vine_fit(d4); list(scenario_copula(d4, c('a', 'b', 'e', 'h'), n = 200, copula = v, seed = 8), scenario_copula(d4, c('a', 'b', 'e', 'h'), n = 200, copula = v, stress = list(e = c(0, 0.1)), seed = 8)) }",
     "(lambda v: [simlev.scenario_copula(d4, ['a', 'b', 'e', 'h'], n=200, copula=v, seed=8), simlev.scenario_copula(d4, ['a', 'b', 'e', 'h'], n=200, copula=v, stress={'e': [0, 0.1]}, seed=8)])(simlev.copula_vine_fit(d4))",
     "(v -> Any[SL.scenario_copula(d4, [\"a\", \"b\", \"e\", \"h\"]; n = 200, copula = v, seed = 8), SL.scenario_copula(d4, [\"a\", \"b\", \"e\", \"h\"]; n = 200, copula = v, stress = [\"e\" => [0, 0.1]], seed = 8)])(SL.copula_vine_fit(d4))", "d4")
sc("szen_alt_null", "d4", c("a", "b", "e"), list(n = num(200), families = c("NULL", "None", "nothing"), structure = c("NULL", "None", "nothing"), copula = c("NULL", "None", "nothing"), seed = num(9)))

# ── Druck (Gruppe ausgabe) ──────────────────────────────────────────────────
cvf("druck_fit", "d6", list(truncation = num(3), independence = num(0.2)), druck_ = TRUE)
cvf("druck_summary", "d4", list(structure = chr("dvine")), druck_ = TRUE, summ = TRUE)
cvf("druck_summary_d6", "d6", list(criterion = chr("bic")), druck_ = TRUE, summ = TRUE)
sc("druck_szen_vine", "d6", A6, list(n = num(200), families = vec(c("t", "joe")), stress = c("list(a = c(0, 0.1), c = c(0.5, 1))", "{'a': [0, 0.1], 'c': [0.5, 1]}", "[\"a\" => [0, 0.1], \"c\" => [0.5, 1]]"), seed = num(10)), druck_ = TRUE)
sc("druck_szen_paar", "d6", c("b", "h"), list(n = num(200), families = chr("all"), seed = num(11)), druck_ = TRUE)

# ── Meldungen (Gruppe fehler) ───────────────────────────────────────────────
cvf("f_familie", "d4", list(families = vec(c("t", "joe_45", "frank_90", "tawn", "independence"))))
cvf("f_all", "d4", list(families = vec(c("all", "t"))))
cvf("f_structure", "d4", list(structure = chr("xvine")))
cvf("f_truncation", "d4", list(truncation = num(3)))
cvf("f_truncation2", "d4", list(truncation = num(1.5)))
cvf("f_independence", "d4", list(independence = num(1)))
cvf("f_order_r", "d4", list(order = vec(c("a", "b", "e", "h"))))
cvf("f_order", "d4", list(structure = chr("dvine"), order = vec(c("a", "b", "e", "a"))))
cvf("f_reihen", "d4", list(assets = chr("a")))
fall("f_wenige", "copula_vine_fit(d4[1:19, ])", "simlev.copula_vine_fit(d4.iloc[:19])", "SL.copula_vine_fit(SL.rows(d4, 1:19))", "d4")
fall("f_konstant", "{ z <- d4; z$b <- 2; copula_vine_fit(z) }", "simlev.copula_vine_fit(d4.assign(b=2.0))",
     "SL.copula_vine_fit(SL.RFrame(\"a\" => collect(d4[\"a\"]), \"b\" => fill(2.0, SL.nrow(d4)), \"e\" => collect(d4[\"e\"]), \"h\" => collect(d4[\"h\"])))", "d4")
sc("f_family", "d4", c("a", "b"), list(family = chr("t"), families = chr("all"), seed = num(1)))
sc("f_alt", "d4", c("a", "b"), list(truncation = num(1), seed = num(1)))
sc("f_alt_crit", "d4", c("a", "b"), list(criterion = chr("bic"), seed = num(1)))
sc("f_copula", "d4", c("a", "b"), list(copula = c("list(1)", "[1]", "[1]"), seed = num(1)))
fall("f_fest", "{ v <- copula_vine_fit(d4); scenario_copula(d4, c('a', 'b', 'e', 'h'), copula = v, structure = 'rvine') }",
     "simlev.scenario_copula(d4, ['a', 'b', 'e', 'h'], copula=simlev.copula_vine_fit(d4), structure='rvine')",
     "SL.scenario_copula(d4, [\"a\", \"b\", \"e\", \"h\"]; copula = SL.copula_vine_fit(d4), structure = \"rvine\")", "d4")
fall("f_assets", "{ v <- copula_vine_fit(d4); scenario_copula(d4, c('a', 'b', 'h', 'e'), copula = v) }",
     "simlev.scenario_copula(d4, ['a', 'b', 'h', 'e'], copula=simlev.copula_vine_fit(d4))",
     "SL.scenario_copula(d4, [\"a\", \"b\", \"h\", \"e\"]; copula = SL.copula_vine_fit(d4))", "d4")
sc("f_draw", "du", c("a", "b", "c"), list(n = num(1000), families = chr("gaussian"), stress = c("list(a = c(0, 1e-4), b = c(0.9999, 1))", "{'a': [0, 1e-4], 'b': [0.9999, 1]}", "[\"a\" => [0, 1e-4], \"b\" => [0.9999, 1]]"), seed = num(1)))
sc("f_stress", "d4", c("a", "b", "e"), list(families = chr("all"), stress = c("list(a = c(0.5, 0.2))", "{'a': [0.5, 0.2]}", "[\"a\" => [0.5, 0.2]]"), seed = num(1)))
ref_done(); ref_schreiben()
