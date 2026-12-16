// gleitende Streuung in O(n): verschobene Summen (Anker je Block), fehlerfrei kompensierte Fortschreibung, Neuaufbau alle w Schritte.
// Wahrheit: Zwei-Durchgang je Fenster in __float128. Vergleich: Zwei-Durchgang je Fenster in double (O(n w)).
#include <cstdio>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
#include <algorithm>
#include <time.h>
#include <quadmath.h>
#define NI __attribute__((noinline))
#define TWOSUM(s,c,v) { double t_=(s)+(v); double z_=t_-(s); (c)+=((s)-(t_-z_))+((v)-z_); (s)=t_; }
NI static void sd_fenster(int64_t n,const double*x,int w,double*out){ for(int64_t i=0;i<n;i++){ if(i<w-1){ out[i]=NAN; continue; } double m=0; for(int k=0;k<w;k++) m+=x[i-k]; m/=w; double q=0; for(int k=0;k<w;k++){ double d=x[i-k]-m; q+=d*d; } out[i]=sqrt(q/(w-1)); } }
static long g_neubau=0;
NI static void sd_on(int64_t n,const double*x,int w,double*out){ double a=0,s1=0,c1=0,s2=0,c2=0; int64_t lauf=1; const double dw=w;
  for(int64_t i=0;i<n;i++){ lauf=(i>0&&x[i]==x[i-1])?lauf+1:1;
    if(i<w-1){ out[i]=NAN; continue; }
    bool neu=((i-(w-1))%w==0);
    if(!neu){ double d=x[i]-a,dd=d*d,e=-(x[i-w]-a),ee=-(e*e); TWOSUM(s1,c1,d); TWOSUM(s1,c1,e); TWOSUM(s2,c2,dd); TWOSUM(s2,c2,ee); }
    double v=0;
    for(int runde=0;runde<2;runde++){
      if(neu){ g_neubau++; double m=0,mc=0; for(int k=0;k<w;k++) TWOSUM(m,mc,x[i-k]); a=(m+mc)/dw; s1=c1=s2=c2=0; for(int64_t k=i-w+1;k<=i;k++){ double d=x[k]-a,dd=d*d; TWOSUM(s1,c1,d); TWOSUM(s2,c2,dd); } }
      double S1=s1+c1,S2=s2+c2,md=S1/dw; v=(S2-S1*md)/(dw-1);
      if(neu||!(md*md>1024.0*v)) break;   // Anker zu weit vom Fenstermittel (Ausloeschung): einmal neu aufbauen
      neu=true; }
    out[i]=(lauf>=w||!(v>0))?0:sqrt(v); } }
static void sd_q(int64_t n,const double*x,int w,__float128*out){ for(int64_t i=w-1;i<n;i++){ __float128 m=0; for(int k=0;k<w;k++) m+=x[i-k]; m/=w; __float128 q=0; for(int k=0;k<w;k++){ __float128 d=x[i-k]-m; q+=d*d; } out[i]=sqrtq(q/(w-1)); } }
static uint64_t st=0xA24BAED4963EE407ULL; static double u01(){ st^=st<<13; st^=st>>7; st^=st<<17; return (st>>11)*(1.0/9007199254740992.0); }
static double gauss(){ double u=u01(),v=u01(); if(u<1e-300)u=1e-300; return sqrt(-2*log(u))*cos(6.283185307179586*v); }
int main(int argc,char**argv){ bool zeit=argc>1&&!strcmp(argv[1],"zeit"); const int64_t n=25200; const char*tn[]={"kurse","renditen","ausreisser_1e8","stufen_konstant","kurs_1e6_ruhig"};
  for(int typ=0;typ<(zeit?1:5);typ++){ std::vector<double> x(n),o1(n),o2(n); std::vector<__float128> q(n); double p=100;
    for(int64_t i=0;i<n;i++){ double r=3e-4+1e-2*gauss(); p*=exp(r); if(typ==0) x[i]=p; else if(typ==1) x[i]=r; else if(typ==2) x[i]=(i%997==500)?1e8*(1+u01()):1e-3*gauss(); else if(typ==3) x[i]=((i/700)%2)?100.1+0.07*(double)(i/700):p; else x[i]=1e6+1e-4*gauss(); }
    for(int w: {20,252,1260}){
      if(!zeit){ sd_q(n,x.data(),w,q.data()); sd_fenster(n,x.data(),w,o1.data()); sd_on(n,x.data(),w,o2.data()); double e1=0,e2=0; long z_soll=0,z1=0,z2=0;
        for(int64_t i=w-1;i<n;i++){ if(q[i]==0){ z_soll++; if(o1[i]==0)z1++; if(o2[i]==0)z2++; continue; } e1=std::max(e1,(double)fabsq((o1[i]-q[i])/q[i])); e2=std::max(e2,(double)fabsq((o2[i]-q[i])/q[i])); }
        printf("roll_sd\t%s\tn=%lld\tw=%d\tmax_relfehler_fenster=%.2e\tmax_relfehler_On=%.2e\tnull_soll=%ld\tnull_fenster=%ld\tnull_On=%ld\tneubau=%ld\n",tn[typ],(long long)n,w,e1,e2,z_soll,z1,z2,g_neubau); g_neubau=0; }
      else { double t1[7],t2[7]; for(int r=0;r<7;r++){ timespec a,b; clock_gettime(CLOCK_MONOTONIC,&a); sd_fenster(n,x.data(),w,o1.data()); clock_gettime(CLOCK_MONOTONIC,&b); t1[r]=((b.tv_sec-a.tv_sec)*1e9+(b.tv_nsec-a.tv_nsec))/1e6;
          clock_gettime(CLOCK_MONOTONIC,&a); for(int z=0;z<20;z++) sd_on(n,x.data(),w,o2.data()); clock_gettime(CLOCK_MONOTONIC,&b); t2[r]=((b.tv_sec-a.tv_sec)*1e9+(b.tv_nsec-a.tv_nsec))/1e6/20; }
        std::sort(t1,t1+7); std::sort(t2,t2+7); printf("zeit_ms\troll_sd\tn=%lld\tw=%d\tfenster=%.3f\tOn=%.3f\n",(long long)n,w,t1[3],t2[3]); } } }
  return 0; }
