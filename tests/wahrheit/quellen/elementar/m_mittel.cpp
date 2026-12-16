// Gegenrechnung: Mittelregel des Kerns vs. S/n (Neumaier) vs. einfache Summe/n, gegen __float128
#include <cmath>
#include <cstdio>
#include <cstdint>
#include <random>
#include <chrono>
#include <vector>
#include "slc.h"
#include "slk_gnu_la.h"
static double exact_mean(int64_t n,const double*x){ __float128 s=0; for(int64_t i=0;i<n;i++) s+=x[i]; return (double)(s/(__float128)n);} 
int main(){
  std::mt19937_64 g(42); int R=2000; int64_t n=25200;
  std::vector<double> x(n); long bad_core=0,bad_sn=0,bad_simple=0; double mx_core=0,mx_sn=0,mx_simple=0;
  double tc=0,ts=0,tp=0;
  for(int r=0;r<R;r++){
    std::normal_distribution<double> d(0.0003,0.012); for(auto&v:x) v=d(g);
    double e=exact_mean(n,x.data());
    auto t0=std::chrono::steady_clock::now(); double mc=slc_mean_ix(n,x.data(),nullptr);
    auto t1=std::chrono::steady_clock::now(); slc_acc a; slc_acc_init(&a,0); for(auto v:x) slc_acc_add(&a,v); double msn=slc_acc_val(&a)/(double)n;
    auto t2=std::chrono::steady_clock::now(); double s=0; for(auto v:x) s+=v; double mp=s/(double)n;
    auto t3=std::chrono::steady_clock::now();
    tc+=std::chrono::duration<double,std::micro>(t1-t0).count(); ts+=std::chrono::duration<double,std::micro>(t2-t1).count(); tp+=std::chrono::duration<double,std::micro>(t3-t2).count();
    auto rel=[&](double m){return std::fabs(m-e)/std::fabs(e);};
    if(mc!=e){bad_core++;} if(msn!=e){bad_sn++;} if(mp!=e){bad_simple++;}
    mx_core=std::fmax(mx_core,rel(mc)); mx_sn=std::fmax(mx_sn,rel(msn)); mx_simple=std::fmax(mx_simple,rel(mp));
  }
  printf("n=%ld R=%d\nnicht korrekt gerundet: Kernregel %ld  S/n %ld  einfach %ld\nmax rel Fehler: Kernregel %.3g  S/n %.3g  einfach %.3g\nZeit je Aufruf us: Kernregel %.1f  S/n %.1f  einfach %.1f\n",(long)n,R,bad_core,bad_sn,bad_simple,mx_core,mx_sn,mx_simple,tc/R,ts/R,tp/R);
}
