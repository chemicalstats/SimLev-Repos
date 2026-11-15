\name{indicator_rolling}
\alias{indicator_rolling}
\encoding{UTF-8}
\title{Rollierende Fensterstatistik (Indikatorbibliothek)}
\description{
Summe, Mittel, Minimum, Maximum, Spanne, Varianz, Standardabweichung, z-Wert und Wilder-Summe über ein gleitendes
Fenster aus Handelstagen (Summe, Mittel, Minimum und Maximum auch laufend seit dem Anfang), für Vektoren und Tabellen
mit Datumsspalte.
Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_rolling(x = NULL, n = NULL, stat = NULL, sample = NULL, cumulative = NULL, trading = NULL,
                  data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}); beliebige Reihen, auch negative Werte.}
\item{n}{Fenster in Handelstagen (ganze Zahl \eqn{\ge 1}, bei \code{"var"}, \code{"sd"}, \code{"zscore"}
  \eqn{\ge 2}); Standard 10 (TTR), bei \code{"zscore"} Pflicht. Mit \code{cumulative = TRUE} die Zahl der Werte,
  ab der ein Ergebnis steht.}
\item{stat}{Pflicht: \code{"sum"}, \code{"mean"}, \code{"min"}, \code{"max"}, \code{"range"} (Maximum minus
  Minimum), \code{"var"}, \code{"sd"}, \code{"zscore"} (\eqn{(x_t - \bar x)/s}) oder \code{"wilder_sum"}.}
\item{sample}{Nur \code{"var"}, \code{"sd"} (Standard \code{TRUE}, TTR) und \code{"zscore"} (Pflicht):
  \code{TRUE} = Stichprobe (Teiler \eqn{n-1}), \code{FALSE} = Population (Teiler \eqn{n}).}
\item{cumulative}{Nur \code{"sum"}, \code{"mean"}, \code{"min"}, \code{"max"}: \code{TRUE} = laufend über alle
  bisherigen Handelstage mit endlichem Wert (wachsendes Fenster); \code{NULL} (Standard) bzw. \code{FALSE} =
  gleitendes Fenster.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und Attribut
\code{filled}.
}
\details{
Fenster aus den letzten \code{n} Handelstagen einschließlich des aktuellen; davor \code{NA}. \code{"sum"} und
\code{"mean"} mit kompensierter Summe (Neumaier, Neuaufbau alle 4096 Schritte; \code{"mean"} ist Bit für Bit
\code{"sum"} durch \code{n} und gleich \code{\link{indicator_ma}} mit \code{"sma"}); \code{"max"} und
\code{"min"} in O(m) über eine monotone Schlange, gleiche Werte wie R \code{max()}/\code{min()} (\eqn{-0} und
\eqn{+0} gelten als gleich, das frühere zählt); \code{"range"} = \code{"max"} \eqn{-} \code{"min"};
\code{"var"} mit zwei Durchgängen je Fenster (Mittel, dann zentrierte Quadrate mit Korrekturterm), ein konstantes
Fenster ergibt genau 0; die Stichprobenvarianz ist die Populationsvarianz mal \eqn{n/(n-1)}; \code{"sd"} ist die
Wurzel daraus. \code{"zscore"} ist \eqn{(x_t - m_t)/s_t} mit \eqn{m_t} aus \code{"mean"} und \eqn{s_t} aus
\code{"sd"} (gleiche Bits); bei \eqn{s_t = 0} liegt \eqn{x_t} auf dem Mittel, das Ergebnis ist 0.
\code{"wilder_sum"} nach Wilder (1978): erster Wert die Summe der ersten \code{n} Werte, danach
\eqn{s_t = (s_{t-1} - s_{t-1}/n) + x_t}; TTR \code{wilderSum} startet anders (Ausnahme T-1), der Unterschied
klingt ab.

\strong{Laufend} (\code{cumulative = TRUE}): Summe, Mittel, Minimum bzw. Maximum aller bisherigen Handelstage mit
endlichem Wert; ein fehlender Wert beendet hier keinen Abschnitt, nur die Zeile ist \code{NA}, danach läuft die
Größe weiter (Skizze §2.4). Ein Ergebnis steht ab dem \code{n}-ten endlichen Wert (wie TTR).

\strong{Standards je Statistik} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle
drei Pflicht):
% indikatoren.tsv: Beginn indicator_rolling
\tabular{lllll}{
  \strong{stat} \tab \strong{n} \tab \strong{sample} \tab \strong{cumulative} \tab \strong{Quelle} \cr
  "sum" \tab 10 (TTR) \tab – \tab NULL \tab Katalog G1.1 \cr
  "mean" \tab 10 (TTR) \tab – \tab NULL \tab Katalog G1.1; Bestand roll_mean_core (Neumaier, Neuaufbau alle 4096) \cr
  "min" \tab 10 (TTR) \tab – \tab NULL \tab Katalog G1.1 \cr
  "max" \tab 10 (TTR) \tab – \tab NULL \tab Katalog G1.1; Bestand roll_max_core (monotone Schlange, zero = 0) \cr
  "range" \tab 10 (TTR) \tab – \tab – \tab Katalog G1.1 \cr
  "var" \tab 10 (TTR) \tab TRUE (TTR) \tab – \tab Katalog G1.2; Bestand roll_cov_core (zwei Durchgänge) \cr
  "sd" \tab 10 (TTR) \tab TRUE (TTR) \tab – \tab Katalog G1.2 \cr
  "zscore" \tab Pflicht \tab Pflicht \tab – \tab Katalog G3 \cr
  "wilder_sum" \tab 10 (TTR) \tab – \tab – \tab Katalog G1.5, T-1 \cr
}
Bereiche: n: ganze Zahl ≥ 1 (sum, mean, min, max, range, wilder_sum); ganze Zahl ≥ 2 (var, sd, zscore); sample: TRUE oder FALSE; cumulative: TRUE oder FALSE.
% indikatoren.tsv: Ende indicator_rolling

Handelstage, fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}. Bei \code{"var"}, \code{"sd"} und \code{"zscore"} wächst der Aufwand mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}). TTR (\code{runSum},
\code{runMean}, \code{runMin}, \code{runMax}, \code{runVar}, \code{runSD}) bricht bei fehlenden Werten mitten in
der Reihe ab; seine Standards \code{n = 10}, \code{sample = TRUE} gelten auch hier (kein Wert eines Erfinders).
Für den z-Wert gibt es weder Erfinder- noch TTR-Standard: \code{n} und \code{sample} sind dort Pflicht.
}
\references{
Wilder, J. W. (1978). \emph{New Concepts in Technical Trading Systems}. Trend Research.
}
\seealso{
\code{\link{indicator_ma}}, \code{\link{indicator_quantile}}, \code{\link{series_trading_days}}
}
\examples{
x <- c(1, 3, 2, 5, 4, NA, 6, 8, 7)
indicator_rolling(x, n = 3, stat = "mean")
indicator_rolling(x, n = 3, stat = "max")
indicator_rolling(x, n = 3, stat = "var", sample = TRUE)
indicator_rolling(x, n = 3, stat = "zscore", sample = TRUE)
indicator_rolling(x, n = 2, stat = "max", cumulative = TRUE)
}
