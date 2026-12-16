/* core/cabi_pla.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich PLA (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_por_research.h"

/* Vorwaertssimulation von planning_goal() (seit 1.7.0; slk_por_research.h, goal_forward): Zustand rs (wird
 * fortgeschrieben; Julia rechnet auf einer Kopie), R S x K, grid (ng), cf (h), pol (h x ng), start, goal, wmin, n_sim,
 * p_dp -> terminal (n_sim), choice (h x n_sim), success (n_sim; 0/1, NA = INT_MIN), kz (3), *warn. Laengen hinter dem
 * Feld: n_R (S K), n_pol (h ng), cap_choice (mindestens h n_sim), cap_kz (mindestens 3); geprueft im Kern */
SIMLEV_C_EXPORT int simlev_c_goal_forward(sl_rng* rs, const double* R, int64_t n_R, int64_t S, int64_t K,
                                          const double* grid, int64_t ng, const double* cf, int64_t h,
                                          const int32_t* pol, int64_t n_pol, double start, double goal, double wmin,
                                          int64_t n_sim, double p_dp, double* terminal, int32_t* choice,
                                          int64_t cap_choice, int32_t* success, double* kz, int64_t cap_kz,
                                          int32_t* warn, sl_ctx* cx) {
    return cabi::run([&] {
        int w = 0;
        if (!simlev::goal_forward(S, K, n_R, R, ng, grid, h, cf, n_pol, pol, start, goal, wmin, n_sim, p_dp, rs,
                                  terminal, cap_choice, choice, success, cap_kz, kz, &w, cx))
            cabi::badcall("goal_forward: Argumente passen nicht");
        *warn = w;
    });
}

/* Rueckwaertsrekursion von planning_goal() (seit 1.5.0; slk_por_research.h, goal_dp): R S x K, grid (ng), cf (h),
 * tie (K) -> stat (K), pol (h x ng), val (ng x (h + 1)), *p_dp, *ncoll (-1 bei Fehler der Verteilungen). Laengen hinter
 * dem Feld: n_R (S K), n_tie (K), cap_pol (mindestens h ng), cap_val (mindestens ng (h + 1)); geprueft im Kern; S, K,
 * ng, h hoechstens INT_MAX vor der Umwandlung */
SIMLEV_C_EXPORT int simlev_c_goal_dp(const double* R, int64_t n_R, int64_t S, int64_t K, const double* grid,
                                     int64_t ng, const double* cf, int64_t h, double goal, double wmin, double wmax,
                                     double sv, const double* tie, int64_t n_tie, double* stat, int32_t* pol,
                                     int64_t cap_pol, double* val, int64_t cap_val, double* p_dp, int64_t* ncoll) {
    return cabi::run([&] {
        if (S < 1 || K < 1 || ng < 2 || h < 1) cabi::badcall("goal_dp: Abmessungen passen nicht");
        simlev::pla_bereich_("goal_dp", "S", (double) S, S <= INT_MAX, "[1, 2147483647]");
        simlev::pla_bereich_("goal_dp", "K", (double) K, K <= INT_MAX, "[1, 2147483647]");
        simlev::pla_bereich_("goal_dp", "ng", (double) ng, ng <= INT_MAX, "[2, 2147483647]");
        simlev::pla_bereich_("goal_dp", "h", (double) h, h <= INT_MAX, "[1, 2147483647]");
        *ncoll = simlev::goal_dp((int) S, (int) K, n_R, R, (int) ng, grid, (int) h, cf, goal, wmin, wmax, sv, n_tie,
                                 tie, stat, cap_pol, pol, cap_val, val, p_dp);
    });
}
