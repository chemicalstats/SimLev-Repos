\name{indicator_persistence}
\alias{indicator_persistence}
\encoding{UTF-8}
\title{Persistenz: Hurst-Exponent und DFA (Indikatorbibliothek)}
\description{
Rollierender Skalenexponent über die letzten \code{n} Log-Renditen: Hurst-Exponent aus der R/S-Analyse mit Korrektur
(\code{"hurst"}) oder Exponent \eqn{\alpha} der trendbereinigten Fluktuationsanalyse nach Peng (\code{"peng"}, DFA). Um
0,5 verhält sich die Reihe zufällig, darüber halten Bewegungen an (Trend), darunter kehren sie um. Für Vektoren und
Tabellen mit Datumsspalte; Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_persistence(x = NULL, n = NULL, method = c("hurst", "peng"), scales = NULL, order = NULL,
                      trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}); Kurse \eqn{> 0}.}
\item{n}{Zahl der Log-Renditen im Fenster (ganze Zahl \eqn{\ge 8}; \eqn{n + 1} Kurse, Handelstage); Standard 504.}
\item{method}{\code{"hurst"} (Standard) oder \code{"peng"}.}
\item{scales}{Kleinste Skala: bei \code{"hurst"} die kleinste Teilfensterlänge \eqn{d} (Standard 50, eigene Festlegung nach Weron 2002), bei
  \code{"peng"} die kleinste Box (ohne Angabe \eqn{2\,order + 2} wie \code{dfa.c}; mindestens \eqn{order + 2}).}
\item{order}{Nur \code{"peng"}: Ordnung des Trendpolynoms je Box (ganze Zahl \eqn{\ge 1}, Standard 1).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und Attribut
\code{filled}.
}
\details{
Renditen \eqn{r_t = \log(C_t / C_{t-1})} von Handelstag zu Handelstag (gerechnet als \code{log1p}, genau auch für
kleine Renditen). Der Wert in Zeile \eqn{t} nutzt die \eqn{n} Renditen bis \eqn{t} (kausal); \code{NA} vorn \eqn{n}.

\strong{\code{"hurst"}} (R/S nach Hurst mit der Korrektur von Anis und Lloyd und dem Faktor von Peters in Werons Form;
). Von den \eqn{n} Renditen zählen die letzten \eqn{L^*}; \eqn{L^*} ist die kleinste
Länge in \eqn{[\min(\lfloor 0.99 n\rfloor, n - 1), n]} mit den meisten Teilern \eqn{d}, \eqn{scales \le d \le L^*/2}. Je
\eqn{d} zerfällt das Fenster in \eqn{L^*/d} Blöcke; je Block ist \eqn{R/S} die Spanne der kumulierten Abweichungen vom
Blockmittel geteilt durch die Stichproben-Standardabweichung, \eqn{(R/S)_d} das Mittel über die Blöcke. Mit
\deqn{E(R/S)_d = \frac{d - 1/2}{d}\,\frac{\Gamma((d-1)/2)}{\sqrt{\pi}\,\Gamma(d/2)} \sum_{i=1}^{d-1}\sqrt{\frac{d-i}{i}}}
ist \eqn{H} die Steigung (kleinste Quadrate) von \eqn{\log_{10}((R/S)_d - E(R/S)_d + \sqrt{\pi d/2})} gegen
\eqn{\log_{10} d}. Das entspricht \code{pracma::hurstexp(...)$Hal}, mit zwei Abweichungen: SimLev nimmt die letzten (nicht
die ersten) \eqn{L^*} Renditen, und \eqn{E(R/S)} gilt für alle \eqn{d} über \code{lgamma} (pracma nähert ab
\eqn{d > 340} mit \eqn{1/\sqrt{d\pi/2}} und springt dort um 0,22 \%).

Streuung: Mit den Standards (\code{n = 504}, \code{scales = 50}) gehen nur sieben Skalen in die Steigung ein; bei
unabhängigen Renditen streut H mit einer Standardabweichung von etwa 0.09 (5 bis 95 \%: etwa 0.34 bis 0.65, rund 60 \%
der Werte außerhalb 0.45 bis 0.55), ein AR(1) mit \eqn{\phi = 0.2} ist davon nicht zu unterscheiden (etwa 0.53 gegen 0.49).
Mit n = 1008 sinkt die Standardabweichung auf etwa 0.06, mit n = 2520 auf etwa 0.04; die ersten 4 bzw. 10 Jahre
bleiben dann leer. Werte nahe 0.5 sind mit den Standards keine Aussage über Trend oder Umkehr; Weron (2002) gibt
empirische Konfidenzbereiche des R/S-Schätzers je Fensterlänge an.

\strong{\code{"peng"}} (DFA nach Pengs Programm \code{dfa.c}). Profil
\eqn{y_k = \sum_{i \le k} (r_i - \bar r)} über das Fenster; Boxgrößen \eqn{s_1 = scales},
\eqn{s_j = \lfloor s_1 2^{(j-1)/8} + 1/2 \rfloor}, nur wenn größer als die vorige, bis \eqn{\lfloor n/4 \rfloor}. Je
\eqn{s} nicht überlappende Boxen vom Fensteranfang an (der Rest am Ende entfällt), je Box ein Polynom der Ordnung
\code{order} nach kleinsten Quadraten (im Kern über orthonormale Polynome auf zentrierten Abszissen),
\eqn{F(s) = \sqrt{\sum \mathrm{Restquadrate} / (\lfloor n/s \rfloor s)}}; \eqn{\alpha} ist die Steigung von
\eqn{\log_{10} F(s)} gegen \eqn{\log_{10} s}.

Ein Block ohne Schwankung (Standardabweichung im Rundungsrauschen, \eqn{\le 16 \sqrt{c}\,\epsilon (1 + \max|v|)} über
\eqn{c} Werte, auch 0) bzw. ein \eqn{F(s)} im Rundungsrauschen hat keinen Exponenten: \code{NA}, mit einem Hinweis und
der Zahl dieser Zeilen (Sonderfallliste 29.1, 29.2; wie \code{\link{indicator_sharpe}}), etwa bei
konstantem Kurs oder konstanter Rendite. Ergeben \code{n} und \code{scales} weniger als zwei Skalen,
ist das ein Fehler (29.4). Je Zeile rechnet der Kern nur die Blöcke bzw. Boxen, die dort enden (jeder gilt für alle
Fenster, die ihn enthalten); gemessen etwa 4 s (\code{"hurst"}) bzw. 9 s (\code{"peng"}) für \eqn{10^6} Zeilen mit
\eqn{n = 504}.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; Fenster: eigene Festlegung,
für rollierende Fenster nennt kein Erfinder eine Länge):
% indikatoren.tsv: Beginn indicator_persistence
\tabular{lllll}{
  \strong{method} \tab \strong{n} \tab \strong{scales} \tab \strong{order} \tab \strong{Quelle} \cr
  "hurst" \tab 504 (eigene Festlegung) \tab 50 (eigene Festlegung) \tab – \tab Hurst 1951 (R/S mit Korrektur nach Anis-Lloyd-Peters in Werons Code) \cr
  "peng" \tab 504 (eigene Festlegung) \tab NULL \tab 1 (Erfinder) \tab Peng 1994 (DFA nach dfa.c) \cr
}
Bereiche: n: ganze Zahl ≥ 8; scales: ganze Zahl ≥ 2 (hurst); ganze Zahl ≥ 3 (peng); order: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_persistence

Fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}.
}
\references{
Hurst, H. E. (1951): Long-term storage capacity of reservoirs. Transactions of the American Society of Civil Engineers
116, 770-799.
Anis, A. A., Lloyd, E. H. (1976): The expected value of the adjusted rescaled Hurst range of independent normal
summands. Biometrika 63(1), 111-116.
Peters, E. E. (1994): Fractal Market Analysis. Wiley.
Weron, R. (2002): Estimating long-range dependence: finite sample properties and confidence intervals. Physica A 312,
285-299.
Peng, C.-K., Buldyrev, S. V., Havlin, S., Simons, M., Stanley, H. E., Goldberger, A. L. (1994): Mosaic organization of
DNA nucleotides. Physical Review E 49, 1685-1689; Programm \code{dfa.c} (PhysioNet, Detrended Fluctuation Analysis
1.0.0, 2001).
}
\seealso{
\code{\link{indicator_variance_ratio}}, \code{\link{indicator_efficiency}}
}
\examples{
set.seed(1)
x <- 100 * exp(cumsum(rnorm(300, 0, 0.01)))
tail(indicator_persistence(x, n = 200, scales = 10))
tail(indicator_persistence(x, n = 200, method = "peng"))
}
