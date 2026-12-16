# Hüllenzähler für den Zählbau (R): Aufrufe je Funktion des Namensraums SimLev, auch in Fork-Kindern.
#
#   Rscript tests/werkzeuge/ordnung/huellenzaehler.R <ordner> <skript.R> [argumente …]
#
# Lädt SimLev (Bibliothek über R_LIBS), versieht jede Funktion des Namensraums mit einem Zähler (trace, auch die
# Einträge der S3-Methodentabelle und die Exporte in package:SimLev) und wertet <skript.R> wie Rscript aus: in globalenv()
# (auch Skripte, die Namen in globalenv() suchen, etwa die Generatoren über .sz_get), sichtbare Werte der obersten Ebene
# werden ausgegeben. Das Skript findet seine Argumente in HUELLENZAEHLER_ARGS (in globalenv()). Jeder Prozess schreibt <ordner>/r_huelle.<pid>.tsv (name<TAB>zahl): der Hauptprozess am Ende,
# ein Fork-Kind (parallel::mcparallel, mclapply; SimLev .par_auto_fork) nach seiner Arbeit, unmittelbar bevor es das
# Ergebnis an den Elternprozess schickt (trace auf parallel:::sendMaster; danach endet das Kind über _exit). Im Zählbau
# (-DSLC_ZAEHLBAU) ruft das Kind vorher sl_zaehl_sichern und schreibt so auch seine Kernzähler (.gcda); im Lieferbau
# ist die Routine nicht registriert, dann nur die Aufrufe. Ein Kind zählt ab dem Fork neu (eigene Prozessnummer).
# Nicht gezählt: Funktionen, die vor dem Laden kopiert wurden, und Aufrufe in neuen R-Prozessen (PSOCK).
# Zusammenführen: huellenzaehler.py zusammen.

local({
  args <- commandArgs(TRUE)
  if (length(args) < 2L) stop("Aufruf: huellenzaehler.R <ordner> <skript.R> [argumente ...]")
  aus <- normalizePath(args[1L], mustWork = FALSE)
  dir.create(aus, showWarnings = FALSE, recursive = TRUE)
  skript <- args[2L]
  suppressPackageStartupMessages(library(SimLev))
  ns <- asNamespace("SimLev")
  Z <- new.env(parent = emptyenv())
  Z$pid <- Sys.getpid(); Z$n <- new.env(hash = TRUE, parent = emptyenv()); Z$fertig <- FALSE
  neu_im_kind <- function() {
    if (Z$pid != Sys.getpid()) {                               # erster Zugriff im Kind: eigene Zählung
      Z$pid <- Sys.getpid(); Z$n <- new.env(hash = TRUE, parent = emptyenv()); Z$fertig <- FALSE
    }
  }
  zaehl <- function(name) {
    neu_im_kind()
    v <- Z$n[[name]]
    Z$n[[name]] <- if (is.null(v)) 1L else v + 1L
    invisible(NULL)
  }
  schreiben <- function(kind) {
    neu_im_kind()
    if (Z$fertig) return(invisible(NULL))
    Z$fertig <- TRUE
    if (kind) try(.Call("sl_zaehl_sichern", PACKAGE = "SimLev"), silent = TRUE)   # nur im Zählbau registriert
    k <- sort(ls(Z$n, all.names = TRUE))
    z <- if (length(k)) paste0(k, "\t", vapply(k, function(x) Z$n[[x]], 0L), "\n") else character()
    p <- file.path(aus, sprintf("r_huelle.%d.tsv", Sys.getpid()))
    writeLines(paste0(z, collapse = ""), paste0(p, ".neu"), sep = "")
    file.rename(paste0(p, ".neu"), p)
    invisible(NULL)
  }
  namen <- ls(ns, all.names = TRUE)
  n_spur <- 0L
  for (f in namen) {
    obj <- get(f, envir = ns, inherits = FALSE)
    if (!is.function(obj) || is.primitive(obj)) next
    ok <- tryCatch({
      suppressMessages(trace(f, tracer = bquote(.(zaehl)(.(f))), where = ns, print = FALSE)); TRUE
    }, error = function(e) FALSE)
    if (ok) n_spur <- n_spur + 1L
  }
  tab <- ns[[".__S3MethodsTable__."]]
  for (m in ls(tab, all.names = TRUE))
    if (exists(m, envir = ns, inherits = FALSE) && is.function(tab[[m]]))
      assign(m, get(m, envir = ns, inherits = FALSE), envir = tab)
  # trace(where = ns) ändert nur die Bindung im Namensraum; Code in globalenv() (etwa die Generatoren über .ref_eval)
  # ruft Exporte über die angehängte Umgebung package:SimLev, daher die gezählten Fassungen auch dort eintragen
  pkg <- as.environment("package:SimLev")
  for (f in intersect(getNamespaceExports(ns), ls(pkg, all.names = TRUE))) {
    obj <- get(f, envir = ns, inherits = FALSE)
    if (!inherits(obj, "functionWithTrace")) next
    unlockBinding(f, pkg); assign(f, obj, envir = pkg); lockBinding(f, pkg)
  }
  eltern <- Sys.getpid()
  # Eingang von sendMaster(what, ...): erst what erzwingen (mcparallel übergibt die Arbeit des Kinds als Versprechen
  # try(eval(expr)); ohne force() schriebe das Kind vor seiner Arbeit), dabei die Zähler einschalten (in einem Tracer
  # ist tracingState() aus), dann schreiben
  suppressMessages(trace("sendMaster", where = asNamespace("parallel"), print = FALSE,
                         tracer = bquote(if (Sys.getpid() != .(eltern)) {
                           tracingState(TRUE); force(what); tracingState(FALSE); .(schreiben)(TRUE)
                         })))
  message(sprintf("huellenzaehler: %d Funktionen mit Zähler", n_spur))
  assign("HUELLENZAEHLER_ARGS", args[-(1:2)], envir = globalenv())
  ok <- tryCatch({ source(skript, local = globalenv(), print.eval = TRUE, echo = FALSE); TRUE },
                 error = function(err) { message(conditionMessage(err)); FALSE })
  schreiben(FALSE)
  if (!ok) quit(status = 1L)
})
