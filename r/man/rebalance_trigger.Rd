\encoding{UTF-8}
\name{rebalance_trigger}
\alias{rebalance_trigger}
\title{Ereignis-Trigger-Spalte für Rebalancing vorberechnen}
\description{
  Berechnet eine binäre Trigger-Spalte, die \code{\link{simulation}} über
  \code{event_col} konsumiert. Die gesamte Schwellenwert-/Bandlogik liegt
  hier, außerhalb der Engine — der Nutzer kann sie nach Bedarf anpassen oder
  ersetzen.

  Zeitpunkt: Ein Auslöser am Tag t entsteht aus den Werten desselben Tages, und
  \code{\link{simulation}} schichtet am Tag t zum Kurs dieses Tages um (ebenso wirken
  Gewichte aus \code{event_weight} am Tag t zum Kurs von t). Spalten, die den Schlusskurs
  von t enthalten (z. B. ein aus Kursen berechneter Hebel oder eine Schwankung), vorher um
  einen Tag verschieben, sonst handelt die Simulation mit Wissen vom Tagesende.

  Vier Trigger-Typen sind implementiert:
  \describe{
    \item{\code{"abs_leverage"}}{
      Trigger, wenn die absolute Abweichung des Ziel-Hebels vom zuletzt
      gehaltenen Hebel größer als \code{threshold} ist.
    }
    \item{\code{"rel_leverage"}}{
      Trigger, wenn die relative Abweichung des Ziel-Hebels vom zuletzt
      gehaltenen Hebel größer als \code{threshold} ist.
    }
    \item{\code{"vol_band"}}{
      Trigger, wenn die Volatilität relativ zum letzten Rebalancing-Referenzwert
      um mehr als \code{threshold} abweicht.
    }
    \item{\code{"combined"}}{
      OR-Verknüpfung mehrerer Sub-Trigger-Specs aus \code{triggers}
      (seit 1.6.5 mit \code{combine = "and"} UND-Verknüpfung).
    }
  }
  Der Referenzwert (gehaltener Hebel bzw. Volatilität) ist der erste nicht
  fehlende Wert (in der Regel der erste Tag; bei führenden \code{NA}, etwa in
  der Anlaufphase einer EWMA-Volatilität, der erste Tag mit Wert; bis dahin
  wird nicht ausgelöst) und wird nur an Tagen fortgeschrieben, an denen dieser Trigger
  auslöst (nicht an kalendarischen Rebalancing-Tagen in
  \code{\link{simulation}}). Ausgelöst wird bei einer Abweichung
  \emph{größer} als die Schwelle; \code{NA}-Werte lösen nicht aus. Seit
  1.6.5 mit einer kleinen Toleranz, damit eine Abweichung genau auf der
  Schwelle nicht je nach Rundung auslöst (absolut: Abweichung größer als
  \code{threshold + 1e-12 * max(1, |Referenz|)}, relativ: größer als
  \code{threshold + 1e-12}). Bei \code{"rel_leverage"} und
  \code{"vol_band"} löst seit 1.7.0 nach einem Referenzwert 0 (etwa nach
  einem Ausstieg auf Hebel 0 oder bei einer Reihe, die mit 0 beginnt) der
  erste Wert ungleich 0 aus und wird neue Referenz: der Wiedereinstieg
  löst aus wie der Ausstieg (bis 1.6.6 ersetzte er seit 1.6.5 die Referenz,
  ohne auszulösen; bis 1.6.4 wurde dann nie mehr ausgelöst). Beispiel: Hebel
  1, 1, 0, 0, 0, 1,5 mit \code{threshold = 10} löst an Tag 3 und Tag 6 aus.
}
\usage{
rebalance_trigger(
  df,
  type,
  threshold = 10,
  lev_col   = "target_leverage",
  vol_col   = "sigma_ewma",
  triggers  = NULL,
  out_col   = "rebal_trigger",
  combine   = "or"
)
}
\arguments{
  \item{df}{
    \code{data.frame} mit täglichen Feldern (mindestens eine Zeile). Muss die
    relevanten numerischen Spalten (\code{lev_col} bzw. \code{vol_col})
    enthalten, sonst Fehler (seit 1.6.4 nur Zahlen oder \code{NA}, kein
    \code{Inf}, kein Faktor; nur ein \code{data.frame}, keine Liste).
  }
  \item{type}{
    Character. Trigger-Typ: \code{"abs_leverage"}, \code{"rel_leverage"},
    \code{"vol_band"} oder \code{"combined"}. Kein Standardwert; andere
    Werte führen zu einem Fehler.
  }
  \item{threshold}{
    Numerisch. Auslöseschwelle \strong{in Prozent} (Paket-Konvention).
    Bedeutung je Typ: \code{"abs_leverage"} in Prozentpunkten des Hebels
    (\code{10} = 0,10 Hebelabweichung); \code{"rel_leverage"}/\code{"vol_band"}
    relative Abweichung (\code{10} = 10 \%). Bei \code{type = "combined"}
    ignoriert (Schwellen je Sub-Trigger). Eine einzelne endliche Zahl
    \code{>= 0}. Standard: \code{10}.
  }
  \item{lev_col}{
    Character. Name der Ziel-Hebel-Spalte in \code{df}. Wird von
    \code{"abs_leverage"} und \code{"rel_leverage"} verwendet.
    Standard: \code{"target_leverage"}.
  }
  \item{vol_col}{
    Character. Name der Volatilitätsspalte in \code{df}. Wird von
    \code{"vol_band"} verwendet. Standard: \code{"sigma_ewma"}.
  }
  \item{triggers}{
    Liste von Sub-Trigger-Specs (nur bei \code{type = "combined"}).
    Jeder Eintrag ist eine Liste mit \code{type} und ggf. \code{threshold}
    (in Prozent, fehlt er: \code{10}), \code{lev_col}, \code{vol_col}.
    Ein eigenes \code{df} braucht dieselbe Zeilenzahl; andere Felder (auch
    \code{out_col}) sind ein Fehler; \code{combine} ist seit 1.6.5 erlaubt.
    Die Ergebnisse werden OR-verknüpft (zu \code{combine = "and"} siehe
    dort); seit 1.7.0 schreiben nach jedem Auslöser alle Sub-Trigger ihren
    Referenzwert fort (der gemeinsam gehaltene Stand; bis 1.6.6 führte jeder
    Sub-Trigger seinen eigenen und löste nach einer Umschichtung zu oft aus).
    Ohne eigenes \code{lev_col} bzw. \code{vol_col} gelten seit 1.7.0 die
    Angaben des äußeren Aufrufs (bis 1.6.6 der Standard). Seit 1.6.5
    ist eine benannte Liste (ein Teil-Trigger ohne äußere Liste) ein Fehler
    wie in Python und Julia. Standard: \code{NULL}.
  }
  \item{out_col}{
    Character. Name der zu erzeugenden logischen Spalte in \code{df}.
    Standard: \code{"rebal_trigger"}.
  
Seit 1.6.4 darf die Spalte in df noch nicht vorhanden sein (vorher still ueberschrieben).}
  \item{combine}{
    Character, nur bei \code{type = "combined"} (seit 1.6.5).
    \code{"or"} (Standard): ausgelöst, wenn ein Sub-Trigger auslöst; seit
    1.7.0 mit gemeinsamen Referenzwerten, die an jedem Auslösetag für alle
    Sub-Trigger fortgeschrieben werden (bis 1.6.6 führte jeder seinen
    eigenen). \code{"and"}: ausgelöst, wenn alle
    Sub-Trigger am selben Tag ihre Schwelle überschreiten, gemessen gegen
    gemeinsame Referenzwerte, die an jedem Auslösetag für alle Sub-Trigger
    fortgeschrieben werden; ein \code{NA} in einem Sub-Trigger verhindert
    die Auslösung. Mit \code{"and"} sind nur die Typen
    \code{"abs_leverage"}, \code{"rel_leverage"} und \code{"vol_band"} als
    Sub-Trigger erlaubt (kein verschachteltes \code{"combined"}).
  }
}
\value{
  \code{df} mit einer zusätzlichen logischen Spalte \code{out_col}.
  \code{TRUE} bedeutet: an diesem Tag wird Rebalancing ausgelöst.
  Tag 1 ist immer \code{FALSE} (kein Rebalancing am Einstiegstag).
}
\examples{
set.seed(42)
n <- 500
data <- data.frame(
  date             = seq.Date(as.Date("2020-01-01"), by = "day", length.out = n),
  ETF              = 100 * cumprod(1 + rnorm(n, 4e-4, 0.012)),
  Anleihe          = 100 * cumprod(1 + rnorm(n, 1e-4, 0.003)),
  target_leverage  = 2 + 0.5 * sin(seq(0, 4 * pi, length.out = n)),
  sigma_ewma       = 0.01 + 0.005 * abs(rnorm(n))
)

# Absoluter Hebel-Trigger (Abweichung > 10 Prozentpunkte)
data <- rebalance_trigger(data, type = "abs_leverage", threshold = 10)
sum(data$rebal_trigger)  # Anzahl Rebalancing-Tage

# Vola-Band-Trigger
data <- rebalance_trigger(data, type = "vol_band",
                              threshold = 20, out_col = "rebal_vol")

# Kombinierter Trigger (OR)
data <- rebalance_trigger(data, type = "combined",
  triggers = list(
    list(type = "abs_leverage", threshold = 10),
    list(type = "vol_band",     threshold = 20)
  ),
  out_col = "rebal_combined"
)

# Kombinierter Trigger (AND, seit 1.6.5): beide Bedingungen zugleich
data <- rebalance_trigger(data, type = "combined",
  triggers = list(
    list(type = "abs_leverage", threshold = 10),
    list(type = "vol_band",     threshold = 20)
  ),
  out_col = "rebal_and", combine = "and"
)

# In simulation() verwenden: zwei Anlagen, damit das Ereignis-Rebalancing etwas umschichtet
strategy <- create_strategy(
  ETF     = asset_config("etf", trading = "bnh", share = 0.6, spread = 0.1, partial_exemption = 30),
  Anleihe = asset_config("etf", trading = "bnh", share = 0.4, spread = 0.1)
)
result <- simulation(data, strategy, start_value = 10000,
  rebalance = rebalance_plan(event_col = "rebal_trigger", event_mode = "replace", skip = TRUE))
ohne <- simulation(data, strategy, start_value = 10000)
c(mit_trigger = tail(result$worth, 1), ohne = tail(ohne$worth, 1))
}
\seealso{
  \code{\link{simulation}} (\code{event_col}, \code{event_mode},
  \code{event_weight})
}
