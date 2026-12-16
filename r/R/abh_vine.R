# ─────────────────────────────────────────────────────────────────────────────
# Vine-Copulas (seit 1.6.6; Kern core/slc_abh_vine.cpp)
#
#   copula_vine_fit()     R-, C- oder D-Vine an d >= 2 Reihen anpassen
#   print/summary         Modell anzeigen
#   .vine_*               Hilfen für copula_vine_fit und scenario_copula (neuer Weg)
# ─────────────────────────────────────────────────────────────────────────────

.VINE_STRUCT <- c("rvine", "cvine", "dvine")
.VINE_ROT_AUTO <- -1L

# Familien der Vine: NULL und "all" = Standardliste (seit 1.7.1 die sechs Familien der Vergleichspakete, bis 1.7.0 dazu
# Galambos, tawn1, tawn2; je Paar mit den zum Vorzeichen von tau passenden Drehungen); ein Name ohne Rotation steht für
# alle passenden Drehungen, "_0", "_90", "_180", "_270" für genau diese. Ergebnis list(fam, rot) für den Kern (rot -1 =
# passende Drehungen).
.vine_families <- function(families, fn) {
  if (is.null(families) || identical(families, "all")) {
    b <- c("gaussian", "t", "clayton", "gumbel", "frank", "joe")
    return(list(fam = unname(.COP_FAM[b]), rot = rep(.VINE_ROT_AUTO, length(b))))
  }
  .e4_names(families, fn, "families", no_date = FALSE)
  if (any(families == "all")) stop(chk_msg("co2.vine_all", fn))
  base <- sub("_.*$", "", families); rot <- ifelse(grepl("_", families), sub("^[^_]*_", "", families), "")
  ok <- base %in% names(.COP_FAM)[-1] & rot %in% c("", "0", "90", "180", "270") &
    !(base %in% c("gaussian", "t", "frank") & rot != "")
  if (any(!ok)) stop(chk_msg("co2.vine_familie", fn, paste0("'", families[!ok], "'", collapse = ", ")))
  list(fam = unname(.COP_FAM[base]), rot = ifelse(rot == "", .VINE_ROT_AUTO, suppressWarnings(as.integer(rot))))
}

# Name der Familie aus Nummer und Rotation (wie copula_fit: ohne Rotation kein Zusatz)
.vine_famname <- function(fam, rot) {
  nm <- names(.COP_FAM)[match(fam, .COP_FAM)]
  ifelse(rot == 0L, nm, paste0(nm, "_", rot))
}

.vine_structure <- function(structure, fn) {
  if (is.null(structure) || identical(structure, .VINE_STRUCT)) return("rvine")
  chk_choice(structure, fn, "structure", .VINE_STRUCT)
  structure
}

# truncation: NULL oder ganze Zahl 1 ... d - 1 (Kern: 0 = keine)
.vine_trunc <- function(truncation, d, fn) {
  if (is.null(truncation)) return(0L)
  if (!is.numeric(truncation) || is.factor(truncation) || length(truncation) != 1L || !is.finite(truncation) ||
      truncation != round(truncation) || truncation < 1 || truncation > d - 1)
    stop(chk_msg("co2.vine_truncation", fn, d - 1L))
  as.integer(truncation)
}

.vine_level <- function(independence, fn) {
  if (is.null(independence)) return(0)
  if (!is.numeric(independence) || is.factor(independence) || length(independence) != 1L ||
      !is.finite(independence) || independence <= 0 || independence >= 1)
    stop(chk_msg("co2.vine_independence", fn))
  as.numeric(independence)
}

.vine_order <- function(order, structure, assets, fn) {
  if (is.null(order)) return(NULL)
  if (structure == "rvine") stop(chk_msg("co2.vine_order_r", fn))
  if (!is.character(order) || length(order) != length(assets) || anyNA(order) || anyDuplicated(order) ||
      !all(order %in% assets))
    stop(chk_msg("co2.vine_order", fn, length(assets), paste(assets, collapse = ", ")))
  match(order, assets)
}

# Bezeichnung eines Paars: "a, b" bzw. "a, b | c, d"
.vine_label <- function(var1, var2, given) ifelse(given == "", paste0(var1, ", ", var2), paste0(var1, ", ", var2, " | ", given))

# Anpassung auf der Renditetabelle X (Spalten = assets); Prüfungen vorher bis auf die Daten
.vine_fit_X <- function(X, assets, families, structure, truncation, criterion, independence, order, fn) {
  d <- length(assets); n <- nrow(X)
  if (d < 2L) stop(chk_msg("co2.vine_reihen", fn))
  cand <- .vine_families(families, fn)
  structure <- .vine_structure(structure, fn)
  std <- is.null(families) || identical(families, "all")
  crit <- .cop_criterion(criterion, fn, if (std) "bic_aic" else "aic")           # seit 1.7.1 Standard "bic_aic"
  trunc <- .vine_trunc(truncation, d, fn)
  level <- .vine_level(independence, fn)
  ord <- .vine_order(order, structure, assets, fn)
  if (n < 20L) stop(chk_msg("co2.vine_wenige", fn, n))
  for (j in seq_len(d)) if (length(unique(X[, j])) < 2L) stop(chk_msg("co2.vine_konstant", fn, assets[j]))
  if (!std) .cop_experimentell(families, fn)                                         # seit 1.7.1
  U <- matrix(0, n, d)
  for (j in seq_len(d)) U[, j] <- .pobs(X[, j])
  r <- .Call(C_sl_vine_fit, U, as.integer(cand$fam), as.integer(cand$rot), match(structure, .VINE_STRUCT) - 1L,
             trunc, .cop_crit_code(crit), as.double(level), if (is.null(ord)) NULL else as.integer(ord),
             .sl_nthreads())
  M <- r[[1]]; EI <- r[[2]]; EG <- r[[3]]; ED <- r[[4]]; TM <- r[[5]]; info <- r[[6]]
  ED[is.nan(ED)] <- NA
  given <- vapply(seq_len(nrow(EG)), function(i) { g <- EG[i, ]; paste(assets[g[g > 0]], collapse = ", ") }, "")
  fam <- .vine_famname(EI[, 4], EI[, 5])
  pairs <- data.frame(tree = EI[, 1], var1 = assets[EI[, 2]], var2 = assets[EI[, 3]], given = given, family = fam,
                      par1 = ED[, 1], par2 = ED[, 2], tau = ED[, 3], loglik = ED[, 4], aic = ED[, 5], bic = ED[, 6],
                      lambda_lower = ED[, 7], lambda_upper = ED[, 8], stringsAsFactors = FALSE)
  if (info[1] != 0L) message(chk_msg("co2.vine_dpfad", fn, d))
  # Randhinweise aus dem Bitfeld edge: Bit 0 erster Parameter, seit 1.7.0 Bit 1 zweiter Parameter (t: nu an 2, Tawn: psi
  # an 0,05)
  for (i in which(EI[, 7] != 0L)) {
    if (bitwAnd(EI[i, 7], 1L))
      message(chk_msg("co2.vine_rand", fn, fam[i], .vine_label(pairs$var1[i], pairs$var2[i], given[i]),
                      format(pairs$par1[i], digits = 6)))
    if (bitwAnd(EI[i, 7], 2L))
      message(chk_msg("co2.vine_rand2", fn, fam[i], .vine_label(pairs$var1[i], pairs$var2[i], given[i]),
                      format(pairs$par2[i], digits = 6), if (sub("_.*$", "", fam[i]) == "t") "2" else "0.05"))
  }
  if (info[2] != 0L) message(chk_msg("co2.vine_umkehr", fn))
  dimnames(TM) <- list(assets, assets)
  # Log-Likelihood, Parameterzahl, AIC und BIC im Kern (seit 1.7.0, abh_vine_ic)
  ks <- .Call(C_abh_vine_ic, as.double(c(pairs$loglik, EI[, 6])), nrow(EI), n, 4L)
  structure(list(assets = assets, n = n, structure = structure, truncation = if (trunc > 0L) trunc else NULL,
                 criterion = crit, independence = if (level > 0) level else NULL, matrix = M,
                 order = assets[rev(diag(M))], pairs = pairs, loglik = ks[1L], aic = ks[3L],
                 bic = ks[4L], npar = as.integer(ks[2L]), tau = TM),
            class = "SimLevVine")
}

# Kanten eines Modells für den Kern (Simulation): Matrix und je Kante var1, var2, Familie, Rotation, Parameter
.vine_edges <- function(fit) {
  p <- fit$pairs; a <- fit$assets
  base <- sub("_.*$", "", p$family); rot <- ifelse(grepl("_", p$family), sub("^[^_]*_", "", p$family), "0")
  par <- cbind(p$par1, p$par2); par[is.na(par)] <- 0
  list(M = fit$matrix, var1 = match(p$var1, a), var2 = match(p$var2, a), fam = unname(.COP_FAM[base]),
       rot = as.integer(rot), par = par)
}

#' Vine-Copula an mehrere Reihen anpassen
#'
#' Passt eine regulaere Vine-Copula (Paar-Copula-Konstruktion; Aas et al. 2009,
#' Czado 2019) an d >= 2 Reihen an: Die gemeinsame Abhaengigkeit wird in
#' d (d - 1) / 2 bivariate Copulas zerlegt, angeordnet in d - 1 Baeumen; jedes
#' Paar im Baum t ist auf t - 1 andere Reihen bedingt (vereinfachende Annahme:
#' die Paar-Copula haengt nicht vom Wert der Bedingung ab). Die Raender gehen
#' nicht ein (Pseudo-Beobachtungen Rang / (n + 1) wie [copula_fit()]).
#'
#' Baumwahl: \code{structure = "rvine"} (Standard) nach Dissmann et al. (2013):
#' je Baum der maximale Spannbaum ueber |Kendalls Tau| der Paare unter der
#' Naehebedingung (Kruskal; gleich grosse Gewichte in fester Paarnummerierung).
#' \code{"cvine"}: je Baum ein Stern um den Knoten mit der groessten Summe |Tau|
#' zu den uebrigen (Czado, Schepsmeier & Min 2012) oder um die Wurzelfolge
#' \code{order}; \code{"dvine"}: Pfad mit der groessten Summe |Tau| im ersten
#' Baum (bis 15 Reihen exakt nach Held & Karp 1962, darueber genaehert mit
#' Hinweis) oder der Pfad \code{order}.
#'
#' Schaetzung sequentiell Baum fuer Baum (Aas et al. 2009): je Paar Auswahl der
#' Familie nach \code{criterion} unter den Kandidaten (Anpassung wie
#' [copula_fit()] im gemeinsamen C++-Kern); die Unabhaengigkeits-Copula ist
#' immer Kandidat (Kriterium 0, gewinnt ohne echt kleineres AIC bzw. BIC einer
#' Familie; mit \code{"bic_aic"} gewinnt sie, wenn keine Familie ein BIC unter 0
#' hat, sonst die Familie mit dem kleinsten AIC). Danach werden die bedingten Werte \eqn{u_{a|D,b} = h(u_{a|D} \mid
#' u_{b|D})} fuer den naechsten Baum gebildet. Mit \code{truncation = K} sind alle
#' Paare ab Baum K + 1 unabhaengig (Brechmann, Czado & Aas 2012); mit
#' \code{independence = alpha} wird je Paar vorab der Unabhaengigkeitstest nach
#' Genest & Favre (2007) gerechnet und bei p > alpha ohne Anpassung die
#' Unabhaengigkeit gesetzt. Gleichstaende werden in fester Reihenfolge entschieden
#' (Familien gaussian, t, clayton, gumbel, frank, joe, galambos, tawn1, tawn2,
#' Rotationen 0, 180, 90, 270); das Ergebnis haengt nicht von der Zahl der
#' Threads ab. Liegt der Parameter der gewaehlten Familie eines Paars am Rand
#' des Suchbereichs, gibt die Funktion einen Hinweis, seit 1.7.0 auch fuer den
#' zweiten Parameter (\eqn{\nu} der t-Copula an 2, \eqn{\psi} der Tawn-Copula
#' an 0.05; Suchbereiche wie [copula_fit()]). Seit 1.7.0 gelten
#' \code{loglik}, \code{aic} und \code{bic} eines Paars an den gezeigten
#' Parametern: eine t-Copula mit gefundenem \eqn{\nu > 500} steht mit
#' \eqn{\nu = 500} in der Tabelle und wird dort bewertet (wie in
#' [copula_fit()]; bis 1.6.6 galten die Guetewerte fuer das gefundene
#' \eqn{\nu}, z. B. \eqn{\nu = \infty}, und lagen um 0,006 bis 0,07 hoeher).
#'
#' Standard seit 1.7.1: sechs Familien und \code{"bic_aic"}, je Paar wie
#' [copula_fit()] (Grund und Studie dort im Abschnitt
#' \dQuote{Details}; nur simulierte Daten, echte Maerkte sind nicht geprueft).
#' Bei unabhaengigen Reihen waehlt dieser Standard in der Studie fuer ein Paar
#' bei 1 000 und 2 500 Werten in 2 % der Faelle eine Familie statt der
#' Unabhaengigkeit, bei 250 Werten in 8,3 %. Das AIC allein (bis 1.7.0
#' Standard) waehlte in einem Abgleich mit simulierten unabhaengigen Reihen
#' (zwei und fuenf Reihen, 250 bis 2 500 Werte) in 40 bis 44 % der Paare eine
#' schwach abhaengige Familie, mit den sechs Familien in rund 34 bis 37 % (im
#' ersten Baum mehr, 61 bis 76 %, weil dort die Paare mit dem groessten
#' \eqn{|\tau|} gewaehlt werden), weil eine Familie mit freiem Parameter auf
#' zufaelligen Daten fast immer eine etwas hoehere Likelihood erreicht und die
#' Strafe von 2 je Parameter das nicht immer ausgleicht. Mit ihrem eigenen
#' Standard (andere Familienmengen) waehlten rvinecopulib dort in 34 bis 36 %
#' und VineCopula in 51 bis 54 % der Paare eine Familie, mit derselben
#' Familienmenge in jedem Datensatz wie SimLev. Abweichung von den
#' Vergleichspaketen: rvinecopulib und VineCopula
#' waehlen mit denselben sechs Familien und der Unabhaengigkeit als Kandidat
#' nach dem AIC; diese Wahl gibt \code{criterion = "aic"} (in einem Abgleich
#' mit simulierten Daten gleiche Struktur und Familie je Kante wie beide Pakete in
#' allen Faellen). Die Wahl bis 1.7.0 gibt \code{criterion = "aic"} mit
#' \code{families = c("gaussian", "t", "clayton", "gumbel", "frank", "joe",
#' "galambos", "tawn1", "tawn2")}. Weitere Wege, schwache Paare als unabhaengig
#' zu setzen: \code{independence = 0.05} (Test vorab) oder
#' \code{criterion = "bic"} (hoehere Strafe).
#'
#' Mindestens 20 vollstaendige Zeilen (Perioden ohne fehlenden Wert); darunter
#' bricht die Funktion mit einer Meldung ab. Mit weniger Zeilen sind Kendalls
#' Tau und die Familienwahl je Paar nicht belastbar (dieselbe Grenze wie bei
#' \code{\link[=copula_fit]{copula_fit()}}); VineCopula und rvinecopulib rechnen auch dann.
#'
#' Laufzeit: Die Paare eines Baums laufen parallel auf den Kern-Threads
#' (Umgebungsvariable \code{SIMLEV_THREADS}, sonst alle Prozessoren). Gemessen
#' fuer 10 Reihen mit den Standardfamilien bis 1.7.0 (neun Familien, AIC), Median aus drei Laeufen auf einem
#' sonst unbelasteten Rechner mit zwei Kernen: 500 Zeilen 3,8 s mit einem
#' Thread und 2,0 s mit zwei; 2 500 Zeilen 17,4 s bzw. 8,6 s; nur Gauss, t,
#' Clayton, Gumbel und Frank (\code{families}) 12,0 s bzw. 6,6 s.
#'
#' @param x data.frame mit Spalte \code{date} (Date) und Kursspalten
#'   (Kursniveaus; Renditen wie \code{\link[=scenario_copula]{scenario_copula()}}) oder fertige Tabelle bzw.
#'   Matrix von Periodenrenditen ohne \code{date}. Bei \code{print}: Objekt der
#'   Klasse \code{SimLevVine}.
#' @param assets Zeichenvektor der Spalten (mindestens zwei); \code{NULL}
#'   (Standard) = alle Spalten ausser \code{date}.
#' @param families Kandidaten je Paar: \code{NULL} oder \code{"all"} (Standard:
#'   seit 1.7.1 die sechs Familien der Vergleichspakete gaussian, t, clayton,
#'   gumbel, frank, joe; bis 1.7.0 dazu galambos, tawn1, tawn2, die seit 1.7.1
#'   experimentell sind, Abschnitt \dQuote{Experimentell}) oder
#'   Namen wie in [copula_fit()]. Anders als dort steht ein Name ohne Rotation
#'   fuer alle zum Vorzeichen von Kendalls Tau des Paars passenden Drehungen
#'   (0 und 180 bei Tau >= 0, sonst 90 und 270); mit
#'   \code{"_0"}, \code{"_90"}, \code{"_180"}, \code{"_270"} genau diese
#'   Drehung.
#' @param structure \code{"rvine"} (Standard), \code{"cvine"} oder \code{"dvine"}.
#' @param truncation \code{NULL} (Standard, keine Kuerzung) oder letzter
#'   angepasster Baum 1 ... d - 1.
#' @param criterion \code{"bic_aic"} (seit 1.7.1: Unabhaengigkeit nach dem
#'   BIC, sonst Familie nach dem AIC), \code{"aic"} oder \code{"bic"}. Ohne
#'   Angabe \code{"bic_aic"} mit der Standardliste (\code{families = NULL} oder
#'   \code{"all"}) und \code{"aic"} mit einer eigenen Familienliste (wie bis
#'   1.7.0; solche Aufrufe rechnen unveraendert). Bis 1.7.0 war der Standard
#'   immer \code{"aic"}.
#' @param independence \code{NULL} (Standard, kein Test) oder Niveau in (0, 1).
#' @param order \code{NULL} oder alle Reihennamen: Pfad des D-Vine bzw.
#'   Wurzelfolge des C-Vine; bei der R-Vine nicht zulaessig.
#' @param frequency Renditefrequenz bei Kursdaten: \code{"week"} (Standard),
#'   \code{"day"} oder \code{"month"}.
#' @return Objekt der Klasse \code{SimLevVine}: \code{assets}, \code{n},
#'   \code{structure}, \code{truncation}, \code{criterion},
#'   \code{independence}, \code{matrix} (R-Vine-Matrix, untere
#'   Dreiecksmatrix mit Positionen in \code{assets}; Spalte i, Zeile k > i: Paar
#'   (M\[i,i\], M\[k,i\] | M\[k+1,i\], ..., M\[d,i\]) im Baum d - k + 1),
#'   \code{order} (Ziehreihenfolge M\[d,d\], ..., M\[1,1\]), \code{pairs}
#'   (data.frame je Paar: \code{tree}, \code{var1}, \code{var2},
#'   \code{given}, \code{family}, \code{par1}, \code{par2}, \code{tau} (empirisches Kendall-Tau der (bedingten) Pseudo-Beobachtungen des Paars, nicht das Tau der angepassten Copula),
#'   \code{loglik}, \code{aic}, \code{bic}, \code{lambda_lower},
#'   \code{lambda_upper}; Copula C(u_var1, u_var2)), \code{loglik},
#'   \code{aic}, \code{bic}, \code{npar}, \code{tau} (Kendalls Tau der Reihen).
#'   Methoden \code{print} (Kopf und Baum 1) und \code{summary} (alle Baeume;
#'   gibt das Objekt unsichtbar zurueck); weiter mit
#'   \code{\link[=scenario_copula]{scenario_copula()}} (\code{copula = }).
#' @section Experimentell:
#' Die Familien \code{galambos}, \code{tawn1} und \code{tawn2} sind seit 1.7.1
#'   experimentell (Grund wie bei \code{\link[=copula_fit]{copula_fit()}}, Abschnitt
#'   \dQuote{Experimentell}): nur mit Namen in \code{families}, nicht in der
#'   Standardliste und nicht in \code{"all"}. Der erste Aufruf mit einer dieser
#'   Familien in einer Sitzung gibt einen Hinweis; die Umgebungsvariable
#'   \code{SIMLEV_EXPERIMENTAL=0} schaltet ihn ab.
#' @seealso [copula_fit()], [scenario_copula()], [dependence_analysis()].
#' @references Aas, K., Czado, C., Frigessi, A. & Bakken, H. (2009),
#'   Insurance: Mathematics and Economics 44(2), 182-198; Dissmann, J.,
#'   Brechmann, E. C., Czado, C. & Kurowicka, D. (2013), Computational
#'   Statistics & Data Analysis 59, 52-69; Czado, C. (2019), Analyzing
#'   Dependent Data with Vine Copulas, Springer.
#' @examples
#' set.seed(1); n <- 500
#' f <- rnorm(n); d <- data.frame(a = f + rnorm(n), b = f + rnorm(n), c = rt(n, 4))
#' v <- copula_vine_fit(d)
#' v
#' summary(v)
#' @export
copula_vine_fit <- function(x, assets = NULL, families = NULL, structure = c("rvine", "cvine", "dvine"),
                            truncation = NULL, criterion = c("bic_aic", "aic", "bic"), independence = NULL, order = NULL,
                            frequency = c("week", "day", "month")) {
  frequency <- .sl_arg(frequency, "copula_vine_fit")
  fn <- "copula_vine_fit"
  if (is.null(assets)) assets <- if (is.data.frame(x) || is.matrix(x)) setdiff(colnames(as.data.frame(x)), "date") else character(0)
  S <- .scen_frame(x, assets, NULL, frequency, fn)
  X <- as.matrix(S[, assets, drop = FALSE])
  .vine_fit_X(X, assets, families, structure, truncation, criterion, independence, order, fn)
}

# Kopf und Tabelle eines Baums (print, summary)
.vine_head <- function(x) {
  lab <- c(rvine = "R-Vine", cvine = "C-Vine", dvine = "D-Vine")[[x$structure]]
  extra <- paste0(if (!is.null(x$truncation)) sprintf(", gek\u00fcrzt nach Baum %d", x$truncation) else "",
                  if (!is.null(x$independence)) sprintf(", Unabh\u00e4ngigkeitstest auf Niveau %g", x$independence) else "")
  c(sprintf("SimLev-Vine-Copula: %s, %d Reihen, %d Beobachtungen, Kriterium %s%s", lab, length(x$assets), x$n,
            .cop_crit_text(x$criterion), extra),
    sprintf("Paare: %s", .vine_counts(x$pairs$family)),
    sprintf("Log-Likelihood %.3f, AIC %.3f, BIC %.3f, %d Parameter", x$loglik, x$aic, x$bic, x$npar),
    sprintf("Ziehreihenfolge: %s", paste(x$order, collapse = ", ")))
}

# "30 t, 8 gumbel_180, 5 independence": nach Anzahl absteigend, dann nach Name (Bytefolge)
.vine_counts <- function(fam) {
  u <- sort(unique(fam), method = "radix"); k <- vapply(u, function(f) sum(fam == f), 0L, USE.NAMES = FALSE)
  o <- order(-k, seq_along(u))
  paste(sprintf("%d %s", k[o], u[o]), collapse = ", ")
}

.vine_num <- function(fmt, v) ifelse(is.na(v), "NA", sprintf(fmt, v))

.vine_tree_table <- function(p) {
  data.frame(Paar = .vine_label(p$var1, p$var2, p$given), Familie = p$family, par1 = .vine_num("%.4f", p$par1),
             par2 = .vine_num("%.4f", p$par2), tau = .vine_num("%.3f", p$tau), loglik = sprintf("%.3f", p$loglik),
             stringsAsFactors = FALSE)
}

#' @rdname copula_vine_fit
#' @param object Objekt der Klasse \code{SimLevVine}.
#' @param ... nicht verwendet.
#' @export
print.SimLevVine <- function(x, ...) {
  cat(paste0(.vine_head(x), "\n"), sep = "")
  cat("\nBaum 1\n")
  print(.vine_tree_table(x$pairs[x$pairs$tree == 1L, , drop = FALSE]), row.names = FALSE)
  invisible(x)
}

#' @rdname copula_vine_fit
#' @export
summary.SimLevVine <- function(object, ...) {
  cat(paste0(.vine_head(object), "\n"), sep = "")
  for (t in sort(unique(object$pairs$tree))) {
    cat(sprintf("\nBaum %d\n", t))
    print(.vine_tree_table(object$pairs[object$pairs$tree == t, , drop = FALSE]), row.names = FALSE)
  }
  invisible(object)
}
