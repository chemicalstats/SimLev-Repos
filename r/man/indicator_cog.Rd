\name{indicator_cog}
\alias{indicator_cog}
\encoding{UTF-8}
\title{Center of Gravity (Indikatorbibliothek)}
\description{
Ehlers' Schwerpunkt-Oszillator auf Schlusskursen und Handelstagen. Teil der Indikatorbibliothek (Familie
\code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_cog(x = NULL, n = NULL, trading = NULL, data = NULL, columns = NULL,
              trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster in Handelstagen (Standard 10, Ehlers).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und
Attribut \code{filled}.
}
\details{
Fassung von 2002 (Formelblatt D2): \eqn{CG_t = -\sum_{i=0}^{n-1} (i + 1) C_{t-i} / \sum_{i=0}^{n-1} C_{t-i}} (bei
konstantem Kurs \eqn{-(n + 1)/2}). Ist der Nenner 0, bleibt der Vorwert stehen (Ehlers), ohne Vorwert \code{NA}. Die
Fassung von 2004 (Cybernetic Analysis) addiert \eqn{(n + 1)/2}; die Signallinie ist \eqn{CG_{t-1}}. \code{NA} vorn
\eqn{n - 1}.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_cog
\tabular{lll}{
  \strong{Methode} \tab \strong{n} \tab \strong{Quelle} \cr
  "cog" \tab 10 (Erfinder) \tab Ehlers 2002 (Formelblatt §1.16, D2) \cr
}
Bereiche: n: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_cog

Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}. Der Aufwand wächst mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}).
}
\references{
Ehlers, J. F. (2002): The CG Oscillator. Technical Analysis of Stocks & Commodities, Mai 2002 (MESA-Papier).
}
\seealso{
\code{\link{indicator_adaptive_ma}}, \code{\link{indicator_filter}}
}
\examples{
x <- 100 + 5 * sin(seq_len(40) / 3)
indicator_cog(x)
}
