# =============================================================================
# simulation(), Phase 1: Eingabepruefung
#
# Diese Datei enthaelt:
#   .sim_study()
#   .sim_study_end()
# =============================================================================

.sim_study <- function() {
  if (isTRUE(.sim_study_env$on)) return(FALSE)
  .sim_study_env$on <- TRUE; .sim_study_env$m <- list()
  .sim_study_env$prep <- .sim_study_env$seen <- .sim_study_env$never <- list()   # Studienkern (seit 1.6.5)
  TRUE
}
.sim_study_end <- function(own) if (isTRUE(own)) {
  .sim_study_env$on <- FALSE; .sim_study_env$m <- NULL
  .sim_study_env$prep <- .sim_study_env$seen <- .sim_study_env$never <- NULL
}
