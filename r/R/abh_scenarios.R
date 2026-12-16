# =============================================================================
#  abh_scenarios.R  —  Szenarien mit eigenen Annahmen und Stresstests
# -----------------------------------------------------------------------------
#  scenario_copula()   Szenarien aus t- bzw. Gauss-Copula mit empirischen
#                       Raendern, optional unter Stress (bedingt auf ein
#                       Quantilband einzelner Anlagen)
#
# Diese Datei enthaelt:
#   .scen_frame()
#   .scen_cop_out()
#   .scen_stress_check()  Stress-Angabe pruefen (wie der bisherige Weg; Meldungen gleich) und Randhinweis
#   .scen_copula_vine()
# .Call-Huellen: src/b_abh.cpp (C_sl_scen_cop_draw, C_sl_scen_cop_fit, C_sl_scen_cop_margins, C_sl_vine_sim,
#   C_sl_vine_paare), registriert in src/init.cpp; Rechnung in slc_abh_scen.cpp, slc_abh_scen.h, slc_abh_vine.cpp,
#   slc_abh_vine.h (Kopien von core/).
# =============================================================================


#' Szenario-Matrix aus Daten (Renditen in Prozent je Periode, Zustaende verzoegert)
#' @keywords internal
#' @noRd
.scen_frame <- function(x, assets, states, frequency, fn) {
  # seit 1.6.4 vor der Rechnung: Namen ohne NA, doppelte und 'date', keine gemeinsame Spalte; Kursdaten wie
  # .e4_data, eine fertige Tabelle bzw. Matrix nur mit Zahlenspalten
  .e4_names(assets, fn, "assets")
  .e4_names(states, fn, "states", null_ok = TRUE)
  .e4_disjoint(assets, states, fn, "assets", "states")
  if (is.data.frame(x) && "date" %in% names(x)) .e4_data(x, c(assets, states), fn)
  else if (is.data.frame(x)) { chk_cols(x, c(assets, states), fn); for (k in c(assets, states)) .e4_numcol(x, k, fn) }
  else if (is.matrix(x) && is.numeric(x)) chk_cols(as.data.frame(x), c(assets, states), fn)   # seit 1.6.5 auch ohne Namen (V1, ...)
  else chk_stop("e4.szenarien", fn)
  if (is.data.frame(x) && "date" %in% names(x)) {
    if (nrow(x) < 2L) chk_stop("e4.wenige", fn)                   # seit 1.6.4 (0 oder 1 Zeile)
    rd <- .dep_returns(x, assets, states, frequency)
    # Renditen in Prozent (seit 1.7.0 im Kern)
    for (a in assets) rd[[a]] <- .Call(C_abh_pct_returns, as.numeric(rd[[a]]), length(rd[[a]]))
    rd <- rd[stats::complete.cases(rd), , drop = FALSE]
    if (nrow(rd) < 2L) chk_stop("e4.wenige", fn)
    return(rd)
  }
  S <- as.data.frame(x)
  # seit 1.6.5: fertige Szenario-Tabelle nur mit endlichen Werten (bis 1.6.4 Rohfehler bzw. still Inf/NaN)
  for (k in c(assets, states)) if (!all(is.finite(S[[k]]))) chk_stop("e3.werte", fn, sprintf("Spalte '%s'", k))
  S
}

#' Szenarien aus einer Copula mit empirischen Raendern
#'
#' Passt eine t-Copula (oder Gauss-Copula) an die Periodenrenditen an:
#' Korrelationsmatrix aus Kendalls Tau (\eqn{\rho = \sin(\pi\tau/2)}; liegt ihr
#' kleinster Eigenwert unter \eqn{10^{-6}}, werden Eigenwerte unter \eqn{10^{-6}}
#' auf \eqn{10^{-6}} angehoben und die Matrix wieder auf Korrelationen normiert),
#' Freiheitsgrade per Profil-Likelihood auf den Raengen, Raender empirisch.
#' Mit \code{stress} wird bedingt simuliert: Die genannten Anlagen werden in
#' ein Quantilband gezwungen (z. B. Aktien in ihre schlechtesten 5 % der
#' Wochen), die uebrigen folgen der bedingten Copula-Verteilung - so zeigt
#' sich, was die Abhaengigkeitsstruktur fuer die anderen Anlagen in solchen
#' Phasen erwarten laesst (einschliesslich gemeinsamer Abstuerze bei der
#' t-Copula).
#'
#' Die Periodenrenditen werden wie bei [scenario_entropy_pooling()] gebildet
#' (einfache Renditen in Prozent je Periode aus Kursdaten; eine fertige
#' Tabelle ohne \code{date} wird unveraendert verwendet). Die Raender sind
#' die empirischen Quantilfunktionen mit linearer Interpolation zwischen den
#' Stuetzstellen (i - 0.5)/T fuer den i-kleinsten von T historischen Werten
#' (ausserhalb konstant); simulierte
#' Werte liegen daher nie ausserhalb der historischen Spannweite. Die
#' Freiheitsgrade werden im Bereich 2.1 bis 100 gesucht; liegen sie an der
#' Obergrenze 100, gibt die Funktion seit 1.6.6 einen Hinweis (die Daten sind
#' dann von der Gauss-Copula kaum zu unterscheiden). Bei einer Anlage in
#' \code{stress} wird ihr Quantil gleichverteilt im Band gezogen; bei mehreren
#' werden deren Werte gemeinsam aus der Copula gezogen und nur Ziehungen
#' behalten, die in allen Baendern liegen (Verwerfungsverfahren, exakt
#' bedingt; bei einer gemeinsamen Trefferquote, die nach 5e7 Ziehungen keine
#' \code{n} Treffer liefert, bricht die Funktion ab; seit 1.7.0 schon frueher,
#' sobald die bisherige Trefferquote auch mit einem Zuschlag von rund fuenf
#' Standardabweichungen keine \code{n} Treffer bis 5e7 Ziehungen erwarten
#' laesst).
#'
#' Seit 1.6.6 (neuer Weg mit \code{families}, \code{structure} oder
#' \code{copula}): Paar- bzw. Vine-Copula aus [copula_vine_fit()], Simulation
#' ueber die inverse Rosenblatt-Transformation (je Szenario d gleichverteilte
#' Zahlen in der Ziehreihenfolge der Vine). Mit \code{stress} steht die
#' Stress-Anlage mit dem schmalsten Band (Gleichstand: die zuerst genannte) vorn
#' in der Ziehreihenfolge und wird gleichverteilt im Band gezogen; jede Vine
#' erlaubt jede Reihe als erste, das Modell bleibt dasselbe wie ohne
#' \code{stress}. Weitere Stress-Anlagen stehen so frueh wie moeglich; eine
#' Ziehung wird verworfen, sobald eine ihr Band verfehlt (exakt bedingt;
#' Obergrenze 5e7 Ziehungen wie oben, Hinweis bei mehr als 100 Ziehungen je
#' Szenario). Ohne die neuen Angaben rechnet die Funktion Bit fuer Bit wie bis
#' 1.6.5.
#'
#' @param x data.frame mit Spalte \code{date} (Date) und Kursspalten
#'   (Kursniveaus) oder fertige Tabelle von Periodenrenditen ohne
#'   \code{date}.
#' @param assets Zeichenvektor der Kurs- bzw. Renditespalten.
#' @param n Anzahl Szenarien (ganze Zahl, Standard 10000).
#'   Seit 1.6.4 hoechstens 10^8.
#' @param family Copula: \code{"t"} (Standard) oder \code{"gaussian"} (eine
#'   elliptische Copula fuer alle Reihen; nicht zusammen mit \code{families},
#'   \code{structure} oder \code{copula}).
#' @param stress Optional benannte Liste von Quantilbaendern je Anlage als
#'   Anteile \code{c(von, bis)} mit 0 <= von < bis <= 1, z. B.
#'   \code{list(aktien = c(0, 0.05))} (schlechteste 5 % der Perioden).
#'   Unbenannte Eintraege, unbekannte Anlagen und ungueltige Baender sind ein
#'   Fehler.
#'   \code{NULL} (Standard) = unbedingte Simulation.
#'   Die Randverteilungen sind empirisch und enden am historischen Minimum
#'   bzw. Maximum: Stress-Szenarien werden je Anlage nie schlechter als deren
#'   schlechteste beobachtete Periode (ein Portfolio kann darunter liegen), und ein Band unter \eqn{1/T} haeuft sich auf diesem
#'   Wert. Reicht ein Band unter \eqn{1/T} bzw. ueber \eqn{1 - 1/T} (T =
#'   Anzahl Perioden), kommt seit 1.6.5 ein Hinweis.
#' @param frequency Renditefrequenz bei Kursdaten: \code{"week"} (Standard,
#'   ISO-Woche), \code{"day"} oder \code{"month"}.
#' @param seed Startwert der Ziehung. Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @param families Seit 1.6.6: Kandidaten je Paar wie in [copula_vine_fit()]
#'   (\code{"all"} oder Namen; ein Name ohne Rotation steht fuer alle zum
#'   Vorzeichen von Kendalls Tau passenden Drehungen). Mit \code{families},
#'   \code{structure} oder \code{copula} rechnet die Funktion mit einer
#'   Paar-Copula (zwei Reihen) bzw. Vine-Copula (ab drei Reihen) statt der einen
#'   elliptischen Copula. \code{NULL} (Standard) = bisheriger Weg.
#' @param structure Seit 1.6.6: \code{"rvine"}, \code{"cvine"} oder
#'   \code{"dvine"} (ab drei Reihen; ohne Angabe bei gesetztem \code{families}
#'   \code{"rvine"}). \code{NULL} (Standard) = bisheriger Weg, sofern
#'   \code{families} und \code{copula} fehlen.
#' @param truncation,criterion,independence Seit 1.6.6: wie in
#'   \code{\link[=copula_vine_fit]{copula_vine_fit()}} (Kuerzung, \code{"bic_aic"}, \code{"aic"} oder
#'   \code{"bic"}, Unabhaengigkeitstest); nur zusammen mit \code{families} oder
#'   \code{structure}. Seit 1.7.1 gilt ohne \code{criterion} mit
#'   \code{families = "all"} oder ohne \code{families} der neue Standard von
#'   \code{\link[=copula_vine_fit]{copula_vine_fit()}} (sechs Familien, Unabhaengigkeit nach dem BIC, sonst
#'   Familie nach dem AIC; bei zwei Reihen simuliert die Funktion dann unabhaengig,
#'   wenn das Paar unabhaengig ist), mit einer eigenen Familienliste wie bis 1.7.0
#'   \code{"aic"}; \code{criterion = "aic"} gibt die Wahl der Vergleichspakete.
#' @param copula Seit 1.6.6: fertige Anpassung aus [copula_vine_fit()] an
#'   dieselben \code{assets} (wiederverwendbar fuer mehrere Stress-Faelle; die
#'   Raender kommen aus \code{x}). Dann sind \code{families},
#'   \code{structure}, \code{truncation}, \code{criterion} und
#'   \code{independence} nicht anzugeben.
#' @return Objekt der Klasse \code{SimLevScenarios} mit \code{scenarios}
#'   (data.frame mit \code{n} Zeilen, eine Spalte je Anlage, in der Einheit
#'   der Eingangsrenditen, bei Kursdaten Prozent je Periode), \code{prob}
#'   und \code{prior} (je 1 / n), \code{effective_n} (= n), \code{copula}
#'   (Liste: \code{family}, \code{correlation}, \code{df}; \code{Inf} bei
#'   \code{"gaussian"}; seit 1.6.6 im neuen Weg \code{family} = Struktur
#'   \code{"rvine"}/\code{"cvine"}/\code{"dvine"} bzw. Name der Paar-Copula,
#'   \code{correlation} = \eqn{\sin(\pi\tau/2)} (nur beschreibend),
#'   \code{df} = \code{NA} und \code{vine} (Ergebnis von
#'   [copula_vine_fit()]) bzw. bei zwei Reihen \code{pair} (Tabelle der
#'   Paar-Copula) und \code{criterion}), \code{stress}, \code{summary} (\code{var},
#'   \code{mean_prior}, \code{sd_prior} der Historie, \code{mean_post},
#'   \code{sd_post} der Szenarien), \code{correlation} (Pearson-Korrelation
#'   der Szenarien), \code{assets}, \code{frequency}, \code{kind}
#'   (\code{"copula"}). Methode \code{print}; weiter mit [scenario_risk()].
#' @references Aas, K., Czado, C., Frigessi, A. & Bakken, H. (2009), Insurance: Mathematics and Economics 44(2), 182-198; Dissmann, J., Brechmann, E. C., Czado, C. & Kurowicka, D. (2013), Computational Statistics & Data Analysis 59, 52-69; Czado, C. (2019), Analyzing Dependent Data with Vine Copulas, Springer (Paar- und Vine-Copula wie bei \code{copula_vine_fit}).
#' @section Experimentell:
#' Die Copula-Familien \code{galambos}, \code{tawn1} und \code{tawn2} sind seit
#'   1.7.1 experimentell (Grund bei \code{\link[=copula_fit]{copula_fit()}}, Abschnitt
#'   \dQuote{Experimentell}): nur mit Namen in \code{families}, nicht in
#'   \code{"all"}. Der erste Aufruf mit einer dieser Familien in einer Sitzung gibt
#'   einen Hinweis; die Umgebungsvariable \code{SIMLEV_EXPERIMENTAL=0} schaltet ihn
#'   ab.
#' @seealso [scenario_risk()], [scenario_entropy_pooling()], [copula_fit()],
#'   [scenario_crisis()], [copula_vine_fit()].
#' @examples
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' e <- rnorm(n)
#' d$aktien <- 100 * cumprod(1 + 0.01 * e)
#' d$anleihen <- 100 * cumprod(1 + 0.004 * (0.3 * e + rnorm(n)))
#' cs <- scenario_copula(d, c("aktien", "anleihen"), n = 2000,
#'                        stress = list(aktien = c(0, 0.05)), seed = 1)
#' cs
#' scenario_risk(cs, c(aktien = 0.6, anleihen = 0.4))
#' d$gold <- 100 * cumprod(1 + 0.008 * rt(n, 4) / 2)
#' cv <- scenario_copula(d, c("aktien", "anleihen", "gold"), n = 2000, families = "all",
#'                        stress = list(aktien = c(0, 0.05)), seed = 1)
#' cv
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Anlage ohne Schwankung (Standardabweichung der Renditen hoechstens 1e-10 je Periode, z. B. konstanter Kurs
#'   oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.
#' @export
scenario_copula <- function(x, assets, n = 10000L, family = c("t", "gaussian"), stress = NULL,
                             frequency = c("week", "day", "month"), seed = NULL, families = NULL, structure = NULL,
                             truncation = NULL, criterion = c("bic_aic", "aic", "bic"), independence = NULL, copula = NULL) {
  # seit 1.6.6: Paar- bzw. Vine-Copula nur mit families, structure oder copula; ohne
  # diese Angaben wie bisher (eine elliptische Copula, gleiche Bits)
  if (!is.null(families) || !is.null(structure) || !is.null(copula))
    return(.scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                             independence, copula))
  if (!is.null(truncation) || !identical(criterion, .COP_CRIT) || !is.null(independence))
    stop(chk_msg("co2.copula_alt"))
  family <- .sl_arg(family, "scenario_copula"); frequency <- .sl_arg(frequency, "scenario_copula")
  fn <- "scenario_copula"
  .e4_count(n, fn, "n")
  S <- .scen_frame(x, assets, NULL, frequency, fn)
  X <- as.matrix(S[, assets, drop = FALSE]); k <- ncol(X); Tn <- nrow(X)
  .flach_stop(fn, X, assets)                     # seit 1.7.0: Reihe ohne Schwankung -> Abbruch mit Spaltennamen
  # seit 1.7.0 im Kern (core/slc_abh_scen.cpp, sl_scen_cop_fit): Pseudo-Beobachtungen, Kendall-Matrix, R = sin(pi tau / 2)
  # mit Eigenwertkorrektur, nu der t-Copula (Suchbereich 2.1 bis 100) und Randhinweis als Merker
  storage.mode(X) <- "double"
  th <- if (family == "t") .sl_nthreads() else 1L
  ft <- .Call(C_sl_scen_cop_fit, X, if (family == "t") 0L else 1L, th)
  if (ft$sdk) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), quote(stats::cor(x, method = "kendall")))
  R <- ft$R; if (!ft$korr) dimnames(R) <- list(assets, assets)
  nu <- ft$nu
  # seit 1.6.6: Hinweis, wenn nu im letzten Promille des Suchbereichs an der
  # Obergrenze 100 liegt (Szenarien unveraendert; wie der Randhinweis von copula_fit)
  if (bitwAnd(ft$rand, 1L)) message(chk_msg("bi.copula_nu_rand", fn, format(nu, digits = 6)))
  if (!is.null(stress)) .scen_stress_check(stress, assets, Tn, fn)
  rs <- .sl_main_stream(seed, "scenario_copula")                                   # Hauptstrom
  st <- if (is.null(stress)) integer(0) else match(names(stress), assets)
  lo <- if (is.null(stress)) numeric(0) else vapply(stress, function(b) as.numeric(b[1]), 0, USE.NAMES = FALSE)
  hi <- if (is.null(stress)) numeric(0) else vapply(stress, function(b) as.numeric(b[2]), 0, USE.NAMES = FALSE)
  # seit 1.7.0 im Kern (sl_scen_cop_draw): Ziehung ohne, mit einem und mit mehreren Bändern (Verwerfung, höchstens
  # 5e7 Zeilen), übrige Anlagen bedingt
  r <- .sl_draw(C_sl_scen_cop_draw, rs, as.double(n), R, as.double(nu), as.integer(st), lo, hi, th)
  if (r[[2]] < n) stop(chk_msg("c.m_draw", sprintf("%.1e", r[[2]] / r[[3]]), sprintf("%.0e", r[[3]])))
  .scen_cop_out(X, r[[1]], n, if (is.finite(nu)) 0L else 1L, nu, th, assets, frequency, stress,
                list(family = family, correlation = R, df = nu))
}

# Ränder, Zusammenfassung und Ergebnisobjekt beider Wege (seit 1.7.0 im Kern, sl_scen_cop_margins): Y[, j] =
# approx((1:T - 0.5) / T, sort(X[, j]), V[, j], rule = 2)$y mit V = pt bzw. pnorm der Ziehung (art 0, 1) oder der
# gleichverteilten Ziehung der Vine (art 2)
.scen_cop_out <- function(X, Z, n, art, nu, th, assets, frequency, stress, cop) {
  storage.mode(X) <- "double"
  m <- .Call(C_sl_scen_cop_margins, X, Z, art, as.double(nu), th)
  Y <- m$Y; colnames(Y) <- assets
  out <- as.data.frame(Y)
  sm <- m$summ; nmv <- function(v) stats::setNames(v, assets)
  if (m$sd0) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), quote(stats::cor(Y)))
  C <- m$C; dimnames(C) <- list(assets, assets)
  pr <- rep(.Call(C_abh_equal_w, n, 1L), n)                      # gleiche Gewichte (seit 1.7.0 im Kern)
  structure(list(scenarios = out, prob = pr, prior = pr, assets = assets, states = NULL,
                 effective_n = n, copula = cop, stress = stress,
                 summary = data.frame(var = assets, mean_prior = nmv(sm[, 1]), mean_post = nmv(sm[, 2]),
                                      sd_prior = nmv(sm[, 3]), sd_post = nmv(sm[, 4]), row.names = NULL),
                 correlation = C, frequency = frequency, kind = "copula"),
            class = "SimLevScenarios")
}

# Stress-Angabe prüfen (wie der bisherige Weg; Meldungen gleich) und Randhinweis
.scen_stress_check <- function(stress, assets, Tn, fn) {
  if (!is.list(stress) || !length(stress) || is.null(names(stress)) || any(names(stress) == "") || anyDuplicated(names(stress)))
    stop(chk_msg("c.m_ll_t"))
  unk <- setdiff(names(stress), assets)
  if (length(unk)) stop(chk_msg("m.ll_t", paste0("'", unk, "'", collapse = ", "), paste(assets, collapse = ", ")))
  for (a in names(stress)) { b <- stress[[a]]
    if (is.factor(b) || !is.numeric(b) || length(b) != 2 || any(!is.finite(b)) || b[1] < 0 || b[2] > 1 || b[1] >= b[2])
      stop(chk_msg("c.m_ll_t_2", a)) }
  for (a in names(stress)) { b <- stress[[a]]
    if (b[1] < 1 / Tn || b[2] > 1 - 1 / Tn) message(chk_msg("c.copula_rand", fn, a, Tn)) }
  invisible(stress)
}

# Form eines Felds für co2.copula_veraendert (gleich in R, Python, Julia): "fehlt" (nicht vorhanden oder NULL), sonst
# die Abmessungen "r x c" (Matrix, Tabelle) bzw. die Länge; passt die Art nicht (zahl: Zahlen ohne logische Werte, text:
# Zeichenketten, tabelle: Tabelle oder Liste), folgt ", keine Zahlen", ", kein Text" bzw. ", keine Tabelle"
.scen_cop_form <- function(x, art) {
  if (is.null(x)) return("fehlt")
  d <- dim(x)
  f <- if (length(d) >= 2L) paste(d, collapse = " x ") else as.character(length(x))
  ok <- switch(art, zahl = is.numeric(x), text = is.character(x), tabelle = is.list(x))
  if (ok) f else paste0(f, switch(art, zahl = ", keine Zahlen", text = ", kein Text", tabelle = ", keine Tabelle"))
}

# Übergebenes Objekt (copula = <copula_vine_fit()>) gegen die Formen seiner Felder prüfen, bevor es in den Kern geht.
# Felder in fester Folge (das erste abweichende wird gemeldet): assets (Text, mindestens 2 Reihen; legt d fest), matrix
# (d x d Zahlen), pairs (Tabelle), deren Spalten var1, var2, family (Text) und par1, par2 (Zahlen) mit je
# ne = d (d - 1) / 2 Werten, tau (d x d Zahlen).
.scen_cop_unveraendert <- function(copula) {
  bad <- function(name, ist, soll) stop(chk_msg("co2.copula_veraendert", name, ist, soll))
  a <- copula[["assets"]]
  fa <- .scen_cop_form(a, "text")
  if (is.null(a) || !is.character(a) || length(dim(a)) >= 2L || length(a) < 2L) bad("assets", fa, "mindestens 2")
  d <- length(a); ne <- .Call(C_sl_vine_paare, d); dd <- paste(d, "x", d)   # Zahl der Paare aus dem Kern
  chk <- function(name, x, art, soll) { f <- .scen_cop_form(x, art); if (f != soll) bad(name, f, soll) }
  chk("matrix", copula[["matrix"]], "zahl", dd)
  p <- copula[["pairs"]]
  fp <- .scen_cop_form(p, "tabelle")
  if (is.null(p) || !is.list(p)) bad("pairs", fp, "Tabelle")
  for (s in c("var1", "var2", "family")) chk(paste0("pairs.", s), p[[s]], "text", as.character(ne))
  for (s in c("par1", "par2")) chk(paste0("pairs.", s), p[[s]], "zahl", as.character(ne))
  chk("tau", copula[["tau"]], "zahl", dd)
  invisible(TRUE)
}

# Neuer Weg (seit 1.6.6): Paar-Copula (zwei Reihen) bzw. Vine-Copula (ab drei Reihen) aus copula_vine_fit
# bzw. copula = <SimLevVine>; Simulation im Kern (sl_vine_sim), stress nach Skizze CO §5 B
.scen_copula_vine <- function(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                              independence, copula) {
  fn <- "scenario_copula"
  if (!identical(family, c("t", "gaussian"))) stop(chk_msg("co2.copula_family"))
  frequency <- match.arg(frequency, c("week", "day", "month"))
  .e4_count(n, fn, "n")
  if (!is.null(copula)) {
    if (!inherits(copula, "SimLevVine")) stop(chk_msg("co2.copula_copula"))
    if (!is.null(families) || !is.null(structure) || !is.null(truncation) || !identical(criterion, .COP_CRIT) ||
        !is.null(independence)) stop(chk_msg("co2.copula_fest"))
    .scen_cop_unveraendert(copula)                 # Felder und Formen vor jedem Kernaufruf
  }
  S <- .scen_frame(x, assets, NULL, frequency, fn)
  X <- as.matrix(S[, assets, drop = FALSE]); k <- ncol(X); Tn <- nrow(X)
  if (!is.null(copula) && !identical(as.character(copula$assets), as.character(assets)))
    stop(chk_msg("co2.copula_assets", paste(copula$assets, collapse = ", ")))
  if (!is.null(stress)) .scen_stress_check(stress, assets, Tn, fn)
  fit <- if (is.null(copula)) .vine_fit_X(X, assets, families, structure, truncation, criterion, independence, NULL, fn)
         else copula
  ed <- .vine_edges(fit)
  st <- if (is.null(stress)) integer(0) else match(names(stress), assets)
  lo <- if (is.null(stress)) numeric(0) else vapply(stress, function(b) as.numeric(b[1]), 0, USE.NAMES = FALSE)
  hi <- if (is.null(stress)) numeric(0) else vapply(stress, function(b) as.numeric(b[2]), 0, USE.NAMES = FALSE)
  rs <- .sl_main_stream(seed, fn)                                                   # Hauptstrom
  r <- .sl_draw(C_sl_vine_sim, rs, ed$M, as.integer(ed$var1), as.integer(ed$var2), as.integer(ed$fam),
                as.integer(ed$rot), as.double(ed$par), as.double(n), as.integer(st), lo, hi, .sl_nthreads())
  if (r[[2]] < n) stop(chk_msg("c.m_draw", sprintf("%.1e", r[[2]] / r[[3]]), sprintf("%.0e", r[[3]])))
  if (length(st) > 1L && r[[3]] > 100 * n)
    message(chk_msg("co2.copula_treffer", sprintf("%.1e", n / r[[3]]), sprintf("%.0e", r[[3]]), n))
  if (isTRUE(r[[4]])) message(chk_msg("co2.vine_umkehr", fn))
  # Korrelation aus Kendalls tau (seit 1.7.0 im Kern)
  R <- fit$tau; R[] <- .Call(C_abh_tau_cor, as.numeric(fit$tau), length(fit$tau))
  cop <- if (k == 2L) list(family = fit$pairs$family[1], correlation = R, df = NA_real_, pair = fit$pairs,
                           criterion = fit$criterion)
         else list(family = fit$structure, correlation = R, df = NA_real_, vine = fit)
  .scen_cop_out(X, r[[1]], n, 2L, NA_real_, 1L, assets, frequency, stress, cop)
}
