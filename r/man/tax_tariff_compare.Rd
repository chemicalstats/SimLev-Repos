% Please edit documentation in R/sim_tax_tariff.R
\encoding{UTF-8}
\name{tax_tariff_compare}
\alias{tax_tariff_compare}
\alias{print.SimLevTaxTariffCompare}
\title{Zwei Einkommensteuertarife vergleichen}
\usage{
tax_tariff_compare(x, y, income = c(20000, 50000, 100000))

\method{print}{SimLevTaxTariffCompare}(x, ...)
}
\arguments{
\item{x, y}{Tarife: Veranlagungsjahr als ganze Zahl (mitgelieferte Datei, wie \code{tax_tariff(year = )}),
Pfad einer Tarifdatei (wie \code{tax_tariff(file = )}) oder Objekt aus \code{tax_tariff()}; bei
\code{print()} ist \code{x} das Ergebnis von \code{tax_tariff_compare()}.}

\item{income}{Zahlenvektor. Zu versteuernde Einkommen in EUR (endlich, >= 0) fuer die Beispielwerte; NULL = keine.}

\item{...}{ohne Wirkung.}
}
\value{
Objekt der Klasse "SimLevTaxTariffCompare" (Liste) mit \code{x}, \code{y} (die Tarife aus \code{tax_tariff()})
und \code{table} (data.frame income, tax_1, tax_2, tax_diff = tax_2 - tax_1, soli_1, soli_2, avg_rate_1,
avg_rate_2, marginal_rate_1, marginal_rate_2; Betraege in EUR, Saetze in Prozent; Durchschnittssteuersatz NA bei
zvE 0). print() zeigt die Geltung beider Tarife, Grundfreibetrag, Spitzensteuersatz und Soli-Freigrenze
nebeneinander (bei DM-Tarifen mit dem Betrag in EUR) und die Beispielwerte.
}
\description{
Stellt zwei Einkommensteuertarife gegenueber, z. B. zwei Veranlagungsjahre (seit 1.6.6):
Grundfreibetrag, Spitzensteuersatz, Soli-Freigrenze und fuer einige zu versteuernde Einkommen die
Einkommensteuer, den Solidaritaetszuschlag, die Differenz der Einkommensteuer sowie Durchschnitts- und
Grenzsteuersatz. Rechnung wie \code{simulation()} mit \code{income_tariff()} (Einzelveranlagung, Grundtarif;
DM-Tarife nach Umrechnung in EUR ungerundet).
}
\details{
Eine eigene Funktion statt einer Methode, weil sie zwei Tarife gleichrangig nimmt und Jahre, Dateipfade und
Objekte aus \code{tax_tariff()} gleich behandelt.
}
\examples{
tax_tariff_compare(2025, 2026)
tax_tariff_compare(2000, 2026, income = c(15000, 40000, 80000))
}
\seealso{
\code{\link{tax_tariff}}
}
