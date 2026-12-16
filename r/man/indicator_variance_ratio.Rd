\name{indicator_variance_ratio}
\alias{indicator_variance_ratio}
\encoding{UTF-8}
\title{Varianzquotient nach Lo und MacKinlay (Indikatorbibliothek)}
\description{
Rollierender Varianzquotient der \code{q}-Perioden-Renditen zu den Ein-Perioden-Renditen über die letzten \code{n}
Log-Renditen und seine Testwerte. Um 1 verhält sich die Reihe wie ein Zufallspfad; darüber laufen Renditen gleich
(Trend), darunter kehren sie um. Für Vektoren und Tabellen mit Datumsspalte; Teil der Indikatorbibliothek (Familie
\code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_variance_ratio(x = NULL, n = NULL, output = c("ratio", "z", "z_homo"), q = NULL,
                         trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}); Kurse \eqn{> 0}.}
\item{n}{Zahl der Renditen im Fenster (ganze Zahl \eqn{\ge 3}; \eqn{n + 1} Kurse, Handelstage); Standard 252.}
\item{output}{\code{"ratio"} (Standard), \code{"z"} (heteroskedastie-robuster Testwert \eqn{z^*}) oder
  \code{"z_homo"} (Testwert unter Homoskedastie).}
\item{q}{Länge der Mehrperiodenrenditen (ganze Zahl \eqn{\ge 2}, kleiner als \code{n}); Standard 2.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und Attribut
\code{filled}.
}
\details{
Auf \eqn{X = \log C} mit \eqn{N = n} Renditen \eqn{e_k = X_k - X_{k-1}} des Fensters (Lo und MacKinlay 1988,
überlappend und bias-korrigiert): \eqn{\mu = \bar e},
\eqn{\hat\sigma^2_a = \sum (e_k - \mu)^2 / (N - 1)},
\eqn{\hat\sigma^2_c = \sum_{k=q}^{N} (X_k - X_{k-q} - q\mu)^2 / m} mit \eqn{m = q (N - q + 1)(1 - q/N)},
\code{"ratio"} \eqn{= \hat\sigma^2_c / \hat\sigma^2_a}. Testwerte (Campbell, Lo und MacKinlay 1997, Gl. 2.4.39 und
2.4.43): \code{"z_homo"} \eqn{= \sqrt{N}(VR - 1) / \sqrt{2(2q-1)(q-1)/(3q)}}, \code{"z"}
\eqn{= \sqrt{N}(VR - 1) / \sqrt{\hat\theta}} mit \eqn{\hat\theta = \sum_{j=1}^{q-1} 4 (1 - j/q)^2 \hat\delta(j)},
\eqn{\hat\delta(j) = N \sum_{k>j} d_k d_{k-j} / (\sum_k d_k)^2}, \eqn{d_k = (e_k - \mu)^2}. Die Renditen rechnet der Kern
als \code{log1p} von Kurs zu Kurs und \eqn{X_k - X_{k-q}} als Summe von \eqn{q} solchen Renditen (genauer als die
Differenz der Logarithmen bei hohem Kursniveau). Für \eqn{q = 2} ist \eqn{VR - 1} etwa die Autokorrelation erster
Ordnung. \code{NA} vorn \eqn{n}.

Gleich Python \code{arch.unitroot.VarianceRatio(log(x), lags = q, debiased = TRUE, overlap = TRUE)} (\code{robust}
für \code{"z"}); R \code{vrtest::Lo.Mac} rechnet ohne Bias-Korrektur und stimmt nur näherungsweise. Ohne Schwankung
(\eqn{\hat\sigma_a} im Rundungsrauschen, \eqn{\le 16 \sqrt{N}\,\epsilon (1 + \max|e|)}, auch 0) gibt es keinen Quotienten:
\code{NA}, mit einem Hinweis und der Zahl dieser Zeilen (Sonderfallliste 30.1; wie
\code{\link{indicator_sharpe}}); \eqn{\hat\theta = 0} macht \code{"z"} zu \code{NA}. Bedingung \eqn{q < n} (30.2). Die Testwerte \code{"z"} und \code{"z_homo"} sind nur für q klein gegen n annähernd standardnormal (Lo & MacKinlay 1988, asymptotisch für festes q und wachsendes n); bei großem q / n ist die Normalnäherung schlecht, dann den Wert nicht als p-Wert lesen. Zahl dazu aus Lo & MacKinlay (1989, Abschnitt 4.1): Weil der Quotient nicht unter 0 fällt, ist der Testwert unter Homoskedastie nach unten beschränkt (Schranke der Quelle \eqn{-\sqrt{3 n / (2 q)}}, gilt ab q = 3; aus der Formel oben genau \eqn{-\sqrt{3 q n / (2 (2q-1)(q-1))}}); bei \eqn{q = n/2} sind das nach der Quelle −1,73, am linken Rand wird dann zum 5-\%-Niveau nie verworfen. Die Autoren rechnen deshalb nur mit q bis zur halben Stichprobe (Faustregel: \eqn{q \le n/2}); nach ihren Simulationen (Abschnitt 3.1) kommen bei großem q / n fast alle Ablehnungen vom oberen Rand.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; Fenster: eigene Festlegung):
% indikatoren.tsv: Beginn indicator_variance_ratio
\tabular{llll}{
  \strong{output} \tab \strong{n} \tab \strong{q} \tab \strong{Quelle} \cr
  "ratio" \tab 252 (eigene Festlegung) \tab 2 (eigene Festlegung) \tab Lo & MacKinlay 1988 (überlappend, bias-korrigiert) \cr
  "z" \tab 252 (eigene Festlegung) \tab 2 (eigene Festlegung) \tab Lo & MacKinlay 1988 (z*, heteroskedastie-robust) \cr
  "z_homo" \tab 252 (eigene Festlegung) \tab 2 (eigene Festlegung) \tab Lo & MacKinlay 1988 (z, homoskedastisch) \cr
}
Bereiche: n: ganze Zahl ≥ 3; q: ganze Zahl ≥ 2.
% indikatoren.tsv: Ende indicator_variance_ratio

Fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}. Der Aufwand wächst mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}).
}
\references{
Lo, A. W., MacKinlay, A. C. (1988): Stock market prices do not follow random walks: evidence from a simple
specification test. The Review of Financial Studies 1(1), 41-66.
Lo, A. W., MacKinlay, A. C. (1989): The size and power of the variance ratio test in finite samples: a Monte Carlo
investigation. Journal of Econometrics 40(2), 203-238 (gelesen als NBER Technical Working Paper 66, Juni 1988).
Campbell, J. Y., Lo, A. W., MacKinlay, A. C. (1997): The Econometrics of Financial Markets. Princeton University Press,
Abschnitt 2.4.
}
\seealso{
\code{\link{indicator_persistence}}, \code{\link{indicator_correlation}}
}
\examples{
set.seed(1)
x <- 100 * exp(cumsum(rnorm(300, 0, 0.01)))
tail(indicator_variance_ratio(x, n = 100))
tail(indicator_variance_ratio(x, n = 100, q = 4, output = "z"))
}
