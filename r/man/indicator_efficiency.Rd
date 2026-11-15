\name{indicator_efficiency}
\alias{indicator_efficiency}
\encoding{UTF-8}
\title{Effizienz- und Trendmaße: Choppiness, Efficiency Ratio, VHF (Indikatorbibliothek)}
\description{
Choppiness Index (Dreiss), Efficiency Ratio (Kaufman) und Vertical Horizontal Filter (White) auf Schlusskursen, für
Vektoren und Tabellen mit Datumsspalte. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_efficiency(x = NULL, n = NULL, type = NULL, trading = NULL, data = NULL, columns = NULL,
                     trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}).}
\item{n}{Zahl der Änderungen im Fenster (\eqn{n + 1} Kurse, Handelstage); Standards je \code{type} in der Tabelle
  unten.}
\item{type}{Pflicht: \code{"dreiss"} (Choppiness Index), \code{"kaufman"} (Efficiency Ratio) oder \code{"white"}
  (Vertical Horizontal Filter).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und Attribut
\code{filled}.
}
\details{
Über die \eqn{n + 1} Kurse \eqn{C_{t-n}, \dots, C_t}: \eqn{S = \sum |\Delta|} (die \eqn{n} Änderungen), \eqn{R =}
größter minus kleinster Kurs, \eqn{D = |C_t - C_{t-n}|}.
\itemize{
\item \code{"kaufman"}: \eqn{ER = D / S} (0 bis 1).
\item \code{"white"}: \eqn{VHF = R / S} (0 bis 1). Fenster mit \eqn{n + 1} Kursen; TTR
  \code{VHF} und TA-Lib nehmen Hoch und Tief nur über \eqn{n} Kurse, die Summe über \eqn{n} Änderungen.
\item \code{"dreiss"}: \eqn{CHOP = 100 \log_{10}(S / R) / \log_{10} n} (0 bis 100; \eqn{n \ge 2}). Mit Schlusskursen
  ist die wahre Spanne die Änderung, daher gilt genau \eqn{CHOP = -100 \log_{10}(VHF) / \log_{10} n}.
}
Es gilt \eqn{ER \le VHF \le 1}; gegen Rundungsreste der Summe werden ER und VHF auf höchstens 1 und \eqn{S/R} auf
\eqn{[1, n]} begrenzt. Ein flaches Fenster (alle Kurse gleich) hat kein Maß: \code{NA} (TA-Lib
liefert 1, 0 bzw. 100, was den Beziehungen widerspricht). \code{NA} vorn \eqn{n}.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_efficiency
\tabular{lll}{
  \strong{type} \tab \strong{n} \tab \strong{Quelle} \cr
  "dreiss" \tab 14 (TA-Lib) \tab Dreiss (Burke 1993, sek.) \cr
  "kaufman" \tab 10 (Erfinder) \tab Kaufman 1995 \cr
  "white" \tab 28 (TTR) \tab White 1991 (n + 1 Kurse) \cr
}
Bereiche: n: ganze Zahl ≥ 2 (dreiss); ganze Zahl ≥ 1 (kaufman, white).
% indikatoren.tsv: Ende indicator_efficiency

Fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}.
}
\references{
Kaufman, P. J. (1995): Smarter Trading. McGraw-Hill.
White, A. (1991): Vertical Horizontal Filter. Futures.
Dreiss, E. W.: Choppiness Index, in Burke, G. (1993): Measuring market choppiness with chaos. Futures, Oktober 1993.
}
\seealso{
\code{\link{indicator_adx}}, \code{\link{indicator_rolling}}
}
\examples{
x <- c(10, 10.4, 10.2, 10.9, 11.3, 11.1, 11.8, 12.0, 11.6, 12.4, 12.9, 12.5)
indicator_efficiency(x, n = 5, type = "kaufman")
indicator_efficiency(x, n = 5, type = "white")
indicator_efficiency(x, n = 5, type = "dreiss")
}
