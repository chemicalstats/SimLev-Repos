# Verkauf (SIM): Ereignispfad linear – jede Änderung der Verkaufsrechnung ist bitneutral. 180 Läufe (Gitter wie
# quellen/verkauf/q01_bitgleich.R: 3 Startwerte x 1/3/10 Anlagen x 700/2 520 Tage x 10 Gestaltungen), Fingerabdruck
# des vollen Ergebnisses je Lauf gegen den Bezug soll/verkauf_laeufe_R.tsv (Stand 1.7.1). Drittes Argument "erzeugen"
# schreibt den Bezug neu (nur bei Freigabe einer gewollten Ergebnisänderung).
source(file.path(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))), "gemein.R"))
laeufe <- function() {
  out <- NULL
  for (seed in c(11L, 23L, 37L)) for (k in c(1L, 3L, 10L)) for (n in c(700L, 2520L)) {
    df <- mkdaten(n, k, seed); tg <- paste(seed, k, n)
    w <- pm_folge(k, seed); w <- w / sum(w)
    mk <- function(...) { l <- lapply(seq_len(k), function(j) asset_config(share = w[j], ...)); names(l) <- paste0("A", seq_len(k)); do.call(create_strategy, l) }
    rb <- rebalance_plan(days = 1:28); rbm <- rebalance_plan(span = 1, unit = "month"); dc <- dca_plan(value = 300, span = 1, unit = "month")
    g <- list(
      none_rb28 = function() simulation(df, mk(), rebalance = rb),
      none_rb28_fee_spread = function() simulation(df, mk(spread = 0.2), rebalance = rb, costs = sim_costs(order_fee = 1)),
      none_rb28_ganz = function() simulation(df, mk(), rebalance = rb, fractions = FALSE, start_value = 1e6),
      none_rb28_dca_ganz_fee = function() simulation(df, mk(spread = 0.1), rebalance = rb, dca = dc, fractions = FALSE, start_value = 2e5, costs = sim_costs(order_fee = 2, dca_fee = 1, custody_fee = 0.2)),
      fund_rb28_dca = function() simulation(df, mk(partial_exemption = 30), rebalance = rb, dca = dc, tax = tax_profile(base_rate = 2), liquidate = TRUE),
      fund_rbm_dca_fee_cust = function() simulation(df, mk(partial_exemption = 30, spread = 0.1), rebalance = rbm, dca = dc, tax = tax_profile(base_rate = 2.5), costs = sim_costs(order_fee = 1, custody_fee = 0.3), liquidate = TRUE),
      fund_rb28_ganz_harvest = function() simulation(df, mk(partial_exemption = 30), rebalance = rb, dca = dc, fractions = FALSE, start_value = 3e5, tax = tax_profile(base_rate = 2, harvest = harvest_rule()), costs = sim_costs(custody_fee = 0.5)),
      cg_rb28_dca_cust = function() simulation(df, mk(tax_regime = "capital_gains"), rebalance = rb, dca = dc, tax = tax_profile(), costs = sim_costs(order_fee = 1, custody_fee = 0.4), liquidate = TRUE),
      ps_rb28_dca_cust = function() simulation(df, mk(tax_regime = "private_sale"), rebalance = rb, dca = dc, tax = tax_profile(), costs = sim_costs(custody_fee = 0.4), liquidate = TRUE),
      fund_dca_only_cust_ganz = function() simulation(df, mk(partial_exemption = 30), dca = dc, fractions = FALSE, start_value = 5e4, tax = tax_profile(base_rate = 3), costs = sim_costs(order_fee = 5, custody_fee = 1), liquidate = TRUE))
    for (nm in names(g)) {
      r <- tryCatch(q(g[[nm]]()), error = function(e) NULL)
      out <- rbind(out, if (is.null(r)) data.frame(lauf = paste(tg, nm), abdruck = "FEHLER", endwert = "NA", verkaeufe = "NA", kaeufe = "NA")
                        else { tr <- r$trades; r$call <- NULL
                               data.frame(lauf = paste(tg, nm), abdruck = fingerabdruck(c(unclass(r), list(trades = tr))), endwert = sprintf("%.17g", tail(r$worth, 1)),
                                          verkaeufe = sum(vapply(tr, function(x) length(x$sells), 0)), kaeufe = sum(vapply(tr, function(x) length(x$buys), 0))) })
    }
  }
  out
}
ist <- laeufe()
if (isTRUE(.arg[3] == "erzeugen")) {
  write.table(ist, file.path(WAHRHEIT, "soll", "verkauf_laeufe_R.tsv"), sep = "\t", quote = FALSE, row.names = FALSE)
} else {
  soll <- lies_soll("verkauf_laeufe_R.tsv"); m <- merge(soll, ist, by = "lauf", suffixes = c(".soll", ".ist"), all = TRUE)
  abw <- sum(is.na(m$abdruck.ist) | is.na(m$abdruck.soll) | m$abdruck.ist != m$abdruck.soll)
  melde("SIM-VERKAUF-1", "Läufe mit abweichendem Fingerabdruck", abw, 0, abw == 0)
  melde("SIM-VERKAUF-1", "Läufe", nrow(ist), nrow(soll), nrow(ist) == nrow(soll) && nrow(ist) == 180)
  melde("SIM-VERKAUF-1", "Läufe mit Fehler", sum(ist$abdruck == "FEHLER"), 0, all(ist$abdruck != "FEHLER"))
  sv <- sum(as.numeric(ist$verkaeufe), na.rm = TRUE); ss <- sum(as.numeric(soll$verkaeufe))
  melde("SIM-VERKAUF-1", "Verkäufe", sv, ss, sv == ss)
}
