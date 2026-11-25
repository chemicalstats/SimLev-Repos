\name{indicator_volatility}
\alias{indicator_volatility}
\encoding{UTF-8}
\title{Volatilität (Indikatorbibliothek)}
\description{
Volatilität auf Schlusskursen: gleitende Standardabweichung der Log-Renditen, EWMA nach RiskMetrics und Chaikins
Volatilität (Abwandlung auf Schlusskursen), wahlweise als Perzentilrang. Teil der Indikatorbibliothek (Familie
\code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_volatility(x = NULL, n = NULL, method = c("close", "ewma", "chaikin"), lambda = NULL,
                     roc_n = NULL, output = NULL, regime_n = NULL, ppy = NULL, trading = NULL,
                     data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{\code{"close"}: Zahl der Renditen im Fenster (ganze Zahl ≥ 2; Standard 10, TTR); \code{"chaikin"}: Fenster
  der Glättung (Standard 10, TTR).}
\item{method}{\code{"close"} (Standard), \code{"ewma"} oder \code{"chaikin"}.}
\item{lambda}{Nur \code{"ewma"}: Gewicht des Vorwerts 0 < λ < 1 (Standard 0,94, RiskMetrics Tagesdaten).}
\item{roc_n}{Nur \code{"chaikin"}: Rückblick der Änderungsrate (Standard 10, TTR).}
\item{output}{\code{"vol"} (Standard) oder \code{"percentile"} (Perzentilrang 0 bis 100 der Volatilität).}
\item{regime_n}{Nur mit \code{"percentile"}: Fenster des Rangs in Handelstagen; \code{NULL} (Standard) = alle
  bisherigen Werte (expandierend, wie \code{\link{tactical_conditional_volatility}}).}
\item{ppy}{Nur \code{"close"} und \code{"ewma"}: Handelstage je Jahr zur Annualisierung; \code{NULL} (Standard) = aus
  den Daten (Tabelle), bei einem Vektor Pflicht.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit
\code{date}, einer Spalte je Kursspalte und Attribut \code{filled}.
}
\details{
r_t = log(x_t / x_(t−1)) (Kurse > 0). \code{"close"}: √ppy · SD der letzten \code{n} Renditen (Stichprobe, zwei
Durchgänge wie \code{\link{indicator_rolling}} mit \code{stat = "sd"}), erster Wert in Zeile n + 1. \code{"ewma"}:
σ²_t = (1 − λ) r²_t + λ σ²_(t−1) mit σ²_1 = r²_1 (RiskMetrics 1996, Tab. 5.3; Mittel 0), Ausgabe √ppy · σ_t ab der
ersten Rendite; RiskMetrics nennt bei λ = 0,94 etwa 75 wirksame Tage. \code{"chaikin"}: E_t / E_(t−roc_n) − 1 mit E =
EMA_n(|Δ|) (Start Mittel der ersten n Änderungen; eigene Abwandlung: Chaikin nutzt die Spanne H − L,
 Anteil; E_(t−roc_n) = 0 ergibt \code{NA}; Werte ≤ 0 erlaubt.

\code{output = "percentile"}: Perzentilrang mit halbem Gleichstand und aktuellem Wert wie
\code{\link{indicator_quantile}} mit \code{stat = "percent_rank"}; konstante Volatilität 50. Ergebnisse als Anteil p.
a. (0,2 = 20 \%). Abweichung zu TTR: \code{TTR::volatility} nimmt N = 260 und n − 1 Renditen. Bei \code{"close"} wächst der Aufwand mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}).

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_volatility
\tabular{llllllll}{
  \strong{method} \tab \strong{n} \tab \strong{lambda} \tab \strong{roc_n} \tab \strong{output} \tab \strong{regime_n} \tab \strong{ppy} \tab \strong{Quelle} \cr
  "close" \tab 10 (TTR) \tab – \tab – \tab "vol" (eigene Festlegung) \tab NULL \tab NULL \tab – \cr
  "ewma" \tab – \tab 0.94 (Erfinder) \tab – \tab "vol" (eigene Festlegung) \tab NULL \tab NULL \tab RiskMetrics 1996 \cr
  "chaikin" \tab 10 (TTR) \tab – \tab 10 (TTR) \tab "vol" (eigene Festlegung) \tab NULL \tab – \tab Chaikin (eigene Abwandlung) \cr
}
Bereiche: n: ganze Zahl ≥ 2 (close); ganze Zahl ≥ 1 (chaikin); lambda: Zahl > 0 und < 1; roc_n: ganze Zahl ≥ 1; output: einer von "vol", "percentile"; regime_n: ganze Zahl ≥ 1; ppy: Zahl > 0.
% indikatoren.tsv: Ende indicator_volatility

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_atr}}, \code{\link{signal_volatility}}, \code{\link{tactical_conditional_volatility}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(300, 0, 0.01))
tail(indicator_volatility(x, n = 20, ppy = 252), 3)
tail(indicator_volatility(x, method = "ewma", ppy = 252), 3)
tail(indicator_volatility(x, n = 20, ppy = 252, output = "percentile", regime_n = 100), 3)
}
