# gemeinsame Datenerzeugung: n Handelstage Mo-Fr, k Anlagen
mkdata <- function(n, k, seed = 1) {
  set.seed(seed)
  alld <- seq(as.Date("1925-01-05"), by = "day", length.out = ceiling(n * 7 / 5) + 10)
  d <- alld[!(as.POSIXlt(alld)$wday %in% c(0L, 6L))][seq_len(n)]
  df <- data.frame(date = d)
  for (j in seq_len(k)) df[[paste0("A", j)]] <- 100 * exp(cumsum(rnorm(n, 0.0003, 0.01)))
  df
}
mkstrat <- function(k, ...) {
  l <- lapply(seq_len(k), function(j) asset_config(share = 1 / k, ...))
  names(l) <- paste0("A", seq_len(k)); do.call(create_strategy, l)
}
