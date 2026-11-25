\name{indicator_filter}
\alias{indicator_filter}
\encoding{UTF-8}
\title{Ehlers-Filter und Kalman-Filter (Indikatorbibliothek)}
\description{
Rekursive Glättungs-, Hoch- und Bandpassfilter nach Ehlers sowie das lokale Niveau nach Kalman, auf Schlusskursen
und Handelstagen. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_filter(x = NULL, period = NULL, type = NULL, period2 = NULL, poles = NULL, bandwidth = NULL,
                 gamma = NULL, q = NULL, trading = NULL, data = NULL, columns = NULL,
                 trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{period}{Periode in Handelstagen (Grenzperiode bzw. Mitte des Bandpasses); nicht für \code{"laguerre"} und
  \code{"kalman"}.}
\item{type}{Pflicht: \code{"supersmoother"}, \code{"butterworth"}, \code{"gauss"}, \code{"highpass"},
  \code{"bandpass"}, \code{"laguerre"}, \code{"roofing"}, \code{"decycler"}, \code{"ultimate"} oder
  \code{"kalman"}.}
\item{period2}{Nur \code{"roofing"}: Periode des Super Smoothers nach dem Hochpass.}
\item{poles}{Zahl der Pole: \code{"gauss"} 1 bis 4, \code{"butterworth"} 2 oder 3.}
\item{bandwidth}{Nur \code{"bandpass"}: relative Breite \eqn{\delta}, \code{bandwidth < period / 8}.}
\item{gamma}{Nur \code{"laguerre"}: Dämpfung \eqn{0 \le \gamma < 1}.}
\item{q}{Nur \code{"kalman"} (Pflicht): Verhältnis \eqn{q = \sigma^2_\eta / \sigma^2_\varepsilon > 0}.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und
Attribut \code{filled}.
}
\details{
Mit \eqn{P} = \code{period}:
\itemize{
\item \code{"supersmoother"} (Ehlers 2013/2014): \eqn{a = \exp(-1.414 \cdot 3.14159 / P)},
  \eqn{b = 2 a \cos(1.414 \cdot 180^\circ / P)}, \eqn{SS_t = (1 - b + a^2) (x_t + x_{t-1}) / 2 + b SS_{t-1} - a^2
  SS_{t-2}}.
\item \code{"butterworth"} (Ehlers, \dQuote{Poles, Zeros, and Higher Order Filters}): 2 Pole
  \eqn{f_t = b f_{t-1} - a^2 f_{t-2} + (1 - b + a^2)(x_t + 2 x_{t-1} + x_{t-2}) / 4} mit \eqn{a, b} wie beim Super
  Smoother; 3 Pole mit \eqn{a = \exp(-3.14159 / P)}, \eqn{b = 2 a \cos(1.738 \cdot 180^\circ / P)}, \eqn{c = a^2}:
  \eqn{f_t = (b + c) f_{t-1} - (c + b c) f_{t-2} + c^2 f_{t-3} + (1 - b + c)(1 - c)(x_t + 3 x_{t-1} + 3 x_{t-2} +
  x_{t-3}) / 8}.
\item \code{"gauss"} (Ehlers, \dQuote{Gaussian and Other Low Lag Filters}): \eqn{N} = \code{poles},
  \eqn{\beta = (1 - \cos(2\pi/P)) / (2^{1/N} - 1)}, \eqn{\alpha = -\beta + \sqrt{\beta^2 + 2\beta}},
  \eqn{f_t = \alpha^N x_t + \sum_{k=1}^{N} (-1)^{k+1} \binom{N}{k} (1 - \alpha)^k f_{t-k}}.
\item \code{"highpass"} (Ehlers 2024): \eqn{c_1 = (1 + b + a^2) / 4},
  \eqn{HP_t = c_1 (x_t - 2 x_{t-1} + x_{t-2}) + b HP_{t-1} - a^2 HP_{t-2}} mit \eqn{a, b} wie beim Super Smoother.
\item \code{"ultimate"} (Ehlers 2024): Ultimate Smoother \eqn{US = x - HP} (gleich der Rekursion des Aufsatzes).
\item \code{"bandpass"} (Ehlers 2006, Swiss Army Knife): \eqn{\beta = \cos(360^\circ / P)},
  \eqn{\gamma = 1 / \cos(720^\circ \delta / P)}, \eqn{\alpha = \gamma - \sqrt{\gamma^2 - 1}},
  \eqn{BP_t = (1 - \alpha)/2 \, (x_t - x_{t-2}) + \beta (1 + \alpha) BP_{t-1} - \alpha BP_{t-2}}; stabil nur mit
  \eqn{\delta < P / 8}.
\item \code{"laguerre"} (Ehlers 2004): \eqn{L_0 = (1 - \gamma) x + \gamma L_{0,t-1}},
  \eqn{L_k = -\gamma L_{k-1} + L_{k-1,t-1} + \gamma L_{k,t-1}} (\eqn{k = 1, 2, 3}), Ausgabe
  \eqn{(L_0 + 2 L_1 + 2 L_2 + L_3) / 6}. Start im Gleichgewicht (alle Stufen = erster Kurs; eigene Festlegung;
  Ehlers startet mit 0). Die spätere Fassung (TASC 07/2025, erste Stufe Ultimate Smoother) ist
  nicht umgesetzt.
\item \code{"roofing"} (Ehlers 2014): Hochpass mit \eqn{\alpha_1 = (\cos\theta + \sin\theta - 1) / \cos\theta},
  \eqn{\theta = 0.707 \cdot 360^\circ / P}: \eqn{HP_t = (1 - \alpha_1/2)^2 (x_t - 2 x_{t-1} + x_{t-2}) + 2 (1 -
  \alpha_1) HP_{t-1} - (1 - \alpha_1)^2 HP_{t-2}}, danach Super Smoother mit \code{period2}.
\item \code{"decycler"} (Ehlers 2015): \eqn{x - HP} mit dem Hochpass von \code{"roofing"} und \code{period}.
\item \code{"kalman"}: lokales Niveau (Kalman 1960) mit dem Verhältnis \eqn{q} (Pflicht, ohne Standard);
  diffuser Start (erster Wert = erster Kurs, \eqn{p = 1 + q}), \eqn{k = p / (p + 1)},
  \eqn{a_t = a_{t-1} + k (x_t - a_{t-1})}, \eqn{p \leftarrow k + q}. Die Verstärkung strebt gegen
  \eqn{(-q + \sqrt{q^2 + 4q}) / 2}; dann ist der Filter eine EMA mit diesem Gewicht. Eine EMA mit Fenster \eqn{n}
  (\eqn{\alpha = 2 / (n + 1)}) entspricht \eqn{q = \alpha^2 / (1 - \alpha)}.
}
Konstanten (1.414, 3.14159) wie im Code des Erfinders; Winkel in Grad rechnet der Kern im Bogenmaß mit exaktem
\eqn{\pi}. Die Koeffizienten stehen im Kern in numerisch stabiler Form, die Tiefpässe in
Differenzform (dieselbe Rekursion; ein konstanter Kurs bleibt Bit für Bit konstant). Start in jedem Abschnitt wie
Ehlers 2024 (\dQuote{CurrentBar < 4}): die ersten drei Zeilen sind bei
Tiefpässen der Kurs, bei Hoch- und Bandpass 0; die Ausgabe beginnt in der ersten Zeile. \code{"gauss"} (Pole 2 bis 4) und \code{"butterworth"} mit 3 Polen rechnen als Kette von Stufen; jede Stufe ist in den ersten drei Zeilen eines Abschnitts gleich ihrer Eingabe (beim ersten Glied der Kurs). Die Ausgabe weicht deshalb in den ersten Zeilen (bei period 20 rund 50 bis 100) von der geschlossenen Rekursion über alle Pole ab. Werte \eqn{\le 0} sind
erlaubt.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_filter
\tabular{llllllll}{
  \strong{type} \tab \strong{period} \tab \strong{period2} \tab \strong{poles} \tab \strong{bandwidth} \tab \strong{gamma} \tab \strong{q} \tab \strong{Quelle} \cr
  "supersmoother" \tab 20 (eigene Festlegung) \tab – \tab – \tab – \tab – \tab – \tab Ehlers 2013 \cr
  "butterworth" \tab 20 (eigene Festlegung) \tab – \tab 2 (eigene Festlegung) \tab – \tab – \tab – \tab Ehlers \cr
  "gauss" \tab 20 (eigene Festlegung) \tab – \tab 2 (eigene Festlegung) \tab – \tab – \tab – \tab Ehlers \cr
  "highpass" \tab 20 (eigene Festlegung) \tab – \tab – \tab – \tab – \tab – \tab Ehlers 2024 \cr
  "bandpass" \tab 20 (eigene Festlegung) \tab – \tab – \tab 0.1 (eigene Festlegung) \tab – \tab – \tab Ehlers 2006 \cr
  "laguerre" \tab – \tab – \tab – \tab – \tab 0.8 (eigene Festlegung) \tab – \tab Ehlers 2004 \cr
  "roofing" \tab 48 (eigene Festlegung) \tab 10 (eigene Festlegung) \tab – \tab – \tab – \tab – \tab Ehlers 2014 \cr
  "decycler" \tab 125 (eigene Festlegung) \tab – \tab – \tab – \tab – \tab – \tab Ehlers 2015 \cr
  "ultimate" \tab 20 (eigene Festlegung) \tab – \tab – \tab – \tab – \tab – \tab Ehlers 2024 \cr
  "kalman" \tab – \tab – \tab – \tab – \tab – \tab Pflicht \tab – \cr
}
Bereiche: period: ganze Zahl ≥ 2; period2: ganze Zahl ≥ 2; poles: ganze Zahl ≥ 2 und ≤ 3 (butterworth); ganze Zahl ≥ 1 und ≤ 4 (gauss); bandwidth: Zahl > 0 und < 1; gamma: Zahl ≥ 0 und < 1; q: Zahl > 0.
% indikatoren.tsv: Ende indicator_filter

Eingabeform, Handelstage, fehlende Werte (jeder Abschnitt läuft neu an) und Hinweise wie bei
\code{\link{indicator_ma}}.
}
\references{
Ehlers, J. F.: Predictive Indicators for Effective Trading Strategies, Technical Analysis of Stocks & Commodities
32(1), 2014 (Super Smoother, Roofing); Poles, Zeros, and Higher Order Filters; Gaussian and Other Low Lag Filters
(MESA-Papiere); Swiss Army Knife Indicator, TASC 24(1), 2006; Time Warp -- Without Space Travel (2004); Decyclers,
TASC 09/2015; The Ultimate Smoother, TASC 42(4), 2024.
Kalman, R. E. (1960): A new approach to linear filtering and prediction problems. Journal of Basic Engineering
82(1), 35--45.
}
\seealso{
\code{\link{indicator_ma}}, \code{\link{indicator_adaptive_ma}}, \code{\link{indicator_rsi}} (Laguerre-RSI)
}
\examples{
x <- 100 + cumsum(c(0, 0.4, -0.2, 0.7, 0.4, -0.2, 0.7, 0.2, -0.4, 0.8, 0.5, -0.4, 0.3, 0.6, -0.1, 0.2))
indicator_filter(x, period = 10, type = "supersmoother")
indicator_filter(x, type = "laguerre")
indicator_filter(x, type = "kalman", q = 0.1)
}
