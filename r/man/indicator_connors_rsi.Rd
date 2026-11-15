\name{indicator_connors_rsi}
\alias{indicator_connors_rsi}
\encoding{UTF-8}
\title{ConnorsRSI (Indikatorbibliothek)}
\description{
ConnorsRSI (Connors Research 2012): Mittel aus kurzem RSI, RSI der Serienlänge und Perzentilrang der Tagesrendite.
Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_connors_rsi(x = NULL, n_rsi = NULL, n_streak = NULL, n_rank = NULL, trading = NULL,
                      data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n_rsi}{Fenster des RSI der Kurse (Standard 3, Connors).}
\item{n_streak}{Fenster des RSI der Serienlänge (Standard 2, Connors).}
\item{n_rank}{Zahl der vorherigen Renditen für den Perzentilrang (Standard 100, Connors).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit
\code{date}, einer Spalte je Kursspalte und Attribut \code{filled}.
}
\details{
CRSI = (RSI(x, n_rsi) + RSI(Serie, n_streak) + PR) / 3 mit Wilder-RSI wie \code{\link{indicator_rsi}}. Serie: Zahl
der Handelstage in Folge mit steigendem (+1, +2, …) bzw. fallendem Kurs (−1, −2, …), unverändert 0, Start eines
Abschnitts 0. PR: Anteil der \code{n_rank} vorherigen Ein-Tages-Renditen, die echt kleiner als die heutige sind, in
Prozent (wie \code{\link{indicator_quantile}} mit \code{ties = "below"}, \code{current = "exclude"}). Kurse > 0.
Erster Wert in Zeile \code{n_rank} + 2; konstanter Kurs: (50 + 50 + 0) / 3.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_connors_rsi
\tabular{lllll}{
  \strong{Methode} \tab \strong{n_rsi} \tab \strong{n_streak} \tab \strong{n_rank} \tab \strong{Quelle} \cr
  "connors" \tab 3 (Erfinder) \tab 2 (Erfinder) \tab 100 (Erfinder) \tab Connors Research 2012 \cr
}
Bereiche: n_rsi: ganze Zahl ≥ 1; n_streak: ganze Zahl ≥ 1; n_rank: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_connors_rsi

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_rsi}}, \code{\link{indicator_quantile}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(150, 0, 0.01))
tail(indicator_connors_rsi(x), 3)
}
