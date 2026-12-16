/* core/slc_por_pf.cpp – Portfolio-Schätzer (SimLev core, seit 1.7.0; Schnittstelle slc_por_pf.h)
 * Verfahren:  Rechenfolge der R-Rümpfe von SimLev 1.6.6 (frühere Datei optimize.R: .opt_cov mit .opt_lw_rows, .risk_parity, .hrp,
 *             Masken von portfolio_cpcv) mit denselben Bausteinen: sl_r_cov (cov), sl_crossprod, sl_matmul,
 *             sl_eigen_sym, sl_r_cov2cor (stats::cov2cor), sl_r_dist/sl_r_hclust (dist, hclust single), sl_solve_spd,
 *             sl_r_sum/sl_r_mean/sl_r_colsums (kompensiert (Neumaier) wie R; rowSums je Zeile = sl_r_sum der Zeile), sl_r_pow1/sl_r_pow_rec (R's ^),
 *             sl_r_log1 (R's log). Ledoit & Wolf (2004): Schrumpfung auf m I mit den Zeilensummen je Beobachtung;
 *             EWMA mit Halbwertszeit min(52, max(5, T / 4)); denoise nach Laloux et al. (1999) mit der Grenze
 *             (1 + sqrt(N / T))^2 und rekursiver Behandlung der Anlagen ohne Schwankung; Gerber et al. (2022)
 *             Gleichung A-3 (gerber) bzw. A-1 (gerber_a1); Risikoparität nach Spinu (2013, gedämpftes Newton);
 *             HRP nach Lopez de Prado (2016) mit Baum auf dem euklidischen Abstand der Spalten von sqrt((1 - C) / 2).
 *             Binäre Operationen zweier Eingaben nach IEEE (ein Zustand fehlend); logische Werte mit NA wie R
 *             (Vergleiche mit NaN, |, !, ifelse, any, all, sum).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/pf_fuzz.R gegen R 1.6.6, Katalog (optimierung).
 */
#include "slc_por_pf.h"
#include "slc_gkx_internal.h"
#include "slc_gla_linalg.h"
#include "slc_gel_rbase.h"
#include "slc_gla_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

#include <limits.h>
#include <math.h>
#include <new>
#include <stdlib.h>
#include <vector>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto PSD_EIG_REL = 1e-12;   /* Eigenwert-Untergrenze relativ zum größten Eigenwert */
static constexpr auto PSD_EIG_MIN = 1e-12;   /* Untergrenze, wenn der größte Eigenwert nicht positiv ist */
static constexpr auto PF_HALBWERT_MAX = 52;
static constexpr auto RP_IT_MAX = 200;
static constexpr auto RP_ARMIJO = 1e-4;
static constexpr auto RP_SCHRITT_MIN = 1e-12;
static constexpr auto RP_KONV_TOL = 1e-14;
static constexpr auto PF_HRP_N_MAX = 65536;


namespace {

typedef std::vector<double> vec;


/* logische Werte wie R: 1, 0, -1 = NA */
inline int ge_(double a, double b) { return (a != a || b != b) ? -1 : (a >= b); }
inline int le_(double a, double b) { return (a != a || b != b) ? -1 : (a <= b); }
inline double lgl_num(int v) { return v < 0 ? SLR_NA : (double) v; }

/* min(a, b) für Doubles wie R (fehlend, sobald ein Operand fehlt) */
inline double rmin2(double a, double b) { return (a != a || b != b) ? a + b : (b < a ? b : a); }

/* t(A) für A n x n */
void transp(int n, const double *A, double *B)
{
    for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) B[j + (size_t) i * n] = A[i + (size_t) j * n];
}

/* V diag(d) t(V) mit zwei vollen Matrixprodukten wie %m% in den Sprachen */
void vdvt(int n, const double *V, const double *d, double *out)
{
    vec D((size_t) n * n, 0.0), A((size_t) n * n), Vt((size_t) n * n);
    for (int i = 0; i < n; i++) D[(size_t) i * n + i] = d[i];
    slc_matmul(n, n, n, V, D.data(), A.data());
    transp(n, V, Vt.data());
    slc_matmul(n, n, n, A.data(), Vt.data(), out);
}

/* Eigenwert-Untergrenze: PSD_EIG_REL mal größter Eigenwert (ohne NaN); ist dieser nicht positiv (oder nicht
   endlich), PSD_EIG_MIN */
double eig_untergrenze(int n, const double *val)
{
    double mx = -INFINITY;
    for (int i = 0; i < n; i++) if (val[i] > mx) mx = val[i];
    return (mx > 0 && mx < INFINITY) ? PSD_EIG_REL * mx : PSD_EIG_MIN;
}

/* psd(M): Eigenwerte pmax(values, eig_untergrenze(values)), V D V', (M2 + t(M2)) / 2 */
int psd(sl_ctx *cx, int n, const double *M, double *out)
{
    vec val((size_t) n), V((size_t) n * n), M2((size_t) n * n);
    int st = sl_eigen_sym(cx, n, (int64_t) n * n, M, 1, val.data(), (int64_t) V.size(), V.data());
    if (st != SL_OK) return st;
    const double lo = eig_untergrenze(n, val.data());
    for (int i = 0; i < n; i++) if (val[i] == val[i] && !(val[i] >= lo)) val[i] = lo;
    vdvt(n, V.data(), val.data(), M2.data());
    for (int j = 0; j < n; j++)
        for (int i = 0; i < n; i++)
            out[i + (size_t) j * n] = (M2[i + (size_t) j * n] + M2[j + (size_t) i * n]) / 2;
    return SL_OK;
}

/* Stichprobenkovarianz wie .sl_cov(R) (use = "everything") */
int cov_s(sl_ctx *cx, int64_t T, int64_t N, const double *R, double *S)
{
    int sd0 = 0;
    return sl_r_cov(cx, T, N, T * N, R, N, 0, NULL, 4, 0, 0, N * N, S, &sd0);
}

void addwarn(int w, int *warn, int nwmax, int *nwarn)
{
    if (*nwarn < nwmax) warn[*nwarn] = w;
    (*nwarn)++;
}

int cov_rec(sl_ctx *cx, int64_t T, int64_t N, const double *R, int type, double *out, int *code, int *warn, int nwmax,
            int *nwarn)
{
    const size_t NN = (size_t) N * N;
    int st = cov_s(cx, T, N, R, out);
    if (st != SL_OK) return st;
    if (type == 1 || N < 2) return SL_OK;
    const int n = (int) N;
    if (type == 2) {                                                     /* Ledoit-Wolf */
        vec cm((size_t) N), X((size_t) T * N), S1(NN), A(NN), acc((size_t) T), buf(NN);
        slc_r_colsums(T, N, R, 0, 1, cm.data());
        for (int64_t j = 0; j < N; j++)
            for (int64_t t = 0; t < T; t++) X[t + j * T] = R[t + j * T] - cm[j];
        slc_crossprod((int) T, n, n, X.data(), X.data(), S1.data());
        for (size_t k = 0; k < NN; k++) S1[k] = S1[k] / (double) T;
        vec dg((size_t) N);
        for (int64_t i = 0; i < N; i++) dg[i] = S1[i * N + i];
        const double m = sl_r_sum(N, dg.data(), 0) / (double) N;
        for (int64_t j = 0; j < N; j++)
            for (int64_t i = 0; i < N; i++) {
                const double a = S1[i + j * N] - (i == j ? m : 0.0);
                A[i + j * N] = a * a;
            }
        const double d2 = sl_r_sum((int64_t) NN, A.data(), 0) / (double) N;
        for (int64_t t = 0; t < T; t++) {                                /* .opt_lw_rows: je Zeile in Spaltenfolge */
            size_t k = 0;
            for (int64_t j = 0; j < N; j++)
                for (int64_t i = 0; i < N; i++, k++) {
                    const double xi = X[t + i * T], xj = X[t + j * T];
                    const double a = (xi * xj) - S1[i + j * N];
                    buf[k] = a * a;
                }
            acc[t] = sl_r_sum((int64_t) NN, buf.data(), 0) / (double) N;   /* = rowSums der Zeile (kompensiert, Folge) */
            SL_POLL(cx, t);
        }
        const double b2 = rmin2(d2, sl_r_sum(T, acc.data(), 0) / ((double) T * (double) T));
        const double a2 = d2 - b2;
        if (!(d2 > 0)) { *code = 1; return SL_OK; }
        const double f1 = b2 / d2, f2 = a2 / d2;
        for (int64_t j = 0; j < N; j++)
            for (int64_t i = 0; i < N; i++) {
                const double sh = (f1 * (i == j ? m : 0.0)) + (f2 * S1[i + j * N]);
                out[i + j * N] = sh * (double) T / (double) (T - 1);
            }
        return SL_OK;
    }
    if (type == 3) {                                                     /* EWMA */
        if (T == 0) {                                                    /* ohne Zeilen: nicht definiert (wie T = 1) */
            for (size_t k = 0; k < NN; k++) out[k] = NAN;
            return SL_OK;
        }
        vec w((size_t) T), e((size_t) T), RW((size_t) T * N), mu((size_t) N), Xs((size_t) T * N), C(NN), w2((size_t) T);
        double hl = (double) T / 4;
        if (!(hl >= 5)) hl = hl != hl ? hl : 5;
        if (!(hl <= PF_HALBWERT_MAX)) hl = hl != hl ? hl : PF_HALBWERT_MAX;
        const double lam = sl_r_pow1(0.5, 1 / hl);
        for (int64_t k = 0; k < T; k++) e[k] = (double) (T - 1 - k);
        slc_r_pow_rec(1, &lam, T, e.data(), w.data());
        const double sw = sl_r_sum(T, w.data(), 0);
        for (int64_t k = 0; k < T; k++) w[k] = w[k] / sw;
        for (int64_t j = 0; j < N; j++) for (int64_t t = 0; t < T; t++) RW[t + j * T] = R[t + j * T] * w[t];
        slc_r_colsums(T, N, RW.data(), 0, 0, mu.data());
        for (int64_t j = 0; j < N; j++)
            for (int64_t t = 0; t < T; t++) Xs[t + j * T] = (R[t + j * T] - mu[j]) * sqrt(w[t]);
        slc_crossprod((int) T, n, n, Xs.data(), Xs.data(), C.data());
        for (int64_t k = 0; k < T; k++) w2[k] = w[k] * w[k];
        const double den = 1 - sl_r_sum(T, w2.data(), 0);
        for (size_t k = 0; k < NN; k++) C[k] = C[k] / den;
        return psd(cx, n, C.data(), out);
    }
    vec sd((size_t) N);
    for (int64_t i = 0; i < N; i++) sd[i] = sqrt(out[i * N + i]);
    if (type == 4) {                                                     /* denoise */
        int all = 1, nna = 0;
        int64_t npos = 0;
        for (int64_t i = 0; i < N; i++) {
            if (sd[i] != sd[i]) nna = 1;
            else if (sd[i] > 0) npos++;
            else all = 0;
        }
        if (all && nna) { *code = 2; return SL_OK; }                     /* if (!all(pos)): NA */
        if (!all) {
            for (size_t k = 0; k < NN; k++) out[k] = out[k] * 0;
            if (nna) { *code = 3; return SL_OK; }                        /* if (sum(pos) > 0): NA */
            if (npos > 0) {
                vec Rp((size_t) (T * npos)), Sp((size_t) (npos * npos));
                std::vector<int64_t> ix;
                for (int64_t i = 0; i < N; i++) if (sd[i] > 0) ix.push_back(i);
                for (int64_t c = 0; c < npos; c++)
                    for (int64_t t = 0; t < T; t++) Rp[t + c * T] = R[t + ix[c] * T];
                st = cov_rec(cx, T, npos, Rp.data(), 4, Sp.data(), code, warn, nwmax, nwarn);
                if (st != SL_OK || *code) return st;
                for (int64_t c = 0; c < npos; c++)
                    for (int64_t r = 0; r < npos; r++) out[ix[r] + ix[c] * N] = Sp[r + c * npos];
            }
            return SL_OK;
        }
        vec C(NN), val((size_t) N), V(NN), C2(NN), C3(NN);
        int w1 = 0;
        slc_r_cov2cor(N, out, C.data(), &w1);
        if (w1) addwarn(1, warn, nwmax, nwarn);
        st = sl_eigen_sym(cx, n, (int64_t) C.size(), C.data(), 1, val.data(), (int64_t) V.size(), V.data());
        if (st != SL_OK) return st;
        const double q = 1 + sqrt((double) N / (double) T), lmax = q * q;
        vec nv;
        for (int64_t i = 0; i < N; i++) if (val[i] < lmax) nv.push_back(val[i]);
        if (nv.size() > 1) {
            const double mn = sl_r_mean((int64_t) nv.size(), nv.data());
            for (int64_t i = 0; i < N; i++) if (val[i] < lmax) val[i] = mn;
        }
        vdvt(n, V.data(), val.data(), C2.data());
        slc_r_cov2cor(N, C2.data(), C3.data(), &w1);
        if (w1) addwarn(2, warn, nwmax, nwarn);
        for (int64_t j = 0; j < N; j++)
            for (int64_t i = 0; i < N; i++) C3[i + j * N] = C3[i + j * N] * (sd[i] * sd[j]);
        return psd(cx, n, C3.data(), out);
    }
    /* Gerber-Statistik (type 5 gerber, 6 gerber_a1) */
    vec Up((size_t) T * N), Dn((size_t) T * N), Mid((size_t) T * N), Uu(NN), Dd(NN), Ud(NN), G(NN);
    for (int64_t j = 0; j < N; j++) {
        const double H = 0.5 * sd[j];
        for (int64_t t = 0; t < T; t++) {
            const int u = ge_(R[t + j * T], H), d = le_(R[t + j * T], -H);
            Up[t + j * T] = lgl_num(u);
            Dn[t + j * T] = lgl_num(d);
            const int o = (u == 1 || d == 1) ? 1 : ((u == 0 && d == 0) ? 0 : -1);   /* Up | Dn */
            Mid[t + j * T] = lgl_num(o < 0 ? -1 : !o);                                /* !(Up | Dn) */
        }
    }
    slc_crossprod((int) T, n, n, Up.data(), Up.data(), Uu.data());
    slc_crossprod((int) T, n, n, Dn.data(), Dn.data(), Dd.data());
    slc_crossprod((int) T, n, n, Up.data(), Dn.data(), Ud.data());
    if (type == 6) {
        for (int64_t j = 0; j < N; j++)
            for (int64_t i = 0; i < N; i++) {
                const double nc = Uu[i + j * N] + Dd[i + j * N], nd = Ud[i + j * N] + Ud[j + i * N];
                const double s = nc + nd;
                G[i + j * N] = s != s ? SLR_NA : (s > 0 ? ((nc - nd) / s) : 0.0);
            }
    } else {
        vec cp(NN);
        slc_crossprod((int) T, n, n, Mid.data(), Mid.data(), cp.data());
        for (int64_t j = 0; j < N; j++)
            for (int64_t i = 0; i < N; i++) {
                const double nc = Uu[i + j * N] + Dd[i + j * N], nd = Ud[i + j * N] + Ud[j + i * N];
                const double den = (double) T - cp[i + j * N];
                G[i + j * N] = den != den ? SLR_NA : (den > 0 ? ((nc - nd) / den) : 0.0);
            }
    }
    for (int64_t i = 0; i < N; i++) G[i * N + i] = 1.0;
    for (int64_t j = 0; j < N; j++)
        for (int64_t i = 0; i < N; i++) G[i + j * N] = G[i + j * N] * (sd[i] * sd[j]);
    if (type == 6) return psd(cx, n, G.data(), out);
    vec ev((size_t) N);
    st = sl_eigen_sym(cx, n, (int64_t) G.size(), G.data(), 0, ev.data(), 0, NULL);
    if (st != SL_OK) return st;
    int na = 0;
    double mn = ev[0];
    for (int64_t i = 0; i < N; i++) { if (ev[i] != ev[i]) na = 1; else if (ev[i] < mn) mn = ev[i]; }
    if (na || mn < eig_untergrenze(n, ev.data())) return psd(cx, n, G.data(), out);
    for (size_t k = 0; k < NN; k++) out[k] = G[k];
    return SL_OK;
}

/* f(y) = 0.5 y'Sy - sum(b log(y)) wie in .risk_parity; *nlog: Zahl der log-Aufrufe mit NaN aus Nicht-NaN */
double rp_f(int N, const double *S, const double *b, const double *y, vec &a, vec &l, int64_t *nlog)
{
    double q = 0.0;
    int bad = 0;
    slc_matmul(1, N, N, y, S, a.data());
    slc_matmul(1, N, 1, a.data(), y, &q);
    for (int i = 0; i < N; i++) {
        l[i] = sl_r_log1(y[i]);
        if (l[i] != l[i] && y[i] == y[i]) bad = 1;
        l[i] = b[i] * l[i];
    }
    if (bad) (*nlog)++;
    return (0.5 * q) - (sl_r_sum(N, l.data(), 0));
}

}  // namespace

extern "C" {

int sl_pf_cov(sl_ctx *cx, int64_t T, int64_t N, int64_t n_R, const double *R, int type, double scale, int64_t cap_S,
              double *S, int *code, int *warn, int nwmax, int *nwarn)
{
    *code = 0;
    *nwarn = 0;
    if (T < 0 || N < 1 || N > 46340 || T > INT_MAX || type < 1 || type > 6)
        return sl_fail(cx, SL_EARG, "interner Fehler: sl_pf_cov: Argumente");
    {
        int64_t tn, nn;
        if (slc_pruef_prod(cx, "sl_pf_cov", "R", T, N, &tn) != SL_OK ||
            slc_pruef_len(cx, "sl_pf_cov", "R", n_R, tn) != SL_OK ||
            slc_pruef_prod(cx, "sl_pf_cov", "S", N, N, &nn) != SL_OK ||
            slc_pruef_cap(cx, "sl_pf_cov", "S", cap_S, nn) != SL_OK)
            return cx->status;
    }
    try {
        int st = cov_rec(cx, T, N, R, type, S, code, warn, nwmax, nwarn);
        if (st == SL_EINTR || st == SL_ENOMEM) return st;
        if (st != SL_OK) { *code = 4; return SL_OK; }                 /* Fehler eines Bausteins: Text in cx->msg */
        if (*code) return SL_OK;
        for (int64_t k = 0; k < N * N; k++) S[k] = S[k] * scale;
        return SL_OK;
    } catch (const std::bad_alloc &) {
        return sl_fail(cx, SL_ENOMEM, "sl_pf_cov: kein Speicher");
    }
}

int sl_pf_risk_parity(sl_ctx *cx, int N, int64_t n_S, const double *S, int64_t n_b, const double *b, double *w,
                      int *code, int64_t cap_nwarn, int64_t *nwarn)
{
    *code = 0;
    if (slc_pruef_cap(cx, "sl_pf_risk_parity", "nwarn", cap_nwarn, 2) != SL_OK) return cx->status;
    nwarn[0] = 0;
    nwarn[1] = 0;
    if (N < 1) return sl_fail(cx, SL_EARG, "interner Fehler: sl_pf_risk_parity: N");
    {
        int64_t nn;
        if (slc_pruef_prod(cx, "sl_pf_risk_parity", "S", N, N, &nn) != SL_OK ||
            slc_pruef_len(cx, "sl_pf_risk_parity", "S", n_S, nn) != SL_OK ||
            slc_pruef_len(cx, "sl_pf_risk_parity", "b", n_b, N) != SL_OK)
            return cx->status;
    }
    try {
        vec y((size_t) N), g((size_t) N), H((size_t) N * N), dx((size_t) N), yn((size_t) N), a((size_t) N),
            l((size_t) N), t((size_t) N);
        for (int i = 0; i < N; i++) {
            const double d = S[(size_t) i * N + i];
            if (d < 0) nwarn[0] = 1;
            y[i] = 1 / sqrt(d);
        }
        double s = sl_r_sum(N, y.data(), 0);
        for (int i = 0; i < N; i++) y[i] = y[i] / s;
        for (int it = 0; it < RP_IT_MAX; it++) {
            slc_matmul(N, N, 1, S, y.data(), g.data());
            for (int i = 0; i < N; i++) g[i] = g[i] - (b[i] / y[i]);
            for (int j = 0; j < N; j++)
                for (int i = 0; i < N; i++)
                    H[i + (size_t) j * N] = S[i + (size_t) j * N] + (i == j ? (b[i] / (y[i] * y[i])) : 0.0);
            for (int i = 0; i < N; i++) dx[i] = g[i];
            int st = sl_solve_spd(cx, N, 1, (int64_t) H.size(), H.data(), (int64_t) dx.size(), dx.data(), NULL);
            if (st == SL_EINTR || st == SL_ENOMEM) return st;
            if (st != SL_OK) { *code = 4; return SL_OK; }             /* Fehler von solve: Text in cx->msg */
            double step = 1;
            int ypos = 1;
            for (int i = 0; i < N; i++) if (!(y[i] > 0)) ypos = 0;          /* isTRUE(all(y > 0)) */
            const double fy = ypos ? rp_f(N, S, b, y.data(), a, l, &nwarn[1]) : 0.0;
            for (;;) {
                int anyc = 0;                                                 /* any(y - step dx <= 0): 1, 0, -1 */
                for (int i = 0; i < N; i++) {
                    yn[i] = y[i] - (step * dx[i]);
                    const int c = le_(yn[i], 0.0);
                    if (c == 1) { anyc = 1; break; }
                    if (c < 0) anyc = -1;
                }
                int cond = anyc;
                if (anyc != 1) {
                    const double fn = rp_f(N, S, b, yn.data(), a, l, &nwarn[1]);
                    const double f0 = ypos ? fy : rp_f(N, S, b, y.data(), a, l, &nwarn[1]);
                    for (int i = 0; i < N; i++) t[i] = g[i] * dx[i];
                    const double rhs = f0 - (RP_ARMIJO * step * sl_r_sum(N, t.data(), 0));
                    const int c2 = (fn != fn || rhs != rhs) ? -1 : (fn > rhs);
                    cond = c2 == 1 ? 1 : (anyc < 0 || c2 < 0 ? -1 : 0);
                }
                if (cond < 0) { *code = 1; return SL_OK; }
                if (!cond) break;
                step = step / 2;
                if (step < RP_SCHRITT_MIN) break;
            }
            double mx = 0.0;
            int nanx = 0;
            for (int i = 0; i < N; i++) {
                y[i] = y[i] - (step * dx[i]);
                const double v = fabs(dx[i] * step);
                if (v != v) nanx = 1; else if (i == 0 || v > mx) mx = v;
            }
            if (nanx) { *code = 2; return SL_OK; }
            if (mx < RP_KONV_TOL) break;
            if (sl_interrupted(cx)) return SL_EINTR;
        }
        s = sl_r_sum(N, y.data(), 0);
        for (int i = 0; i < N; i++) w[i] = y[i] / s;
        return SL_OK;
    } catch (const std::bad_alloc &) {
        return sl_fail(cx, SL_ENOMEM, "sl_pf_risk_parity: kein Speicher");
    }
}

int sl_pf_hrp(sl_ctx *cx, int N, int64_t n_S, const double *S, double *w, int *nwarn, int *code)
{
    *nwarn = 0;
    *code = 0;
    if (N < 1 || N > PF_HRP_N_MAX) return sl_fail(cx, SL_EARG, "interner Fehler: sl_pf_hrp: N");
    {
        int64_t nn;
        if (slc_pruef_prod(cx, "sl_pf_hrp", "S", N, N, &nn) != SL_OK ||
            slc_pruef_len(cx, "sl_pf_hrp", "S", n_S, nn) != SL_OK)
            return cx->status;
    }
    if (N == 1) { w[0] = 1; return SL_OK; }
    try {
        const size_t NN = (size_t) N * N;
        vec C(NN), X(NN), D(NN / 2 + 1), memb((size_t) N, 1.0), height((size_t) N);
        std::vector<int64_t> merge((size_t) 2 * N), ord((size_t) N);
        int wn = 0, wd = 0;
        slc_r_cov2cor(N, S, C.data(), &wn);
        *nwarn = wn;
        for (size_t k = 0; k < NN; k++) {
            double d = (1 - C[k]) / 2;
            if (d < 0) d = 0;
            X[k] = sqrt(d);
        }
        slc_r_dist(N, N, X.data(), 1, 2.0, D.data(), &wd);
        const int64_t nd = (int64_t) N * (N - 1) / 2;
        for (int64_t k = 0; k < nd; k++) if (!isfinite(D[k])) { *code = 1; return SL_OK; }
        int st = slc_r_hclust(N, 2, memb.data(), D.data(), merge.data(), height.data(), ord.data());
        if (st != SL_OK) return sl_fail(cx, st, "hclust: %s", st == SL_ENOMEM ? "kein Speicher" : "interner Fehler");
        for (int i = 0; i < N; i++) w[i] = 1;
        std::vector<std::vector<int> > cl(1), nx;
        for (int i = 0; i < N; i++) cl[0].push_back((int) ord[i] - 1);
        vec a, sub, iv, t;
        auto cv = [&](const std::vector<int> &ix) {
            const int k = (int) ix.size();
            sub.assign((size_t) k * k, 0.0);
            iv.assign((size_t) k, 0.0);
            t.assign((size_t) k, 0.0);
            for (int c = 0; c < k; c++)
                for (int r = 0; r < k; r++) sub[r + (size_t) c * k] = S[ix[r] + (size_t) ix[c] * N];
            for (int i = 0; i < k; i++) iv[i] = 1 / sub[i + (size_t) i * k];
            const double s = sl_r_sum(k, iv.data(), 0);
            for (int i = 0; i < k; i++) iv[i] = iv[i] / s;
            double q = 0.0;
            slc_matmul(1, k, k, iv.data(), sub.data(), t.data());
            slc_matmul(1, k, 1, t.data(), iv.data(), &q);
            return q;
        };
        while (!cl.empty()) {
            nx.clear();
            for (const std::vector<int> &c : cl) {
                if (c.size() <= 1) continue;
                const size_t h = c.size() / 2;
                std::vector<int> c1(c.begin(), c.begin() + h), c2(c.begin() + h, c.end());
                const double v1 = cv(c1), v2 = cv(c2), al = 1 - (v1 / (v1 + v2));
                for (int i : c1) w[i] = w[i] * al;
                for (int i : c2) w[i] = w[i] * (1 - al);
                nx.push_back(c1);
                nx.push_back(c2);
            }
            cl.swap(nx);
        }
        const double s = sl_r_sum(N, w, 0);
        for (int i = 0; i < N; i++) w[i] = w[i] / s;
        return SL_OK;
    } catch (const std::bad_alloc &) {
        return sl_fail(cx, SL_ENOMEM, "sl_pf_hrp: kein Speicher");
    }
}

int sl_pf_cpcv_masks(sl_ctx *cx, int64_t T, const int32_t *grp, int k, const int32_t *combo, int64_t purge,
                     int64_t embargo, unsigned char *test, unsigned char *train)
{
    int64_t t, a, b, u;
    const int64_t after = purge > embargo ? purge : embargo;
    if (T < 0 || k < 0 || purge < 0 || embargo < 0) return sl_fail(cx, SL_EARG, "interner Fehler: sl_pf_cpcv_masks");
    if ((T > 0 && (!grp || !test || !train)) || (k > 0 && !combo))
        return sl_fail(cx, SL_EARG, "interner Fehler: sl_pf_cpcv_masks: Feld fehlt (NULL)");
    for (t = 0; t < T; t++) {
        int in = 0;
        for (int j = 0; j < k && !in; j++) in = grp[t] == combo[j];
        test[t] = (unsigned char) in;
        train[t] = (unsigned char) !in;
    }
    for (t = 0; t < T; t++) {                      /* Testblöcke: Beginn s0 und Ende e (1-basiert wie in R) */
        if (test[t] && (t == 0 || !test[t - 1])) {
            a = t + 1 - purge; b = t;               /* drop_rows(s0 - purge, s0 - 1) */
            if (a < 1) a = 1;
            if (b > T) b = T;
            for (u = a; u <= b; u++) train[u - 1] = 0;
        }
    }
    for (t = 0; t < T; t++) {
        if (test[t] && (t == T - 1 || !test[t + 1])) {
            a = t + 2;                              /* drop_rows(e + 1, e + max(purge, embargo)) */
            b = after >= T - (t + 1) ? T : t + 1 + after;
            for (u = a; u <= b; u++) train[u - 1] = 0;
        }
    }
    return SL_OK;
}

}  /* extern "C" */
