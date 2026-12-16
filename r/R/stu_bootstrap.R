# =============================================================================
#  stu_bootstrap.R  —  Bootstrap-Pfade fuer Indizes, Hebelprodukte und Signale
# -----------------------------------------------------------------------------
#    bootstrap_study()    erzeugt Pfade, berechnet Signale, simuliert
#                         Strategien mit simulation() und behaelt nur Kennzahlen
#                         (streamend, parallel, fortsetzbar)
#
# Diese Datei enthaelt: .lauf_sammeln(), .laeufe_ausgeben(), .hinweise_ausgeben(), .par_lapply(), .par_lapply_auto(),
#   .par_rec_unit(), .par_replay(), .par_auto_fork(), bootstrap_study_metrics(), .path_frame(), .chunk_stem(),
#   .CHUNK_KENNUNG, .chunk_kenndaten(), .chunk_meldung(), .chunk_pruefen(), .chunk_tmp_weg(), .wq_meldung(),
#   summary.SimLevBootstrapStudy(), print.summary.SimLevBootstrapStudy(), print.SimLevBootstrapStudy(),
#   plot.SimLevBootstrapStudy().
# .Call-Huellen: src/b_gpa.cpp (C_sl_child_guard); src/b_gre.cpp (C_sl_ret_paar); src/b_ueb.cpp (C_sl_bst_richtung),
#   registriert in src/init.cpp; Rechnung in slc_gre_ret.cpp, slc_gre_ret.h, slc_ueb_ana.cpp, slc_ueb_ana.h,
#   slc_ueb_bst.cpp (Kopien von core/).
# =============================================================================


# Einheit einer Studie ueber simulation() mit gesammelten Hinweisen und Warnungen (seit 1.7.0): list(v = Ergebnis,
# hinweise, warnungen); .laeufe_ausgeben gibt beide nach den Einheiten aus (Hinweise wie .hinweise_ausgeben,
# Warnungen je Text einmal mit Anzahl) und liefert die Tabelle fuer das Attribut warnings
.lauf_sammeln <- function(expr) .hinweise_sammeln(list(v = expr), warnungen = TRUE)
.laeufe_ausgeben <- function(out) {
  .hinweise_ausgeben(lapply(out, `[[`, "hinweise"))
  .warnungen_ausgeben(lapply(out, `[[`, "warnungen"))
}
# gesammelte Hinweise der Einheiten ausgeben: jeder Text einmal in der Reihenfolge des ersten Auftretens, bei mehr als
# einem Auftreten mit der Anzahl
.hinweise_ausgeben <- function(hs) {
  a <- unlist(hs, use.names = FALSE)
  if (!length(a)) return(invisible(NULL))
  u <- unique(a); k <- tabulate(match(a, u), length(u))
  for (j in seq_along(u)) message(if (k[j] > 1L) chk_msg("bs.mehrfach", u[j], k[j]) else u[j])
  invisible(NULL)
}

.par_lapply <- function(X, FUN, cores) {
  if (identical(cores, "auto")) return(.par_lapply_auto(X, FUN))   # seit 1.6.4: Planer
  if (cores <= 1 || length(X) <= 1) return(.sl_in_unit(lapply(X, FUN)))
  # seit 1.6.5: eine feste Zahl ist der Hoechstwert der automatischen Wahl (Planer mit
  # hoechstens cores Laeufen); bis 1.6.4 immer min(cores, Einheiten) Forks ohne Messung (.par_lapply_fixed)
  if (.Platform$OS.type == "unix") return(.par_lapply_auto(X, FUN, max_runs = as.integer(cores)))
  .sl_nthreads()                                               # Hinweis zu SIMLEV_THREADS hoechstens einmal, hier
  cl <- parallel::makePSOCKcluster(cores)
  on.exit(parallel::stopCluster(cl))
  parallel::clusterEvalQ(cl, { suppressPackageStartupMessages(library(SimLev))
    assign("in_unit", TRUE, envir = SimLev:::.sl_state) })      # Merker "in Einheit": globaler Zustand gesperrt
  # Kern-Threads je Prozess (seit 1.6.4): Prozessoren / Prozesse, mindestens 1
  parallel::clusterCall(cl, function(k) assign("thread_cap", k, envir = get(".sl_state", envir = asNamespace("SimLev"))),
                        .sl_unit_threads(min(as.integer(cores), length(X))))
  parallel::parLapplyLB(cl, X, FUN)
}

#' Parallele Ausfuehrung mit cores = "auto" (seit 1.6.4)
#'
#' Ergebnis, Ausgaben, Meldungen, Warnungen und Fehler wie \code{cores = 1} (\code{lapply} als parallele Einheit):
#' \itemize{
#'   \item Messen: die ersten Einheiten laufen nacheinander im Elternprozess, bis die Startzeit eines weiteren
#'     Laufs (\code{.sl_par_probe}) vergangen ist (mindestens zwei Einheiten); Rechenzeit je Einheit = Mittel ohne
#'     die erste (sie enthaelt Anlaufkosten), bei nur einer Einheit deren Zeit; Ergebnisgroesse je Einheit aus
#'     \code{object.size}.
#'   \item Planen: \code{.sl_par_plan} (Kern sl_par_plan) waehlt Laeufe c und Kern-Threads je Lauf aus der Zahl der
#'     Prozessoren, dem freien Speicher, den restlichen Einheiten und den Kosten; c = 1: der Rest nacheinander.
#'   \item Verteilen (c > 1, nur Unix): Rest in hoechstens 2 c Pakete aufeinanderfolgender Einheiten, je Paket ein
#'     Fork (\code{mcparallel}), hoechstens c gleichzeitig, dynamisch zugeteilt. Im Kind schneidet
#'     \code{.par_rec_unit} Ausgaben, Meldungen und Warnungen jeder Einheit mit (nach dem ersten Fehler eines
#'     Pakets keine weiteren Einheiten); der Elternprozess gibt sie in Einheitenreihenfolge wieder, sobald alle
#'     Einheiten davor fertig sind, und loest den ersten Fehler in Einheitenreihenfolge erneut aus (laufende
#'     Kinder werden beendet). Endet ein Kind ohne Ergebnis: Fehler.
#'   \item Windows (PSOCK, Startkosten hier nicht gemessen) und ein Prozessor: nacheinander.
#'   \item Seit 1.6.5 rechnet auch eine feste Zahl \code{cores} hier, mit hoechstens \code{cores} Laeufen (\code{max_runs}).
#' }
#' @keywords internal
#' @noRd
.par_lapply_auto <- function(X, FUN, max_runs = NULL) {
  if (!is.vector(X) || is.object(X)) X <- as.list(X)              # wie lapply
  FUN <- match.fun(FUN)
  n <- length(X)
  .sl_state$par_last <- c(probed = n, runs = 1L, threads = NA_integer_)   # letzter Plan (intern, fuer Proben)
  if (n <= 1L || .Platform$OS.type != "unix" || .sl_nprocs() < 2L) return(.sl_in_unit(lapply(X, FUN)))
  res <- vector("list", n)
  one <- function(i, ...) FUN(X[[i]], ...)                        # Aufruf wie in lapply: FUN(X[[i]], ...)
  probe <- .sl_par_probe(0L)
  k <- 0L; t_first <- 0; t_rest <- 0
  .sl_in_unit(repeat {
    k <- k + 1L
    t0 <- as.numeric(Sys.time())
    res[k] <- list(one(k))
    dt <- as.numeric(Sys.time()) - t0
    if (k == 1L) t_first <- dt else t_rest <- t_rest + dt
    if (k >= n || (k >= 2L && t_first + t_rest >= probe)) break
  })
  if (k < n) {
    u <- if (k >= 2L) t_rest / (k - 1L) else t_first
    np <- .sl_nprocs()
    pl <- .sl_par_plan(n - k, u, as.numeric(utils::object.size(res[seq_len(k)])) / k, 0L, nprocs = np,
                       max_runs = if (is.null(max_runs)) np else min(np, max_runs))
    .sl_state$par_last <- c(probed = k, runs = pl[1L], threads = pl[2L])
    idx <- (k + 1L):n
    res[idx] <- if (pl[1L] >= 2L) .par_auto_fork(X, idx, FUN, pl[1L], pl[2L])
                else .sl_in_unit(lapply(idx, one))
  }
  names(res) <- names(X)
  res
}

# Eine Einheit im Kind mitschneiden: list(ok, value, ev); ev = Ereignisse in Reihenfolge, je list(art, wert) mit art
# "o" (Ausgabe als Bytes), "m" (Meldung), "w" (Warnung); bei Fehler ok = FALSE und value = Bedingung
.par_rec_unit <- function(X, i, FUN) {
  ev <- list(); pos <- 0L
  rc <- rawConnection(raw(0), open = "w")
  sink(rc)
  flush_out <- function() {
    b <- rawConnectionValue(rc)
    if (length(b) > pos) { ev[[length(ev) + 1L]] <<- list("o", b[(pos + 1L):length(b)]); pos <<- length(b) }
  }
  r <- tryCatch(withCallingHandlers(list(ok = TRUE, value = FUN(X[[i]])),
                                    message = function(m) { flush_out(); ev[[length(ev) + 1L]] <<- list("m", m)
                                                            invokeRestart("muffleMessage") },
                                    warning = function(w) { flush_out(); ev[[length(ev) + 1L]] <<- list("w", w)
                                                            invokeRestart("muffleWarning") }),
                error = function(e) list(ok = FALSE, value = e))
  flush_out()
  sink()
  close(rc)
  r$ev <- ev
  r
}

# Ereignisse einer Einheit im Elternprozess wiedergeben (Meldungen und Warnungen als dieselben Bedingungen; der
# Hinweis zu SIMLEV_THREADS hoechstens einmal je Sitzung wie nacheinander)
.par_replay <- function(ev) {
  hint <- NULL
  for (e in ev) {
    if (e[[1L]] == "o") cat(rawToChar(e[[2L]]))
    else if (e[[1L]] == "m") {
      if (is.null(hint)) hint <- paste0(chk_msg("hinweis.prozessoren", "SIMLEV_THREADS", .sl_nprocs()), "\n")
      if (identical(conditionMessage(e[[2L]]), hint)) {
        if (isTRUE(.sl_state$threads_hint)) next
        assign("threads_hint", TRUE, envir = .sl_state)
      }
      message(e[[2L]])
    } else warning(e[[2L]])
  }
  invisible(NULL)
}

# Rest idx in Paketen auf c Forks (mcparallel), Kern-Threads je Kind cap; Wiedergabe in Einheitenreihenfolge
.par_auto_fork <- function(X, idx, FUN, c, cap) {
  m <- length(idx)
  n_pk <- min(m, 2L * c)                                          # 2 Pakete je Lauf (Kern: packs)
  packs <- unname(split(idx, ((seq_len(m) - 1) * n_pk) %/% m))
  parent <- Sys.getpid()
  run_pack <- function(ii) {
    .Call(C_sl_child_guard, parent)                               # seit 1.6.4: endet mit dem Elternprozess
    .sl_state$in_unit <- TRUE                                     # nur im Kind
    .sl_state$thread_cap <- cap
    out <- vector("list", length(ii))
    for (j in seq_along(ii)) {
      out[[j]] <- .par_rec_unit(X, ii[[j]], FUN)
      if (!out[[j]]$ok) { length(out) <- j; break }
    }
    out
  }
  res <- vector("list", m)
  got <- vector("list", n_pk); have <- logical(n_pk)
  running <- list(); nxt <- 1L; done <- 0L
  # Aufraeumen und Einsammeln ohne die Warnung "k parallel job(s) did not deliver a result" von mccollect (seit 1.6.4):
  # ob ein Kind kein Ergebnis lieferte, prueft die Wiedergabe unten (Fehler)
  on.exit(for (r in running) {
    tools::pskill(r$job$pid); suppressWarnings(parallel::mccollect(r$job, wait = TRUE))
  }, add = TRUE)
  while (done < n_pk) {
    while (length(running) < c && nxt <= n_pk) {
      pk <- packs[[nxt]]
      job <- parallel::mcparallel(run_pack(pk), silent = FALSE)
      running[[as.character(job$pid)]] <- list(job = job, p = nxt)
      nxt <- nxt + 1L
    }
    r <- if (length(running))
      suppressWarnings(parallel::mccollect(lapply(running, `[[`, "job"), wait = FALSE, timeout = 0.02))
    for (pid in names(r)) {
      p <- running[[pid]]$p
      got[p] <- list(r[[pid]]); have[p] <- TRUE
      running[[pid]] <- NULL
    }
    while (done < n_pk && have[done + 1L]) {
      p <- done + 1L; out <- got[[p]]
      # Kind ohne Ergebnis: seit 1.6.4 Baustein ohne Nummer, in R und Python gleich (bis dahin
      # "par_lapply: Prozess endete ohne Ergebnis (Element k)" mit dem ersten Element des Pakets)
      if (!is.list(out) || inherits(out, "try-error")) chk_stop("ut2.prozess", "par_lapply")
      for (j in seq_along(out)) {
        .par_replay(out[[j]]$ev)
        if (!out[[j]]$ok) stop(out[[j]]$value)
        res[match(packs[[p]][j], idx)] <- list(out[[j]]$value)
      }
      got[p] <- list(NULL)
      done <- p
    }
  }
  res
}

#' Standard-Kennzahlen fuer bootstrap_study()
#'
#' Fasst ein Ergebnis von [simulation()] zu einem benannten Kennzahlenvektor
#' zusammen. Standardwert des Arguments \code{metrics} von
#' [bootstrap_study()], [sensitivity_grid()], [sensitivity_rebalancing()] und
#' [sensitivity_leverage()]; eigene Kennzahlfunktionen muessen ebenfalls ein
#' \code{SimLevResult} entgegennehmen und einen benannten numerischen Vektor
#' liefern.
#'
#' @param res \code{SimLevResult} aus [simulation()].
#' @return Benannter numerischer Vektor mit
#'   \describe{
#'     \item{cagr, ttwror}{CAGR und annualisierte TTWROR als Anteil (0.05 = 5 Prozent).
#'       Mit Sparplan (Einzahlungen nach dem Starttag, \code{res$external_flows}) ist
#'       \code{cagr} die geldgewichtete Jahresrendite (XIRR, siehe [simulation()]),
#'       \code{ttwror} die zeitgewichtete.}
#'     \item{final_value}{Endwert des Depots (Waehrungseinheiten).}
#'     \item{max_drawdown, avg_drawdown}{Maximaler und mittlerer Drawdown
#'       (Mittel ueber Zeilen mit Drawdown > 0), als positiver Anteil.}
#'     \item{dd_q50, dd_q90}{Median und 90-Prozent-Quantil der Drawdowns ueber alle
#'       Zeilen, als Anteil.}
#'     \item{ulcer_index}{Ulcer Index (Drawdowns als Anteil).}
#'     \item{longest_drawdown}{Laengste Drawdown-Phase in Zeilen der Daten.}
#'     \item{sharpe, sortino, calmar, omega}{Kennzahlen aus
#'       \code{res$statistics}, wie in [simulation()] berechnet.}
#'     \item{mean, sd, skewness, kurtosis, lpm, hpm}{Momente und partielle
#'       Momente der Renditen je Zeile aus \code{res$statistics}.}
#'     \item{taxes}{Gezahlte Steuern gesamt (Waehrungseinheiten; 0 ohne
#'       Steuerbericht).}
#'     \item{trades}{Kaeufe plus Verkaeufe je Jahr, summiert ueber alle Assets.}
#'   }
#' @examples
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' res <- simulation(d, create_strategy(aktien = asset_config("etf", "bnh")))
#' round(bootstrap_study_metrics(res), 4)
#' @seealso [bootstrap_study()], [sensitivity_grid()], [simulation()]
#' @export
bootstrap_study_metrics <- function(res) {
  if (!inherits(res, "SimLevResult")) chk_stop("klasse", "bootstrap_study_metrics", "res", "simulation()")   # seit 1.6.4
  s <- res$statistics
  # seit 1.7.0 im Kern (stu_study_dq): Quantile der Drawdowns, Kaeufe plus Verkaeufe
  dd <- as.double(res$drawdowns); b <- as.double(unlist(res$buys, use.names = FALSE))
  sl <- as.double(unlist(res$sells, use.names = FALSE))
  dq <- .Call(C_stu_study_dq, c(dd, b, sl), length(dd), length(b), length(sl), 4L)
  if (dq[4L] != 0) stats::quantile(res$drawdowns, c(0.5, 0.9), names = FALSE)   # NA/NaN: Fehler von quantile wie bisher
  c(cagr = res$cagr, ttwror = res$ttwror, final_value = utils::tail(res$worth, 1),
    max_drawdown = s$max_drawdown, avg_drawdown = s$average_drawdown, dd_q50 = dq[1], dd_q90 = dq[2],
    ulcer_index = s$ulcer_index, longest_drawdown = s$longest_drawdown,
    sharpe = s$sharpe, sortino = s$sortino, calmar = s$calmar, omega = s$omega,
    mean = s$mean, sd = s$sd, skewness = s$skewness, kurtosis = s$kurtosis, lpm = s$lpm, hpm = s$hpm,
    taxes = res$tax_report$total_taxes_paid %||% 0,
    trades = dq[3L])
}

#' Strategien auf Bootstrap-Pfaden auswerten
#'
#' Erzeugt Bootstrap-Pfade wie [bootstrap()], berechnet je Pfad die Signale,
#' simuliert alle Strategien mit [simulation()] auf DEMSELBEN Pfad (Common
#' Random Numbers, gepaarter Vergleich) und speichert nur Kennzahlen. Pfade
#' werden nach der Auswertung verworfen; der Speicherbedarf ist daher
#' unabhaengig von \code{n}. Entspricht der Pipeline aus '06 Bootstraps'
#' (Chunks, Parallelisierung), ohne die Pfade zwischenzuspeichern.
#'
#' Ablauf je Pfad: Pfadmatrix erzeugen, mit \code{dates} zu einem data.frame
#' wie in [bootstrap_data()] machen (Spalte \code{date} plus Pfadspalten aus
#' [bootstrap_config()]), je Strategie optional \code{signal} und \code{map}
#' anwenden, die ersten \code{burn_in} Zeilen verwerfen, [simulation()] mit
#' \code{sim_args} aufrufen und \code{metrics} auswerten. Weiterverarbeitung:
#' \code{summary()} und \code{plot()} (siehe [SimLevBootstrap-methods]),
#' [bootstrap_probability()]; mit \code{keep_returns} zusaetzlich
#' [withdrawal_paths()] bzw. [withdrawal_simulation()] (Entnahmephase auf den
#' simulierten Strategiepfaden).
#'
#' @inheritParams bootstrap
#' @param strategies Benannte, nicht leere Liste. Jedes Element ist entweder
#'   direkt eine Strategie (\code{\link[=create_strategy]{create_strategy()}}) oder eine Liste mit
#'   \describe{
#'   \item{strategy}{Strategie (Pflicht).}
#'   \item{signal}{Optional Funktion, die den Pfad-data.frame (alle Zeilen
#'   einschliesslich \code{burn_in}) erhaelt und entweder einen data.frame
#'   (ersetzt den Pfad-data.frame) oder eine benannte Liste von Spalten
#'   gleicher Laenge zurueckgibt, z. B. \code{list(buy = ..., sell = ...)};
#'   \code{NA} in logischen Spalten wird zu \code{FALSE}.}
#'   \item{args}{Liste von Argumenten fuer \code{\link[=simulation]{simulation()}}, die
#'   \code{sim_args} fuer diese Strategie ueberschreiben.}
#'   \item{map}{Spalten-Aliase als benannter Zeichenvektor Alias ->
#'   Pfadspalte, z. B. \code{c(letf = "eu_l2")}.}
#'   }
#'   Die Asset-Namen der Strategien muessen Spaltennamen des Pfads (bzw.
#'   Aliase aus \code{map}) sein. Schlaegt Signal, Simulation oder
#'   Kennzahlberechnung fuer einen Pfad fehl, fehlt diese Zeile im Ergebnis;
#'   die Funktion warnt mit der Anzahl und der haeufigsten Fehlermeldung
#'   (alle in \code{errors}). Schlagen alle Kombinationen fehl, bricht sie
#'   mit dieser Meldung ab. Warnungen aus Signal, Simulation und Kennzahlen
#'   werden je Pfad gesammelt, dedupliziert und am Ende als eine Warnung
#'   ausgegeben (mit Anzahl der betroffenen Pfade; alle in \code{warnings});
#'   bei \code{cores > 1} ebenso.
#'   Seit 1.6.4 ohne doppelte Namen.
#' @param sim_args Benannte Liste gemeinsamer Argumente fuer \code{\link[=simulation]{simulation()}}
#'   (Standard \code{list()}), z. B. \code{list(start_value = 1000,
#'     tax = tax_profile())}: Argumente von \code{\link[=simulation]{simulation()}} ausser \code{data} und \code{strategy},
#'   also auch Bausteine (z. B. \code{dca = dca_plan(100, 1)}, \code{tax = tax_profile()}) und
#'   Pfade zu Parametern der Bausteine (\code{"dca.value"}, siehe
#'   \code{\link{sensitivity_grid}}). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B.
#'   \code{dca_value}) ergeben einen Fehler, der den Baustein nennt.
#' @param dates,start Kalender der Pfade: \code{dates} ist ein
#'   Datumsvektor der Laenge \code{path_length + 1}; \code{NULL} (Standard) =
#'   seit 1.7.0 eine Pfadzeile je Handelstag im Kalender der Daten ab
#'   \code{start} (Standard "2000-01-01"; bis 1.6.6 Kalendertage), siehe
#'   [bootstrap_data()]. Mit \code{keep_returns}
#'   bricht die Studie ab, wenn die Pfadzeilen weiter auseinander liegen als
#'   die Periode.
#' @param burn_in Anzahl Anfangszeilen des Pfads, die nach der
#'   Signalberechnung verworfen werden (Signal-Vorlauf, z. B. 730 Tage fuer
#'   eine 430-Tage-SMA; Standard 0). Muss kleiner als \code{path_length} sein.
#'   Seit 1.6.4 eine ganze Zahl >= 0.
#' @param metrics Funktion \code{SimLevResult -> benannter numerischer Vektor}
#'   (Standard \code{\link[=bootstrap_study_metrics]{bootstrap_study_metrics()}}); die Namen werden zu Spalten von
#'   \code{results}.
#'   Seit 1.6.4 geprueft: eine Funktion.
#'   Seit 1.6.4 muessen die Namen der Kennzahlen eindeutig und nicht leer sein und duerfen nicht path,
#'   weight, combo, tries oder strategy heissen (sonst Fehler nach dem Rechnen).
#' @param benchmark Name einer Strategie aus \code{strategies} als Vergleich
#'   fuer die gepaarte Auswertung in \code{summary()}; \code{NULL} (Standard)
#'   = keine. Seit 1.7.0 gelten dort sd, lpm und taxes als "kleiner ist besser", Kennzahlen ohne feste
#'   Richtung (skewness, kurtosis, hpm, trades, eigene) als neutral (Anteil mit groesserem Wert; Spalte
#'   \code{direction}), dazu das Wilson-Intervall \code{p_lower}, \code{p_upper}. Gepaart wird je Pfad; ein Gleichstand (Differenz 0) zaehlt als nicht besser (bei "neutral" als nicht groesser), Pfade mit nicht endlicher Differenz entfallen.
#' @param chunk_size Pfade je Arbeitspaket (Standard 25); Einheit der
#'   Parallelisierung und der Zwischenspeicherung.
#'   Seit 1.6.4 eine ganze Zahl >= 1.
#' @param chunk_dir Optional (Standard \code{NULL}) Verzeichnis fuer
#'   Zwischenergebnisse je Chunk (Dateien \code{chunk_<Nr>_seed<Seed>_r.rds},
#'   bei \code{keep_returns} mit Frequenz-Suffix, bei \code{keep_paths} > 0 mit
#'   Suffix \code{_keep<k>}, jeweils vor \code{_r.rds}; Python schreibt
#'   \code{_py.pkl}, Julia \code{_jl.bin}). Liegt zu einem Chunk nur eine Datei
#'   einer anderen Sprache oder der Form bis 1.6.2 (\code{chunk_<Nr>_seed<Seed>.rds}),
#'   bricht die Studie mit einer Meldung ab. Vorhandene Dateien werden
#'   gelesen statt neu gerechnet; so wird ein abgebrochener Lauf mit
#'   gleichem Seed fortgesetzt. Die Dateinamen tragen Chunk-Nummer, Seed, \code{keep_returns} und
#'   \code{keep_paths}; seit 1.7.0 enthaelt jede Datei zusaetzlich die Kenndaten des Laufs (Verfahren,
#'   Parameter je Kombination, Zahl der Pfade, \code{chunk_size}, Pfadlaenge, Daten, Pfade des Chunks mit
#'   Kombination und Gewicht, Daten der Pfadzeilen, \code{burn_in}, \code{keep_aux} und Strategien). Eine
#'   Datei eines Laufs mit anderen Einstellungen oder ohne Kenndaten (geschrieben bis 1.6.6) bricht mit
#'   einer Meldung ab (bis 1.6.6 still gelesen: z. B. mit \code{ess = TRUE} und groesserem \code{n}
#'   falsche Parameter je Pfad); dann ein eigenes Verzeichnis verwenden oder die Dateien loeschen.
#'   Seit 1.6.4 ein einzelner, nicht leerer Text.
#'   Seit 1.6.4 werden die Dateien atomar geschrieben (temporaerer Name, dann umbenannt); eine
#'   unvollstaendige oder beschaedigte Datei bricht bei jedem cores mit derselben Meldung ab.
#' @param keep_paths Pfadmatrizen zusaetzlich zurueckgeben (Diagnose):
#'   \code{TRUE} = alle Pfade, \code{FALSE} oder 0 (Standard) = keine, ganze
#'   Zahl k >= 1 = die ersten k Pfade (k groesser als die Pfadzahl: alle);
#'   \code{NA}, Text, Vektoren, negative oder nicht ganze Zahlen ergeben einen
#'   Fehler. Speicherbedarf: Alle behaltenen Pfadmatrizen bleiben im Ergebnis
#'   und gehen bei \code{cores > 1} auch durch die Prozessgrenze, ungefaehr
#'   Pfade x (Pfadlaenge + 1) x Reihen x 8 Byte (z. B. 10 000 Pfade x 7 300
#'   Tage x 3 Reihen x 8 Byte = 1,75 GB).
#' @param keep_returns \code{"none"} (Standard) oder \code{"year"},
#'   \code{"quarter"}, \code{"month"}: speichert je Strategie und Pfad die
#'   zeitgewichteten Brutto-Periodenrenditen (aus [result_index()], Perioden
#'   ab dem ersten Tag nach \code{burn_in}). Die Studie kann dann direkt an
#'   [withdrawal_simulation()] bzw. [withdrawal_paths()] uebergeben werden.
#' @param keep_aux Zeichenvektor mit Namen von Zusatzreihen aus \code{config},
#'   deren Brutto-Inflation je Periode ebenfalls gespeichert wird (Inflation
#'   fuer die Entnahmephase, Argument \code{inflation} von
#'   \code{\link[=withdrawal_paths]{withdrawal_paths()}}); nur zusammen mit \code{keep_returns} wirksam. Die
#'   Behandlung folgt \code{aux_type} in \code{\link[=bootstrap_config]{bootstrap_config()}}:
#'   \code{"level"} (Preisindex) = Periodenverhaeltnisse des kumulierten
#'   Niveaus in der Pfadspalte; ausdruecklich \code{"rate"} = Inflationsrate
#'   in Prozent pro Jahr (2 = 2 % p. a.; nicht je Datenperiode, kein Anteil),
#'   je Pfadzeile ueber die Kalendertage aus \code{dates} aufgezinst,
#'   \eqn{\prod (1 + r/100)^{Tage/365.25}} ueber die Zeilen der Periode
#'   (wie \code{inflation_type = "rate_pa"} in \code{\link[=withdrawal_paths]{withdrawal_paths()}}, das
#'   dann nicht erneut angegeben werden muss). Ohne Angabe in
#'   \code{aux_type} gilt die Reihe wie bisher als Niveau (Niveau-Variante
#'   des Pfads, Attribut \code{aux_level}, siehe \code{\link[=bootstrap]{bootstrap()}}: Verhaeltnis
#'   der kumulierten Zeilenverhaeltnisse an den Periodenenden), so dass jede
#'   Periode die Inflation der gezogenen Zeilen eines Preisindex enthaelt;
#'   eine Ratenspalte ergibt so keine Inflation in Prozent p. a. Sind gespeicherte Faktoren nicht
#'   endlich oder <= 0 (z. B. eine nicht gekennzeichnete Zinsreihe mit
#'   Vorzeichenwechsel), warnt die Funktion, und \code{\link[=withdrawal_paths]{withdrawal_paths()}} bricht
#'   mit dieser Reihe als Inflation ab. Standard \code{NULL}.
#'   Seit 1.6.4 ohne doppelte Namen.
#' @param cores Anzahl Prozesse; parallelisiert wird ueber Chunks:
#'   \code{"auto"} (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl >= 1.
#'   Mit \code{"auto"} rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und waehlt
#'   dann die Zahl der Prozesse und der Kern-Threads je Prozess selbst (Planer, gleiche Regel in R,
#'   Python und Julia): hoechstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder hoeherer Prioritaet), so
#'   viele, wie der freie Speicher traegt, und
#'   nur, wenn die Startkosten der Prozesse kleiner sind als der Gewinn (kleine Rechnungen bleiben bei
#'   einem Prozess; unter Windows immer einer). Ausgaben, Meldungen, Warnungen und Fehler der Einheiten
#'   erscheinen dabei wie mit \code{cores = 1}, in Einheitenreihenfolge.
#'   Eine feste Zahl ist seit 1.6.5 der Hoechstwert der automatischen Wahl: SimLev misst und plant wie mit
#'   \code{"auto"}, nimmt aber hoechstens so viele Prozesse (bis 1.6.4 immer so viele Prozesse ohne Messung);
#'   unter Windows rechnet eine feste Zahl wie bis 1.6.3 ueber einen PSOCK-Cluster; hoechstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten):
#'   mehr wird mit einem Hinweis begrenzt.
#'   In Julia erscheinen Ausgaben, die eigene Funktionen (etwa
#'   \code{metrics}) direkt mit \code{println} schreiben, bei mehreren Aufgaben in der Reihenfolge, in
#'   der die Einheiten fertig werden (in R und Python in Einheitenreihenfolge).
#'   Das Ergebnis haengt nicht von cores ab.
#'   Je paralleler Einheit rechnen die Kerne mit hoechstens Zahl der Prozessoren / Prozesse Threads (mindestens 1).
#'   Der MS-GARCH-Fit der Vorberechnung nutzt ebenso viele Threads (mit \code{"auto"} die Kern-Threads;
#'   Ergebnis unabhaengig davon).
#' @param progress Logisch: Fortschrittsmeldungen per \code{message()}
#'   (Standard \code{TRUE}; Meldung je Chunk bei jedem \code{cores}, seit 1.6.4; bis dahin nur bei
#'   \code{cores = 1} und \code{cores = "auto"}).
#'
#' @return Objekt der Klasse \code{SimLevBootstrapStudy}, eine Liste mit
#'   \describe{
#'     \item{results}{data.frame mit einer Zeile je Pfad und Strategie:
#'       \code{strategy}, \code{path} (Pfadnummer), \code{weight}
#'       (Pfadgewicht), \code{combo} (ESS-Kombination), \code{tries}
#'       (Versuche) und den Kennzahlen aus \code{metrics} (bei
#'       [bootstrap_study_metrics()] z. B. \code{cagr} und \code{max_drawdown} als Anteil).}
#'     \item{method, n_paths, strategies, benchmark, config, params, seed,
#'       burn_in, path_length, elapsed}{Metadaten (\code{elapsed} in Sekunden).}
#'     \item{ess_design, path_weights}{ESS-Design (oder \code{NULL}) und
#'       Gewichte aller Pfade.}
#'     \item{paths}{Liste der mit \code{keep_paths} behaltenen Pfadmatrizen.}
#'     \item{returns, aux_returns}{Bei \code{keep_returns}: je Strategie bzw.
#'       Zusatzreihe eine Matrix (Perioden x Pfade) von Brutto-Periodenrenditen
#'       bzw. Brutto-Inflation (z. B. 1.05 bzw. 1.02), sonst \code{NULL}.}
#'     \item{returns_frequency, returns_dates}{Frequenz und Periodenenden
#'       (Datum) der gespeicherten Renditen.}
#'     \item{errors}{data.frame der Fehler der Einzelsimulationen
#'       (\code{strategy}, \code{stage} = "Signal", "Simulation" oder
#'       "Kennzahlen", \code{message}, \code{n} = Anzahl Pfade,
#'       \code{first_path}), nach Haeufigkeit sortiert; \code{NULL}, wenn
#'       keine.}
#'     \item{warnings}{data.frame der deduplizierten Warnungen
#'       (\code{strategy}, \code{message}, \code{n} = Anzahl Pfade mit
#'       dieser Warnung, \code{first_path}); \code{NULL}, wenn keine.}
#'   }
#' @examples
#' # Kleine Studie: 4 Pfade, 2 Jahre (plus 100 Tage Vorlauf), 2 Strategien
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' d$zins <- 2                                   # Prozent p. a.
#' cfg <- bootstrap_config(c(akt = "aktien"), aux = c(zins = "zins"), input = "prices",
#'   letfs = list(list(base = "akt", leverage = 2, finance = "zins", expense = 0.6)))
#' sma <- function(df, k = 100) {
#'   s <- stats::filter(df$akt_l2, rep(1 / k, k), sides = 1)
#'   list(buy = df$akt_l2 >= s, sell = df$akt_l2 < s)
#' }
#' st <- bootstrap_study(d, cfg, "stationary", n = 4, params = list(L = 30),
#'   path_length = 2 * 365 + 100, burn_in = 100, cores = 1, seed = 1,
#'   progress = FALSE, benchmark = "bnh", keep_returns = "year",
#'   strategies = list(
#'     bnh = create_strategy(akt_l2 = asset_config("etf", "bnh", partial_exemption = 30)),
#'     sma = list(strategy = create_strategy(akt_l2 = asset_config("etf", "signal",
#'                  partial_exemption = 30, signal_buy = "buy", signal_sell = "sell")),
#'                signal = sma)))
#' st$results[, c("strategy", "path", "cagr", "max_drawdown")]
#' bootstrap_probability(st, cagr > 0, joint = cagr > 0 & max_drawdown <= 0.5)
#' wp <- withdrawal_paths(st, strategy = "sma", inflation = 2)
#' dim(wp$returns)                               # Jahre x Pfade
#' \dontrun{
#' # Typische Groessenordnung mit echten Daten (hist: Renditespalten us_ret,
#' # eu_ret und Zins eu_rate in Prozent p. a.)
#' cfg <- bootstrap_config(c(us = "us_ret", eu = "eu_ret"), regime_index = "us",
#'   letfs = list(list(base = "eu", leverage = 2, finance = "rate", expense = 0.5)),
#'   aux = c(rate = "eu_rate"))
#' sma_signal <- function(df, n = 310) {
#'   s <- stats::filter(df$eu, rep(1 / n, n), sides = 1)
#'   list(buy = df$eu >= s, sell = df$eu < s)
#' }
#' st <- bootstrap_study(hist, cfg, "stationary", n = 1000, params = list(L = 250),
#'   strategies = list(
#'     bnh = create_strategy(eu_l2 = asset_config("etf", "bnh", partial_exemption = 30)),
#'     sma = list(strategy = create_strategy(eu_l2 = asset_config("etf", "signal",
#'                  partial_exemption = 30, signal_buy = "buy", signal_sell = "sell")),
#'                signal = sma_signal)),
#'   sim_args = list(start_value = 1000, tax = tax_profile()),
#'   burn_in = 730, benchmark = "bnh", cores = 8, seed = 42)
#' summary(st)
#' bootstrap_probability(st, ttwror >= 0.10 & max_drawdown <= 0.6)
#' }
#' @references Haas, M., Mittnik, S. & Paolella, M.S. (2004), A New Approach
#'   to Markov-Switching GARCH Models, Journal of Financial Econometrics 2(4)
#'   (Verfahren "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"); Hamilton, J.D.
#'   (1989), Econometrica 57(2) (Filter); Kim, C.-J. (1994), Dynamic Linear Models with Markov-Switching, Journal of Econometrics 60(1-2), 1-22 (Glaettung: Start der Pfade und Regimemittel).
#' @seealso [bootstrap()], [bootstrap_probability()], [simulation()],
#'   [withdrawal_paths()]
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Laeufe (Strategie und Pfad) ohne Sharpe Ratio (Pfad ohne Schwankung) nennt ein Sammelhinweis mit ihrer Zahl.
#' @export
bootstrap_study <- function(data, config, method = "stationary", n = 1000, strategies,
                            params = list(), ess = FALSE, ess_grid = NULL, path_length = NULL,
                            dates = NULL, start = "2000-01-01", burn_in = 0L,
                            sim_args = list(), metrics = bootstrap_study_metrics, benchmark = NULL,
                            chunk_dir = NULL, keep_paths = 0L,
                            keep_returns = c("none", "year", "quarter", "month"), keep_aux = NULL,
                            max_tries = 10L, chunk_size = 25L, seed = NULL, cores = "auto", progress = TRUE) {
  own_cache <- .sim_study(); on.exit(.sim_study_end(own_cache), add = TRUE)   # Pruef-Cache je Studie (seit 1.5.1)
  .e5_choice(keep_returns, c("none", "year", "quarter", "month"), "bootstrap_study", "keep_returns")   # seit 1.6.4 Pruefung vor match.arg (Meldung auswahl)
  keep_returns <- match.arg(keep_returns)
  fn <- "bootstrap_study"
  # seit 1.6.4: config vor keep_aux (vorher "$ operator is invalid"), keep_aux nur Text ohne Doppel
  if (!inherits(config, "bootstrap_config")) chk_stop("klasse", "bootstrap_study", "config", "bootstrap_config()")
  if (!is.null(keep_aux) && (!is.character(keep_aux) || !all(keep_aux %in% config$aux_names)))
    chk_stop("ut2.keep_aux", "bootstrap_study")
  if (anyDuplicated(keep_aux)) chk_stop("e2.doppelt", fn, "keep_aux")
  t0 <- Sys.time()
  if (missing(strategies) || !is.list(strategies) || inherits(strategies, "strategy") || !length(strategies) ||
      is.null(names(strategies)) || anyNA(names(strategies)) || any(names(strategies) == ""))
    chk_stop("ut2.strategies", "bootstrap_study")
  if (anyDuplicated(names(strategies))) chk_stop("e2.doppelt", fn, "strategies")   # vorher: R erste, Julia letzte
  specs <- lapply(strategies, function(s) {
    if (is.list(s) && !is.null(s$strategy) && !inherits(s, "strategy")) s else list(strategy = s)
  })
  for (sp in specs) .e2_check_strategy(sp$strategy)   # wie simulation(), vor dem Ziehen (seit 1.6.4)
  if (!is.null(benchmark) && (!is.character(benchmark) || length(benchmark) != 1L || !benchmark %in% names(specs)))
    chk_stop("ut2.benchmark_name", "bootstrap_study")
  if (!is.null(sim_args) && !is.list(sim_args)) chk_stop("liste", fn, "sim_args")
  if (!is.function(metrics)) chk_stop("e2.funktion", fn, "metrics")
  if (!is.null(chunk_dir)) {
    chk_name1(chunk_dir, fn, "chunk_dir")
    if (file.exists(chunk_dir) && !dir.exists(chunk_dir)) chk_stop("e2.verzeichnis", fn, "chunk_dir")
  }
  chk_int1(burn_in, fn, "burn_in", lo = 0)
  chk_int1(chunk_size, fn, "chunk_size")
  chk_date1(start, fn, "start")
  # Argumente fuer simulation() je Strategie einmal aufloesen (Bausteine, Pfade; alte flache Namen: Fehler)
  sim_args <- .sim_args_set(list(), sim_args, "bootstrap_study")
  for (nm in names(specs)) specs[[nm]]$sim <- .sim_args_set(sim_args, specs[[nm]]$args, "bootstrap_study")
  setup <- .boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores, max_tries, progress, fn)
  cores <- setup$cores   # begrenzt
  keep_paths <- .keep_count(keep_paths, setup$n_paths, "bootstrap_study")   # TRUE = alle Pfade
  chk_nofactor(dates, "bootstrap_study", "dates")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
  # seit 1.7.0 Tage der Pfadzeilen aus dem Kern (sl_kal_pfadtage: eine Pfadzeile = ein Handelstag im Kalender der Daten,
  # sonst Montag bis Freitag; bis 1.6.6 Kalendertage ab start)
  if (is.null(dates)) dates <- structure(.pfad_tage(setup$n_out + 1L, .to_date(start, "start"), setup$cal, fn),
                                         class = "Date")
  if (length(dates) != setup$n_out + 1L) chk_stop("rs.dates_studie", fn, setup$n_out + 1L)
  dates <- .to_date(dates, "dates")
  if (burn_in >= setup$n_out) chk_stop("rs.burn_in", fn)
  if (is.null(seed)) seed <- .sl_next_seed() else .sl_check_seed(seed, "bootstrap_study")   # NULL -> einmal k aus G
  streams <- .sl_streams(seed, setup$n_paths)                 # U_i = J^i(S_0) je Pfad
  chunks <- split(seq_len(setup$n_paths), ceiling(seq_len(setup$n_paths) / chunk_size))
  chunk_file <- function(ci) NULL
  cached <- vector("list", length(chunks))
  kenn <- function(ci) .chunk_kenndaten(setup, method, chunks[[ci]], specs, dates, burn_in, keep_returns, keep_paths,
                                        keep_aux, chunk_size)
  if (!is.null(chunk_dir)) {
    dir.create(chunk_dir, showWarnings = FALSE, recursive = TRUE)
    chunk_file <- function(ci) file.path(chunk_dir, paste0(.chunk_stem(ci, seed, keep_returns, keep_paths), "_r.rds"))
    .chunk_pruefen(chunk_dir, length(chunks), seed, keep_returns, keep_paths, "_r.rds")
    .chunk_tmp_weg(chunk_dir, "_r.rds", fn)   # seit 1.6.5
    # seit 1.6.4: vorhandene Zwischendateien vor dem Rechnen lesen; eine unvollstaendige oder
    # beschaedigte Datei bricht bei jedem cores mit derselben Meldung ab (bis 1.6.3 bei cores > 1 nur Warnung und
    # fehlende Pfade)
    # seit 1.7.0 mit Kenndaten des Laufs je Datei (list(kenndaten, ergebnis)); Dateien eines anderen Laufs oder ohne
    # Kenndaten (bis 1.6.6) brechen ab (bis 1.6.6 still gelesen)
    for (ci in seq_along(chunks)) {
      f <- chunk_file(ci)
      if (!file.exists(f)) next
      x <- tryCatch(readRDS(f), error = function(e) NULL)
      if (is.list(x) && is.null(names(x)) && length(x) == length(chunks[[ci]])) chk_stop("b2.chunk_alt", fn, ci)
      if (!is.list(x) || !identical(names(x), c("kenndaten", "ergebnis")) || !is.list(x$ergebnis) ||
          length(x$ergebnis) != length(chunks[[ci]])) chk_stop("chunk_kaputt", fn, ci)
      if (!identical(x$kenndaten, kenn(ci))) chk_stop("b2.chunk_kenndaten", fn, ci)
      cached[ci] <- list(x$ergebnis)
    }
  }
  sim_rows <- (burn_in + 1L):(setup$n_out + 1L)
  ret_ends <- if (keep_returns != "none") .anniv_ends(dates[sim_rows], keep_returns, fn) else NULL
  if (!is.null(ret_ends) && length(ret_ends) < 2) chk_stop("rs.burn_in_kurz", fn)
  per_ret <- function(v) { v <- v[ret_ends]; .Call(C_sl_ret_paar, v[-1], v[-length(v)], 1L, NULL) }   # Quotienten im Kern
  # keep_aux: Inflationsniveau je Pfadzeile. aux_type "rate" (ausdruecklich): Rate in Prozent p. a.
  # ueber die Kalendertage aufgezinst; "level": Pfadspalte (kumuliertes Niveau); ohne Angabe wie
  # bisher die Niveau-Variante (Attribut aux_level), da Originalwerte an Blockgrenzen springen
  rate_aux <- intersect(keep_aux, names(which((config$aux_type %||% character(0))[config$aux_type_set %||% character(0)] == "rate")))
  day_sim <- as.double(dates[sim_rows])
  aux_level_of <- function(P, a) {   # Rate seit 1.7.0 im Kern (stu_rate_level)
    if (a %in% rate_aux)
      return(.Call(C_stu_rate_level, c(as.double(P[sim_rows[-1], a]), day_sim), length(day_sim) - 1L, length(day_sim)))
    if (isTRUE(config$aux_type[[a]] == "level")) P[sim_rows, a] else attr(P, "aux_level")[sim_rows, a]
  }

  # seit 1.6.6: Hinweise je Pfad gesammelt und nach der Rechnung gleiche nur einmal mit Anzahl ausgegeben
  eval_path <- function(i) .hinweise_sammeln(eval_path0(i))
  eval_path0 <- function(i) {
    dp <- .draw_path(setup, i, streams[[i]], config, method, max_tries)
    if (is.null(dp$path)) return(NULL)
    df0 <- .path_frame(dates, dp$path)
    df_cut <- NULL   # Ausschnitt nach burn_in fuer Strategien ohne signal und map: seit 1.6.3 einmal je Pfad
    rows <- lapply(names(specs), function(nm) {
      sp <- specs[[nm]]; df <- df0; wr <- character()
      # Warnungen je Pfad sammeln (statt verschlucken), Fehler mit Stufe und Meldung zurueckgeben
      catch_w <- function(expr) withCallingHandlers(expr, warning = function(w) { wr <<- c(wr, conditionMessage(w)); invokeRestart("muffleWarning") })
      fail <- function(stage, msg) list(row = NULL, ret = NULL, err = c(stage = stage, message = msg), warn = unique(wr))
      if (!is.null(sp$signal)) {
        sg <- tryCatch(catch_w(sp$signal(df)), error = function(e) e)
        if (inherits(sg, "error")) return(fail("Signal", conditionMessage(sg)))
        if (is.null(sg)) return(fail("Signal", "Signal-Funktion lieferte NULL"))
        if (is.data.frame(sg)) df <- sg else for (k in names(sg)) {
          v <- sg[[k]]; if (is.logical(v)) v[is.na(v)] <- FALSE; df[[k]] <- v }
      }
      if (!is.null(sp$map)) for (a in names(sp$map)) df[[a]] <- df[[sp$map[[a]]]]
      if (burn_in > 0) {
        if (is.null(sp$signal) && is.null(sp$map)) {
          if (is.null(df_cut)) df_cut <<- df0[(burn_in + 1L):nrow(df0), , drop = FALSE]
          df <- df_cut
        } else df <- df[(burn_in + 1L):nrow(df), , drop = FALSE]
      }
      res <- tryCatch(suppressMessages(catch_w(.sim_call(.pfad_filled(df), sp$strategy, sp$sim))), error = function(e) e)
      if (inherits(res, "error")) return(fail("Simulation", conditionMessage(res)))
      m <- tryCatch(catch_w(metrics(res)), error = function(e) e)
      if (inherits(m, "error")) return(fail("Kennzahlen", conditionMessage(m)))
      if (is.null(m)) return(fail("Kennzahlen", "metrics() lieferte NULL"))
      list(row = c(path = i, weight = setup$weights[i], combo = setup$combo_of_path[i], tries = dp$tries, m),
           ret = if (!is.null(ret_ends)) per_ret(result_index(res)$value) else NULL, warn = unique(wr))
    })
    names(rows) <- names(specs)
    aux_ret <- if (!is.null(ret_ends) && length(keep_aux))
      lapply(stats::setNames(keep_aux, keep_aux), function(a) per_ret(aux_level_of(dp$path, a))) else NULL
    list(id = i, rows = rows, aux = aux_ret, path = if (i <= keep_paths) dp$path else NULL, hoch = isTRUE(dp$hoch))
  }
  run_chunk <- function(ci) {
    if (!is.null(cached[[ci]])) return(cached[[ci]])
    f <- chunk_file(ci)
    out <- lapply(chunks[[ci]], eval_path)
    if (!is.null(f)) {   # seit 1.6.4 atomar: erst unter einem temporaeren Namen, dann umbenennen
      tmp <- paste0(f, ".tmp", Sys.getpid())
      ein <- list(kenndaten = kenn(ci), ergebnis = out)
      saveRDS(ein, tmp)
      if (!file.rename(tmp, f)) { unlink(tmp); saveRDS(ein, f) }
    }
    # seit 1.6.4 bei jedem cores (bis dahin nur bei cores = 1 und "auto")
    if (progress) message(sprintf("  Chunk %d/%d fertig (%.0f s)", ci, length(chunks),
                                  as.numeric(difftime(Sys.time(), t0, units = "secs"))))
    out
  }
  if (progress) message(sprintf("Bootstrap-Studie '%s': %d Pfade x %d Strategien, %d Chunks, %s Kern(e)",
                                method, setup$n_paths, length(specs), length(chunks), format(cores)))
  res <- .par_lapply(seq_along(chunks), run_chunk, cores)
  # seit 1.6.4 (/UT2) ohne die Behandlung von try-error-Chunks ("k Chunks mit Fehler"):
  # loest jeder Weg von .par_lapply den ersten Fehler aus (Unix wie cores = 1, Windows parLapplyLB selbst)
  res <- unlist(res, recursive = FALSE)
  .hinweise_ausgeben(lapply(res, `[[`, "hinweise"))
  if (any(vapply(res, function(r) isTRUE(r$hoch), TRUE))) warning(chk_msg("b1.ms_pfad_hoch", fn), call. = FALSE)
  # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und keine feste Spalte (bis 1.6.3 je
  # Sprache verschiedene falsche Tabellen); geprueft nach dem Rechnen, bei jedem cores gleich
  # seit 1.6.5: je Strategie dieselben Kennzahlen in jedem Pfad; andere Reihenfolge
  # wird nach Namen eingeordnet (wie Julia), andere Menge ist ein Fehler (bis 1.6.4 R/Python still nach Position)
  ref <- list()
  for (ri in seq_along(res)) for (nm in names(specs)) {
    rw <- res[[ri]]$rows[[nm]]$row
    if (is.null(rw)) next
    mn <- names(rw)[-(1:4)]
    if (anyNA(mn) || any(mn == "") || anyDuplicated(mn) ||
        any(mn %in% c("path", "weight", "combo", "tries", "strategy")))
      chk_stop("kennzahl_namen", fn)
    if (is.null(ref[[nm]])) { ref[[nm]] <- mn; next }
    if (identical(mn, ref[[nm]])) next
    fehlt <- setdiff(ref[[nm]], mn); extra <- setdiff(mn, ref[[nm]])
    if (length(fehlt) || length(extra))
      chk_stop("b1.kennzahl_pfad", fn, as.integer(res[[ri]]$id), nm,
               paste(c(if (length(fehlt)) paste0("fehlt ", paste(fehlt, collapse = ", ")),
                       if (length(extra)) paste0("zus\u00e4tzlich ", paste(extra, collapse = ", "))), collapse = "; "))
    res[[ri]]$rows[[nm]]$row <- rw[c(names(rw)[1:4], ref[[nm]])]
  }
  tab <- do.call(rbind, lapply(names(specs), function(nm) {
    m <- do.call(rbind, lapply(res, function(r) r$rows[[nm]]$row))
    if (is.null(m)) return(NULL)
    data.frame(strategy = nm, m, check.names = FALSE, stringsAsFactors = FALSE)
  }))
  # Fehler und Warnungen der Einzelsimulationen je Strategie zusammenfassen (Anzahl = Pfade)
  # seit 1.6.4 die Teile je Pfad und Strategie in vorab angelegten Listen, am Ende einmal unlist (bis 1.6.3 c()
  # je Eintrag, quadratisch in der Zahl der Eintraege); gleiche Vektoren in gleicher Reihenfolge
  cond_tab <- function(field) {
    m <- length(res) * length(specs)
    stl <- vector("list", m); sgl <- vector("list", m); msl <- vector("list", m); pal <- vector("list", m); j <- 0L
    for (r in res) for (nm in names(specs)) { v <- r$rows[[nm]][[field]]
      if (!length(v)) next
      j <- j + 1L
      if (field == "err") { sgl[j] <- list(v[["stage"]]); v <- v[["message"]] } else sgl[[j]] <- rep(NA_character_, length(v))
      stl[[j]] <- rep(nm, length(v)); msl[j] <- list(v); pal[[j]] <- rep(as.integer(r$id), length(v)) }
    st <- c(character(), unlist(stl)); sg <- c(character(), unlist(sgl)); ms <- c(character(), unlist(msl))
    pa <- c(integer(), unlist(pal))
    if (!length(st)) return(NULL)
    key <- paste(st, sg, ms, sep = "\r"); first <- !duplicated(key)
    out <- data.frame(strategy = st[first], stage = sg[first], message = ms[first], n = as.integer(table(key)[key[first]]),
                      first_path = pa[first], stringsAsFactors = FALSE)
    if (field == "warn") out$stage <- NULL
    out <- out[order(-out$n), , drop = FALSE]; rownames(out) <- NULL; out
  }
  errs <- cond_tab("err"); warns <- cond_tab("warn")
  first_err <- if (!is.null(errs)) sprintf("Strategie '%s', %s, %d-mal: %s", errs$strategy[1], errs$stage[1], errs$n[1], errs$message[1]) else NULL
  if (is.null(tab)) stop(if (is.null(first_err)) chk_msg("m.cond_tab_3")
                         else chk_msg("m.cond_tab_4", setup$n_paths * length(specs), nrow(errs), first_err))
  rownames(tab) <- NULL
  n_fail <- setup$n_paths * length(specs) - nrow(tab)
  if (n_fail > 0) warning(chk_msg("m.cond_tab", n_fail, if (is.null(first_err)) "" else sprintf("; h\u00e4ufigster Fehler (%s); alle Fehler in $errors", first_err)))
  if (!is.null(warns)) {
    k <- min(3L, nrow(warns))
    warning(chk_msg("m.cond_tab_2", nrow(warns), paste(sprintf("[Strategie '%s', %d von %d Pfaden] %s", warns$strategy[1:k], warns$n[1:k], setup$n_paths, warns$message[1:k]), collapse = "; "), if (nrow(warns) > k) sprintf("; ... und %d weitere", nrow(warns) - k) else ""), call. = FALSE)
  }
  # seit 1.7.0: Laeufe ohne Sharpe Ratio (Pfad ohne Schwankung) -> ein Sammelhinweis je Studie
  if ("sharpe" %in% names(tab) && (nna <- sum(is.na(tab$sharpe))) > 0)
    message(chk_msg("k.studie_pfade", "bootstrap_study", nna, nrow(tab)))
  returns <- aux_returns <- NULL
  if (!is.null(ret_ends)) {
    n_per <- length(ret_ends) - 1L
    ids <- vapply(res, function(r) if (is.null(r)) NA_integer_ else as.integer(r$id), 0L)
    fill_mat <- function(get) {
      M <- matrix(NA_real_, n_per, setup$n_paths)
      for (j in seq_along(res)) if (!is.na(ids[j])) { v <- get(res[[j]]); if (!is.null(v)) M[, ids[j]] <- v }
      M
    }
    returns <- lapply(stats::setNames(names(specs), names(specs)), function(nm) fill_mat(function(r) r$rows[[nm]]$ret))
    if (length(keep_aux)) aux_returns <- lapply(stats::setNames(keep_aux, keep_aux), function(a) fill_mat(function(r) r$aux[[a]]))
    for (a in keep_aux) { r <- aux_returns[[a]]; r <- r[!is.na(r)]       # Raten statt Niveaus ergeben unsinnige Faktoren
      if (any(!is.finite(r) | r <= 0))
        warning(chk_msg(if (a %in% rate_aux) "m.keep_aux_rate" else "m.keep_aux_niveau", a,
                        format(r[!is.finite(r) | r <= 0][1], digits = 4))) }
  }
  elapsed <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  if (progress) message(sprintf("Fertig: %d Ergebniszeilen in %.1f s.", nrow(tab), elapsed))
  structure(list(
    results = tab, method = method, n_paths = setup$n_paths, strategies = names(specs),
    benchmark = benchmark, config = config, params = setup$base_p[[1]], ess_design = setup$design,
    seed = seed, burn_in = burn_in, path_length = setup$n_out, elapsed = elapsed,
    paths = Filter(Negate(is.null), lapply(res, `[[`, "path")),
    returns = returns, aux_returns = aux_returns, returns_frequency = if (keep_returns != "none") keep_returns else NULL,
    returns_dates = if (!is.null(ret_ends)) dates[sim_rows][ret_ends] else NULL,
    path_weights = setup$weights, errors = errs, warnings = warns
  ), class = "SimLevBootstrapStudy")
}

#' Pfad als Tabelle fuer simulation(): wie data.frame(date = dates, as.data.frame(P), check.names = FALSE), seit 1.6.5
#' (Studienkern) ohne die Umwege von data.frame() direkt gebaut (gleiches Objekt, identical()), wenn der Pfad
#' keine Zeilennamen und eindeutige, nicht leere Spaltennamen ausser "date" hat; sonst ueber data.frame()
#' @keywords internal
#' @noRd
.path_frame <- function(dates, P) {
  cn <- colnames(P)
  if (!is.null(rownames(P)) || is.null(cn) || anyNA(cn) || any(cn == "") || anyDuplicated(cn) || any(cn == "date") ||
      !is.double(P) || length(dates) != nrow(P))
    return(data.frame(date = dates, as.data.frame(P), check.names = FALSE))
  structure(c(list(date = dates), lapply(seq_len(ncol(P)), function(j) P[, j])), names = c("date", cn),
            row.names = c(NA_integer_, -nrow(P)), class = "data.frame")
}

#' Chunk-Dateien von bootstrap_study(chunk_dir) (seit 1.6.3 je Sprache)
#'
#' Name: <Stamm><Kennung>, Stamm chunk_<Nr>_seed<Seed>\[_<keep_returns>\]\[_keep<k>\], Kennung je Sprache: R "_r.rds"
#' (saveRDS), Python "_py.pkl" (pickle), Julia "_jl.bin" (eigenes Binaerformat); bis 1.6.2 in allen Sprachen
#' "<Stamm>.rds" mit drei Formaten. .chunk_pruefen bricht ab, wenn zu einem Chunk ohne eigene Datei eine Datei
#' einer anderen Sprache oder der alten Form vorliegt (gleiche Meldung in R, Python und Julia).
#' @keywords internal
#' @noRd
.chunk_stem <- function(ci, seed, keep_returns, keep_paths)
  sprintf("chunk_%05d_seed%.0f%s%s", ci, seed, if (keep_returns != "none") paste0("_", keep_returns) else "",
          if (keep_paths > 0) sprintf("_keep%.0f", keep_paths) else "")
.CHUNK_KENNUNG <- c(".rds", "_r.rds", "_py.pkl", "_jl.bin")
# seit 1.7.0: Kenndaten des Laufs fuer eine Zwischendatei (ein Text): Fassung des Formats, Verfahren, Zahl der Pfade,
# chunk_size, Pfadlaenge, Daten (Groesse, erste und letzte Renditezeile), Parameter je Kombination, Pfade des Chunks mit
# Kombination und Gewicht, Daten der Pfadzeilen, burn_in, keep_returns, keep_paths, keep_aux und Strategien. Zahlen mit
# 17 signifikanten Stellen; je Sprache ein eigenes Format (die Dateien sind je Sprache getrennt).
.chunk_kenndaten <- function(setup, method, ids, specs, dates, burn_in, keep_returns, keep_paths, keep_aux, chunk_size) {
  g <- function(v) paste(sprintf("%.17g", as.double(unlist(v, use.names = FALSE))), collapse = ",")
  ret <- setup$ex$ret
  par <- vapply(setup$base_p, function(p) paste(names(p), vapply(p, function(v)
    if (is.numeric(v) || is.logical(v)) g(v) else paste(as.character(unlist(v)), collapse = ","), ""), sep = "=", collapse = ";"), "")
  paste(c("simlev-chunk-1", method, setup$n_paths, g(chunk_size), setup$n_out, paste(dim(ret), collapse = "x"),
          g(ret[1L, ]), g(ret[nrow(ret), ]), paste(colnames(ret), collapse = ","), par,
          paste(ids, collapse = ","), paste(setup$combo_of_path[ids], collapse = ","), g(setup$weights[ids]),
          g(as.double(dates[c(1L, length(dates))])), burn_in, keep_returns, keep_paths,
          paste(keep_aux, collapse = ","), paste(names(specs), collapse = ",")), collapse = "|")
}
.chunk_meldung <- function(datei) chk_msg("m.chunk_fremd", datei)
.chunk_pruefen <- function(dir, n_chunks, seed, keep_returns, keep_paths, eigen) {
  for (ci in seq_len(n_chunks)) {
    st <- .chunk_stem(ci, seed, keep_returns, keep_paths)
    if (file.exists(file.path(dir, paste0(st, eigen)))) next
    for (k in setdiff(.CHUNK_KENNUNG, eigen))
      if (file.exists(file.path(dir, paste0(st, k)))) stop(.chunk_meldung(paste0(st, k)))
  }
  invisible(NULL)
}

# seit 1.6.5: verwaiste Zwischendateien <Chunk-Datei>.tmp<Prozessnummer> der eigenen Sprache (Abbruch
# waehrend des Schreibens) vor dem Rechnen entfernen, mit Hinweis; bis 1.6.4 blieben sie liegen (nie gelesen)
.chunk_tmp_weg <- function(dir, eigen, fn) {
  pat <- paste0("^chunk_.*", gsub(".", "\\.", eigen, fixed = TRUE), "\\.tmp[0-9]+$")
  f <- list.files(dir, pattern = pat)
  if (!length(f)) return(invisible(0L))
  ok <- file.remove(file.path(dir, f))
  if (any(ok)) message(chk_msg("b1.chunk_tmp", fn, sum(ok)))
  invisible(sum(ok))
}
.wq_meldung <- function(code, laenge = 0) {
  if (laenge != 0) warning(simpleWarning("longer object length is not a multiple of shorter object length",
                                         quote(is.finite(x) & is.finite(w))))
  if (code == 1) stop(simpleError("missing value where TRUE/FALSE needed",
                                  quote(if (!(sw > 0)) return(rep(NA_real_, length(probs))))))
  if (code == 2) stop(simpleError("missing values and NaN's not allowed if 'na.rm' is FALSE",
                                  quote(quantile.default(x, probs, names = FALSE, type = 7))))
}

#' @rdname SimLevBootstrap-methods
#' @export
summary.SimLevBootstrapStudy <- function(object, metrics = c("cagr", "ttwror", "max_drawdown", "sharpe", "ulcer_index", "final_value"),
                                         probs = c(0.05, 0.25, 0.5, 0.75, 0.95), ...) {
  probs <- .check_probs(probs, "summary")   # seit 1.6.5: Pruefung vorab, doppelte Werte einmal
  tab <- object$results
  metrics <- intersect(metrics, names(tab))
  dist <- do.call(rbind, lapply(object$strategies, function(s) {
    d <- tab[tab$strategy == s, , drop = FALSE]
    do.call(rbind, lapply(metrics, function(m) {
      q <- .wquantile(d[[m]], d$weight, probs)
      data.frame(strategy = s, metric = m, mean = .wmean(d[[m]], d$weight, na.rm = TRUE),
                 t(setNames(q, .q_names(probs))), check.names = FALSE)
    }))
  }))
  paired <- NULL
  if (!is.null(object$benchmark)) {
    b <- tab[tab$strategy == object$benchmark, , drop = FALSE]
    richt <- .Call(C_sl_bst_richtung, as.character(metrics), 1L)   # seit 1.7.0: Richtung je Kennzahl aus dem Kern (Regel 1)
    paired <- do.call(rbind, lapply(setdiff(object$strategies, object$benchmark), function(s) {
      d <- tab[tab$strategy == s, , drop = FALSE]
      mm <- merge(d, b, by = "path", suffixes = c("", ".bench"))
      do.call(rbind, lapply(seq_along(metrics), function(k) {
        m <- metrics[k]
        # seit 1.7.0 im Kern (boo_wprob_paired): Differenz, Anteil besser, Standardfehler, Quantile der Differenz
        # seit 1.7.0 mit Wilson-Intervall (intervall 1) und Richtung 2 (neutral: Anteil der Pfade mit groesserem Wert)
        r <- .Call(C_boo_wprob_paired,
                   c(as.double(mm[[m]]), as.double(mm[[paste0(m, ".bench")]]), as.double(mm$weight)),
                   nrow(mm), nrow(mm), richt[k], 1, 12L)
        .wq_meldung(r[10L])
        if (r[5L] != 0) warning(simpleWarning("NaNs produced", quote(sqrt(p * (1 - p)/(sum(w[ok])^2/sum(w[ok]^2))))))
        data.frame(strategy = s, metric = m, direction = c("higher", "lower", "neutral")[richt[k] + 1L],
                   p_better = r[1L], se = r[3L], diff_q05 = r[7L], diff_median = r[8L], diff_q95 = r[9L],
                   p_lower = r[11L], p_upper = r[12L])
      }))
    }))
  }
  out <- list(distribution = dist, paired = paired, n_paths = object$n_paths, method = object$method,
              benchmark = object$benchmark, path_length = object$path_length, burn_in = object$burn_in %||% 0)
  class(out) <- "summary.SimLevBootstrapStudy"
  out
}

#' @rdname SimLevBootstrap-methods
#' @export
print.summary.SimLevBootstrapStudy <- function(x, ...) {
  fmt <- function(v, m) {
    pct <- m %in% c("cagr", "ttwror", "max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "p_better")
    # seit 1.7.0 Momente der Renditen je Zeile (mean, sd, lpm, hpm) mit 4 gueltigen Stellen (bis 1.6.6 drei
    # Nachkommastellen: 0.001, 0.000, -0.000)
    if (pct) sprintf("%8.2f%%", 100 * v) else if (m %in% c("final_value", "taxes")) sprintf("%10.0f", v)
    else if (m %in% c("mean", "sd", "lpm", "hpm")) sprintf("%9.4g", v) else sprintf("%9.3f", v)
  }
  cat("\n\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  cat("                 SimLev Bootstrap-Studie                       \n")
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  # seit 1.7.0 Zeilen mit Vorlauf (bis 1.6.6 "Tage")
  vl <- if (!is.null(x$burn_in) && x$burn_in > 0) sprintf(" (davon %d Vorlauf)", as.integer(x$burn_in)) else ""
  cat(sprintf("  Verfahren: %s | Pfade: %d | Pfadl\u00e4nge: %d Zeilen%s\n", x$method, x$n_paths, as.integer(x$path_length), vl))
  d <- x$distribution
  qc <- grep("^q[0-9]", names(d), value = TRUE)
  for (m in unique(d$metric)) {
    dm <- d[d$metric == m, , drop = FALSE]
    lab <- if (m == "cagr") "cagr (mit Sparplan geldgewichtet, XIRR)" else m
    cat(sprintf("\n  %s\n  %-14s %10s %s\n", lab, "Strategie", "Mittel", paste(sprintf("%10s", qc), collapse = "")))
    for (i in seq_len(nrow(dm)))
      cat(sprintf("  %-14s %10s %s\n", dm$strategy[i], fmt(dm$mean[i], m),
                  paste(vapply(qc, function(q) sprintf("%10s", fmt(dm[[q]][i], m)), ""), collapse = "")))
  }
  if (!is.null(x$paired)) {
    cat(sprintf("\n  Gepaarter Vergleich gegen '%s' (gleiche Pfade)\n", x$benchmark))
    p <- x$paired
    neutral <- !is.null(p$direction) && any(p$direction == "neutral")
    isn <- if (is.null(p$direction)) rep(FALSE, nrow(p)) else p$direction %in% "neutral"
    lab <- ifelse(isn, paste0(p$metric, "*"), p$metric)
    wk <- max(14L, nchar(lab))   # seit 1.7.0: Spalte Kennzahl so breit wie der laengste Name
    cat(sprintf("  %-14s %-*s %10s %8s %17s %11s %11s %11s\n", "Strategie", wk, "Kennzahl", "P(besser)", "SE", "95%-Intervall",
                "Diff q05", "Diff Median", "Diff q95"))
    for (i in seq_len(nrow(p)))
      cat(sprintf("  %-14s %-*s %9.1f%% %7.1f%%  [%5.1f%%, %5.1f%%] %11s %11s %11s\n", p$strategy[i], wk, lab[i],
                  100 * p$p_better[i], 100 * p$se[i], 100 * p$p_lower[i], 100 * p$p_upper[i],
                  fmt(p$diff_q05[i], p$metric[i]), fmt(p$diff_median[i], p$metric[i]), fmt(p$diff_q95[i], p$metric[i])))
    if (neutral) cat("  * ohne feste Richtung: Anteil der Pfade mit gr\u00f6\u00dferem Wert als der Benchmark\n")
  }
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  invisible(x)
}

#' @rdname SimLevBootstrap-methods
#' @export
print.SimLevBootstrapStudy <- function(x, ...) {
  cat(sprintf("SimLev Bootstrap-Studie '%s': %d Pfade, Strategien: %s, %d Ergebniszeilen, %.1f s\n",
              x$method, x$n_paths, paste(x$strategies, collapse = ", "), nrow(x$results), x$elapsed))
  print(summary(x))
  invisible(x)
}

#' @rdname SimLevBootstrap-methods
#' @export
plot.SimLevBootstrapStudy <- function(x, metric = "cagr", ...) {
  tab <- x$results
  # seit 1.6.5: metric aus den Zahlenspalten von results; Strategien mit weniger als 2 endlichen Werten
  # fehlen mit Hinweis (Legende "(nicht definiert)"), sind es alle: Fehler (bis 1.6.4 innere Meldung von bw.nrd0)
  num <- setdiff(names(tab)[vapply(tab, is.numeric, NA)], c("path", "weight", "combo", "tries"))
  chk_choice(metric, "plot", "metric", num)
  dl <- lapply(x$strategies, function(s) tab[[metric]][tab$strategy == s])
  ok <- vapply(dl, function(v) sum(is.finite(v)) >= 2L, NA)
  if (!any(ok)) chk_stop("b1.plot_keine", "plot", metric)
  if (!all(ok)) message(chk_msg("b1.plot_undef", "plot", metric, paste(x$strategies[!ok], collapse = ", ")))
  rng <- range(unlist(dl[ok]), finite = TRUE)
  cols <- grDevices::hcl.colors(length(dl), "Dark 3")
  dens <- lapply(dl[ok], function(v) .sl_kde(v[is.finite(v)]))   # Gauss-Kerndichte (slc; nur Grafik)
  plot(NULL, xlim = rng, ylim = c(0, max(vapply(dens, function(d) max(d$y), 0))),
       xlab = metric, ylab = "Dichte", main = sprintf("Verteilung %s (%s, %d Pfade)", metric, x$method, x$n_paths), ...)
  for (i in seq_along(dens)) graphics::lines(dens[[i]], col = cols[ok][i], lwd = 1.5)
  graphics::legend("topright", legend = ifelse(ok, x$strategies, paste(x$strategies, "(nicht definiert)")), col = cols,
                   lwd = 1.5, lty = ifelse(ok, 1, 0), bty = "n")
  invisible(x)
}
