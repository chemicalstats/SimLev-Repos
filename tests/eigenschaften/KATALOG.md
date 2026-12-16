# Katalog der Eigenschaften (tests/eigenschaften)

Eigenschaften sind Gesetze, die ohne Sollwert gelten. Sie laufen über die Python-Fassung (`run.py`); R und Julia rechnen
über denselben Kern und sind über die Gleichlauf-Tests an Python gebunden. Jede Eigenschaft hat einen Beleg: Hilfe
(Docstring der Funktion), Vorschrift (Gesetz, Rechenregel der Hilfe), Literatur (`LITERATUR.md`), die Strategie nach
Stufe 1 (Abschnitt 5.2: Abschneiden, Skalierung, Grenzfälle, Vertauschung, Bilanz, Zielerreichung; 5.3: Störungstest)
oder die Abnahme eines Bündels im Bündelplan der Stufe 2. Gesetze ohne Beleg stehen je Gruppe unter „Ohne Gesetz“ und
werden nicht umgesetzt.

Spalten:

- **id** `<Buchstabe>-<Nr>[Zusatz]`; der Buchstabe nennt die Gruppe.
- **gilt** `heute` (muss heute gelten; verletzt = VERSTOSS) oder `erwartet` (heute bekannt verletzt; Verweis auf Bündel
  und Frage bzw. Phase, die es beheben). In Gruppen, die noch nicht umgesetzt sind, ist `gilt` der Planstand: Wer die
  Gruppe umsetzt, prüft ihn. Eine `heute`-Eigenschaft, die verletzt ist, wird nicht aufgeweicht, sondern als Frage
  gemeldet; eine `erwartet`-Eigenschaft, die erfüllt ist, meldet `run.py` als BEHOBEN.
- **Feldart** je verglichenem Feld: `gleich` (bitgenau), `toleranz` (Schranke fest oder c·κ·eps mit κ aus der Aufgabe,
  Bezug element/feld/eins), `optimum` (Zielfunktionswert statt Argument, Gleichstand zulässig; Bezug eins oder
  element).
- **Funktionen/Bausteine**: exportierte Funktionen und Kernstellen, die die Eigenschaft berührt (für die Kernkarte).

Umgesetzt: alle elf Gruppen, je in einer eigenen Datei (Spalte „Datei“ in der Übersicht).

## Übersicht

| Gruppe | Buchstabe | Datei | Eigenschaften | heute | erwartet | Stand |
|---|---|---|---|---|---|---|
| Engine | E | `_sim_simulation.py` | 32 | 31 | 1 | umgesetzt |
| Steuer und Tarif | T | `steuer.py` | 24 | 24 | 0 | umgesetzt |
| Kalender und Datenaufbereitung | K | `kalender.py` | 20 | 20 | 0 | umgesetzt |
| Signale und Taktik | S | `signale.py` | 19 | 19 | 0 | umgesetzt |
| Indikatoren | I | `indikatoren.py` | 17 | 17 | 0 | umgesetzt |
| Ausgabe, Meldungen und Auswertung | A | `ausgabe.py` | 16 | 13 | 3 | umgesetzt |
| Portfolio | P | `portfolio.py` | 12 | 12 | 0 | umgesetzt |
| Entnahme und Planung | W | `entnahme.py` | 18 | 18 | 0 | umgesetzt |
| Forschung und Überanpassung | O | `forschung.py` | 17 | 17 | 0 | umgesetzt |
| Abhängigkeit und Szenarien | D | `abhaengigkeit.py` | 20 | 20 | 0 | umgesetzt |
| Bootstrap und Modelle | G | `modelle.py` | 18 | 18 | 0 | umgesetzt |
| **gesamt** | | | **213** | **209** | **4** | |

Aufruf und Rahmen: `tests/eigenschaften/run.py` (Kopf der Datei) und `gemeinsam.py` (Feldarten, Daten, Abschneiden,
Skalieren, Vertauschen, Stören, κ-Helfer, Bilanz).

## E – Engine (`_sim_simulation.py`, umgesetzt)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| E-01 | Die Drawdowns bis Tag t ändern sich nicht, wenn die Daten nach t entfernt werden, auch wenn der erste Sparplan-Zufluss erst nach t kommt. | Strategie 5.2 (Abschneidetest); Hilfe simulation(), Feld drawdowns | heute | drawdowns: gleich | evaluate |
| E-02 | Werden die Daten nach Tag t entfernt, bleiben worth, twr_index, invested, drawdowns und report bis zum Vortag von t bitgleich (Termine, Signale, Steuer, Kosten, Ereignisse). | Strategie 5.2 (Abschneidetest) | heute | reihen: gleich | Engine::run_days, prepare, sched_of, evaluate |
| E-03 | Werden die Kurse nach Tag t geändert, bleiben worth, twr_index, invested, drawdowns und report bis zum Vortag von t bitgleich. | Strategie 5.2 (Abschneidetest: Daten nach t geändert) | heute | reihen: gleich | Engine::run_days, evaluate |
| E-04 | Alle Geldbeträge (Startwert, Sparrate, Gebühren einschließlich Depotgebühr, Freibeträge) mal 2^k skalieren worth, invested und Steuern genau mit 2^k; Renditen und Drawdowns bleiben bitgleich. | Strategie 5.2 (Skalierung: Beträge mal Konstante, feste Beträge mitskaliert) | erwartet (Phase 2a (feste Schwelle 0,005 EUR bei Zahlung der Depotgebühr; Kernvertrag Regel 7, benannte relative Schwellen)) | skaliert: gleich | Engine::day_custody, Engine::pay_one |
| E-05 | Ohne Depotgebühr skalieren alle Geldbeträge (Startwert, Sparrate, Order- und Sparplangebühr, Sparer-Pauschbetrag, Freigrenze) mal 2^k worth, invested und Steuern genau mit 2^k; Renditen und Drawdowns bleiben bitgleich. | Strategie 5.2 (Skalierung); Hilfe Bausteine: keine Cent-Rundung der Abgeltungsteuer | heute | skaliert: gleich | slk_sim_engine.h:Engine, evaluate |
| E-06 | Alle Geldbeträge mal 3 (keine Zweierpotenz) skalieren worth und invested mit 3 bis auf Rundung (Schranke c·κ·eps, κ = Zahl der Tage). | Strategie 5.2 (Skalierung) | heute | skaliert: toleranz(8·κ·eps, feld) | slk_sim_engine.h:Engine, evaluate |
| E-07 | Kurse je Anlage mal 2^k (Bruchteile erlaubt, ohne Splits) lassen worth, twr_index, drawdowns, report und Steuern bitgleich. | Strategie 5.2 (Skalierung: Kurse mal Konstante lassen Renditen und Gewichte gleich) | heute | werte: gleich | Engine::market_update, Engine::perform_buy |
| E-08 | Kurse je Anlage mal beliebige Konstante lassen worth, twr_index und report bis auf Rundung gleich (Schranke c·κ·eps, κ = Zahl der Tage). | Strategie 5.2 (Skalierung) | heute | werte: toleranz(8·κ·eps, feld) | Engine::market_update, Engine::perform_buy |
| E-09 | Automatische Splits ändern keinen Wert: worth und twr_index mit split_rule gleich ohne, bis auf Rundung (Bruchteile erlaubt). | Hilfe split_rule (Bestand, Lots und Kurshistorie werden umgerechnet) | heute | werte: toleranz(16·κ·eps, feld) | Engine::day_split, Engine::asset_split |
| E-10 | Ohne Kosten, Steuer und Sparplan folgt eine einzelne Anlage dem Kurs: worth = start_value · P_t / P_0 und twr_index = P_t / P_0 (reine Verzinsung). | Strategie 5.2 (Grenzfälle: Kosten und Steuer null ergibt reine Verzinsung) | heute | verlauf: toleranz(4·κ·eps, element) | Engine::market_update, evaluate |
| E-11 | Eine zusätzliche Kursspalte in data, die keine Anlage der Strategie ist, ändert nichts. | Strategie 5.2 (Grenzfälle: eine Anlage mit Gewicht null ändert nichts; Gewicht 0 lehnt asset_config ab, geprüft wird daher die ungenutzte Spalte) | heute | reihen: gleich | prepare, Engine::run_days |
| E-12 | Kosten null wirken wie keine Kosten: sim_costs(order_fee = 0, dca_fee = 0, custody_fee = 0) gibt dasselbe Ergebnis wie costs = None. | Strategie 5.2 (Grenzfälle); Hilfe simulation(costs = None: keine Kosten) | heute | ergebnis: gleich | Engine::fee_amount |
| E-13 | Steuer null wirkt wie keine Steuer: tax_profile(rate = 0) gibt dieselben Werte wie tax = None (bis auf Rundung). | Strategie 5.2 (Grenzfälle: Kosten und Steuer gleich null) | heute | ergebnis: toleranz(4·κ·eps, feld) | Engine::pay_tax, Engine::settle_vp |
| E-14 | Die Reihenfolge der Anlagen in strategy und data ändert nur die Reihenfolge der Ausgabe: worth, twr_index und report je Anlage bleiben bis auf Rundung gleich (ohne Steuer). | Strategie 5.2 (Vertauschung) | heute | werte: toleranz(8·κ·eps, feld) | Engine::pay_order, Engine::day_rebalance |
| E-15 | Die Reihenfolge der Spalten in data (bei gleicher strategy) ändert nichts; Kursspalten werden über den Namen gefunden. | Hilfe simulation(data: je eine Kursspalte pro Asset, Name wie in strategy) | heute | ergebnis: gleich | prepare |
| E-16 | Bei konstanten Kursen geht kein Geld verloren: Endwert + gezahlte Gebühren = Startwert + Einzahlungen (Order-, Sparplan- und Depotgebühr, Steuer ohne Gewinn null). | Strategie 5.2 (Bilanz: Einzahlungen, Kosten, Steuern und Endwert gehen auf); Hilfe simulation(fees_paid) | heute | bilanz: toleranz(8·κ·eps, element) | Engine::fee_amount, Engine::day_custody, Engine::dca_flows |
| E-17 | Der Depotwert ist die Summe der Anlagen: worth = Σ report.total, report.total = report.worth + report.money, invested = start_value + kumulierte Zuflüsse aus report.flows. | Hilfe simulation() (Felder worth, invested, report) | heute | bilanz: toleranz(8·κ·eps, feld) | Engine::total_report, Engine::dca_flows |
| E-18 | Mit Sparplan erfüllt cagr die XIRR-Gleichung S(1+r)^T + Σ F_i (1+r)^(T−t_i) = W_n (Jahre = Kalendertage/365,25, S = start_value plus Rate am Starttag). | Hilfe simulation(), Feld cagr | heute | xirr: toleranz(64·κ·eps, element) | xirr |
| E-19 | Kennzahlen passen zu den Reihen: max_drawdown = größter Drawdown der echten Handelstage, ohne Zuflüsse cagr = (W_n/S)^(1/T) − 1 und ulcer_index = Wurzel des mittleren quadrierten Drawdowns. | Hilfe simulation(), Felder cagr, drawdowns, statistics | heute | kennzahl: toleranz(64·κ·eps, element) | evaluate |
| E-20 | Mit liquidate = TRUE hält am letzten Tag keine Anlage mehr Bestand (report.worth = 0). | Hilfe simulation(liquidate) | heute | bestand: gleich | Engine::day_liquidate |
| E-21 | Ohne Bruchteile (fractions = FALSE) hält jede Anlage nur ganze Stücke (offene Lots). | Hilfe simulation(fractions) | heute | stuecke: gleich | Engine::calculate_sell_count, Engine::pay_one |
| E-22 | Nach einem Rebalancing ohne Steuer und Kosten stimmen die Ist-Gewichte am Rebalancing-Tag mit den Zielgewichten überein. | Strategie 5.2 (Zielerreichung) | heute | gewicht: toleranz(16·κ·eps, eins) | Engine::day_rebalance |
| E-23 | Nach einem Rebalancing mit Steuer (Gewinne, Teilfreistellung) stimmen die Ist-Gewichte am Rebalancing-Tag mit den Zielgewichten überein. | Strategie 5.2 (Zielerreichung, Abnahme für S-3) | heute | gewicht: toleranz(16·κ·eps, eins) | Engine::day_rebalance, Engine::reb_fixpoint, Engine::bt_add |
| E-24 | Handelstagsdaten und dieselben Daten als Kalendertabelle aus series_align() (mit filled) geben dasselbe Ergebnis an den echten Handelstagen und dieselben Kennzahlen. | Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform) | heute | ergebnis: toleranz(8·κ·eps, feld) | dates_flags, sched_of, evaluate |
| E-25 | Eine Kalendertabelle ohne Attribut filled gibt dasselbe Ergebnis wie mit filled (Wochenenden und Feiertage werden erkannt). | Bündelplan B1, Abnahme (gleiches Ergebnis für Kalendertabelle mit und ohne filled) | heute | kennzahl: toleranz(8·κ·eps, element) | dates_flags |
| E-26 | Ein Tag mit Kauf- und Verkaufssignal zugleich ändert den Signalzustand nicht (wirkt wie ein Tag ohne Signal). | Hilfe signal_state (beide TRUE ändern den Zustand nicht); Bündelplan B3, Abnahme | heute | ergebnis: gleich | Engine::buy_signal, Engine::sell_signal, Engine::day_trade |
| E-27 | Störungstest: Kurse relativ um 1e-13 gestört ändern worth, twr_index und die Kennzahlen nur im Rahmen der Störung (Schranke c·κ·1e-13, mindestens 1e-12). | Strategie 5.3 (Störungstest) | heute | streuung: toleranz(1·κ·eps, feld) | slk_sim_engine.h:Engine, evaluate |
| E-28 | Derselbe Aufruf zweimal gibt bitgleiche Ergebnisse. | Strategie 5.1 (Reliabilität: bei gleicher Lage dasselbe Ergebnis) | heute | ergebnis: gleich | slk_sim_engine.h:Engine |
| E-29 | Die Reihenfolge der Anlagen ändert auch mit Steuer (Rebalancing, Sparer-Pauschbetrag, Teilfreistellung) weder worth noch die Steuern. | Strategie 5.2 (Vertauschung); Hilfe simulation() (Verteilung der Vorabpauschale unabhängig von der Reihenfolge in strategy) | heute | werte: toleranz(8·κ·eps, feld) | Engine::day_rebalance, Engine::reb_fixpoint, Engine::bt_add |
| E-30 | Auch wenn Anlagen an verschiedenen Tagen handeln (wartendes Geld bis zum eigenen Handelstag) geht die Bilanz auf: bei konstanten Kursen Endwert + Gebühren + Steuern = Startwert + Einzahlungen, worth = Σ report.total, report.total = report.worth + report.money. | Bündelplan B3, Abnahme (Bilanz geht auf, auch mit wartendem Geld) | heute | bilanz: toleranz(8·κ·eps, feld) | Engine::day_pending, Engine::day_rebalance, Engine::day_trade, prepare |
| E-31 | Handeln alle Anlagen an denselben Tagen, ändert die Verschiebung je Anlage nichts: Zeilen, an denen alle Kurse fehlen (gemeinsame Feiertage), geben dasselbe Ergebnis wie dieselben Daten ohne diese Zeilen. | Bündelplan B3, Abnahme (bei gleichen Kalendern ändert KAL-3 nichts) | heute | ergebnis: gleich | prepare, Engine::day_pending |
| E-32 | Geldzins 0 wirkt wie kein Geldzins: simulation(cash_rate = 0) gibt dieselben Werte wie ohne Angabe, auch mit verschiedenen Handelstagen je Anlage. | Bündelplan B3, Abnahme (E-CASH mit Standard 0 ändert nichts) | heute | ergebnis: gleich | Engine::accrue, Engine::batch_market_update |

**Ohne Gesetz (nicht umgesetzt):**

- Eine Anlage mit Zielgewicht 0 (Strategie 5.2): asset_config verlangt share > 0; geprüft wird stattdessen die ungenutzte Kursspalte (E-11).
- Höhere Ordergebühr gibt keinen höheren Endwert: ohne Beleg in Hilfe oder Strategie.
- Zielerreichung des Rebalancings mit Spread oder Gebühren (ohne Steuer): ohne Beleg; die Strategie nennt nur die Steuer (E-23).
- Abschneidetest am letzten Tag des gekürzten Laufs: Liquidation, Abrechnung „als begänne das Folgejahr“ und anteilige Depotgebühr gelten laut Hilfe am letzten Tag; verglichen wird bis zum Vortag.

## T – Steuer und Tarif (`steuer.py`, umgesetzt)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| T-01 | Die Einkommensteuer ist 0 bis unter den Beginn der zweiten Tarifzone (Grundfreibetrag), in jedem mitgelieferten Tarif 2000–2026. | Hilfe tax_tariff (Zonen, erste Zone ab 0); § 32a Abs. 1 EStG | heute | est: gleich | slk_sim_tariff.h, research_vec:tariff |
| T-02 | Die Einkommensteuer hängt nur vom auf volle Euro abgerundeten zvE ab und ist ein ganzer Eurobetrag: T(x) = T(⌊x⌋) (Tarife ohne Fremdwährung). | Hilfe tax_tariff (Rechenregeln: x und Ergebnis auf volle Euro abrunden); § 32a Abs. 1 EStG | heute | est: gleich | slk_sim_tariff.h |
| T-03 | Die Einkommensteuer steigt mit dem zvE: innerhalb jeder Zone nie fallend, an Zonengrenzen höchstens 1 EUR Sprung nach unten (mitgelieferte Tarife). | Hilfe tax_tariff (Plausibilität: Grenzsteuersatz jeder Zone zwischen 0 und 1; Sprungwarnung über 1 EUR) | heute | anstieg: gleich | slk_sim_tariff.h |
| T-04 | Die Einkommensteuer übersteigt weder das zvE noch Spitzensteuersatz mal zvE: 0 ≤ T(x) ≤ s_max · x. | Hilfe tax_tariff (Plausibilität T(x) ≤ x; Grenzsteuersatz höchstens der der letzten Zone) | heute | grenze: gleich | slk_sim_tariff.h |
| T-05 | Soli: 0 bis zur Freigrenze, sonst min(Satz·E, Milderungssatz·(E − Freigrenze)) auf Cent abgerundet; nie über Satz·E. | Hilfe tax_tariff (Rechenregeln Soli S(E)); §§ 3, 4 SolZG | heute | soli: toleranz(1e-09, eins) | slk_sim_tariff.h |
| T-06 | Durchschnittssteuersatz = ESt / zvE und Grenzsteuersatz zwischen 0 und 100 %. | Hilfe tax_tariff_compare (Spalten avg_rate, marginal_rate); Hilfe tax_tariff (print) | heute | satz: toleranz(1e-12, eins) | research_vec:tariff |
| T-07 | Vertauschung: tax_tariff_compare(y, x) tauscht Spalte 1 und 2 von tax_tariff_compare(x, y) und kehrt das Vorzeichen der Differenz um. | Strategie 5.2 (Vertauschung); Hilfe tax_tariff_compare (tax_diff = tax_2 − tax_1) | heute | tabelle: gleich | research_vec:tariff |
| T-08 | Bilanz: Wird nur am letzten Tag liquidiert (keine Vorabpauschale), ist Endwert ohne Steuer − Endwert mit Steuer = gezahlte Steuer (Abgeltungsteuer und § 23). | Strategie 5.2 (Bilanz); Hilfe simulation(liquidate, tax_report$total_taxes_paid) | heute | bilanz: toleranz(16·κ·eps, eins) | Engine::day_liquidate, Engine::pay_tax, Engine::settle_p23 |
| T-09 | Die Abgeltungsteuer eines Verkaufsgewinns ist linear im Satz: Satz 2r gibt die doppelte Steuer von Satz r (ohne Pauschbetrag). | Hilfe simulation(open_lots: steuerpflichtiger Gewinn, danach Abgeltungsteuer); Hilfe tax_profile(rate) | heute | steuer: toleranz(8·κ·eps, eins) | Engine::pay_tax |
| T-10 | Teilfreistellung f mindert die Steuer eines Fondsgewinns auf (1 − f/100) der Steuer ohne Teilfreistellung (ohne Pauschbetrag und Vorabpauschale). | Hilfe simulation(open_lots: steuerpflichtig (G − VP) · (1 − asset_bonus/100)); § 20 InvStG | heute | steuer: toleranz(8·κ·eps, eins) | Engine::pay_tax |
| T-11 | Sparer-Pauschbetrag: genutzt wird höchstens der jährliche Betrag je Jahr, und die Ersparnis ist genutzter Pauschbetrag mal Steuersatz. | Hilfe simulation(tax_report: sparer_pauschbetrag_used, sparer_pauschbetrag_tax_saved); Hilfe tax_profile(sparer_pauschbetrag) | heute | pauschbetrag: toleranz(16·κ·eps, eins) | Engine::pay_tax, Engine::year_change |
| T-12 | Basiszins 0 oder negativ wirkt wie kein Basiszins (keine Vorabpauschale). | Hilfe tax_profile(base_rate: negativ erlaubt und wie 0 behandelt); Hilfe simulation(Vorabpauschale VP = Bestand · max(0, min(P_A · 0,7 · Basiszins, P_E − P_A))) | heute | ergebnis: gleich | Engine::day_assess_vp, Engine::settle_vp |
| T-13 | Ohne Wertzuwachs im Kalenderjahr keine Vorabpauschale: bei in jedem Jahr fallendem Kurs zahlt Buy-and-Hold keine Steuer. | Hilfe simulation(Vorabpauschale: max(0, min(…, P_E − P_A))) | heute | steuer: gleich | Engine::day_assess_vp |
| T-14 | § 23: Ein Gewinn aus einem Verkauf mehr als ein Jahr nach dem Kauf ist steuerfrei; unter der Freigrenze ist der Jahressaldo steuerfrei. | Hilfe simulation(open_lots: private_sale nur innerhalb eines Jahres); Hilfe tax_profile(private_sale_threshold: Freigrenze § 23 Abs. 3 Satz 5 EStG) | heute | steuer: gleich | Engine::settle_p23 |
| T-15 | Günstigerprüfung: je Jahr ist guenstiger genau dann wahr, wenn die Belastung mit Prüfung kleiner ist, und die Abrechnung trägt die kleinere Belastung (settlement + abgeltung_burden). | Hilfe simulation(Einkommensteuertarif, § 32d Abs. 6 EStG; tariff_years) | heute | pruefung: gleich, belastung: toleranz(1e-09, eins) | Engine::settle_gp, Engine::tariff_book |
| T-16 | Die Vorabpauschale mehrerer Fonds am selben Tag wird unabhängig von der Reihenfolge der Anlagen verrechnet (Buy-and-Hold, Zwangsverkäufe ohne Verlust und ohne Pauschbetrag). | Hilfe simulation(Steuer und Pauschbetrag anteilig, unabhängig von ihrer Reihenfolge in strategy) | heute | werte: toleranz(8·κ·eps, feld) | Engine::settle_vp, Engine::vp_taxes |
| T-17 | Alle Geldbeträge einschließlich Sparer-Pauschbetrag und § 23-Freigrenze mal 2^k skalieren Steuern, genutzten Pauschbetrag und Verlustvorträge genau mit 2^k. | Strategie 5.2 (Skalierung, feste Beträge mitskaliert); Hilfe Bausteine (keine Cent-Rundung der Abgeltungsteuer) | heute | skaliert: gleich | Engine::pay_tax, Engine::settle_p23 |
| T-18 | Die gezahlten Steuern abzüglich Erstattungen sind nie negativ (Erstattung nur für zuvor im Jahr versteuerte Gewinne), auch bei Verlusten. | Hilfe simulation(tax_report$total_taxes_paid; § 20-Erstattung bei Verlust nach versteuerten Gewinnen) | heute | steuer: gleich | Engine::year_change, Engine::refund_weights |
| T-19 | Mit Ernte (harvest_rule) wird der Sparer-Pauschbetrag mindestens so weit genutzt wie ohne (ohne Kosten). | Hilfe tax_profile(harvest: Gewinne bis zum freien Sparer-Pauschbetrag realisieren und wieder anlegen) | heute | pauschbetrag: gleich | Engine::harvest_group, Engine::day_harvest |
| T-20 | Übersteigen schon die Ordergebühren von Verkauf und Rückkauf die größtmögliche Ersparnis (Steuersatz × Sparer-Pauschbetrag), wird nicht geerntet: Ergebnis gleich wie ohne harvest_rule. | Bündelplan B3, Abnahme (Ernteregel Steuersatz × Gewinn > Spread + Gebühren) | heute | ergebnis: gleich | Engine::harvest_group |
| T-21 | Kirchensteuer 0 wirkt wie der Standard; mit Kirchensteuer k ist der Satz der Abgeltungsteuer 25 %/(1 + 0,25 k) mal (1 + 5,5 % + k) und die Steuer eines Gewinns entsprechend. | Hilfe tax_profile(church_tax: § 32d Abs. 1 EStG, z. B. 27,99 % bei 9 %) | heute | steuer: toleranz(16·κ·eps, eins) | Engine::pay_tax |
| T-22 | Störungstest: Kurse relativ um 1e-13 gestört ändern Steuern und Endwert nur im Rahmen der Störung (abseits der Freigrenze). | Strategie 5.3 (Störungstest) | heute | streuung: toleranz(1·κ·eps, element) | Engine::pay_tax, Engine::settle_vp |
| T-23 | Auch mit Sparer-Pauschbetrag und Verlusten hängen Steuern und Endwert nicht von der Reihenfolge der Anlagen ab, wenn mehrere Zwangsverkäufe für die Vorabpauschale am selben Tag anfallen. | Strategie 5.2 (Vertauschung); Hilfe simulation(Verteilung unabhängig von der Reihenfolge in strategy) | heute | werte: toleranz(8·κ·eps, feld) | Engine::pay_vp, Engine::pay_group, Engine::bt_add |
| T-24 | Mit Ernte (harvest_rule) mehrerer Anlagen am selben Tag hängen Steuern, genutzter Pauschbetrag und Endwert nicht von der Reihenfolge der Anlagen ab (Tages-Batch: Raum anteilig nach erntbarem Gewinn). | Festlegung (Tax Harvesting gegen den übrigen Tages-Batch); Hilfe tax_profile(harvest) | heute | werte: toleranz(8·κ·eps, feld) | Engine::harvest_group, Engine::bt_eval |

**Ohne Gesetz (nicht umgesetzt):**

- Durchschnittssteuersatz steigt mit dem zvE: wegen der Rundung auf volle Euro zwischen zwei Euro-Schritten nicht monoton; ohne Gesetz.
- Günstigerprüfung senkt total_taxes_paid über die ganze Laufzeit: Erstattungen werden wieder angelegt (Pfadabhängigkeit); geprüft wird die Jahresregel (T-15).
- Ernte mit Kosten erhöht den Endwert ohne Liquidation: latente Steuern erscheinen nicht im Endwert; ohne Gesetz (T-20 prüft den Fall, in dem nicht geerntet werden darf).

## K – Kalender und Datenaufbereitung (`kalender.py`, geplant)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| K-01 | series_align füllt nur innerhalb der Laufzeit einer Reihe: vor ihrem ersten und nach ihrem letzten vorhandenen Datum bleibt sie NA (range = "all"). | Hilfe series_align (fill: gefüllt wird nur innerhalb der Laufzeit) | heute | gleich (NA-Lage) | series_align; slc_gka_prep.cpp:sl_cal_fill_real |
| K-02 | series_align lässt echte Werte unverändert, und das Attribut filled ist genau an den Zeilen ohne echten Wert der Quelle wahr. | Hilfe series_align (Returns: filled, True = gefüllter Wert) | heute | gleich | series_align; slc_gka_prep.cpp |
| K-03 | Nie rückwärts füllen: series_align und series_deflate geben keiner Zeile einen Wert, der erst an einem späteren Datum bekannt ist (vor dem ersten bekannten Wert NA). | Bündelplan B1, Abnahme (nie rückwärts füllen); Hilfe series_deflate (vor dem ersten bekannten Wert nicht zurückgefüllt) | heute | gleich | series_align, series_deflate; slc_gka_prep.cpp |
| K-04 | Auch Stufentabellen (fx, rate, yield) wirken nicht vor ihrem ersten Datum. | Bündelplan B1, Abnahme (nie rückwärts füllen) | heute | gleich | series_convert_currency, index_money_market, index_bond, index_currency_hedged |
| K-05 | Abschneidetest series_align_macro: Werte bis Tag t ändern sich nicht, wenn Makrowerte entfernt werden, deren Referenzdatum plus Verzug nach t liegt. | Hilfe series_align_macro (so, wie sie zum jeweiligen Tag bekannt waren); Strategie 5.2 (Abschneidetest) | heute | gleich | series_align_macro; slc_kon_kal.cpp:sl_kal_macro |
| K-06 | Abschneidetest der Handelstagsmaske: series_trading_days bis t ändert sich nicht, wenn Zeilen nach t entfernt werden. | Strategie 5.2 (Abschneidetest) | heute | gleich | series_trading_days; slk_gka_handel.h:trading_mask |
| K-07 | series_deflate: real = nominal · cpi_b / cpi_t, am Bezugsdatum real = nominal; Preisindex mal Konstante ändert die realen Werte nicht. | Hilfe series_deflate (Formel, base_date); Strategie 5.2 (Skalierung) | heute | toleranz(c·κ·eps, element), κ = 4 | series_deflate |
| K-08 | series_convert_currency mit "divide" und danach "multiply" mit demselben Kurs gibt die Ausgangskurse. | Hilfe series_convert_currency (method divide/multiply) | heute | toleranz(c·κ·eps, element), κ = 2 | series_convert_currency |
| K-09 | index_money_market mit Zins 0 und Abschlag 0 bleibt auf dem Startwert; mit festem Zins gilt I_t = I_{t-1}(1 + i/100 · Δt/B). | Hilfe index_money_market (Formel) | heute | gleich (Zins 0); toleranz(c·κ·eps), κ = Zeilen | index_money_market; slc_idx_idx.cpp |
| K-10 | index_total_return ohne Ausschüttung und Rendite ist proportional zum Kurs (Renditen gleich P_t/P_{t-1} − 1). | Hilfe index_total_return (Formel) | heute | toleranz(c·κ·eps, feld), κ = Zeilen | index_total_return; slc_idx_idx.cpp |
| K-11 | series_leverage mit Hebel 1, Zins 0, TER 0 und Spread 0 ist proportional zum Index. | Hilfe series_leverage (MSCI-Formel) | heute | toleranz(c·κ·eps, feld), κ = Zeilen | series_leverage; slc_kon_idx.cpp:sl_idx_leverage |
| K-12 | series_shift_return verschiebt nur das Mittel der Log-Renditen: Streuung und Schiefe bleiben, die geometrische Rendite trifft das Ziel. | Hilfe series_shift_return | heute | toleranz(c·κ·eps, element), κ = Zeilen | series_shift_return |
| K-13 | series_splice: jede Rendite der verketteten Reihe ist die Rendite der Reihe, die laut source an diesem Tag gilt. | Hilfe series_splice (verkettet mit den Renditen der nächsten Reihe; Spalte source) | heute | toleranz(c·κ·eps, element), κ = 4 | series_splice |
| K-14 | Tabellenform: Handelstagsreihe und Kalendertabelle aus series_align (mit filled) geben an den Handelstagen dieselben Indikator- und Signalwerte. | Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform) | heute | gleich | series_align, indicator_*, signal_*; slk_gka_handel.h:trading_mask |
| K-15 | Rohtabelle mit NA am eigenen Feiertag einer Kursspalte gibt dieselben Werte wie die Handelstagsreihe dieser Spalte. | Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform) | heute | gleich | indicator_*, signal_*; slk_gka_handel.h:trading_mask |
| K-16 | series_align_macro ohne Angabe von lag gilt erst nach dem Standardverzug von einem Monat. | Bündelplan B1 (Antwort zu KAL-6: Standard 1 Monat Verzug) | heute | gleich | series_align_macro; slc_kon_kal.cpp:sl_kal_macro |
| K-17 | index_bond mit konstanter Rendite y wächst geometrisch mit y p. a. | Bündelplan B1, Abnahme (geschlossene Lösung E-BOND) | heute | toleranz(1e-12, element) | index_bond; slc_idx_idx.cpp:sl_idx_bond |
| K-18 | Kalendertagsdaten werden an jeder Sonntagszeile erkannt, auch wenn der einzige Sonntag in der ersten Zeile steht: bei trading_days = "auto" ohne filled ist jede Zeile, deren Kurs den Kurs der Vorzeile wiederholt, kein Handelstag. | Hilfe indicator_ma (Kalendertagsdaten = mindestens eine Zeile auf einem Sonntag) | heute | maske: gleich | series_trading_days; slk_gka_handel.h:trading_mask |
| K-19 | Zeile ohne Kurs (NA, NaN) ist bei einer Tabelle in keinem Modus ein Handelstag; bei Handelstagsdaten und Kalendertabelle mit filled bleiben die übrigen Zeilen, wie sie mit Kurs wären. | Bündelplan B1 (Antwort zu KAL-2) | heute | maske: gleich | series_trading_days; slk_gka_handel.h:trading_mask |
| K-20 | Eine Spalte mit der Rolle "stufe" gibt in einer Kalendertabelle und in der Tabelle nur der Handelstage (Mo bis Fr) an den Handelstagen dieselben Indikatorwerte und Signale (Fenster und lag in Kalendertagen; beide beginnen an einem Montag, neue Werte nur an Werktagen); Lücken (NA) in der Handelstagstabelle (an Zeilen ohne neuen Wert) halten den Vorwert. | Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform); Antwort zu KAL-7 (Kalendertage) | heute | gleich | indicator_ma, signal_threshold, slc_gka_kal.cpp:sl_kal_raster, slc_gka_kal.cpp:sl_kal_spalte |

**Ohne Gesetz (nicht umgesetzt):**

- Füllung über series_splice vor dem Start der ersten Reihe: Die Hilfe beschreibt die Rückwärtsverkettung als gewollt; kein Gesetz „nie rückwärts“ für diese Funktion.
- Annualisierung mit ppy aus der ganzen Reihe (Abschneidetest): erklärte Ausnahme (KAL-8), nicht geprüft.

## S – Signale und Taktik (`signale.py`, geplant)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| S-01 | Abschneidetest: buy und sell bis Tag t ändern sich nicht, wenn die Daten nach t entfernt werden (signal_sma, signal_ema, signal_momentum, signal_drawdown, signal_cross, signal_threshold; signal_volatility mit festem ppy). | Strategie 5.2 (Abschneidetest) | heute | gleich | signal_*; slc_ind_sig.cpp:sl_sig_* |
| S-02 | Kurse mal 2^k lassen die Signale bitgleich (Signale ohne Preiseinheit im Ergebnis). | Bündelplan B4, Abnahme (Kurse mal Konstante lassen Signale gleich); Strategie 5.2 (Skalierung) | heute | gleich | signal_*; slc_ind_sig.cpp |
| S-03 | Störungstest auf konstantem Kurs: Signale hängen nicht von der Rundung ab (Gleichstand innerhalb der Toleranz hält den Zustand). | Bündelplan B4, Abnahme (Störungstest, KON-2) | heute | gleich | signal_sma, signal_ema, signal_cross; slc_ind_sig.cpp |
| S-04 | signal_state: Zeilen mit beiden Signalen FALSE oder beiden TRUE ändern den Zustand nicht. | Hilfe signal_state | heute | gleich | signal_state |
| S-05 | signal_combine: "and" kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft; "or" umgekehrt. | Hilfe signal_combine | heute | gleich | signal_combine |
| S-06 | signal_combine: die Reihenfolge der Signale ändert das Ergebnis nicht. | Strategie 5.2 (Vertauschung); Hilfe signal_combine | heute | gleich | signal_combine |
| S-07 | signal_threshold: Gleichheit mit der Kaufschwelle kauft, Gleichheit mit der Verkaufsschwelle verkauft nicht. | Hilfe signal_threshold | heute | gleich | signal_threshold; slk_ind_signal.h |
| S-08 | signal_cross mit y ≥ 0 rechnet wie signal_crossover (y · (1 ± band/100)). | Hilfe signal_cross | heute | gleich | signal_cross, signal_crossover |
| S-09 | tactical_blend: Gewichte je Zeile nicht negativ mit Summe 1; die Reihenfolge der Gewichtsreihen (mit ihren Anteilen) ändert nichts. | Hilfe tactical_blend (Σ shares_k w_k, normiert); Strategie 5.2 (Vertauschung) | heute | toleranz(c·κ·eps, eins), κ = Reihen | tactical_blend |
| S-10 | tactical_glidepath: vor start gilt from, nach end gilt to, dazwischen (1 − p) · from + p · to. | Hilfe tactical_glidepath | heute | toleranz(c·κ·eps, eins), κ = 4 | tactical_glidepath |
| S-11 | tactical_rotation: Gewichte nicht negativ mit Summe 1; Abschneidetest: die Gewichte bis zu einem Termin hängen nicht von späteren Daten ab. | Hilfe tactical_rotation (Entscheidung am Periodenende); Strategie 5.2 (Abschneidetest) | heute | gleich | tactical_rotation, momentum_score; slc_tak_tac.cpp:sl_tac_weights |
| S-12 | tactical_target_volatility: der Risikoanteil ist min(max_exposure, (target/100)/vol) und nie größer als max_exposure. | Hilfe tactical_target_volatility | heute | toleranz(c·κ·eps, eins), κ = Fenster | tactical_target_volatility; slc_tak_tac.cpp:sl_tac_risk_vol |
| S-13 | Zielvolatilität mit sicherer Anlage: ppy und Volatilität kommen aus den Handelstagen der Risikoanlagen, unabhängig davon, wie lange das Depot ganz in der sicheren Anlage liegt. | Bündelplan B4, Abnahme (E-TAKT); Antwort zu KAL-8 (Tage aus den Risikoanlagen) | heute | toleranz(c·κ·eps, element) | tactical_target_volatility; slc_tak_tac.cpp:sl_tac_exposure_tv |
| S-14 | tactical_simulation ohne Steuer und Kosten: nach jedem Wechseltermin stimmen die Ist-Gewichte mit den Zielgewichten überein. | Strategie 5.2 (Zielerreichung); Hilfe tactical_simulation | heute | toleranz(c·κ·eps, eins), κ = 1 | tactical_simulation, simulation; slk_sim_engine.h:Engine::day_rebalance |
| S-15 | tactical_rules: die erste zutreffende Regel gewinnt; zwei Regeln, die sich ausschließen, dürfen getauscht werden. | Hilfe tactical_rules | heute | gleich | tactical_rules |
| S-16 | rebalance_trigger "abs_leverage": Auslöser genau dann, wenn \|Zielhebel − zuletzt gehaltener Hebel\| > threshold. | Hilfe rebalance_trigger; Bündelplan B4, Abnahme (Auslöser nach der Regel) | heute | gleich | rebalance_trigger; slc_sim_chk.cpp:sl_trig_run |
| S-17 | momentum_score mit weights = (3, 1, 0,5, 0,25) zu lookbacks (1, 3, 6, 12) gleicht "13612w" bis auf Rundung. | Hilfe momentum_score | heute | toleranz(c·κ·eps, element), κ = 4 | momentum_score |
| S-18 | lag = 0 gibt einen Hinweis und dieselben Zahlen wie heute. | Bündelplan B4, Abnahme (E-LAG) | heute | gleich (Zahlen); Meldung vorhanden | signal_* |
| S-19 | Zielvolatilität mit scope = "portfolio": der Risikoteil des Depots ist gleich exposure, an den Terminen unter max_exposure gilt exposure · vol = target/100; der Standard scope = "risky" bleibt bitgleich (Risikoteil exposure · Summe der Risikogewichte). | Bündelplan B4, Abnahme (Schalter aus E-TAKT trifft das Ziel im Depot, der Standard bleibt gleich); Hilfe tactical_target_volatility | heute | toleranz(c·κ·eps, eins), κ = 4; Standard gleich | tactical_target_volatility; slc_tak_tac.cpp:sl_tac_risk_weights |

**Ohne Gesetz (nicht umgesetzt):**

- Signale mal beliebige (nicht 2^k) Konstante bitgleich: an Gleichständen kann die Rundung kippen; Gesetz nur mit Toleranz (S-03).

## I – Indikatoren (`indikatoren.py`, geplant)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| I-01 | Abschneidetest: Indikatorwerte bis Tag t ändern sich nicht, wenn die Daten nach t entfernt werden (fester ppy, wo annualisiert). | Strategie 5.2 (Abschneidetest); erklärte Ausnahme ppy aus der ganzen Reihe (KAL-8) | heute | gleich | indicator_*; slk_ind_core.h |
| I-02 | Kurse mal 2^k: Indikatoren ohne Preiseinheit (RSI, Stochastik, %B, ROC, Volatilität der Log-Renditen, Drawdown-Tiefe) bleiben bitgleich, solche mit Preiseinheit (Mittel, Bänder, ATR) skalieren genau mit 2^k. | Strategie 5.2 (Skalierung) | heute | gleich | indicator_* |
| I-03 | Kurse mal beliebige Konstante: wie I-02 bis auf Rundung. | Strategie 5.2 (Skalierung) | heute | toleranz(c·κ·eps, feld), κ = Fenster | indicator_* |
| I-04 | Rechnung nur auf Handelstagen, an den übrigen Zeilen der Vorwert. | Hilfe indicator_ma (Eingabe, trading) | heute | gleich | indicator_*, series_trading_days; slk_gka_handel.h:trading_mask |
| I-05 | Rohtabelle mit NA am eigenen Feiertag gibt an den Handelstagen dieselben Werte wie die Handelstagsreihe. | Bündelplan B1, Abnahme (Tabellenform) | heute | gleich | indicator_*; slk_gka_handel.h:trading_mask_gemeinsam |
| I-06 | indicator_rolling: "mean" = "sum" / n Bit für Bit, "range" = "max" − "min". | Hilfe indicator_rolling | heute | gleich | indicator_rolling; slk_ind_roll.h |
| I-07 | indicator_correlation: Werte in [−1, 1], konstante Reihe im Fenster NA, cor(x, y) = cor(y, x). | Hilfe indicator_correlation; Strategie 5.2 (Vertauschung) | heute | toleranz(c·κ·eps, eins), κ = Fenster | indicator_correlation; slk_ind_stat.h |
| I-08 | Wertebereiche: RSI und Stochastik %K, %D in [0, 100], Williams %R in [−100, 0], CMO in [−100, 100], Drawdown-Tiefe ≤ 0. | Hilfe indicator_rsi, indicator_stochastic, indicator_drawdown | heute | gleich (Bedingung) | indicator_rsi, indicator_stochastic, indicator_drawdown; slk_ind_mom.h |
| I-09 | indicator_ma "wilder" gleicht "ema" mit lambda = 1 − 1/n. | Hilfe indicator_ma | heute | gleich | indicator_ma; slk_ind_rec.h |
| I-10 | indicator_quantile: "median" und "quantile" mit prob = 0,5 (Art 7) stimmen bis auf Rundung überein. | Hilfe indicator_quantile | heute | toleranz(c·κ·eps, element), κ = 2 | indicator_quantile |
| I-11 | RSI und Stochastik im flachen Abschnitt übernehmen den Vortageswert. | Bündelplan B4, Abnahme (Sollwert KON-5) | heute | gleich | indicator_rsi, indicator_stochastic; slk_ind_mom.h:ind_wilder_paar, ind_stoch_k |
| I-12 | Störungstest auf konstantem Kurs: RSI, Stochastik und %B hängen nicht an der Rundung (RSI nach Ehlers bis auf die Kondition der gerundeten skalierten Kurse). | Bündelplan B4, Abnahme (Störungstest) | heute | toleranz(1e-12, eins); Ehlers toleranz(c = 16, feld) mit κ | indicator_rsi, indicator_stochastic, indicator_bands |
| I-13 | Störungstest: Kurse relativ um 1e-13 gestört ändern die Indikatoren höchstens um c·κ·1e-13, κ = kappa_schaetzer im Fenster. | Strategie 5.3 (Störungstest) | heute | toleranz(c·κ·eps, element), κ = kappa_schaetzer | indicator_* |
| I-14 | Vertauschung: bei mehreren Kursspalten hängt das Ergebnis je Spalte nicht von der Spaltenreihenfolge ab. | Strategie 5.2 (Vertauschung) | heute | gleich | indicator_* |
| I-15 | Wiederholung: derselbe Aufruf zweimal gibt bitgleiche Werte (auch über die Vorkompilierung der Indikatortabelle). | Strategie 5.1 (Reliabilität) | heute | gleich | indicator_*; core/indikatoren.tsv |
| I-16 | Perioden je Jahr aus den Handelstagen: ppy = (N − 1) / Spanne in Jahren; bei Spanne 0 oder weniger als zwei Tagen nicht bestimmbar (NaN, nicht Inf). | Hilfe indicator_volatility; Sonderfallliste 4.7 | heute | ppy: toleranz(4·eps, element) | slk_gka_handel.h:ppy_aus_tagen, slc_gka_kal.cpp:sl_kal_ppy |
| I-17 | indicator_roc mit accel (Zeilen): accel = None ändert nichts, A = M − M(t − k) Bit für Bit, geglättet erster Wert in Zeile n + k + s. | Hilfe indicator_roc (Beschleunigung) | heute | gleich | indicator_roc; slk_ind_mom.h:ind_roc_accel |

**Ohne Gesetz (nicht umgesetzt):**

- Abschneidetest mit ppy = None (ppy aus der ganzen Reihe): erklärte Ausnahme (KAL-8; nur Hilfe).
- Monotonie gleitender Mittel bei monotonen Kursen: nur für Verfahren mit nicht negativen Gewichten belegt (sma, wma, ema); für hma, tema, zlema ohne Gesetz.

## A – Ausgabe, Meldungen und Auswertung (`ausgabe.py`, geplant)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| A-01 | Wiederholung: print und summary desselben Objekts sind zweimal hintereinander zeichengleich. | Strategie 5.1 (Reliabilität) | heute | gleich | print-/summary-Methoden; core/slc_gfm_rbase_fmt.cpp |
| A-02 | Drucken ändert das Objekt nicht (Felder vorher und nachher bitgleich). | Hilfe summary, plot (generisch, rufen die Methode auf) | heute | gleich | print, summary, plot |
| A-03 | plot: die dargestellten Werte je Panel (data) sind die Felder des Ergebnisses (Wertentwicklung = worth bzw. twr_index, Drawdown = drawdowns). | Hilfe plot (dargestellte Werte je Panel in data) | heute | gleich | plot, export_dashboard; _iau_svg.py |
| A-04 | export_dashboard schreibt dieselbe SVG wie plot(..., file = "….svg") und nur mit Endung .svg. | Hilfe export_dashboard | heute | gleich | export_dashboard |
| A-05 | result_index gibt den gespeicherten twr_index zurück. | Hilfe result_index | heute | gleich | result_index |
| A-06 | result_analysis: Sparplan-Zuflüsse ändern die Renditekennzahlen nicht (Grundlage ist der zeitgewichtete Wertindex). | Hilfe result_analysis | heute | toleranz(c·κ·eps, element), κ = Tage | result_analysis, result_index |
| A-07 | result_heatmap: Kurse mal Konstante ändern die Renditen nicht (verglichen als Wachstumsfaktor (1 + r)^h, weil die Rendite nahe 0 schlecht konditioniert ist). | Strategie 5.2 (Skalierung); Hilfe result_heatmap | heute | toleranz(4·κ·eps, element), κ = kappa_kette(h + 4) je Haltedauer h | result_heatmap |
| A-08 | Jede Meldung an Anwender kommt aus core/meldungen.tsv (kein roher Text der Basissprache). | Bündelplan B0, Abnahme (jede Meldung hat einen Schlüssel) | heute | gleich (Text aus der Tabelle) | _meldungen.py; core/meldungen.tsv |
| A-09 | Python warnt bei jedem Aufruf, nicht nur beim ersten. | Bündelplan B0, Abnahme (WARN-1) | heute | gleich (Zahl der Warnungen) | Warnweg der Hülle; python/src/_ext_slc_hull.h |
| A-10 | Druck unter deutscher Spracheinstellung (LC_NUMERIC de_DE) ist zeichengleich mit dem Druck unter C.UTF-8; ohne SIMLEV_LOCPATH MANGEL. | Bündelplan B9, Abnahme (E-LOCALE); Kernvertrag (gedruckte Ausgaben zeichengleich) | erwartet (B9, Frage E-LOCALE) | gleich | core/slc_gfm_rbase_fmt.cpp; _dsh_dashboard.py |
| A-11 | Grafik läuft unter Python vor 3.13 (ohne math.fma); auf neuerem Python MANGEL. | Bündelplan B9, Abnahme (E-PYVER) | erwartet (B9, Frage E-PYVER) | gleich (läuft) | _iau_svg.py:_fma |
| A-12 | Dashboard: das Fenster der rollierenden Renditen ist wählbar, Standard 1 Jahr. | Bündelplan B9 (Antwort zu E-DASH) | erwartet (B9, Frage E-DASH) | gleich | plot, export_dashboard; _dsh_dashboard.py |
| A-13 | summary(result) zeigt cagr und ttwror wie im Ergebnis (gerundet nach der Druckregel). | Hilfe simulation() (print und summary) | heute | gleich (Text) | summary |
| A-14 | Störungstest: der Druck ist unter einer Störung von 1e-13 zeichengleich, außer bei Zahlen, die näher als die Störung an einer Rundungsgrenze liegen. | Strategie 5.3 (Störungstest: sonst weniger gedruckte Stellen) | heute | gleich (Text) | print-Methoden; core/slc_gfm_rbase_fmt.cpp |
| A-15 | Studien über simulation() geben jede Warnung der inneren Läufe nach der Studie einmal aus, bei n Läufen mit „(n-mal)“, und legen sie mit der Anzahl im Attribut warnings ab. | Bündelplan B0, Abnahme (WARN-1: der Sammler gibt jede Warnung einmal mit Anzahl aus) | heute | gleich | _stu_util._lauf_sammeln, _ueb_util._warnungen_ausgeben; sensitivity_grid, param_search |
| A-16 | Hilfe aus dem Funktionsregister: jede exportierte Funktion hat in jeder ihrer Sprachen Hilfe, die Argumente der Hilfe sind die der Signatur, die Signaturzeile der Julia-Hilfe passt zum Code. | Bündelplan B9, Abnahme (HLP-1) | heute | gleich (keine Befunde) | register/funktionen.tsv; tests/werkzeuge/doku/hilfe.py; core/gen_indikatoren.py |

**Ohne Gesetz (nicht umgesetzt):**

- Zeichengleichheit der Drucke zwischen R, Python und Julia: über Python allein nicht prüfbar (Gleichlauf der Ausgabe-Fälle).

## P – Portfolio (`portfolio.py`, geplant)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| P-01 | portfolio_optimize: Gewichte nicht negativ, Summe 1, innerhalb der Grenzen je Anlage. | Hilfe portfolio_optimize (Long-only, Summe 1, Grenzen) | heute | toleranz(1e-12, eins) | portfolio_optimize; slc_por_pf.cpp, slc_gop_opt.cpp |
| P-02 | Vertauschung der Anlagen: Gewichte werden mit vertauscht, der Zielwert bleibt (Gleichstand zulässig). | Strategie 5.2 (Vertauschung) | heute | optimum(c·κ·eps) | portfolio_optimize |
| P-03 | Kurse je Anlage mal Konstante ändern die Renditen nicht und damit auch nicht den Zielwert. | Strategie 5.2 (Skalierung) | heute | optimum(c·κ·eps) | portfolio_optimize, portfolio_frontier |
| P-04 | portfolio_risk_contributions: die Beiträge summieren sich zum Risiko, Σ RC_i = ρ. | Hilfe portfolio_risk_contributions (Euler-Zerlegung) | heute | toleranz(c·κ·eps, eins), κ = kappa_summe | portfolio_risk_contributions |
| P-04g | ewma, denoise und gerber_a1 heben Eigenwerte unter 1e-12 mal dem größten Eigenwert auf diesen Wert an (ist der größte Eigenwert nicht positiv, auf 1e-12): Renditen mal 1e-4 ändern den Zielwert der Minimum-Varianz-Lösung nicht. | Hilfe portfolio_optimize (cov); Kernvertrag Regel 7 | heute | optimum(c·κ·eps) | portfolio_optimize; slc_por_pf.cpp |
| P-05 | portfolio_frontier: mit fallender Risikoaversion steigen erwartete Rendite und Risiko nicht ab. | Hilfe portfolio_frontier (Problem max μ'w − γ/2 w'Σw; folgt aus der Definition) | heute | toleranz(1e-10, eins) | portfolio_frontier |
| P-06 | portfolio_returns: die Periodenrendite ist Σ w_i r_i der Anlagen (Rebalancing zu Beginn jeder Periode). | Hilfe portfolio_returns | heute | toleranz(c·κ·eps, eins), κ = kappa_summe | portfolio_returns |
| P-07 | portfolio_rolling: Abschneidetest, jede Entscheidung nutzt nur Daten bis zum Entscheidungstag. | Hilfe portfolio_rolling; Strategie 5.2 (Abschneidetest) | heute | gleich | portfolio_rolling |
| P-08 | portfolio_cpcv: Trainings- und Testperioden überschneiden sich nicht, Sperrzone und Embargo liegen dazwischen. | Hilfe portfolio_cpcv; Lopez de Prado 2018 | heute | gleich | portfolio_cpcv |
| P-09 | max_sharpe und max_diversification brechen bei einer Anlage ohne Schwankung mit dem Spaltennamen ab. | Bündelplan B4 (Antwort zu KON-3) | heute | gleich (Abbruch) | portfolio_optimize; slk_por_research.h:opt_weights |
| P-10 | max_sharpe ohne Anlage über dem risikolosen Zins warnt und gibt die Minimum-Varianz-Lösung. | Bündelplan B4 (Antwort zu E-OPT) | heute | optimum(c·κ·eps) | portfolio_optimize |
| P-11 | Störungstest: Renditen relativ um 1e-13 gestört ändern den Zielwert höchstens um c·κ·1e-13 (κ: Kondition der Kovarianz, bei Verfahren mit erwarteter Rendite mal Kondition des Mittels). | Strategie 5.3 (Störungstest) | heute | optimum(kappa_stoerung(κ, 16), element) | portfolio_optimize |

**Ohne Gesetz (nicht umgesetzt):**

- Eindeutigkeit der Gewichte bei Gleichstand: ohne Gesetz; deshalb Feldart optimum.

## W – Entnahme und Planung (`entnahme.py`, geplant)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| W-01 | withdrawal_perfect_rate mit Renditen 0 und Zielvermögen 0 ist 100/n Prozent. | Hilfe withdrawal_perfect_rate (Formel); Suarez, Suarez & Walz 2015 | heute | toleranz(c·κ·eps, element), κ = n | withdrawal_perfect_rate |
| W-02 | Bilanz je Pfad ohne Steuer und Kosten: Endvermögen = Start · Π(1 + r) minus die aufgezinsten Entnahmen. | Strategie 5.2 (Bilanz) | heute | toleranz(c·κ·eps, eins), κ = Perioden | withdrawal_simulation; slk_ent_withdrawal.h:wd_simulate |
| W-03 | Eine höhere konstante Entnahmerate ergibt keine höhere Erfolgsquote. | Hilfe withdrawal_max_rate (Bisektion über die Rate) | heute | gleich (Bedingung) | withdrawal_simulation, withdrawal_rule |
| W-04 | planning_lumpsum_vs_dca bei konstantem Kurs ohne Kosten: kein Unterschied zwischen Einmalanlage und gestrecktem Einstieg. | Strategie 5.2 (Grenzfall); Hilfe planning_lumpsum_vs_dca | heute | toleranz(c·κ·eps, eins), κ = Monate | planning_lumpsum_vs_dca |
| W-05 | Pfadgewichte alle gleich wirken wie keine Gewichte. | Hilfe withdrawal_simulation (gewichtete Kennzahlen); Strategie 5.2 (Grenzfall) | heute | toleranz(c·κ·eps, element), κ = Pfade | withdrawal_simulation |
| W-06 | Vertauschung der Pfade ändert die Kennzahlen nicht. | Strategie 5.2 (Vertauschung) | heute | toleranz(c·κ·eps, element), κ = Pfade | withdrawal_simulation |
| W-07 | Startvermögen, Entnahmen und Zielvermögen mal 2^k (ohne Steuer) skalieren alle Beträge genau mit 2^k; Quoten bleiben gleich. | Strategie 5.2 (Skalierung) | heute | gleich | withdrawal_simulation |
| W-08 | withdrawal_horizon: derselbe Startwert gibt dieselben Laufzeiten. | Hilfe withdrawal_horizon | heute | gleich | withdrawal_horizon |
| W-09 | Basiszins der Entnahme: ändert sich der Basiszins nur nach der ersten Periode des Jahres, bleibt die Steuer gleich. | Bündelplan B5, Abnahme (S-6, § 18 Abs. 4 InvStG) | heute | gleich | withdrawal_simulation; slk_ent_withdrawal.h:wd_simulate |
| W-10 | Gescheiterte Pfade geben ce_spending NA. | Bündelplan B5, Abnahme (E-CE) | heute | gleich | withdrawal_simulation; slk_ent_withdrawal.h:wd_metrics |
| W-11 | Ohne Inflationsangabe sind die Zahlen dieselben wie mit Inflation 0. | Bündelplan B5, Abnahme (E-INFL ändert keine Zahl) | heute | gleich | withdrawal_simulation |
| W-12 | Regel "hebeler": die Entnahme im letzten Planjahr übersteigt das Vermögen nicht. | Bündelplan B5, Abnahme (letztes Planjahr der Regel hebeler) | heute | gleich (Bedingung) | withdrawal_rule; slk_ent_withdrawal.h:rule_amount |
| W-13 | planning_goal: Wahrscheinlichkeiten in [0, 1]; Ziel 0 ohne Auszahlungen erreicht jeder Pfad. | Hilfe planning_goal; Das et al. 2020 | heute | gleich | planning_goal; slk_pla_research.h:goal_dp |
| W-14 | planning_goal: liegt die Obergrenze des Vermögensrasters über Start plus allen Einzahlungen, ändert eine höhere Grenze die Erfolgswahrscheinlichkeit nicht. | Bündelplan B5, Abnahme (Obergrenze des Rasters aus den Zahlungen) | heute | toleranz(1e-6, eins) | planning_goal; slk_pla_research.h:goal_dp |
| W-15 | withdrawal_max_rate für die konstante Regel ohne Steuern und Einkommen gleicht dem Quantil der Perfect Withdrawal Rate (historisch: Minimum über alle Kohorten). | Hilfe withdrawal_max_rate | heute | toleranz(Bisektionsgenauigkeit, element) | withdrawal_max_rate, withdrawal_perfect_rate, withdrawal_cohorts |
| W-16 | Wer genau die Perfect Withdrawal Rate entnimmt, hinterlässt genau das Zielvermögen. | Hilfe withdrawal_perfect_rate (Definition: PWR braucht das Depot genau auf bzw. hinterlässt das Zielvermögen) | heute | toleranz(c·κ·eps, eins), κ = Perioden | withdrawal_perfect_rate, withdrawal_simulation |
| W-17 | sensitivity_leverage mit Hebel 1 ohne Zins und Kosten gibt die Kennzahlen des Index als Buy-and-Hold. | Hilfe sensitivity_leverage, series_leverage | heute | toleranz(c·κ·eps, element), κ = Tage | sensitivity_leverage, series_leverage |
| W-18 | Knock-out eines Hebels wird mit cagr −1 ausgewiesen. | Bündelplan B5, Abnahme (Sollwert E-SENS) | heute | gleich | sensitivity_leverage; slc_kon_idx.cpp:sl_idx_leverage |

**Ohne Gesetz (nicht umgesetzt):**

- Erfolgsquote monoton in der Laufzeit: mit Steuer und Einkommen nicht belegt.

## O – Forschung und Überanpassung (`forschung.py`, geplant)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| O-01 | overfit_pbo: PBO in [0, 1]; Zahl der Aufteilungen binom(S, S/2). | Hilfe overfit_pbo (CSCV); Bailey u. a. 2017 | heute | gleich | overfit_pbo; slk_ueb_research.h:pbo_cscv |
| O-02 | overfit_pbo: die Reihenfolge der Strategien (Spalten) ändert PBO nicht. | Strategie 5.2 (Vertauschung) | heute | gleich | overfit_pbo |
| O-03 | sharpe_probabilistic: Werte in [0, 1], fallend in benchmark. | Hilfe sharpe_probabilistic (PSR = Φ(…)) | heute | gleich (Bedingung) | sharpe_probabilistic |
| O-04 | sharpe_deflated ist nicht größer als die PSR zum Vergleichswert 0 (SR_0 ≥ 0). | Hilfe sharpe_deflated; Bailey & López de Prado 2014 | heute | gleich (Bedingung) | sharpe_deflated |
| O-05 | sharpe_min_track_record: eine höhere Wahrscheinlichkeit verlangt keine kürzere Historie. | Hilfe sharpe_min_track_record (MinTRL-Formel) | heute | gleich (Bedingung) | sharpe_min_track_record |
| O-06 | sharpe_haircut: korrigierte p-Werte sind nicht kleiner als die rohen. | Hilfe sharpe_haircut; Harvey & Liu 2015 | heute | gleich (Bedingung) | sharpe_haircut |
| O-07 | sharpe_test: Vertauschung der beiden Strategien kehrt das Vorzeichen der Differenz um, der p-Wert bleibt. | Strategie 5.2 (Vertauschung); Hilfe sharpe_test | heute | toleranz(c·κ·eps, eins), κ = Perioden | sharpe_test; slk_ueb_research.h:sharpe_delta |
| O-08 | sharpe_test: proportionale Reihen geben p = 1. | Bündelplan B4, Abnahme (Sollwert E-SHARPE) | heute | gleich | sharpe_test |
| O-09 | Sharpe-Funktionen brechen bei sd ≤ 1e-10 ab. | Bündelplan B4 (Antwort zu KON-3: eine Schwelle für alle Sharpe-Funktionen) | heute | gleich (Abbruch) | sharpe_* |
| O-10 | param_search mit Raster: jede Kombination genau einmal. | Hilfe param_search, param_space | heute | gleich | param_search, param_space |
| O-11 | param_search mit Zufallssuche: derselbe Startwert gibt dieselben Punkte, unabhängig von cores. | Kernvertrag (Zufall: Ergebnisse unabhängig von cores und Aufteilung) | heute | gleich | param_search; slc_gzu_rng.cpp |
| O-12 | Rangordnung bei Gleichstand nach dem eigenen Wert, auch mit unendlichen Werten. | Bündelplan B6, Abnahme (E-PARAM) | heute | gleich | param_plateau, param_search; slc_ueb_ps.cpp |
| O-13 | Ganzzahlige Dimensionen werden gleichmäßig gezogen. | Bündelplan B6, Abnahme (E-PARAM) | heute | gleich (Häufigkeit im Zufallsfehler) | param_range, param_search |
| O-14 | param_plateau mit radius 0 gibt den Wert des Punkts selbst. | Hilfe param_plateau (Nachbarn im Radius) | heute | gleich | param_plateau; slc_ueb_ps.cpp:sl_ps_neighbours_grid |
| O-15 | overfit_walk_forward: Abschneidetest, die Out-of-Sample-Rendite eines Testfensters hängt nicht von späteren Daten ab. | Hilfe overfit_walk_forward; Strategie 5.2 (Abschneidetest) | heute | gleich | overfit_walk_forward |
| O-16 | overfit_reality_check: p-Werte in [0, 1]; derselbe Startwert gibt dieselben p-Werte. | Hilfe overfit_reality_check; Kernvertrag (Zufall) | heute | gleich | overfit_reality_check |
| O-17 | signal_analysis: überlappende Renditen mit Hansen-Hodrick-Gewichten (Varianz der Differenz mit Kreuzkovarianz der Bereiche). | Bündelplan B6, Abnahme (Sollwert E-SIGAN) | heute | toleranz(1e-10, eins) | signal_analysis; slc_ind_ana.cpp |

**Ohne Gesetz (nicht umgesetzt):**

- PBO steigt mit der Zahl der Versuche: kein Gesetz (hängt an den Daten).

## D – Abhängigkeit und Szenarien (`abhaengigkeit.py`, geplant)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| D-01 | tail_dependence: vollständige Abhängigkeit y = x gibt Randabhängigkeit genau 1. | Bündelplan B6, Abnahme (Sollwert E-TAIL) | heute | gleich | tail_dependence; slc_abh_dep.cpp:sl_dep_tail |
| D-02 | copula_fit auf Rängen: streng monotone Transformation der Reihen ändert das Ergebnis nicht. | Hilfe copula_fit (Pseudo-ML auf Rängen); Genest, Ghoudi & Rivest 1995 | heute | gleich | copula_fit; slc_abh_cop.cpp |
| D-03 | dependence_analysis: Rangkorrelationen sind symmetrisch (x, y) = (y, x). | Strategie 5.2 (Vertauschung) | heute | toleranz(c·κ·eps, eins), κ = n | dependence_analysis |
| D-04 | scenario_copula: die Korrelationsmatrix aus Kendalls τ (ρ = sin(πτ/2)) ist symmetrisch mit Einsen auf der Diagonale. | Hilfe scenario_copula | heute | toleranz(1e-12, eins) | scenario_copula; slc_abh_tcop.cpp |
| D-05 | scenario_copula: derselbe Startwert gibt dieselben Szenarien, unabhängig von cores. | Kernvertrag (Zufall) | heute | gleich | scenario_copula; slc_gzu_rng.cpp |
| D-06 | regime_hmm: Zeilen der Übergangsmatrix und Zustandswahrscheinlichkeiten je Periode summieren sich zu 1. | Hilfe regime_hmm (Gauß'sches HMM) | heute | toleranz(1e-12, eins) | regime_hmm; slk_reg_research.h:hmm_em |
| D-07 | regime_states mit type = "filtered": Abschneidetest, kein Wert hängt von Perioden nach seinem Tag ab. | Hilfe regime_states (filtered enthält keine Zukunftsinformation) | heute | gleich | regime_states |
| D-08 | regime_hmm unter der Mindestzahl der Beobachtungen bricht ab. | Bündelplan B6, Abnahme (E-HMM) | heute | gleich (Abbruch) | regime_hmm |
| D-09 | dependence_dcc: Korrelationen in [−1, 1], jede Korrelationsmatrix positiv semidefinit. | Hilfe dependence_dcc; Engle 2002 | heute | toleranz(1e-12, eins) | dependence_dcc; slc_abh_dcc.cpp |
| D-10 | quantile_regression: die Lösung ist optimal, keine Störung der Koeffizienten senkt Σ ρ_τ(y − Xβ). | Hilfe quantile_regression (exakte Lösung mit Optimalitätsnachweis); Koenker & Bassett 1978 | heute | optimum(c·κ·eps) | quantile_regression; slk_abh_research.h:quantile_reg_core |
| D-11 | quantile_regression: y mal c > 0 gibt Koeffizienten mal c (Zielwert mal c). | Koenker & Bassett 1978 (Äquivarianz) | heute | optimum(c·κ·eps) | quantile_regression |
| D-12 | copula_vine_fit: d (d − 1) / 2 Paar-Copulas in d − 1 Bäumen. | Hilfe copula_vine_fit | heute | gleich | copula_vine_fit; slc_abh_vine.cpp |
| D-13 | scenario_crisis: die Rendite je Anlage im Fenster ist Kurs am Ende / Kurs am Anfang − 1. | Hilfe scenario_crisis | heute | toleranz(c·κ·eps, element), κ = 2 | scenario_crisis |
| D-14 | Störungstest: Kurse relativ um 1e-13 gestört ändern Korrelationen und Abhängigkeitsmaße höchstens um c·κ·1e-13, κ = kappa_schaetzer. | Strategie 5.3 (Störungstest) | heute | toleranz(c·κ·eps, eins), κ = kappa_schaetzer | dependence_analysis, tail_dependence |
| D-15 | dependence_analysis: p = min(1, 2 (Anzahl + 1)/(B + 1)). | Bündelplan B6, Abnahme (Sollwert E-DEP) | heute | toleranz(1e-12, eins) | dependence_analysis |
| D-16 | dependence_dcc: die geschätzte Likelihood ist nicht kleiner als die jedes Startpunkts des Rasters. | Bündelplan B6 (Antwort zu E-DCC: Startraster) | heute | optimum(c·κ·eps) | dependence_dcc; slc_abh_dcc.cpp:sl_dcc_fit |
| D-17 | scenario_entropy_pooling: q ≥ 0, Σ q = 1, alle Annahmen innerhalb der Toleranz erfüllt. | Hilfe scenario_entropy_pooling (Genauigkeit 1e-8 bis 4e-8); Meucci 2008 | heute | toleranz(4e-8, eins) | scenario_entropy_pooling, view_*; slc_por_scen.cpp |
| D-18 | scenario_entropy_pooling ohne Annahmen gibt die Ausgangsverteilung q = p zurück. | Hilfe scenario_entropy_pooling (min KL-Abstand zu p) | heute | toleranz(1e-12, eins) | scenario_entropy_pooling |
| D-19 | scenario_entropy_pooling: Vertauschung der Szenarien vertauscht q mit. | Strategie 5.2 (Vertauschung); Hilfe scenario_entropy_pooling (Genauigkeit) | heute | toleranz(1e-10, eins) | scenario_entropy_pooling |
| D-20 | scenario_risk: mit gleichen Wahrscheinlichkeiten ist die mittlere Portfoliorendite das Mittel von Σ_i w_i X_ji. | Hilfe scenario_risk | heute | toleranz(c·κ·eps, eins), κ = kappa_summe | scenario_risk |

**Ohne Gesetz (nicht umgesetzt):**

- Abschneidetest für geglättete Regime (smoothed, Viterbi): erklärte Ausnahme (Regime aus der ganzen Historie).

## G – Bootstrap und Modelle (`modelle.py`, geplant)

| id | Gesetz | Quelle | gilt | Feldart | Funktionen/Bausteine |
|---|---|---|---|---|---|
| G-01 | Derselbe Startwert gibt dieselben Pfade. | Kernvertrag (Zufall über seed und simlev_seed) | heute | gleich | bootstrap, bootstrap_pooled, simlev_seed; slc_gzu_rng.cpp |
| G-02 | Das Ergebnis hängt nicht von cores und chunk_size ab. | Kernvertrag (Ergebnisse unabhängig von cores und der Aufteilung) | heute | gleich | bootstrap, bootstrap_study |
| G-03 | Block-Bootstrap: jede gezogene Rendite stammt aus den Daten. | Hilfe bootstrap (Blöcke aus der Historie) | heute | gleich | bootstrap; slc_boo_bootpath.cpp:sl_boot_path |
| G-04 | bootstrap_data: Spalten heißen wie die Pfade, Zeilen folgen dem Kalender der Daten. | Hilfe bootstrap_data | heute | gleich | bootstrap_data |
| G-05 | bootstrap_block_length: Renditen mal Konstante ändern die Blocklänge nicht. | Politis & White 2004 (Blocklänge aus Autokorrelationen); Strategie 5.2 (Skalierung) | heute | toleranz(c·κ·eps, element), κ = n | bootstrap_block_length |
| G-06 | Verfahren reset: Pfade behalten die Drift der Daten. | Bündelplan B2, Abnahme (E-RESET) | heute | toleranz(Monte-Carlo-Fehler) | bootstrap; slc_boo_boot.cpp:sl_boot_reset |
| G-07 | ms_garch: die simulierte Varianz trifft die Modellvarianz innerhalb des Monte-Carlo-Fehlers. | Bündelplan B2, Abnahme (G-1) | heute | toleranz(Monte-Carlo-Fehler) | bootstrap; slc_gmo_msgarch.cpp, slc_boo_boot.cpp:sl_boot_ms_garch |
| G-08 | GPD-Schätzung mit lauter gleichen Überschreitungen bricht ab. | Bündelplan B2, Abnahme (KON-6) | heute | gleich (Abbruch) | bootstrap; slc_boo_bst.cpp:fit_tail_ |
| G-09 | Verfahren evt bei zu kurzer Reihe bricht mit Rat ab. | Bündelplan B2, Abnahme (E-EVT) | heute | gleich (Abbruch) | bootstrap; slc_boo_boot.cpp:sl_boot_evt |
| G-10 | bootstrap_pooled: jeder Block stammt aus genau einem Land. | Hilfe bootstrap_pooled | heute | gleich | bootstrap_pooled; slc_gzu_sample.cpp:sl_pooled_draw |
| G-11 | bootstrap_study: dieselbe Strategie zweimal gibt bitgleiche Kennzahlen (gemeinsame Pfade). | Hilfe bootstrap_study (Common Random Numbers) | heute | gleich | bootstrap_study |
| G-12 | bootstrap_probability: Wahrscheinlichkeiten in [0, 1], P(A) + P(nicht A) = 1. | Hilfe bootstrap_probability (Pfadgewichte) | heute | toleranz(1e-12, eins) | bootstrap_probability |
| G-13 | Kindprozesse ohne Startwert ziehen verschiedene Zahlen, mit Startwert dieselben. | Bündelplan B8, Abnahme (ZUF-1) | heute | gleich | slc_gzu_rng.cpp:sl_rng_seed_entropy |
| G-14 | Rollierende Volatilität: NaN im Fenster bleibt NaN und wird nicht Volatilität 0; die Regimeeinteilung meldet die Lücke als Fehler. | Bündelplan B7, Abnahme (E-NUM) | heute | gleich | bootstrap; slc_gfe_boot.cpp:sl_rolling_vol, slc_gmo_msgarch.cpp:sl_assign_regimes |
| G-15 | Störungstest: Daten relativ um 1e-13 gestört ändern die geschätzten Modellparameter höchstens um c·κ·1e-13, κ = kappa_schaetzer (Risikoanlagen, ohne sichere Anlage). | Strategie 5.3 (Störungstest) | heute | toleranz(c·κ·eps, element), κ = kappa_schaetzer | bootstrap; slc_gmo_garch.cpp:sl_garch11_estimate |
| G-16 | backcast_fit: hybrid_weight wirkt wie ein Anteil (0 und 1 geben die beiden reinen Ziele). | Bündelplan B7, Abnahme (E-BACK) | heute | optimum(c·κ·eps) | backcast_fit; slc_kon_backcast.cpp |
| G-17 | Stichprobe ohne Zurücklegen hat keine Dopplung. | Bündelplan B7, Abnahme (sl_sample) | heute | gleich | bootstrap_pooled, overfit_pbo; slc_gzu_sample.cpp:sl_sample |
| G-18 | Die Auswahl der Pfade zur Prüfung zieht gleichmäßig über alle Pfade (dependence_validate mit max_paths bei nach Blocklänge geordneten ESS-Pfaden), nicht die ersten; bootstrap_validate behält dabei alle gültigen Pfade. | Bündelplan B2 (Antwort zu E-BOOTVERF: validate gleichmäßig) | heute | gleich (Häufigkeit im Zufallsfehler) | bootstrap_validate, dependence_validate |

**Ohne Gesetz (nicht umgesetzt):**

- Monte-Carlo-Gesetze mit fester Schranke (z. B. Mittel der Pfade = Mittel der Daten): nur mit Schranke aus dem Monte-Carlo-Fehler, nie fest.
