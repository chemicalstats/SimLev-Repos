\name{indicator_trend_mode}
\alias{indicator_trend_mode}
\encoding{UTF-8}
\title{Hilbert-Trendmodus (Indikatorbibliothek)}
\description{
Ehlers' Trendmodus: 1 im Trend, 0 im Zyklus, auf Schlusskursen und Handelstagen. Teil der Indikatorbibliothek
(Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_trend_mode(x = NULL, trading = NULL, data = NULL, columns = NULL,
                     trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor mit 0 und 1 (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit \code{date},
einer Spalte je Kursspalte und Attribut \code{filled}.
}
\details{
Ehlers (2001), Einzelheiten nach TA-Lib \code{HT_TRENDMODE} (Formelblatt §1.13). Der Hilbert-Kern (wie
\code{\link{indicator_adaptive_ma}} mit \code{method = "mama"}) misst die Zykluslänge; die Phase der dominanten
Schwingung kommt aus der Fourier-Summe über eine Zykluslänge des geglätteten Kurses, daraus \eqn{Sine} und
\eqn{LeadSine} (45° voraus). Trend ist 0 nach einem Kreuzen der beiden Linien für eine halbe Zykluslänge und während
die Phase im Zyklustempo läuft (0.67 bis 1.5 \eqn{\cdot} 360° / Zykluslänge je Zeile); weicht der geglättete Kurs um
mindestens 1.5 \% von der Instantaneous Trendline (\code{\link{indicator_adaptive_ma}} mit \code{method = "ehlers"})
ab, ist er 1. Keine Parameter. \code{NA} vorn 63 (Rückblick von TA-Lib). TA-Lib rechnet mit \code{fma} und anderem
Vorlauf; die Werte stimmen nach dem Abklingen überein.

% indikatoren.tsv: Beginn indicator_trend_mode
\tabular{ll}{
  \strong{Methode} \tab \strong{Quelle} \cr
  "hilbert" \tab Ehlers 2001 (Formelblatt §1.13) \cr
}
% indikatoren.tsv: Ende indicator_trend_mode

Eingabeform, Handelstage, fehlende Werte (jeder Abschnitt läuft neu an) und Hinweise wie bei
\code{\link{indicator_ma}}.
}
\references{
Ehlers, J. F. (2001): Rocket Science for Traders. Wiley.
}
\seealso{
\code{\link{indicator_adaptive_ma}}, \code{\link{indicator_efficiency}}
}
\examples{
x <- 100 + 0.05 * seq_len(200) + 2 * sin(seq_len(200) / 3)
table(indicator_trend_mode(x), useNA = "ifany")
}
