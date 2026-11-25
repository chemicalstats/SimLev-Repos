\name{series_trading_days}
\alias{series_trading_days}
\encoding{UTF-8}
\title{Handelstage einer Kursspalte}
\description{
Bestimmt, welche Zeilen einer Tabelle für eine Kursspalte Handelstage sind (Attribut \code{filled}, Kalender,
unveränderte Kurse), wie es die Indikatoren tun.
}
\usage{
series_trading_days(data, column, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{data}{Tabelle (\code{data.frame}) mit Datumsspalte \code{date}.}
\item{column}{Name einer Kursspalte.}
\item{trading_days}{\code{"auto"} (Standard), \code{"filled"} oder \code{"all"} wie bei \code{\link{indicator_ma}}.}
}
\value{
Logischer Vektor mit einem Wert je Zeile von \code{data}: \code{TRUE} = Handelstag.
}
\details{
Liefert die Maske, die die Indikatoren für diese Spalte nutzen (Stufen und Hinweise wie bei
\code{\link{indicator_ma}}; seit 1.7.0 ist eine Zeile ohne Kurs, \code{NA} oder \code{NaN}, kein Handelstag), zum Weitergeben an Indikatoren auf Vektoren (\code{trading =}). Für abgeleitete Reihen
(z. B. ein Mittel eines Indikators) dieselbe Maske übergeben: Auf einer abgeleiteten Reihe wiederholen sich Werte
oft, ohne dass ein Tag fehlt. Seit 1.7.0 zählen bei einer Spalte mit der Rolle \code{"stufe"} (\code{\link{series_roles}}) alle
Zeilen ab dem ersten Wert (der Wert gilt bis zum nächsten).
}
\seealso{
\code{\link{indicator_ma}}, \code{\link{series_align}}
}
\examples{
d <- data.frame(date = as.Date("2024-01-05") + 0:9,
                spx = c(100, 100, 100, 101, 102, 103, 104, 105, 105, 105))
series_trading_days(d, "spx")
m <- indicator_ma(d$spx, n = 2, trading = series_trading_days(d, "spx"))
}
