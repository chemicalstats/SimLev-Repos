/* core/cabi_pla.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich PLA (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_por_research.h"

/* Vorwaertssimulation von planning_goal() (seit 1.7.0; slk_por_research.h, goal_forward): Zustand rs (wird
 * fortgeschrieben; Julia rechnet auf einer Kopie), R S x K, grid (ng), cf (h), pol (h x ng), start, goal, wmin, n_sim,
 * p_dp -> terminal (n_sim), choice (h x n_sim), success (n_sim; 0/1, NA = INT_MIN), kz (3), *warn */
SIMLEV_C_EXPORT int simlev_c_goal_forward(sl_rng* rs, const double* R, int64_t S, int64_t K, const double* grid,
                                          int64_t ng, const double* cf, int64_t h, const int32_t* pol, double start,
                                          double goal, double wmin, int64_t n_sim, double p_dp, double* terminal,
                                          int32_t* choice, int32_t* success, double* kz, int32_t* warn, sl_ctx* cx) {
    return cabi::run([&] {
        int w = 0;
        if (!simlev::goal_forward(S, K, R, ng, grid, h, cf, pol, start, goal, wmin, n_sim, p_dp, rs, terminal, choice,
                                  success, kz, &w, cx))
            cabi::badcall("goal_forward: Argumente passen nicht");
        *warn = w;
    });
}

/* Rueckwaertsrekursion von planning_goal() (seit 1.5.0; slk_por_research.h, goal_dp): R S x K, grid (ng), cf (h),
 * tie (K) -> stat (K), pol (h x ng), val (ng x (h + 1)), *p_dp, *ncoll (-1 bei Fehler der Verteilungen) */
SIMLEV_C_EXPORT int simlev_c_goal_dp(const double* R, int64_t S, int64_t K, const double* grid, int64_t ng,
                                     const double* cf, int64_t h, double goal, double wmin, double wmax, double sv,
                                     const double* tie, double* stat, int32_t* pol, double* val, double* p_dp,
                                     int64_t* ncoll) {
    return cabi::run([&] {
        if (S < 1 || K < 1 || ng < 2 || h < 1) cabi::badcall("goal_dp: Abmessungen passen nicht");
        *ncoll = simlev::goal_dp((int) S, (int) K, R, (int) ng, grid, (int) h, cf, goal, wmin, wmax, sv, tie, stat, pol,
                                 val, p_dp);
    });
}
