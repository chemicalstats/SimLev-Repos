# Pruefung der Regel Z/W. (1) eine Spalte, drei Kursarten: Fehler von auto (A) gegen W. (2) zwei Spalten mit
# verschiedenen Feiertagskalendern (Produkt DE, Index US): Z gegen auto gegen wahres filled, ueber backcast_fit.
.arg <- commandArgs(TRUE); suppressMessages(library(SimLev, lib.loc = .arg[1])); q <- function(e) suppressMessages(suppressWarnings(e))
dall <- seq.Date(as.Date("2008-01-01"), as.Date("2019-12-31"), by = "day"); wd <- as.POSIXlt(dall)$wday; werk <- which(wd %in% 1:5)
rep1 <- function(v) c(FALSE, !is.na(v[-1]) & !is.na(head(v, -1)) & v[-1] == head(v, -1))
locf <- function(v, idx) { o <- rep(NA_real_, length(dall)); o[idx] <- v; i <- cummax(ifelse(is.na(o), 0L, seq_along(o))); o[i > 0] <- o[i[i > 0]]; o }
# ---- (1) eine Spalte
set.seed(5301); fei <- sort(sample(werk[-1], 120)); handel <- setdiff(werk, fei); n <- length(handel)
arten <- list(Aktie_100_1pct = c(100, 0.01, 3e-4), Rentenfonds_25_2pctpa = c(25, 0.02 / sqrt(252), 1e-4), Geldmarkt_100 = c(100, 0.003 / sqrt(252), 0.02 / 252), Aktie_5_1pct = c(5, 0.01, 3e-4))
r1 <- NULL
for (an in names(arten)) { a <- arten[[an]]; ech <- numeric(0); ver <- NULL
  for (l in 1:20) { p <- round(a[1] * cumprod(1 + rnorm(n, a[3], a[2])), 2); K <- locf(p, handel); ok <- !is.na(K); r <- rep1(K); wahr <- !(seq_along(dall) %in% handel)
    mA <- !r & ok; mW <- !(r & wd %in% c(0, 6)) & ok; mT <- !wahr & ok
    vol <- function(m) sd(diff(log(K[m]))); f200 <- function(m) { w <- which(m); mean(sapply(seq(200, length(w), 50), function(i) sum(mT[w[i - 199]:w[i]]))) }
    ver <- rbind(ver, c(echte_verworfen_A = sum(!mA & mT) / sum(mT) * 100, feiertage_behalten_A = sum(mA & wahr & wd %in% 1:5), feiertage_behalten_W = sum(mW & wahr & wd %in% 1:5),
      vola_A_rel = (vol(mA) / vol(mT) - 1) * 100, vola_W_rel = (vol(mW) / vol(mT) - 1) * 100, fenster200_A = f200(mA), fenster200_W = f200(mW))) }
  r1 <- rbind(r1, data.frame(art = an, t(round(colMeans(ver), 3)))) }
print(r1, row.names = FALSE); write.table(r1, file.path(.arg[2], "q03_eine_spalte.tsv"), sep = "\t", quote = FALSE, row.names = FALSE)
# ---- (2) zwei Spalten, verschiedene Kalender: je 120 Feiertage in 12 Jahren, 48 gemeinsam
r2 <- NULL
for (l in 1:20) { set.seed(5400 + l); gem <- sample(werk[-(1:5)], 48); fp <- c(gem, sample(setdiff(werk[-(1:5)], gem), 72)); fi <- c(gem, sample(setdiff(werk[-(1:5)], c(gem, fp)), 72))
  hi <- setdiff(werk, fi); hp <- setdiff(werk, fp); x <- rnorm(length(hi), 3e-4, 0.01); x[1] <- 0; idx <- round(3000 * cumprod(1 + x), 2); Ki <- locf(idx, hi)
  T <- c(1, diff(hi)); nav <- 40 * cumprod(1 + 2 * c(0, diff(idx) / head(idx, -1)) - 0.5 / 100 * T / 365); Kn <- locf(nav, hi)     # Hebel 2, drag 0,5; Wert folgt dem Index
  Kp <- locf(round(Kn[hp], 2), hp); Kp[seq_along(dall) < werk[1500]] <- NA                                                # Produktkurs nur an DE-Handelstagen
  K <- data.frame(date = dall, p = Kp, i = Ki); keep <- !is.na(K$i); K <- K[keep, ]; wk <- wd[keep]; ix <- which(keep)
  wahr <- cbind(p = !(ix %in% hp), i = !(ix %in% hi)); rp <- rep1(K$p); ri <- rep1(K$i); alle <- (rp | is.na(K$p)) & ri
  Z <- cbind(p = (rp & wk %in% c(0, 6)) | (rp & alle & wk %in% 1:5), i = (ri & wk %in% c(0, 6)) | (ri & alle & wk %in% 1:5))
  lauf <- function(fl) { D <- K; if (!is.null(fl)) attr(D, "filled") <- fl
    f <- q(backcast_fit(D, "p", "i", leverage = 2, validate = FALSE)); g <- q(backcast_fit(D, "p", "i", model = "linear", fit = character(0), validate = FALSE))
    h <- q(backcast_fit(D, "p", "i", leverage = 2, objective = "return", validate = FALSE))
    c(n_obs = f$diagnostics$n_obs, drag = f$params$drag, TE = f$diagnostics$tracking_error, beta_linear = unname(g$regression$coef[2]), drag_return = h$params$drag) }
  r2 <- rbind(r2, data.frame(lauf = l, regel = c("filled_wahr", "auto", "Z"), rbind(lauf(wahr), lauf(NULL), lauf(Z)),
    falsch_p = c(0, NA, sum(Z[, "p"] != wahr[, "p"] & !is.na(K$p))))) }
a2 <- aggregate(. ~ regel, r2[, -1], mean, na.action = na.pass); s2 <- aggregate(cbind(drag, beta_linear, drag_return) ~ regel, r2, sd)
print(a2, row.names = FALSE, digits = 6); cat("Streuung ueber 20 Laeufe:\n"); print(s2, row.names = FALSE, digits = 4)
write.table(a2, file.path(.arg[2], "q03_zwei_spalten.tsv"), sep = "\t", quote = FALSE, row.names = FALSE)
