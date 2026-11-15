\name{indicator_adaptive_ma}
\alias{indicator_adaptive_ma}
\encoding{UTF-8}
\title{Adaptive gleitende Mittel: KAMA, FRAMA, MAMA, Instantaneous Trendline (Indikatorbibliothek)}
\description{
Gleitende Mittel, deren Tempo sich nach dem Kursverlauf richtet (Kaufman, Ehlers), auf Schlusskursen und
Handelstagen. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_adaptive_ma(x = NULL, n = NULL, method = c("kama", "frama", "mama", "ehlers"), fast = NULL,
                      slow = NULL, fast_limit = NULL, slow_limit = NULL, trading = NULL, data = NULL,
                      columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster in Handelstagen (\code{"kama"}: Änderungen der Effizienz, \code{"frama"}: Kurse, gerade); nicht für
  \code{"mama"} und \code{"ehlers"}. Standards in der Tabelle unten.}
\item{method}{\code{"kama"} (Standard), \code{"frama"}, \code{"mama"} oder \code{"ehlers"} (Instantaneous
  Trendline).}
\item{fast, slow}{Nur \code{"kama"}: Fenster der schnellsten und der langsamsten Glättung (EMA-Fenster, Gewicht
  \eqn{2 / (n + 1)}); \code{fast <= slow}.}
\item{fast_limit, slow_limit}{Nur \code{"mama"}: größtes und kleinstes Gewicht, \code{slow_limit <= fast_limit}.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und
Attribut \code{filled}. \code{"mama"}: Tabelle mit \code{mama} und \code{fama} (Following Adaptive Moving Average),
bei einer Tabelle \code{<spalte>.mama}, \code{<spalte>.fama}.
}
\details{
\itemize{
\item \code{"kama"} (Kaufman 1995): Effizienz \eqn{ER = |C_t - C_{t-n}| / S} mit \eqn{S} = Summe der \eqn{n} Beträge
  der Änderungen (wie \code{\link{indicator_efficiency}} mit \code{type = "kaufman"}; flaches Fenster \eqn{ER = 1}),
  \eqn{SC = (ER (2/(fast+1) - 2/(slow+1)) + 2/(slow+1))^2},
  \eqn{KAMA_t = KAMA_{t-1} + SC (C_t - KAMA_{t-1})}. Start mit dem Kurs der Zeile \eqn{n} (Code zu Kaufman, TASC
  Traders' Tips 03/1998), \code{NA} vorn \eqn{n}.
\item \code{"frama"} (Ehlers 2005): \eqn{n} gerade; Spannen (größter minus kleinster Kurs) der letzten \eqn{n/2} Kurse
  (\eqn{N_1}), der \eqn{n/2} Kurse davor (\eqn{N_2}) und aller \eqn{n} Kurse (\eqn{N_3}), je durch die Länge geteilt;
  Dimension \eqn{D = \log((N_1 + N_2) / N_3) / \log 2} (ist eine Spanne 0, gilt der Vorwert, Start 0),
  \eqn{\alpha = \exp(-4.6 (D - 1))} auf \eqn{[0.01, 1]}, \eqn{FRAMA_t = \alpha C_t + (1 - \alpha) FRAMA_{t-1}}. Ehlers
  nimmt Hoch und Tief; hier Schlusskurse (dann kann \eqn{D < 1} sein, \eqn{\alpha} wird auf 1 begrenzt). Start mit dem
  Kurs der Zeile \eqn{n}, \code{NA} vorn \eqn{n}.
\item \code{"mama"} (Ehlers 2001): MESA Adaptive Moving Average. Der Hilbert-Kern misst Phase und Zykluslänge
  (Formelblatt §1.2); \eqn{\alpha = fast\_limit / \Delta Phase} (Phasenänderung in Grad, mindestens 1), mindestens
  \code{slow_limit}; \eqn{MAMA_t = \alpha C_t + (1 - \alpha) MAMA_{t-1}},
  \eqn{FAMA_t = 0.5 \alpha MAMA_t + (1 - 0.5 \alpha) FAMA_{t-1}}.
\item \code{"ehlers"} (Instantaneous Trendline, Ehlers 2001; Fassung mit dem Hilbert-Zyklus, Formelblatt D3): Mittel
  der Kurse über die gemessene Zykluslänge (\eqn{\lfloor SmoothPeriod + 0.5 \rfloor} Zeilen), mit den Gewichten 4, 3,
  2, 1 über die letzten vier Werte geglättet.
}
Der Hilbert-Kern (\code{"mama"}, \code{"ehlers"}, \code{\link{indicator_trend_mode}}) rechnet wie Ehlers ab der
sechsten Zeile eines Abschnitts mit Startwerten 0; MAMA und FAMA starten mit dem Kurs der fünften Zeile (eigene
Festlegung wie bei KAMA; Ehlers startet mit 0). Ausgegeben wird erst nach dem Rückblick von TA-Lib: \code{NA} vorn 32
(\code{"mama"}) bzw. 63 (\code{"ehlers"}). TA-Lib \code{KAMA}, \code{MAMA} und \code{HT_TRENDLINE} rechnen mit
\code{fma} und anderem Vorlauf; die Werte stimmen erst nach dem Abklingen überein.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_adaptive_ma
\tabular{lllllll}{
  \strong{method} \tab \strong{n} \tab \strong{fast} \tab \strong{slow} \tab \strong{fast_limit} \tab \strong{slow_limit} \tab \strong{Quelle} \cr
  "kama" \tab 10 (Erfinder) \tab 2 (Erfinder) \tab 30 (Erfinder) \tab – \tab – \tab Kaufman 1995 (TT98) \cr
  "frama" \tab 16 (Erfinder) \tab – \tab – \tab – \tab – \tab Ehlers 2005 (Formelblatt §1.1) \cr
  "mama" \tab – \tab – \tab – \tab 0.5 (Erfinder) \tab 0.05 (Erfinder) \tab Ehlers 2001 (Formelblatt §1.2) \cr
  "ehlers" \tab – \tab – \tab – \tab – \tab – \tab Ehlers 2001 (Instantaneous Trendline, Formelblatt §1.7) \cr
}
Bereiche: n: ganze Zahl ≥ 1 (kama); ganze Zahl ≥ 2 (frama); fast: ganze Zahl ≥ 1; slow: ganze Zahl ≥ 1; fast_limit: Zahl > 0 und ≤ 1; slow_limit: Zahl > 0 und ≤ 1.
% indikatoren.tsv: Ende indicator_adaptive_ma

Eingabeform, Handelstage, fehlende Werte (jeder Abschnitt läuft neu an) und Hinweise wie bei
\code{\link{indicator_ma}}.
}
\references{
Kaufman, P. J. (1995): Smarter Trading. McGraw-Hill; Code in Technical Analysis of Stocks & Commodities, Traders'
Tips, März 1998.
Ehlers, J. F. (2001): Rocket Science for Traders. Wiley (MAMA, Instantaneous Trendline; MESA-Papier
\dQuote{MAMA -- The Mother of Adaptive Moving Averages}).
Ehlers, J. F. (2005): Fractal Adaptive Moving Averages. Technical Analysis of Stocks & Commodities 23(10).
}
\seealso{
\code{\link{indicator_ma}}, \code{\link{indicator_filter}}, \code{\link{indicator_trend_mode}},
\code{\link{indicator_efficiency}}
}
\examples{
x <- 100 + cumsum(c(0, 0.4, -0.2, 0.7, 0.4, -0.2, 0.7, 0.2, -0.4, 0.8, 0.5, -0.4, 0.3, 0.6, -0.1, 0.2))
indicator_adaptive_ma(x, n = 5)
indicator_adaptive_ma(x, n = 4, method = "frama")
y <- 100 + 5 * sin(seq_len(120) / 4)
tail(indicator_adaptive_ma(y, method = "mama"))
}
