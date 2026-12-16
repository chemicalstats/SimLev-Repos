# tests/werkzeuge/gleichlauf/tariff_ref.R – R-Fassung des Tarifwegs von SimLev 1.6.6 als Orakel für tariff_fuzz.R
# (seit 1.7.0 rechnen .tariff_x, .tariff_income_tax, .tariff_soli und .tariff_marginal im Paket über den Tarifkern
# core/slk_sim_tariff.h; .tariff_base, .tariff_full, .tariff_diff und .tariff_close nutzte nur dieser Vergleich).
# Wortgleich aus r/R/sim_tax_tariff.R und r/R/sim_base.R von 1.6.6; die Funktionen stehen in der Umgebung TARIFF_REF.
TARIFF_REF <- local({
`%||%` <- function(a, b) if (is.null(a)) b else a

#' x nach § 32a EStG in der Tarifwaehrung: zvE * Kurs auf volle Einheiten abgerundet (negativ: 0), mit Tabellenstufe
#' auf ein Vielfaches der Stufe abgerundet plus Zuschlag (seit 1.6.6)
#' @keywords internal
#' @noRd
.tariff_x <- function(tariff, zve) {
  kurs <- tariff$waehrung %||% 1; r <- tariff$rundung
  zz <- if (kurs != 1) zve * kurs else zve
  x <- max(0, floor(zz + 1e-9))
  if (!is.null(r)) x <- floor(x / r$stufe) * r$stufe + r$zuschlag
  x
}

#' Tarifliche Einkommensteuer T(x) (§ 32a Abs. 1 EStG)
#'
#' Seit 1.6.6 mit Tarifwaehrung und Tabellenstufen: x nach .tariff_x(), Zwischenergebnisse der
#' Multiplikationen nach dem Horner-Schema auf r$stellen Stellen gekuerzt (trunc(round(v 10^d, 6)) / 10^d), Steuer
#' auf volle Einheiten abgerundet, bei DM durch den Kurs geteilt (in EUR ungerundet). Ohne die Zeilen wie bisher.
#' @param tariff Objekt aus tax_tariff()
#' @param zve Zahl. Zu versteuerndes Einkommen in EUR
#' @return ESt in EUR (volle EUR; bei Tarifwaehrung DM volle DM in EUR umgerechnet)
#' @keywords internal
#' @noRd
.tariff_income_tax <- function(tariff, zve) {
  z <- tariff$zones
  if (is.null(tariff$waehrung) && is.null(tariff$rundung)) {   # Datei ohne waehrung und rundung: wie bis 1.6.5
    x <- max(0, floor(zve + 1e-9))                       # auf volle Euro abrunden
    k <- max(which(z$ab <= x))
    u <- (x - z$bezug[k]) / z$teiler[k]
    return(max(0, floor(round((z$a[k] * u + z$b[k]) * u + z$c[k], 6))))   # Steuerbetrag auf volle Euro abrunden
  }
  kurs <- tariff$waehrung %||% 1; r <- tariff$rundung
  x <- .tariff_x(tariff, zve)
  k <- max(which(z$ab <= x))
  u <- (x - z$bezug[k]) / z$teiler[k]
  if (!is.null(r) && !is.na(r$stellen)) {
    s <- 10^r$stellen
    m1 <- trunc(round((z$a[k] * u) * s, 6)) / s
    m2 <- trunc(round(((m1 + z$b[k]) * u) * s, 6)) / s
    v <- m2 + z$c[k]
  } else {
    v <- (z$a[k] * u + z$b[k]) * u + z$c[k]
  }
  e <- max(0, floor(round(v, 6)))
  if (kurs != 1) e / kurs else e
}

#' Solidaritaetszuschlag S(E) auf die Einkommensteuer (§§ 3 Abs. 3, 4 SolZG)
#' @param tariff Objekt aus tax_tariff()
#' @param est Zahl. Einkommensteuer in EUR
#' @return Soli in EUR (Bruchteile eines Cents bzw. bei DM eines Pfennigs bleiben ausser Ansatz; DM in EUR ungerundet)
#' @keywords internal
#' @noRd
.tariff_soli <- function(tariff, est) {
  s <- tariff$soli
  if (!is.null(tariff$waehrung) && tariff$waehrung != 1) {
    kurs <- tariff$waehrung
    e <- est * kurs
    if (!(e > s$freigrenze)) return(0)
    v <- min(s$satz / 100 * e, s$milderung / 100 * (e - s$freigrenze))
    return((floor(round(v * 100, 6)) / 100) / kurs)
  }
  if (!(est > s$freigrenze)) return(0)
  v <- min(s$satz / 100 * est, s$milderung / 100 * (est - s$freigrenze))
  floor(round(v * 100, 6)) / 100
}

#' Grenzsteuersatz in Prozent: Ableitung der Zonenformel (2 a u + b) / teiler am x nach .tariff_x()
#' @keywords internal
#' @noRd
.tariff_marginal <- function(tariff, zve) {
  z <- tariff$zones
  x <- .tariff_x(tariff, zve)
  k <- max(which(z$ab <= x))
  u <- (x - z$bezug[k]) / z$teiler[k]
  (2 * z$a[k] * u + z$b[k]) / z$teiler[k] * 100
}

#' zvE eines Jahres und Saldo des Kirchensteuer-Bescheids aus dem Vorjahr (Zahlung > 0, Erstattung < 0)
#' @param env Umgebung der Tarifrechnung (simulation()): tariff, zve_all bzw. zve (benannt nach
#'   Jahr), ks (KiSt-Saldo je Zahlungsjahr, benannt), church_k, kapest_rate, use_gp, rows
#' @param year Ganzzahl. Kalenderjahr
#' @return Liste zve (vorgegeben, NA ohne Angabe) und ks_prev (im Jahr gezahlte (> 0) bzw. erstattete
#'   (< 0) Kirchensteuer aus dem Bescheid des Vorjahres)
#' @keywords internal
#' @noRd
.tariff_base <- function(env, year) {
  zv <- if (!is.null(env$zve_all)) env$zve_all else unname(env$zve[as.character(year)])
  ks <- unname(env$ks[as.character(year)]); if (!length(ks) || is.na(ks)) ks <- 0
  list(zve = zv, ks_prev = ks)
}

#' Tarifliche Belastung F(x) = T(x) + S(T(x)) + KiSt (church_k x T(x), nicht gerundet)
#' @keywords internal
#' @noRd
.tariff_full <- function(env, x) {
  e <- .tariff_income_tax(env$tariff, x); so <- .tariff_soli(env$tariff, e); ki <- env$church_k * e
  list(est = e, soli = so, kist = ki, total = e + so + ki)
}

#' Unterschied der tariflichen Belastung F(x1) - F(x0) je Bestandteil (ESt, Soli, KiSt, Summe)
#' @keywords internal
#' @noRd
.tariff_diff <- function(env, x1, x0) {
  if (is.na(x1) || is.na(x0)) return(list(est = 0, soli = 0, kist = 0, total = 0))
  a <- .tariff_full(env, x1); b <- .tariff_full(env, x0)
  list(est = a$est - b$est, soli = a$soli - b$soli, kist = a$kist - b$kist, total = a$total - b$total)
}

#' Jahresabschluss im Tarifweg: Veranlagung des Jahres (§ 23, Guenstigerpruefung, Kirchensteuer als
#' Sonderausgabe nach dem Zahlungsjahr), Jahreszeile
#'
#' Belastung durch die Simulation gegenueber der Basis F(zvE) (zvE ohne die Simulation):
#' ohne Guenstigerpruefung X0 = F(zvE - ks_prev + G23) - F(zvE) + Abgeltung(K);
#' mit Guenstigerpruefung X1 = F(zvE - ks_prev - KiSt_abg(K) + G23 + K) - F(zvE).
#' ks_prev = Saldo des KiSt-Bescheids des Vorjahres, im Jahr gezahlt (> 0, Sonderausgabe) bzw. erstattet
#' (< 0, Verrechnung bzw. Hinzurechnung, § 10 Abs. 4b Satz 2/3 EStG); KiSt_abg(K) = als Zuschlag zur
#' Abgeltungsteuer auf K einbehaltene KiSt, im Jahr gezahlt und nur bei tariflicher Besteuerung von K
#' abziehbar (§ 10 Abs. 1 Nr. 4, § 11 EStG). Guenstiger, wenn X1 < X0. Abrechnung am Abrechnungstag
#' des Folgejahres: Saldo D = X - Abgeltung(K) (D > 0 Nachzahlung, D < 0 Erstattung); der KiSt-Saldo
#' dieses Bescheids (tarifliche KiSt-Aenderung minus angerechnete KiSt_abg) ist Zahlung bzw. Erstattung
#' des Folgejahres (env$ks).
#' @param g23 Zahl. Steuerpflichtiger § 23-Gewinn des Jahres (nach Freigrenze und Verlustvortrag)
#' @param k_base Zahl. Kapitaleinkuenfte K nach § 20 (Bemessungsgrundlage der Abgeltungsteuer per Saldo)
#' @param abg_rate Zahl. Abgeltungsteuersatz inkl. Soli/KiSt als Anteil
#' @return Saldo D in EUR (> 0 Nachzahlung, < 0 Erstattung); NA ohne zvE fuer das Jahr (keine Veranlagung)
#' @keywords internal
#' @noRd
.tariff_close <- function(env, year, g23, k_base, abg_rate, details = FALSE) {
  b <- .tariff_base(env, year)
  if (is.na(b$zve)) return(NA_real_)
  k <- max(0, k_base); abg <- k * abg_rate
  kabg <- k * env$kapest_rate * env$church_k            # KiSt-Anteil der einbehaltenen Abgeltungsteuer auf K
  gp_on <- isTRUE(env$use_gp) && k > 0
  B0 <- b$zve - b$ks_prev                               # Sonderausgaben-Saldo aus dem Vorjahresbescheid
  B1 <- B0 - kabg                                       # mit Guenstigerpruefung: einbehaltene KiSt auf K abziehbar
  X0 <- .tariff_diff(env, B0 + g23, b$zve)$total + abg
  X1 <- if (gp_on) .tariff_diff(env, B1 + g23 + k, b$zve)$total else NA_real_
  fav <- gp_on && X1 < X0
  Bx <- if (fav) B1 else B0
  ded <- .tariff_diff(env, Bx, b$zve)                   # Wirkung des Sonderausgaben-Saldos auf das uebrige Einkommen
  p23 <- .tariff_diff(env, Bx + g23, Bx)
  tk <- if (isTRUE(env$use_gp)) .tariff_diff(env, B1 + g23 + k, B1 + g23) else list(est = NA_real_, soli = NA_real_, kist = NA_real_, total = NA_real_)
  tot <- .tariff_diff(env, Bx + g23 + if (fav) k else 0, b$zve)
  D <- (if (fav) X1 else X0) - abg
  ks <- tot$kist - if (fav) kabg else 0                 # KiSt-Bescheid: > 0 Nachzahlung, < 0 Erstattung im Folgejahr
  env$ks[as.character(year + 1L)] <- ks
  paid <- max(0, b$ks_prev) + if (fav) kabg else 0; refunded <- max(0, -b$ks_prev)
  env$rows[[length(env$rows) + 1L]] <- data.frame(
    year = as.integer(year), taxable_income = b$zve,
    church_tax_paid_deductible = paid, church_tax_refunded = refunded, church_tax_net_deduction = paid - refunded,
    taxable_income_net = Bx, deduction_effect = ded$total,
    gain_p23 = g23, income_tax_p23 = p23$est, soli_p23 = p23$soli, church_tax_p23 = p23$kist, tax_p23 = p23$total,
    capital_income = k, abgeltung_burden = abg, church_tax_withheld_k = kabg,
    tariff_income_tax_k = tk$est, tariff_soli_k = tk$soli, tariff_church_tax_k = tk$kist, tariff_burden = tk$total,
    burden_without_gp = X0, burden_with_gp = X1, guenstiger = fav,
    settlement = D, refund = max(0, -D), church_tax_settlement_next_year = ks)
  if (details) {
    cat(sprintf("  Tarif %d: zvE %.2f EUR - KiSt-Sonderausgaben %.2f EUR (gezahlt %.2f, erstattet %.2f) = %.2f EUR (Wirkung %.2f EUR)\n",
                year, b$zve, paid - refunded, paid, refunded, Bx, ded$total))
    if (g23 > 0) cat(sprintf("    \u00a7 23: Gewinn %.2f EUR -> Steuerlast ESt %.2f + Soli %.2f + KiSt %.2f = %.2f EUR\n",
                             g23, p23$est, p23$soli, p23$kist, p23$total))
    if (isTRUE(env$use_gp)) cat(sprintf("    G\u00fcnstigerpr\u00fcfung: K %.2f EUR, Abgeltungsteuer %.2f EUR (KiSt %.2f), Tarif auf K %.2f EUR (ESt %.2f + Soli %.2f + KiSt %.2f); Belastung ohne %.2f / mit %s EUR -> %s\n",
                           k, abg, kabg, tk$total, tk$est, tk$soli, tk$kist, X0, if (is.na(X1)) "-" else sprintf("%.2f", X1),
                           if (fav) "Tarif" else "Abgeltungsteuer bleibt"))
    cat(sprintf("    Abrechnung: %s %.2f EUR; KiSt-Bescheid %+.2f EUR (Sonderausgabe %d)\n",
                if (D >= 0) "Nachzahlung" else "Erstattung", abs(D), ks, year + 1L))
  }
  D
}

environment()
})
