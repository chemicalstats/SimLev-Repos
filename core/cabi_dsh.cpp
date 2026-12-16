/* core/cabi_dsh.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich DSH (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
/* slk_dsh_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus
 * slk_gnu_research.h) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "slk_dsh_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

/* Rechenarten des Bereichs, je Rechenart eine Funktion mit benannten Argumenten (Kern
 * in core/slk_dsh_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x, n_laengen,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Zahlungen je Tag von .dashboard_returns (op 55 Art 0): x = Zahlungen der a Anlagen hintereinander, n Tage, laengen
 * Zahl der Zahlungen je Anlage (a Werte; par[3] ...) -> out n + 2 (Summe je Tag ueber die Anlagen mit Wiederverwendung
 * der kuerzeren Laenge wie R, 1 = Zahlungen nach dem Starttag, Zahl der Warnungen der Wiederverwendung); laengen:
 * Laenge n_laengen, negativ bzw. NULL bei Laenge > 0 wie x Code 5 */
SIMLEV_C_EXPORT int simlev_c_dsh_flows_tag(const double* x, int64_t n_x, double n, double a, const double* laengen,
                                           int64_t n_laengen, double* out, int64_t cap_out) {
    return cabi::rv_run("dsh_flows_tag", 55, true, x, n_x, out, cap_out, [&] {
        if (n_laengen < 0) cabi::badcall("%s: Laenge negativ", "dsh_flows_tag");
        if (n_laengen > 0 && !laengen)
            cabi::badcall("%s: Feld NULL bei Laenge > 0 (laengen %lld Werte)", "dsh_flows_tag", (long long) n_laengen);
        std::vector<double> par((size_t) 3 + (size_t) n_laengen);
        par[0] = 0; par[1] = n; par[2] = a;
        for (int64_t i = 0; i < (int64_t) n_laengen; ++i) par[(size_t) (3 + i)] = laengen[i];
        return simlev::rv_dash_0(n_x, x, (int64_t) par.size(), par.data(), cap_out, out);
    });
}

/* Gesamtrendite von plot.SimLevResult und _tot_ret (op 55 Art 1): sparplan 0/1 (mit Sparplan aus dem Index: index_ende
 * - 1, sonst wert_ende / wert_start - 1) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_dsh_total_return(double sparplan, double index_ende, double wert_start,
                                              double wert_ende, double* out, int64_t cap_out) {
    const double par[5] = {1, sparplan, index_ende, wert_start, wert_ende};
    return cabi::rv_run("dsh_total_return", 55, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_dash_1(0, nullptr, 5, par, cap_out, out); });
}

/* Volatilitaet p. a. von plot.SimLevResult und _ann_vol (op 55 Art 2): sd * sqrt(ppy) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_dsh_ann_vol(double sd, double ppy, double* out, int64_t cap_out) {
    const double par[3] = {2, sd, ppy};
    return cabi::rv_run("dsh_ann_vol", 55, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_dash_2(0, nullptr, 3, par, cap_out, out); });
}

/* max(x) wie R von plot.SimLevResult und _max_r (op 55 Art 3) -> out 2 (Wert, 1 = x leer) */
SIMLEV_C_EXPORT int simlev_c_dsh_max_r(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {3};
    return cabi::rv_run("dsh_max_r", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_3(n_x, x, 1, par, cap_out, out); });
}

/* Startkapital von plot.SimLevResult und _stats_sections (op 55 Art 4): invested - sum(x) mit x = Zahlungen am Starttag
 * -> out 1 */
SIMLEV_C_EXPORT int simlev_c_dsh_start_capital(const double* x, int64_t n_x, double invested, double* out,
                                               int64_t cap_out) {
    const double par[2] = {4, invested};
    return cabi::rv_run("dsh_start_capital", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_4(n_x, x, 2, par, cap_out, out); });
}

/* rollierende Renditen von plot.SimLevResult und _rolling_returns (op 55 Art 5): x = (Renditen (n - 1), Tage (n)),
 * jahre Fenster in Jahren (> 0) -> out n + 5 (Fenster in Kalendertagen, erste Zeile, Zahl der Werte, Zahl und Einheit
 * des Titels, Werte in Prozent) */
SIMLEV_C_EXPORT int simlev_c_dsh_rolling(const double* x, int64_t n_x, double n, double jahre, double* out,
                                         int64_t cap_out) {
    const double par[3] = {5, n, jahre};
    return cabi::rv_run("dsh_rolling", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_5(n_x, x, 3, par, cap_out, out); });
}

/* Monatsrenditen von plot.SimLevResult und _monthly_matrix (op 55 Art 6): x = (Renditen, Jahre, Monate) je n, ny Zahl
 * der Jahre -> out ny + 12 ny (Jahre, Matrix Jahre x 12 zeilenweise) */
SIMLEV_C_EXPORT int simlev_c_dsh_monthly(const double* x, int64_t n_x, double n, double ny, double* out,
                                         int64_t cap_out) {
    const double par[3] = {6, n, ny};
    return cabi::rv_run("dsh_monthly", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_6(n_x, x, 3, par, cap_out, out); });
}

/* rollierende Korrelation von plot.SimLevResult und _correlation (op 55 Art 7): x = (rx, ry) je m -> out m + 3
 * (Fenster, 1 = zeichenbar, Gesamtkorrelation, Werte) */
SIMLEV_C_EXPORT int simlev_c_dsh_rolling_cor(const double* x, int64_t n_x, double m, double* out, int64_t cap_out) {
    const double par[2] = {7, m};
    return cabi::rv_run("dsh_rolling_cor", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_7(n_x, x, 2, par, cap_out, out); });
}

/* Tagesrenditen in Prozent von plot.SimLevResult und _panel_distribution (op 55 Art 8) -> out n + 2 (Werte, kleinste,
 * groesste) */
SIMLEV_C_EXPORT int simlev_c_dsh_daily_pct(const double* x, int64_t n_x, double n, double* out, int64_t cap_out) {
    const double par[2] = {8, n};
    return cabi::rv_run("dsh_daily_pct", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_8(n_x, x, 2, par, cap_out, out); });
}

/* Verteilung von plot.SimLevResult und _panel_distribution (op 55 Art 9): x = (Renditen (n), Grenzen (nb)) -> out 4 + 2
 * nbe - 1 + 200 (Mittel, sd, 1 = sd > 0, Klassenbreite, Grenzen, Zahlen je Klasse, Normaldichte an 100 Stellen) */
SIMLEV_C_EXPORT int simlev_c_dsh_distribution(const double* x, int64_t n_x, double n, double nb, double* out,
                                              int64_t cap_out) {
    const double par[3] = {9, n, nb};
    return cabi::rv_run("dsh_distribution", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_9(n_x, x, 3, par, cap_out, out); });
}

/* Betraege von plot.SimLevResult und _format_amount (op 55 Art 10): signif3 0/1 -> out 4 nx (Wert, Stellen, Einheit,
 * Zustand) */
SIMLEV_C_EXPORT int simlev_c_dsh_amount(const double* x, int64_t n_x, double signif3, double* out, int64_t cap_out) {
    const double par[2] = {10, signif3};
    return cabi::rv_run("dsh_amount", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_10(n_x, x, 2, par, cap_out, out); });
}

/* Strategievergleich von plot.SimLevResult und _comparison_rows (op 55 Art 11): x = je Strategie 4 Kennzahlen -> out 16
 * (Werte, Differenz, Wertung) */
SIMLEV_C_EXPORT int simlev_c_dsh_compare(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {11};
    return cabi::rv_run("dsh_compare", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_11(n_x, x, 1, par, cap_out, out); });
}

/* Linien je Vorzeichen von plot.SimLevResult und _sign_lines (op 55 Art 12): x = (x (m), Werte (m)) -> out 1 + 3 (2 m -
 * 1) (Zahl der Punkte, x, Linie >= 0, Linie < 0) */
SIMLEV_C_EXPORT int simlev_c_dsh_sign_lines(const double* x, int64_t n_x, double m, double* out, int64_t cap_out) {
    const double par[2] = {12, m};
    return cabi::rv_run("dsh_sign_lines", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_12(n_x, x, 2, par, cap_out, out); });
}

/* Laengen der Zahlungsreihen zusammenfassbar von .dashboard_returns und _chk_flows (op 65 Art 3): laengen Zahl der
 * Zahlungen je Anlage (par[1] ...) -> out 1 (1 = der Reihe nach gleich oder 1); laengen: Laenge n_laengen, negativ bzw.
 * NULL bei Laenge > 0 wie x Code 5 */
SIMLEV_C_EXPORT int simlev_c_dsh_flows_ok(const double* laengen, int64_t n_laengen, double* out, int64_t cap_out) {
    return cabi::rv_run("dsh_flows_ok", 65, false, nullptr, 0, out, cap_out, [&] {
        if (n_laengen < 0) cabi::badcall("%s: Laenge negativ", "dsh_flows_ok");
        if (n_laengen > 0 && !laengen)
            cabi::badcall("%s: Feld NULL bei Laenge > 0 (laengen %lld Werte)", "dsh_flows_ok", (long long) n_laengen);
        std::vector<double> par((size_t) 1 + (size_t) n_laengen);
        par[0] = 3;
        for (int64_t i = 0; i < (int64_t) n_laengen; ++i) par[(size_t) (1 + i)] = laengen[i];
        return simlev::rv_svix_3(0, nullptr, (int64_t) par.size(), par.data(), cap_out, out);
    });
}
