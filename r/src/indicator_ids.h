/* core/indicator_ids.h -- erzeugt von core/gen_indikatoren.py aus core/indikatoren.tsv – nicht von Hand ändern.
 *
 * Kennzahlen der Indikatorbibliothek (Familie = Funktionsnummer, Methode = Kennzahl in der Funktion),
 * Parameterplätze (IND_<FUNKTION>_P_<ARGUMENT>, 0-basiert), n_par und n_out je Methode, Standards, Bereiche
 * und Geltung je Argument und Methode. Gelesen nur von core/slk_ind_core.h (Prüfung des Aufrufs und
 * Standards für nicht gesetzte Plätze, Schritt 1). Werte im Parameterfeld: Zahl; Wahrheitswert
 * 0/1; Auswahl 1-basiert in der Reihenfolge der Tabelle; NaN = nicht gesetzt. */
#ifndef SIMLEV_INDICATOR_IDS_H
#define SIMLEV_INDICATOR_IDS_H

#include <math.h>

#define IND_NAN (NAN)
#define IND_INF (INFINITY)

/* Typen der Argumente */
#define IND_T_GANZ 1
#define IND_T_ZAHL 2
#define IND_T_WAHR 3
#define IND_T_AUSWAHL 4
#define IND_T_REIHE 5

/* Eintrag je (Methode, Argument): gilt (0/1), Pflicht (0/1), Standard (NaN = keiner), Bereich, Zahl der
 * Auswahlwerte */
typedef struct { int gilt, pflicht, typ; double std, lo, hi; int lo_offen, hi_offen, n_werte; } ind_arg;
/* Eintrag je Methode */
/* Eintrag je Methode; k = Zahl der Eingabespalten (0 = beliebig viele), ppy_platz = Platz des Arguments ppy
 * (-1: ohne) */
typedef struct { int fam, method, umgesetzt, laufend, n_par, n_out, k, ppy_platz; const char* funktion;
                 const char* name; const ind_arg* args; } ind_meth;

/* ---- indicator_rolling (Familie 1) ---- */
#define IND_FAM_ROLLING 1
#define IND_ROLLING_SUM 1
#define IND_ROLLING_MEAN 2
#define IND_ROLLING_MIN 3
#define IND_ROLLING_MAX 4
#define IND_ROLLING_RANGE 5
#define IND_ROLLING_VAR 6
#define IND_ROLLING_SD 7
#define IND_ROLLING_ZSCORE 8
#define IND_ROLLING_WILDER_SUM 9
#define IND_ROLLING_P_N 0
#define IND_ROLLING_P_SAMPLE 1
#define IND_ROLLING_P_CUMULATIVE 2
#define IND_ROLLING_NPAR 3
static const ind_arg ind_args_rolling_sum[3] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rolling_mean[3] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rolling_min[3] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rolling_max[3] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rolling_range[3] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rolling_var[3] = {
    {1, 0, 1, 10.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 3, 1.0, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rolling_sd[3] = {
    {1, 0, 1, 10.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 3, 1.0, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rolling_zscore[3] = {
    {1, 1, 1, IND_NAN, 2.0, IND_INF, 0, 1, 0},
    {1, 1, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rolling_wilder_sum[3] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};

/* ---- indicator_quantile (Familie 2) ---- */
#define IND_FAM_QUANTILE 2
#define IND_QUANTILE_MEDIAN 1
#define IND_QUANTILE_QUANTILE 2
#define IND_QUANTILE_MAD 3
#define IND_QUANTILE_PERCENT_RANK 4
#define IND_QUANTILE_P_N 0
#define IND_QUANTILE_P_PROB 1
#define IND_QUANTILE_P_CONSTANT 2
#define IND_QUANTILE_P_TIES 3
#define IND_QUANTILE_P_CURRENT 4
#define IND_QUANTILE_NPAR 5
static const ind_arg ind_args_quantile_median[5] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_quantile_quantile[5] = {
    {1, 0, 1, 100.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 2, 0.5, 0.0, 1.0, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_quantile_mad[5] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, 1.4826, 0.0, IND_INF, 1, 1, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_quantile_percent_rank[5] = {
    {1, 0, 1, 260.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
};

/* ---- indicator_correlation (Familie 3) ---- */
#define IND_FAM_CORRELATION 3
#define IND_CORRELATION_COR 1
#define IND_CORRELATION_COV 2
#define IND_CORRELATION_P_Y 0
#define IND_CORRELATION_P_N 1
#define IND_CORRELATION_NPAR 2
static const ind_arg ind_args_correlation_cor[2] = {
    {1, 1, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 1, 10.0, 2.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_correlation_cov[2] = {
    {1, 1, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 1, 10.0, 2.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_regression (Familie 4) ---- */
#define IND_FAM_REGRESSION 4
#define IND_REGRESSION_VALUE 1
#define IND_REGRESSION_FORECAST 2
#define IND_REGRESSION_ANGLE 3
#define IND_REGRESSION_T 4
#define IND_REGRESSION_SLOPE 5
#define IND_REGRESSION_INTERCEPT 6
#define IND_REGRESSION_R2 7
#define IND_REGRESSION_COR 8
#define IND_REGRESSION_CLENOW 9
#define IND_REGRESSION_P_N 0
#define IND_REGRESSION_P_Y 1
#define IND_REGRESSION_P_LOG 2
#define IND_REGRESSION_P_PPY 3
#define IND_REGRESSION_NPAR 4
static const ind_arg ind_args_regression_value[4] = {
    {1, 0, 1, 14.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_regression_forecast[4] = {
    {1, 0, 1, 14.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_regression_angle[4] = {
    {1, 0, 1, 14.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_regression_t[4] = {
    {1, 1, 1, IND_NAN, 3.0, IND_INF, 0, 1, 0},
    {1, 0, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_regression_slope[4] = {
    {1, 0, 1, 14.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_regression_intercept[4] = {
    {1, 0, 1, 14.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_regression_r2[4] = {
    {1, 1, 1, IND_NAN, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_regression_cor[4] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_regression_clenow[4] = {
    {1, 0, 1, 90.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 5, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 3, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, IND_NAN, 0.0, IND_INF, 1, 1, 0},
};

/* ---- indicator_ma (Familie 5) ---- */
#define IND_FAM_MA 5
#define IND_MA_SMA 1
#define IND_MA_WMA 2
#define IND_MA_ALMA 3
#define IND_MA_EMA 4
#define IND_MA_WILDER 5
#define IND_MA_DEMA 6
#define IND_MA_TEMA 7
#define IND_MA_TILLSON_GD 8
#define IND_MA_TILLSON 9
#define IND_MA_HMA 10
#define IND_MA_ZLEMA 11
#define IND_MA_MEDIAN 12
#define IND_MA_P_N 0
#define IND_MA_P_LAMBDA 1
#define IND_MA_P_START 2
#define IND_MA_P_V 3
#define IND_MA_P_OFFSET 4
#define IND_MA_P_SIGMA 5
#define IND_MA_P_ZLEMA_FORM 6
#define IND_MA_NPAR 7
static const ind_arg ind_args_ma_sma[7] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_wma[7] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_alma[7] = {
    {1, 0, 1, 9.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, 0.85, 0.0, 1.0, 0, 0, 0},
    {1, 0, 2, 6.0, 0.0, IND_INF, 1, 1, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_ema[7] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 2, IND_NAN, 0.0, 1.0, 1, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_wilder[7] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_dema[7] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_tema[7] = {
    {1, 0, 1, 30.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_tillson_gd[7] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {1, 0, 2, 1.0, -IND_INF, IND_INF, 1, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_tillson[7] = {
    {1, 0, 1, 5.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {1, 0, 2, 0.7, -IND_INF, IND_INF, 1, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_hma[7] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_zlema[7] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
};
static const ind_arg ind_args_ma_median[7] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 2},
};

/* ---- indicator_adaptive_ma (Familie 6) ---- */
#define IND_FAM_ADAPTIVE_MA 6
#define IND_ADAPTIVE_MA_KAMA 1
#define IND_ADAPTIVE_MA_FRAMA 2
#define IND_ADAPTIVE_MA_MAMA 3
#define IND_ADAPTIVE_MA_EHLERS 4
#define IND_ADAPTIVE_MA_P_N 0
#define IND_ADAPTIVE_MA_P_FAST 1
#define IND_ADAPTIVE_MA_P_SLOW 2
#define IND_ADAPTIVE_MA_P_FAST_LIMIT 3
#define IND_ADAPTIVE_MA_P_SLOW_LIMIT 4
#define IND_ADAPTIVE_MA_NPAR 5
static const ind_arg ind_args_adaptive_ma_kama[5] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 2.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 30.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_adaptive_ma_frama[5] = {
    {1, 0, 1, 16.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_adaptive_ma_mama[5] = {
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, 0.5, 0.0, 1.0, 1, 0, 0},
    {1, 0, 2, 0.05, 0.0, 1.0, 1, 0, 0},
};
static const ind_arg ind_args_adaptive_ma_ehlers[5] = {
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};

/* ---- indicator_filter (Familie 7) ---- */
#define IND_FAM_FILTER 7
#define IND_FILTER_SUPERSMOOTHER 1
#define IND_FILTER_BUTTERWORTH 2
#define IND_FILTER_GAUSS 3
#define IND_FILTER_HIGHPASS 4
#define IND_FILTER_BANDPASS 5
#define IND_FILTER_LAGUERRE 6
#define IND_FILTER_ROOFING 7
#define IND_FILTER_DECYCLER 8
#define IND_FILTER_ULTIMATE 9
#define IND_FILTER_KALMAN 10
#define IND_FILTER_P_PERIOD 0
#define IND_FILTER_P_PERIOD2 1
#define IND_FILTER_P_POLES 2
#define IND_FILTER_P_BANDWIDTH 3
#define IND_FILTER_P_GAMMA 4
#define IND_FILTER_P_Q 5
#define IND_FILTER_NPAR 6
static const ind_arg ind_args_filter_supersmoother[6] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_filter_butterworth[6] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 1, 2.0, 2.0, 3.0, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_filter_gauss[6] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 1, 2.0, 1.0, 4.0, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_filter_highpass[6] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_filter_bandpass[6] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, 0.1, 0.0, 1.0, 1, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_filter_laguerre[6] = {
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, 0.8, 0.0, 1.0, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_filter_roofing[6] = {
    {1, 0, 1, 48.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 10.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_filter_decycler[6] = {
    {1, 0, 1, 125.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_filter_ultimate[6] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_filter_kalman[6] = {
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 1, 2, IND_NAN, 0.0, IND_INF, 1, 1, 0},
};

/* ---- indicator_trend_mode (Familie 8) ---- */
#define IND_FAM_TREND_MODE 8
#define IND_TREND_MODE_HILBERT 1
#define IND_TREND_MODE_NPAR 0

/* ---- indicator_cog (Familie 9) ---- */
#define IND_FAM_COG 9
#define IND_COG_COG 1
#define IND_COG_P_N 0
#define IND_COG_NPAR 1
static const ind_arg ind_args_cog_cog[1] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_distance (Familie 10) ---- */
#define IND_FAM_DISTANCE 10
#define IND_DISTANCE_RETURN 1
#define IND_DISTANCE_RATIO 2
#define IND_DISTANCE_VOL 3
#define IND_DISTANCE_P_N 0
#define IND_DISTANCE_P_MA 1
#define IND_DISTANCE_P_VOL_N 2
#define IND_DISTANCE_P_V 3
#define IND_DISTANCE_NPAR 4
static const ind_arg ind_args_distance_return[4] = {
    {1, 1, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 1, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 12},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, IND_NAN, -IND_INF, IND_INF, 1, 1, 0},
};
static const ind_arg ind_args_distance_ratio[4] = {
    {1, 1, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 1, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 12},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, IND_NAN, -IND_INF, IND_INF, 1, 1, 0},
};
static const ind_arg ind_args_distance_vol[4] = {
    {1, 1, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 1, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 12},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 2, IND_NAN, -IND_INF, IND_INF, 1, 1, 0},
};

/* ---- indicator_macd (Familie 11) ---- */
#define IND_FAM_MACD 11
#define IND_MACD_PRICE 1
#define IND_MACD_PERCENT 2
#define IND_MACD_P_FAST 0
#define IND_MACD_P_SLOW 1
#define IND_MACD_P_SIGNAL 2
#define IND_MACD_P_MA 3
#define IND_MACD_NPAR 4
static const ind_arg ind_args_macd_price[4] = {
    {1, 0, 1, 12.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 26.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 9.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
};
static const ind_arg ind_args_macd_percent[4] = {
    {1, 0, 1, 12.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 26.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 9.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
};

/* ---- indicator_trix (Familie 12) ---- */
#define IND_FAM_TRIX 12
#define IND_TRIX_TRIX 1
#define IND_TRIX_P_N 0
#define IND_TRIX_P_SIGNAL 1
#define IND_TRIX_NPAR 2
static const ind_arg ind_args_trix_trix[2] = {
    {1, 0, 1, 20.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 9.0, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_roc (Familie 13) ---- */
#define IND_FAM_ROC 13
#define IND_ROC_RETURN 1
#define IND_ROC_LOG 2
#define IND_ROC_DIFF 3
#define IND_ROC_SIGN 4
#define IND_ROC_P_N 0
#define IND_ROC_P_SKIP 1
#define IND_ROC_P_UNIT 2
#define IND_ROC_P_ACCEL 3
#define IND_ROC_P_SMOOTH 4
#define IND_ROC_P_MA 5
#define IND_ROC_NPAR 6
static const ind_arg ind_args_roc_return[6] = {
    {1, 0, 1, 1.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 0.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
};
static const ind_arg ind_args_roc_log[6] = {
    {1, 0, 1, 1.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 0.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
};
static const ind_arg ind_args_roc_diff[6] = {
    {1, 0, 1, 1.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 0.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
};
static const ind_arg ind_args_roc_sign[6] = {
    {1, 0, 1, 1.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 0.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 3},
};

/* ---- indicator_rsi (Familie 14) ---- */
#define IND_FAM_RSI 14
#define IND_RSI_WILDER 1
#define IND_RSI_CUTLER 2
#define IND_RSI_CHANDE 3
#define IND_RSI_EHLERS 4
#define IND_RSI_P_N 0
#define IND_RSI_P_GAMMA 1
#define IND_RSI_NPAR 2
static const ind_arg ind_args_rsi_wilder[2] = {
    {1, 0, 1, 14.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rsi_cutler[2] = {
    {1, 0, 1, 14.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rsi_chande[2] = {
    {1, 0, 1, 14.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_rsi_ehlers[2] = {
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, 0.5, 0.0, 1.0, 0, 1, 0},
};

/* ---- indicator_stochastic (Familie 15) ---- */
#define IND_FAM_STOCHASTIC 15
#define IND_STOCHASTIC_PERCENT 1
#define IND_STOCHASTIC_WILLIAMS 2
#define IND_STOCHASTIC_P_N 0
#define IND_STOCHASTIC_P_SMOOTH_K 1
#define IND_STOCHASTIC_P_SMOOTH_D 2
#define IND_STOCHASTIC_P_SOURCE 3
#define IND_STOCHASTIC_P_RSI_N 4
#define IND_STOCHASTIC_NPAR 5
static const ind_arg ind_args_stochastic_percent[5] = {
    {1, 0, 1, 14.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 3.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 3.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_stochastic_williams[5] = {
    {1, 0, 1, 14.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 1.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_connors_rsi (Familie 16) ---- */
#define IND_FAM_CONNORS_RSI 16
#define IND_CONNORS_RSI_CONNORS 1
#define IND_CONNORS_RSI_P_N_RSI 0
#define IND_CONNORS_RSI_P_N_STREAK 1
#define IND_CONNORS_RSI_P_N_RANK 2
#define IND_CONNORS_RSI_NPAR 3
static const ind_arg ind_args_connors_rsi_connors[3] = {
    {1, 0, 1, 3.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 2.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 100.0, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_tsi (Familie 17) ---- */
#define IND_FAM_TSI 17
#define IND_TSI_BLAU 1
#define IND_TSI_P_LONG 0
#define IND_TSI_P_SHORT 1
#define IND_TSI_P_SIGNAL 2
#define IND_TSI_NPAR 3
static const ind_arg ind_args_tsi_blau[3] = {
    {1, 0, 1, 25.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 13.0, 1.0, IND_INF, 0, 1, 0},
    {1, 1, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_cci (Familie 18) ---- */
#define IND_FAM_CCI 18
#define IND_CCI_LAMBERT 1
#define IND_CCI_P_N 0
#define IND_CCI_P_C 1
#define IND_CCI_NPAR 2
static const ind_arg ind_args_cci_lambert[2] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 2, 0.015, 0.0, IND_INF, 1, 1, 0},
};

/* ---- indicator_schaff (Familie 19) ---- */
#define IND_FAM_SCHAFF 19
#define IND_SCHAFF_SCHAFF 1
#define IND_SCHAFF_P_FAST 0
#define IND_SCHAFF_P_SLOW 1
#define IND_SCHAFF_P_CYCLE 2
#define IND_SCHAFF_P_FACTOR 3
#define IND_SCHAFF_NPAR 4
static const ind_arg ind_args_schaff_schaff[4] = {
    {1, 0, 1, 23.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 50.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 2, 0.5, 0.0, 1.0, 1, 0, 0},
};

/* ---- indicator_volatility (Familie 20) ---- */
#define IND_FAM_VOLATILITY 20
#define IND_VOLATILITY_CLOSE 1
#define IND_VOLATILITY_EWMA 2
#define IND_VOLATILITY_CHAIKIN 3
#define IND_VOLATILITY_P_N 0
#define IND_VOLATILITY_P_LAMBDA 1
#define IND_VOLATILITY_P_ROC_N 2
#define IND_VOLATILITY_P_OUTPUT 3
#define IND_VOLATILITY_P_REGIME_N 4
#define IND_VOLATILITY_P_PPY 5
#define IND_VOLATILITY_NPAR 6
static const ind_arg ind_args_volatility_close[6] = {
    {1, 0, 1, 10.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 2, IND_NAN, 0.0, IND_INF, 1, 1, 0},
};
static const ind_arg ind_args_volatility_ewma[6] = {
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 2, 0.94, 0.0, 1.0, 1, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 2, IND_NAN, 0.0, IND_INF, 1, 1, 0},
};
static const ind_arg ind_args_volatility_chaikin[6] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 2},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};

/* ---- indicator_atr (Familie 21) ---- */
#define IND_FAM_ATR 21
#define IND_ATR_ATR 2
#define IND_ATR_TR 1
#define IND_ATR_NATR 3
#define IND_ATR_P_N 0
#define IND_ATR_NPAR 1
static const ind_arg ind_args_atr_atr[1] = {
    {1, 0, 1, 14.0, 1.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_atr_tr[1] = {
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_atr_natr[1] = {
    {1, 0, 1, 14.0, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_bands (Familie 22) ---- */
#define IND_FAM_BANDS 22
#define IND_BANDS_BOLLINGER 1
#define IND_BANDS_KELTNER 2
#define IND_BANDS_DONCHIAN 3
#define IND_BANDS_ENVELOPE 4
#define IND_BANDS_P_N 0
#define IND_BANDS_P_K 1
#define IND_BANDS_P_ATR_N 2
#define IND_BANDS_P_MA 3
#define IND_BANDS_P_LAG 4
#define IND_BANDS_NPAR 5
static const ind_arg ind_args_bands_bollinger[5] = {
    {1, 0, 1, 20.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 2, 2.0, 0.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 0, 4, 1.0, IND_NAN, IND_NAN, 0, 0, 12},
    {1, 0, 1, 0.0, 0.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_bands_keltner[5] = {
    {1, 0, 1, 20.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 2, 2.0, 0.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 4, 4.0, IND_NAN, IND_NAN, 0, 0, 12},
    {1, 0, 1, 0.0, 0.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_bands_donchian[5] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 2, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {0, 0, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 12},
    {1, 0, 1, 0.0, 0.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_bands_envelope[5] = {
    {1, 1, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 1, 2, IND_NAN, 0.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
    {1, 1, 4, IND_NAN, IND_NAN, IND_NAN, 0, 0, 12},
    {1, 0, 1, 0.0, 0.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_stop (Familie 23) ---- */
#define IND_FAM_STOP 23
#define IND_STOP_CHANDELIER 1
#define IND_STOP_SUPERTREND 2
#define IND_STOP_P_N 0
#define IND_STOP_P_K 1
#define IND_STOP_NPAR 2
static const ind_arg ind_args_stop_chandelier[2] = {
    {1, 0, 1, 22.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 2, 3.0, 0.0, IND_INF, 1, 1, 0},
};
static const ind_arg ind_args_stop_supertrend[2] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 2, 3.0, 0.0, IND_INF, 1, 1, 0},
};

/* ---- indicator_sar (Familie 24) ---- */
#define IND_FAM_SAR 24
#define IND_SAR_WILDER 1
#define IND_SAR_P_AF_START 0
#define IND_SAR_P_AF_STEP 1
#define IND_SAR_P_AF_MAX 2
#define IND_SAR_NPAR 3
static const ind_arg ind_args_sar_wilder[3] = {
    {1, 0, 2, 0.02, 0.0, 1.0, 1, 0, 0},
    {1, 0, 2, 0.02, 0.0, 1.0, 0, 0, 0},
    {1, 0, 2, 0.2, 0.0, 1.0, 1, 0, 0},
};

/* ---- indicator_ichimoku (Familie 25) ---- */
#define IND_FAM_ICHIMOKU 25
#define IND_ICHIMOKU_HOSODA 1
#define IND_ICHIMOKU_P_TENKAN 0
#define IND_ICHIMOKU_P_KIJUN 1
#define IND_ICHIMOKU_P_SENKOU 2
#define IND_ICHIMOKU_NPAR 3
static const ind_arg ind_args_ichimoku_hosoda[3] = {
    {1, 0, 1, 9.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 26.0, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 52.0, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_aroon (Familie 26) ---- */
#define IND_FAM_AROON 26
#define IND_AROON_CHANDE 1
#define IND_AROON_P_N 0
#define IND_AROON_NPAR 1
static const ind_arg ind_args_aroon_chande[1] = {
    {1, 0, 1, 20.0, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_adx (Familie 27) ---- */
#define IND_FAM_ADX 27
#define IND_ADX_WILDER 1
#define IND_ADX_P_N 0
#define IND_ADX_NPAR 1
static const ind_arg ind_args_adx_wilder[1] = {
    {1, 0, 1, 14.0, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_efficiency (Familie 28) ---- */
#define IND_FAM_EFFICIENCY 28
#define IND_EFFICIENCY_DREISS 1
#define IND_EFFICIENCY_KAUFMAN 2
#define IND_EFFICIENCY_WHITE 3
#define IND_EFFICIENCY_P_N 0
#define IND_EFFICIENCY_NPAR 1
static const ind_arg ind_args_efficiency_dreiss[1] = {
    {1, 0, 1, 14.0, 2.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_efficiency_kaufman[1] = {
    {1, 0, 1, 10.0, 1.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_efficiency_white[1] = {
    {1, 0, 1, 28.0, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_persistence (Familie 29) ---- */
#define IND_FAM_PERSISTENCE 29
#define IND_PERSISTENCE_HURST 1
#define IND_PERSISTENCE_PENG 2
#define IND_PERSISTENCE_P_N 0
#define IND_PERSISTENCE_P_SCALES 1
#define IND_PERSISTENCE_P_ORDER 2
#define IND_PERSISTENCE_NPAR 3
static const ind_arg ind_args_persistence_hurst[3] = {
    {1, 0, 1, 504.0, 8.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 50.0, 2.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_persistence_peng[3] = {
    {1, 0, 1, 504.0, 8.0, IND_INF, 0, 1, 0},
    {1, 0, 1, IND_NAN, 3.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 1.0, 1.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_variance_ratio (Familie 30) ---- */
#define IND_FAM_VARIANCE_RATIO 30
#define IND_VARIANCE_RATIO_RATIO 1
#define IND_VARIANCE_RATIO_Z 2
#define IND_VARIANCE_RATIO_Z_HOMO 3
#define IND_VARIANCE_RATIO_P_N 0
#define IND_VARIANCE_RATIO_P_Q 1
#define IND_VARIANCE_RATIO_NPAR 2
static const ind_arg ind_args_variance_ratio_ratio[2] = {
    {1, 0, 1, 252.0, 3.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 2.0, 2.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_variance_ratio_z[2] = {
    {1, 0, 1, 252.0, 3.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 2.0, 2.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_variance_ratio_z_homo[2] = {
    {1, 0, 1, 252.0, 3.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 2.0, 2.0, IND_INF, 0, 1, 0},
};

/* ---- indicator_turbulence (Familie 31) ---- */
#define IND_FAM_TURBULENCE 31
#define IND_TURBULENCE_KRITZMAN 1
#define IND_TURBULENCE_P_N 0
#define IND_TURBULENCE_P_PER_ASSET 1
#define IND_TURBULENCE_NPAR 2
static const ind_arg ind_args_turbulence_kritzman[2] = {
    {1, 0, 1, 2520.0, 2.0, IND_INF, 0, 1, 0},
    {1, 0, 3, 0.0, IND_NAN, IND_NAN, 0, 0, 0},
};

/* ---- indicator_drawdown (Familie 32) ---- */
#define IND_FAM_DRAWDOWN 32
#define IND_DRAWDOWN_DEPTH 1
#define IND_DRAWDOWN_DURATION 2
#define IND_DRAWDOWN_MAX 3
#define IND_DRAWDOWN_ULCER 4
#define IND_DRAWDOWN_VIX_FIX 5
#define IND_DRAWDOWN_P_WINDOW 0
#define IND_DRAWDOWN_P_N 1
#define IND_DRAWDOWN_NPAR 2
static const ind_arg ind_args_drawdown_depth[2] = {
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_drawdown_duration[2] = {
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};
static const ind_arg ind_args_drawdown_max[2] = {
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 0, 1, 756.0, 1.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_drawdown_ulcer[2] = {
    {1, 0, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
    {1, 1, 1, IND_NAN, 1.0, IND_INF, 0, 1, 0},
};
static const ind_arg ind_args_drawdown_vix_fix[2] = {
    {1, 0, 1, 22.0, 1.0, IND_INF, 0, 1, 0},
    {0, 0, 1, IND_NAN, IND_NAN, IND_NAN, 0, 0, 0},
};

/* ---- indicator_sharpe (Familie 33) ---- */
#define IND_FAM_SHARPE 33
#define IND_SHARPE_SHARPE 1
#define IND_SHARPE_SORTINO 2
#define IND_SHARPE_P_N 0
#define IND_SHARPE_P_RF 1
#define IND_SHARPE_P_PPY 2
#define IND_SHARPE_NPAR 3
static const ind_arg ind_args_sharpe_sharpe[3] = {
    {1, 1, 1, IND_NAN, 2.0, IND_INF, 0, 1, 0},
    {1, 1, 2, IND_NAN, -1.0, IND_INF, 1, 1, 0},
    {1, 0, 2, IND_NAN, 0.0, IND_INF, 1, 1, 0},
};
static const ind_arg ind_args_sharpe_sortino[3] = {
    {1, 1, 1, IND_NAN, 2.0, IND_INF, 0, 1, 0},
    {1, 1, 2, IND_NAN, -1.0, IND_INF, 1, 1, 0},
    {1, 0, 2, IND_NAN, 0.0, IND_INF, 1, 1, 0},
};

/* Alle Methoden (Suche nach fam und method) */
static const ind_meth ind_methods[] = {
    {1, 1, 1, 0, 3, 1, 1, -1, "indicator_rolling", "sum", ind_args_rolling_sum},
    {1, 2, 1, 0, 3, 1, 1, -1, "indicator_rolling", "mean", ind_args_rolling_mean},
    {1, 3, 1, 0, 3, 1, 1, -1, "indicator_rolling", "min", ind_args_rolling_min},
    {1, 4, 1, 0, 3, 1, 1, -1, "indicator_rolling", "max", ind_args_rolling_max},
    {1, 5, 1, 0, 3, 1, 1, -1, "indicator_rolling", "range", ind_args_rolling_range},
    {1, 6, 1, 0, 3, 1, 1, -1, "indicator_rolling", "var", ind_args_rolling_var},
    {1, 7, 1, 0, 3, 1, 1, -1, "indicator_rolling", "sd", ind_args_rolling_sd},
    {1, 8, 1, 0, 3, 1, 1, -1, "indicator_rolling", "zscore", ind_args_rolling_zscore},
    {1, 9, 1, 0, 3, 1, 1, -1, "indicator_rolling", "wilder_sum", ind_args_rolling_wilder_sum},
    {2, 1, 1, 0, 5, 1, 1, -1, "indicator_quantile", "median", ind_args_quantile_median},
    {2, 2, 1, 0, 5, 1, 1, -1, "indicator_quantile", "quantile", ind_args_quantile_quantile},
    {2, 3, 1, 0, 5, 1, 1, -1, "indicator_quantile", "mad", ind_args_quantile_mad},
    {2, 4, 1, 0, 5, 1, 1, -1, "indicator_quantile", "percent_rank", ind_args_quantile_percent_rank},
    {3, 1, 1, 0, 2, 1, 2, -1, "indicator_correlation", "cor", ind_args_correlation_cor},
    {3, 2, 1, 0, 2, 1, 2, -1, "indicator_correlation", "cov", ind_args_correlation_cov},
    {4, 1, 1, 0, 4, 1, 1, -1, "indicator_regression", "value", ind_args_regression_value},
    {4, 2, 1, 0, 4, 1, 1, -1, "indicator_regression", "forecast", ind_args_regression_forecast},
    {4, 3, 1, 0, 4, 1, 1, -1, "indicator_regression", "angle", ind_args_regression_angle},
    {4, 4, 1, 0, 4, 1, 1, -1, "indicator_regression", "t", ind_args_regression_t},
    {4, 5, 1, 0, 4, 1, 1, -1, "indicator_regression", "slope", ind_args_regression_slope},
    {4, 6, 1, 0, 4, 1, 1, -1, "indicator_regression", "intercept", ind_args_regression_intercept},
    {4, 7, 1, 0, 4, 1, 1, -1, "indicator_regression", "r2", ind_args_regression_r2},
    {4, 8, 1, 0, 4, 1, 1, -1, "indicator_regression", "cor", ind_args_regression_cor},
    {4, 9, 1, 0, 4, 1, 1, 3, "indicator_regression", "clenow", ind_args_regression_clenow},
    {5, 1, 1, 0, 7, 1, 1, -1, "indicator_ma", "sma", ind_args_ma_sma},
    {5, 2, 1, 0, 7, 1, 1, -1, "indicator_ma", "wma", ind_args_ma_wma},
    {5, 3, 1, 0, 7, 1, 1, -1, "indicator_ma", "alma", ind_args_ma_alma},
    {5, 4, 1, 0, 7, 1, 1, -1, "indicator_ma", "ema", ind_args_ma_ema},
    {5, 5, 1, 0, 7, 1, 1, -1, "indicator_ma", "wilder", ind_args_ma_wilder},
    {5, 6, 1, 0, 7, 1, 1, -1, "indicator_ma", "dema", ind_args_ma_dema},
    {5, 7, 1, 0, 7, 1, 1, -1, "indicator_ma", "tema", ind_args_ma_tema},
    {5, 8, 1, 0, 7, 1, 1, -1, "indicator_ma", "tillson_gd", ind_args_ma_tillson_gd},
    {5, 9, 1, 0, 7, 1, 1, -1, "indicator_ma", "tillson", ind_args_ma_tillson},
    {5, 10, 1, 0, 7, 1, 1, -1, "indicator_ma", "hma", ind_args_ma_hma},
    {5, 11, 1, 0, 7, 1, 1, -1, "indicator_ma", "zlema", ind_args_ma_zlema},
    {5, 12, 1, 0, 7, 1, 1, -1, "indicator_ma", "median", ind_args_ma_median},
    {6, 1, 1, 0, 5, 1, 1, -1, "indicator_adaptive_ma", "kama", ind_args_adaptive_ma_kama},
    {6, 2, 1, 0, 5, 1, 1, -1, "indicator_adaptive_ma", "frama", ind_args_adaptive_ma_frama},
    {6, 3, 1, 0, 5, 2, 1, -1, "indicator_adaptive_ma", "mama", ind_args_adaptive_ma_mama},
    {6, 4, 1, 0, 5, 1, 1, -1, "indicator_adaptive_ma", "ehlers", ind_args_adaptive_ma_ehlers},
    {7, 1, 1, 0, 6, 1, 1, -1, "indicator_filter", "supersmoother", ind_args_filter_supersmoother},
    {7, 2, 1, 0, 6, 1, 1, -1, "indicator_filter", "butterworth", ind_args_filter_butterworth},
    {7, 3, 1, 0, 6, 1, 1, -1, "indicator_filter", "gauss", ind_args_filter_gauss},
    {7, 4, 1, 0, 6, 1, 1, -1, "indicator_filter", "highpass", ind_args_filter_highpass},
    {7, 5, 1, 0, 6, 1, 1, -1, "indicator_filter", "bandpass", ind_args_filter_bandpass},
    {7, 6, 1, 0, 6, 1, 1, -1, "indicator_filter", "laguerre", ind_args_filter_laguerre},
    {7, 7, 1, 0, 6, 1, 1, -1, "indicator_filter", "roofing", ind_args_filter_roofing},
    {7, 8, 1, 0, 6, 1, 1, -1, "indicator_filter", "decycler", ind_args_filter_decycler},
    {7, 9, 1, 0, 6, 1, 1, -1, "indicator_filter", "ultimate", ind_args_filter_ultimate},
    {7, 10, 1, 0, 6, 1, 1, -1, "indicator_filter", "kalman", ind_args_filter_kalman},
    {8, 1, 1, 0, 0, 1, 1, -1, "indicator_trend_mode", "hilbert", 0},
    {9, 1, 1, 0, 1, 1, 1, -1, "indicator_cog", "cog", ind_args_cog_cog},
    {10, 1, 1, 0, 4, 1, 1, -1, "indicator_distance", "return", ind_args_distance_return},
    {10, 2, 1, 0, 4, 1, 1, -1, "indicator_distance", "ratio", ind_args_distance_ratio},
    {10, 3, 1, 0, 4, 1, 1, -1, "indicator_distance", "vol", ind_args_distance_vol},
    {11, 1, 1, 0, 4, 3, 1, -1, "indicator_macd", "price", ind_args_macd_price},
    {11, 2, 1, 0, 4, 3, 1, -1, "indicator_macd", "percent", ind_args_macd_percent},
    {12, 1, 1, 0, 2, 2, 1, -1, "indicator_trix", "trix", ind_args_trix_trix},
    {13, 1, 1, 0, 6, 1, 1, -1, "indicator_roc", "return", ind_args_roc_return},
    {13, 2, 1, 0, 6, 1, 1, -1, "indicator_roc", "log", ind_args_roc_log},
    {13, 3, 1, 0, 6, 1, 1, -1, "indicator_roc", "diff", ind_args_roc_diff},
    {13, 4, 1, 0, 6, 1, 1, -1, "indicator_roc", "sign", ind_args_roc_sign},
    {14, 1, 1, 0, 2, 1, 1, -1, "indicator_rsi", "wilder", ind_args_rsi_wilder},
    {14, 2, 1, 0, 2, 1, 1, -1, "indicator_rsi", "cutler", ind_args_rsi_cutler},
    {14, 3, 1, 0, 2, 1, 1, -1, "indicator_rsi", "chande", ind_args_rsi_chande},
    {14, 4, 1, 0, 2, 1, 1, -1, "indicator_rsi", "ehlers", ind_args_rsi_ehlers},
    {15, 1, 1, 0, 5, 2, 1, -1, "indicator_stochastic", "percent", ind_args_stochastic_percent},
    {15, 2, 1, 0, 5, 1, 1, -1, "indicator_stochastic", "williams", ind_args_stochastic_williams},
    {16, 1, 1, 0, 3, 1, 1, -1, "indicator_connors_rsi", "connors", ind_args_connors_rsi_connors},
    {17, 1, 1, 0, 3, 2, 1, -1, "indicator_tsi", "blau", ind_args_tsi_blau},
    {18, 1, 1, 0, 2, 1, 1, -1, "indicator_cci", "lambert", ind_args_cci_lambert},
    {19, 1, 1, 0, 4, 1, 1, -1, "indicator_schaff", "schaff", ind_args_schaff_schaff},
    {20, 1, 1, 0, 6, 1, 1, 5, "indicator_volatility", "close", ind_args_volatility_close},
    {20, 2, 1, 0, 6, 1, 1, 5, "indicator_volatility", "ewma", ind_args_volatility_ewma},
    {20, 3, 1, 0, 6, 1, 1, -1, "indicator_volatility", "chaikin", ind_args_volatility_chaikin},
    {21, 2, 1, 0, 1, 1, 1, -1, "indicator_atr", "atr", ind_args_atr_atr},
    {21, 1, 1, 0, 1, 1, 1, -1, "indicator_atr", "tr", ind_args_atr_tr},
    {21, 3, 1, 0, 1, 1, 1, -1, "indicator_atr", "natr", ind_args_atr_natr},
    {22, 1, 1, 0, 5, 5, 1, -1, "indicator_bands", "bollinger", ind_args_bands_bollinger},
    {22, 2, 1, 0, 5, 5, 1, -1, "indicator_bands", "keltner", ind_args_bands_keltner},
    {22, 3, 1, 0, 5, 5, 1, -1, "indicator_bands", "donchian", ind_args_bands_donchian},
    {22, 4, 1, 0, 5, 5, 1, -1, "indicator_bands", "envelope", ind_args_bands_envelope},
    {23, 1, 1, 0, 2, 1, 1, -1, "indicator_stop", "chandelier", ind_args_stop_chandelier},
    {23, 2, 1, 0, 2, 2, 1, -1, "indicator_stop", "supertrend", ind_args_stop_supertrend},
    {24, 1, 1, 0, 3, 2, 1, -1, "indicator_sar", "wilder", ind_args_sar_wilder},
    {25, 1, 1, 0, 3, 4, 1, -1, "indicator_ichimoku", "hosoda", ind_args_ichimoku_hosoda},
    {26, 1, 1, 0, 1, 3, 1, -1, "indicator_aroon", "chande", ind_args_aroon_chande},
    {27, 1, 1, 0, 1, 4, 1, -1, "indicator_adx", "wilder", ind_args_adx_wilder},
    {28, 1, 1, 0, 1, 1, 1, -1, "indicator_efficiency", "dreiss", ind_args_efficiency_dreiss},
    {28, 2, 1, 0, 1, 1, 1, -1, "indicator_efficiency", "kaufman", ind_args_efficiency_kaufman},
    {28, 3, 1, 0, 1, 1, 1, -1, "indicator_efficiency", "white", ind_args_efficiency_white},
    {29, 1, 1, 0, 3, 1, 1, -1, "indicator_persistence", "hurst", ind_args_persistence_hurst},
    {29, 2, 1, 0, 3, 1, 1, -1, "indicator_persistence", "peng", ind_args_persistence_peng},
    {30, 1, 1, 0, 2, 1, 1, -1, "indicator_variance_ratio", "ratio", ind_args_variance_ratio_ratio},
    {30, 2, 1, 0, 2, 1, 1, -1, "indicator_variance_ratio", "z", ind_args_variance_ratio_z},
    {30, 3, 1, 0, 2, 1, 1, -1, "indicator_variance_ratio", "z_homo", ind_args_variance_ratio_z_homo},
    {31, 1, 1, 0, 2, 1, 0, -1, "indicator_turbulence", "kritzman", ind_args_turbulence_kritzman},
    {32, 1, 1, 1, 2, 1, 1, -1, "indicator_drawdown", "depth", ind_args_drawdown_depth},
    {32, 2, 1, 1, 2, 1, 1, -1, "indicator_drawdown", "duration", ind_args_drawdown_duration},
    {32, 3, 1, 0, 2, 1, 1, -1, "indicator_drawdown", "max", ind_args_drawdown_max},
    {32, 4, 1, 0, 2, 1, 1, -1, "indicator_drawdown", "ulcer", ind_args_drawdown_ulcer},
    {32, 5, 1, 0, 2, 1, 1, -1, "indicator_drawdown", "vix_fix", ind_args_drawdown_vix_fix},
    {33, 1, 1, 0, 3, 1, 1, 2, "indicator_sharpe", "sharpe", ind_args_sharpe_sharpe},
    {33, 2, 1, 0, 3, 1, 1, 2, "indicator_sharpe", "sortino", ind_args_sharpe_sortino},
};
#define IND_N_METHODS ((int) (sizeof ind_methods / sizeof ind_methods[0]))

#endif
