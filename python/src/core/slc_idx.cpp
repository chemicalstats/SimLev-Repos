/* core/slc_idx.cpp – Indexreihen (SimLev core, seit 1.6.7; Schnittstelle slc_idx.h)
 * Verfahren:  Tagesrenditen je Zeile als einzelne IEEE-Operationen in der Reihenfolge und Klammerung von R; Index als
 *             Startwert mal laufendes Produkt der Faktoren 1 + r (sl_r_cumprod, long double wie R). Binäre Operationen nach
 *             IEEE (ein Zustand fehlend).
 *             Kursrenditen über die gemeinsame Renditefunktion sl_ret_quot (slc_ret.cpp).
 *             Anleihe: Par-Anleihe mit Kupon = Rendite des Vortags, Kurs über L = log1p(i), Abzinsung exp(-n L),
 *             Rentenbarwert -expm1(-n L) / i; Duration -expm1(-n log1p(i)) / (i m), Konvexität geschlossen bzw. für
 *             |i| (n + 1) < 0.05 als Reihe mit 16 Gliedern (Swinkels 2019); Kupon seit 1.6.7 geometrisch je Kuponperiode
 *             (bis 1.6.6 linear, bitgleich zu den Sprachfassungen).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/idx_fuzz.R gegen R 1.6.6, Katalog.
 */
#include "slc_idx.h"
#include "slc_kal.h"
#include "slc_ret.h"
#include "slc_rbase.h"
#include "slc_rbase2.h"
#include "slc_internal.h"
#include "slc_la_internal.h"

#include <math.h>
#include <stdlib.h>
#include "slc_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto IDX_BOND_REIHE = 0.05;
static constexpr auto IDX_BOND_REIHE_N = 15;


/* Abbruchprüfung mit Freigabe des Arbeitsspeichers (Sprung nach ende) */
#define IDX_POLL(cx, i, st) \
    do { if ((((i) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { (st) = SL_EINTR; goto ende; } } while (0)

/* Index = s * cumprod(f) an Ort und Stelle (f darf out sein) */
static void index_(int64_t n, const double *f, double s, double *out)
{
    int64_t k;
    sl_r_cumprod(n, f, out);
    for (k = 0; k < n; k++) out[k] = s * out[k];
}

/* ── Anleihe ── */

/* Kuponertrag der Zeile (einzige Stelle für den Kuponertrag): Kupon c0 (Anteil p. a.) mit m Kupons je Jahr über dt
 * Jahre geometrisch, (1 + c0 / m)^(m dt) - 1 = expm1(m dt log1p(c0 / m)); bei unveränderter Rendite wächst der Index
 * so mit der effektiven Rendite der Par-Anleihe, unabhängig von der Zeilendichte (bis 1.6.6 linear c0 dt) */
static inline double kupon_(double c0, double m, double dt)
{
    return sl_expm1((m * dt) * sl_log1p(c0 / m));
}

/* Größen der Par-Anleihe zu i = y / m (nm = maturity * m) je Tag, einmal gerechnet: L = log1p(i),
 * E = expm1(-nm L) (für Kurs, Duration und Konvexität gemeinsam), modifizierte Duration und Konvexität (NA und NaN -> NA;
 * Konvexität für |i| (nm + 1) < 0.05 als Reihe) */
typedef struct { double i, L, E, du, cv; } bond_tag;

static inline void bond_tag_(double i, double nm, double maturity, double m, bond_tag *b)
{
    int k;
    double t; slc_sum s;
    b->i = i; b->L = sl_log1p(i); b->E = sl_expm1((-nm) * b->L);
    if (isnan(i)) { b->du = SLR_NA; b->cv = SLR_NA; return; }
    b->du = i == 0 ? maturity : -b->E / (i * m);
    if (fabs(i) * (nm + 1) < IDX_BOND_REIHE) {
        t = nm * (nm + 1) / 2; s = t;
        for (k = 1; k <= IDX_BOND_REIHE_N; k++) {
            t = t * (-i) * (nm + k + 1) * (double) (k + 1) / (double) (k * (k + 2));
            s += t;
        }
        b->cv = 2 * s / (m * m);
    } else {
        b->cv = 2 * (-b->E / i - nm * sl_exp((-(nm + 1)) * b->L)) / (i * (m * m));
    }
}

int sl_idx_bond(sl_ctx *cx, int64_t n, const double *y, const double *day, double maturity, double m, int exact,
                double start, double *out, double *dur, double *cvx, int64_t *bad)
{
    int64_t k;
    int st = SL_OK;
    double nm = maturity * m, *yy = NULL, *f = NULL;
    bond_tag b, b0;
    if (n < 0 || (n && (!y || !day || !out || !dur || !cvx)) || !bad) return sl_fail(cx, SL_EARG, "interner Fehler: idx_bond");
    *bad = 0;
    if (!n) return SL_OK;
    yy = (double *) malloc(sizeof(double) * (size_t) (2 * n));
    if (!yy) return sl_fail(cx, SL_ENOMEM, "idx_bond: kein Speicher");
    f = yy + n;
    for (k = 0; k < n; k++) {
        yy[k] = y[k] / 100;
        if (!*bad && yy[k] / m <= -1) *bad = k + 1;
    }
    if (*bad) goto ende;
    for (k = 0; k < n; k++) {
        /* Vortag: Kupon c0 = Rendite des Vortags (Zeile 1: eigene); seine Duration und Konvexität sind die des Vortags */
        double y0 = k ? yy[k - 1] : yy[0], c0 = y0, dt = (k ? day[k] - day[k - 1] : 0.0) / 365.25, price, r;
        IDX_POLL(cx, k, st);
        bond_tag_(yy[k] / m, nm, maturity, m, &b);
        if (!k) b0 = b;
        dur[k] = b.du; cvx[k] = b.cv;
        if (exact) {
            double dis = sl_exp((-nm) * b.L), ann = (-b.E) / b.i;
            if (b.i == 0) ann = nm;
            price = ((c0 / m) * ann) + dis;
        } else {
            double dy = yy[k] - y0;
            price = (1 - (b0.du * dy)) + ((0.5 * b0.cv) * (dy * dy));
        }
        b0 = b;
        r = (price - 1) + kupon_(c0, m, dt);
        f[k] = 1 + (k ? r : 0.0);
    }
    index_(n, f, start, out);
ende:
    free(yy);
    return st;
}

/* ── Geldmarkt, Währungssicherung, Total Return, Hebel ── */

int sl_idx_money_market(sl_ctx *cx, int64_t n, const double *i, const double *day, double spread, double basis,
                        double start, double *out, int64_t *bad)
{
    int64_t k;
    if (n < 0 || (n && (!i || !day || !out)) || !bad) return sl_fail(cx, SL_EARG, "interner Fehler: idx_money_market");
    *bad = 0;
    for (k = 0; k < n; k++) {
        double r = k ? (i[k - 1] - spread) / 100 * (day[k] - day[k - 1]) / basis : 0.0;
        SL_POLL(cx, k);
        out[k] = 1 + r;
        if (!(out[k] > 0) && !*bad) *bad = k + 1;
    }
    if (*bad) return SL_OK;
    index_(n, out, start, out);
    return SL_OK;
}

int sl_idx_hedged(sl_ctx *cx, int64_t n, const double *x, const double *id, const double *ifr, const double *day,
                  double cost, double basis, int hat_start, double start, double *out)
{
    int64_t k;
    int st;
    if (n < 0 || (n && (!x || !id || !ifr || !day || !out))) return sl_fail(cx, SL_EARG, "interner Fehler: idx_hedged");
    /* Kursrenditen x[k] / x[k - 1] - 1 (gemeinsame Renditefunktion) in out[1 ... n - 1] */
    if (n > 1 && (st = sl_ret_quot(cx, n - 1, x + 1, 1, x, 1, SL_RET_EINFACH, NULL, 0, out + 1, NULL)) != SL_OK) return st;
    for (k = 0; k < n; k++) {
        double r = 0.0;
        SL_POLL(cx, k);
        if (k) {
            double days = day[k] - day[k - 1];
            r = (out[k] + ((id[k - 1] - ifr[k - 1]) / 100 * days / basis)) - (cost / 100 * days / 365);
        }
        out[k] = 1 + r;
    }
    if (n) index_(n, out, hat_start ? start : x[0], out);
    return SL_OK;
}

int sl_idx_total_return(sl_ctx *cx, int64_t n, const double *p, const double *D, int64_t ny, const double *y,
                        double withholding, const double *day, int hat_start, double start, double *out)
{
    int64_t k;
    int st = SL_OK;
    double w = withholding / 100, *dv = NULL;
    if (n < 0 || (n && (!p || !out)) || !(ny == 0 || ny == 1 || ny == n) || (ny && !y))
        return sl_fail(cx, SL_EARG, "interner Fehler: idx_total_return");
    if (!n) return SL_OK;
    if (D) {
        dv = (double *) malloc(sizeof(double) * (size_t) n);
        if (!dv) return sl_fail(cx, SL_ENOMEM, "idx_total_return: kein Speicher");
        st = sl_kal_spalte(cx, n, D, SL_ROLLE_EREIGNIS, SL_FUELL_NULL, dv, NULL);   /* fehlend -> 0 */
        if (st != SL_OK) { free(dv); return st; }
    }
    /* Kursrenditen (p[k] + D[k] (1 - w)) / p[k - 1] - 1 (gemeinsame Renditefunktion) in out[1 ... n - 1] */
    for (k = 1; k < n; k++) out[k] = p[k] + ((dv ? dv[k] : 0.0) * (1 - w));
    if (n > 1 && (st = sl_ret_quot(cx, n - 1, out + 1, 1, p, 1, SL_RET_EINFACH, NULL, 0, out + 1, NULL)) != SL_OK)
        goto ende;
    for (k = 0; k < n; k++) {
        double r = 0.0;
        IDX_POLL(cx, k, st);
        if (k) {
            double yk = ny ? y[ny == 1 ? 0 : k] : 0.0, dt = day ? day[k] - day[k - 1] : 7.0 / 5.0;
            r = out[k] + (yk / 100 * (1 - w) * dt / 365.25);
        }
        out[k] = 1 + r;
    }
    index_(n, out, hat_start ? start : p[0], out);
ende:
    free(dv);
    return st;
}

/* max(a, b) wie R max() über zwei Zahlen ohne NA: bei Gleichheit (auch +0/-0) bleibt a */
static inline double rmax2_(double a, double b) { return b > a ? b : a; }

int sl_idx_leverage(sl_ctx *cx, int64_t n, const double *idx, const double *day, const double *rt,
                    const int *handel, double leverage, double expense, double spread, double start, double *out)
{
    int64_t k, lt = 0;
    int st, ko = 0;
    double L = leverage, mh = rmax2_(L - 1, 0) + rmax2_(-L, 0), *v = NULL;
    if (n < 0 || (n && (!idx || !day || !rt || !out))) return sl_fail(cx, SL_EARG, "interner Fehler: idx_leverage");
    if (!n) return SL_OK;
    v = (double *) malloc(sizeof(double) * (size_t) n);
    if (!v) return sl_fail(cx, SL_ENOMEM, "idx_leverage: kein Speicher");
    st = sl_kal_spalte(cx, n, idx, SL_ROLLE_KURS, SL_FUELL_LOCF, v, NULL);
    if (st != SL_OK) goto ende;
    /* Kursrenditen v[k] / v[k - 1] - 1 (gemeinsame Renditefunktion) in out[1 ... n - 1]; mit handel je Handelstag
     * gegen den letzten Handelstag davor (Zeile 1 zählt als Anfang) */
    if (!handel) {
        if (n > 1 && (st = sl_ret_quot(cx, n - 1, v + 1, 1, v, 1, SL_RET_EINFACH, NULL, 0, out + 1, NULL)) != SL_OK)
            goto ende;
    } else {
        for (k = 1; k < n; k++) {
            if (!handel[k]) { out[k] = 0.0; continue; }
            if ((st = sl_ret_quot(cx, 1, v + k, 1, v + lt, 1, SL_RET_EINFACH, NULL, 0, out + k, NULL)) != SL_OK) goto ende;
            lt = k;
        }
        lt = 0;
    }
    for (k = 0; k < n; k++) {
        double r = 0.0;
        IDX_POLL(cx, k, st);
        if (k && (!handel || handel[k])) {
            double dd = day[k] - day[handel ? lt : k - 1], x = out[k];
            r = ((L * x) + ((1 - L) * rt[k] / 100 * dd / 360)) - expense / 100 * dd / 365 - spread / 100 * mh * dd / 360;
            lt = k;
        }
        if (!ko && r <= -1) ko = 1;
        out[k] = 1 + (ko ? -1.0 : r);
    }
    index_(n, out, start, out);
    for (k = 0; k < n; k++) if (out[k] < 0) out[k] = 0;
ende:
    free(v);
    return st;
}
