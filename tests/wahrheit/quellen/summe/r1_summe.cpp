// Gegenprobe zu summe.cpp (Summe/Mittel/Varianz): andere Startwerte, Raender, Bitvergleich Regel gegen Ersatz.
#include <cstdio>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
#include <algorithm>
#include <time.h>
#include <quadmath.h>
static inline double sl_na() { return NAN; }
#define SL_NOTHROW
#include "slk_gnu_la.h"
#define NI __attribute__((noinline))
#define TWOSUM(s,c,v) { double t_=(s)+(v); double z_=t_-(s); (c)+=((s)-(t_-z_))+((v)-z_); (s)=t_; }
NI static double s_naiv(int64_t n,const double*x){ double s=0; for(int64_t i=0;i<n;i++) s+=x[i]; return s; }
NI static double s_regel(int64_t n,const double*x){ slc_acc a; slc_acc_init(&a,0.0); for(int64_t i=0;i<n;i++) slc_acc_add(&a,x[i]); return slc_acc_val(&a); }
NI static double s_sum2(int64_t n,const double*x){ double s=0,c=0; for(int64_t i=0;i<n;i++) TWOSUM(s,c,x[i]); return std::isfinite(s)?s+c:s; }
// Regel (mit Verzweigung) in 8 Bahnen: trennt die Wirkung "Bahnen" von der Wirkung "ohne Verzweigung"
NI static double s_regelb8(int64_t n,const double*x){ slc_acc a[8]; for(int k=0;k<8;k++) slc_acc_init(&a[k],0.0); int64_t i=0;
  for(;i+8<=n;i+=8) for(int k=0;k<8;k++) slc_acc_add(&a[k],x[i+k]);
  for(int k=0;i<n;i++,k++) slc_acc_add(&a[k],x[i]);
  slc_acc t; slc_acc_init(&t,a[0].s); t.c=a[0].c; for(int k=1;k<8;k++){ slc_acc_add(&t,a[k].s); t.c+=a[k].c; } return slc_acc_val(&t); }
template<int L> NI static double s_sum2b(int64_t n,const double*x){ double s[L],c[L]; for(int k=0;k<L;k++){s[k]=0;c[k]=0;} int64_t i=0;
  for(;i+L<=n;i+=L) for(int k=0;k<L;k++) TWOSUM(s[k],c[k],x[i+k]);
  for(int k=0;i<n;i++,k++) TWOSUM(s[k],c[k],x[i]);
  double S=s[0],C=c[0]; for(int k=1;k<L;k++){ TWOSUM(S,C,s[k]); C+=c[k]; }
  return std::isfinite(S)?S+C:S; }
NI static double m_neu(int64_t n,const double*x){ const int L=4; double s[L],c[L],lo[L],hi[L]; for(int k=0;k<L;k++){s[k]=0;c[k]=0;lo[k]=INFINITY;hi[k]=-INFINITY;} int64_t i=0;
  for(;i+L<=n;i+=L) for(int k=0;k<L;k++){ double v=x[i+k]; TWOSUM(s[k],c[k],v); lo[k]=v<lo[k]?v:lo[k]; hi[k]=v>hi[k]?v:hi[k]; }
  for(int k=0;i<n;i++,k++){ double v=x[i]; TWOSUM(s[k],c[k],v); lo[k]=v<lo[k]?v:lo[k]; hi[k]=v>hi[k]?v:hi[k]; }
  double S=s[0],C=c[0],a=lo[0],b=hi[0]; for(int k=1;k<L;k++){ TWOSUM(S,C,s[k]); C+=c[k]; a=lo[k]<a?lo[k]:a; b=hi[k]>b?hi[k]:b; }
  if(!std::isfinite(S)){ double m=0; for(i=0;i<n;i++) m+=x[i]/(double)n; return m; }
  double m=(S+C)/(double)n; return m<a?a:(m>b?b:m); }
NI static double m_regel(int64_t n,const double*x){ return slc_mean(n,x); }
// einfachster Ersatz: Summe nach der bestehenden Regel (eine Bahn, Bits der Summe unveraendert) / n, auf [min,max] begrenzt
NI static double m_einf(int64_t n,const double*x){ slc_acc a; slc_acc_init(&a,0.0); double lo=INFINITY,hi=-INFINITY; for(int64_t i=0;i<n;i++){ double v=x[i]; slc_acc_add(&a,v); lo=v<lo?v:lo; hi=v>hi?v:hi; }
  double s=slc_acc_val(&a); if(!std::isfinite(s)){ slc_acc_init(&a,0.0); for(int64_t i=0;i<n;i++) slc_acc_add(&a,x[i]/(double)n); return slc_acc_val(&a); }
  double m=s/(double)n; return m<lo?lo:(m>hi?hi:m); }
NI static double v_neu2(int64_t n,const double*x){ double m=m_neu(n,x); double q[4]={0,0,0,0},qc[4]={0,0,0,0},e[4]={0,0,0,0}; int64_t i=0;
  for(;i+4<=n;i+=4) for(int k=0;k<4;k++){ double d=x[i+k]-m,dd=d*d; TWOSUM(q[k],qc[k],dd); e[k]+=d; }
  for(int k=0;i<n;i++,k++){ double d=x[i]-m,dd=d*d; TWOSUM(q[k],qc[k],dd); e[k]+=d; }
  double Q=q[0],C=qc[0]; for(int k=1;k<4;k++){ TWOSUM(Q,C,q[k]); C+=qc[k]; } double E=(e[0]+e[1])+(e[2]+e[3]); double v=((Q+C)-E*E/(double)n)/(double)(n-1); return v<0?0:v; }
NI static double v_regel(int64_t n,const double*x){ double m=slc_mean(n,x); return slc_var_m(n,x,m); }
static __float128 q_sum(int64_t n,const double*x){ __float128 s=0,c=0; for(int64_t i=0;i<n;i++){ __float128 v=x[i],t=s+v; c+=(fabsq(s)>=fabsq(v))?((s-t)+v):((v-t)+s); s=t; } return s+c; }
static __float128 q_var(int64_t n,const double*x){ __float128 m=q_sum(n,x)/n,s=0; for(int64_t i=0;i<n;i++){ __float128 d=(__float128)x[i]-m; s+=d*d; } return s/(n-1); }
static uint64_t st=0x1234ABCD9876EF01ULL; static double u01(){ st^=st<<13; st^=st>>7; st^=st<<17; return (st>>11)*(1.0/9007199254740992.0); }
static double gauss(){ double u=u01(),v=u01(); if(u<1e-300)u=1e-300; return sqrt(-2*log(u))*cos(6.283185307179586*v); }
static double rel(double v,__float128 q){ return q==0? fabs(v) : (double)fabsq(((__float128)v-q)/q); }
static bool gl(double a,double b){ return (std::isnan(a)&&std::isnan(b))||!memcmp(&a,&b,8); }
typedef double (*fn)(int64_t,const double*);
static double zeit_us(fn f,int64_t n,const double*x){ int wd=(int)std::max<int64_t>(1,4000000/n); double t[9]; volatile double sink=0;
  for(int r=0;r<9;r++){ timespec a,b; clock_gettime(CLOCK_MONOTONIC,&a); for(int w=0;w<wd;w++) sink+=f(n,x); clock_gettime(CLOCK_MONOTONIC,&b); t[r]=((b.tv_sec-a.tv_sec)*1e9+(b.tv_nsec-a.tv_nsec))/wd/1e3; }
  std::sort(t,t+9); return t[4]; }
static void zeile_s(const char*name,int64_t n,const double*x){ __float128 w=q_sum(n,x); double A=0; for(int64_t i=0;i<n;i++) A+=fabs(x[i]);
  printf("summe_rand\t%s\tn=%lld\tkond=%.1e\tnaiv=%.2e\tregel=%.2e\tsum2b8=%.2e\twert_regel=%.17g\twert_sum2b8=%.17g\n",name,(long long)n,w==0?INFINITY:A/fabs((double)w),rel(s_naiv(n,x),w),rel(s_regel(n,x),w),rel(s_sum2b<8>(n,x),w),s_regel(n,x),s_sum2b<8>(n,x)); }
int main(int argc,char**argv){ bool zeit=argc>1&&!strcmp(argv[1],"zeit");
  if(!zeit){
    // A Raender der Bahnen-Summe
    for(int64_t n: {7LL,9LL,252LL,25200LL}) for(double dl: {1e-10,1e-13,1e-16}){ std::vector<double> x(n); for(int64_t i=0;i<n/2;i++){ double a=ldexp(0.5+u01(),(int)(u01()*60)); x[2*i]=a; x[2*i+1]=-a*(1+dl*(0.5+u01())); } if(n%2) x[n-1]=u01();
      for(int64_t i=n-1;i>0;i--){ int64_t j=(int64_t)(u01()*(i+1)); std::swap(x[i],x[j]); } char nm[64]; snprintf(nm,64,"paare_delta=%.0e",dl); zeile_s(nm,n,x.data()); }
    { int64_t n=25200; std::vector<double> x(n); for(int64_t i=0;i<n;i++) x[i]=(i%8==0)?((i%16==0)?1:-1)*1e16*(1+u01()):1e-3*gauss(); zeile_s("bahn0_gross",n,x.data());
      for(int64_t i=0;i<n;i++) x[i]=gauss()*exp(40*u01()); std::sort(x.begin(),x.end()); zeile_s("sortiert_auf",n,x.data()); std::sort(x.begin(),x.end(),[](double a,double b){return fabs(a)>fabs(b);}); zeile_s("sortiert_betrag_ab",n,x.data());
      for(int64_t i=0;i<n;i++) x[i]=(i%2?-1:1)*1e308; zeile_s("wechsel_1e308",n,x.data());
      for(int64_t i=0;i<n;i++) x[i]=(i%2?-1:1)*1e304; zeile_s("wechsel_1e304",n,x.data());
      for(int64_t i=0;i<n;i++) x[i]=(i%2?-1:1)*1e8*(1+u01())+3e-4+1e-2*gauss(); zeile_s("ausloeschung_1e8",n,x.data()); }
    // B Bitvergleich Regel gegen Ersatz auf Finanzreihen (Wirkung auf Referenzwerte) und wer naeher an der Wahrheit liegt
    for(int typ=0;typ<2;typ++) for(int64_t n: {20LL,252LL,2520LL,25200LL}){ int R=n<=252?20000:(n<=2520?4000:600); long ds=0,ds1=0,dm=0,dme=0,dmne=0,dv=0, fs_r=0,fs_n=0,fm_r=0,fm_n=0,fm_e=0; double ems=0,emr=0,eme=0,evr=0,evn=0;
      std::vector<double> x(n); for(int r=0;r<R;r++){ double p=100; for(int64_t i=0;i<n;i++){ double q=3e-4+1e-2*gauss(); p*=exp(q); x[i]=typ?p:q; }
        double a=s_regel(n,x.data()),b=s_sum2b<8>(n,x.data()),c=s_sum2(n,x.data()); if(!gl(a,b))ds++; if(!gl(a,c))ds1++;
        __float128 qs=q_sum(n,x.data()),qm=qs/n; if((double)qs!=a)fs_r++; if((double)qs!=b)fs_n++;
        double ma=m_regel(n,x.data()),mb=m_neu(n,x.data()),mc=m_einf(n,x.data()); if(!gl(ma,mb))dm++; if(!gl(ma,mc))dme++; if(!gl(mb,mc))dmne++;
        if((double)qm!=ma)fm_r++; if((double)qm!=mb)fm_n++; if((double)qm!=mc)fm_e++; emr=std::max(emr,rel(ma,qm)); ems=std::max(ems,rel(mb,qm)); eme=std::max(eme,rel(mc,qm));
        double va=v_regel(n,x.data()),vb=v_neu2(n,x.data()); if(!gl(va,vb))dv++; __float128 qv=q_var(n,x.data()); evr=std::max(evr,rel(va,qv)); evn=std::max(evn,rel(vb,qv)); }
      printf("bits\t%s\tn=%lld\tlaeufe=%d\tsumme_regel!=sum2b8=%ld\tsumme_regel!=sum2_eine_bahn=%ld\tsumme_nicht_korrekt_gerundet_regel=%ld\tsum2b8=%ld\tmittel_regel!=neu=%ld\tmittel_regel!=einfach=%ld\tmittel_neu!=einfach=%ld\tmittel_nicht_korrekt_gerundet_regel=%ld\tneu=%ld\teinfach=%ld\tmittel_maxfehler_regel=%.2e\tneu=%.2e\teinfach=%.2e\tvarianz_regel!=neu=%ld\tvarianz_maxfehler_regel=%.2e\tneu=%.2e\n",
        typ?"kurse":"renditen",(long long)n,R,ds,ds1,fs_r,fs_n,dm,dme,dmne,fm_r,fm_n,fm_e,emr,ems,eme,dv,evr,evn); }
    // C Mittel: Ausloeschung (Fall aus summe.cpp), anderer Startwert; konstante und fast konstante Reihen fuer den einfachen Ersatz
    for(int64_t n: {25200LL,1260000LL}){ std::vector<double> x(n); double er=0,en=0,ee=0; for(int r=0;r<5;r++){ for(int64_t i=0;i<n;i++) x[i]=(i%2?-1:1)*1e8*(1+u01())+3e-4+1e-2*gauss(); __float128 qm=q_sum(n,x.data())/n; er=std::max(er,rel(m_regel(n,x.data()),qm)); en=std::max(en,rel(m_neu(n,x.data()),qm)); ee=std::max(ee,rel(m_einf(n,x.data()),qm)); }
      printf("mittel_ausloeschung\tn=%lld\tlaeufe=5\tmaxfehler_regel=%.2e\tneu=%.2e\teinfach=%.2e\n",(long long)n,er,en,ee); }
    { long tot=0,b_e=0,b_n=0,b_r=0; for(int n=1;n<=3000;n++) for(double c: {0.1,0.07,1.0/3,123.456,7e-4,-0.013,1e15/3,-0.0,5e-324,1.7e308}){ std::vector<double> x(n,c); tot++; if(!gl(m_einf(n,x.data()),c))b_e++; if(!gl(m_neu(n,x.data()),c))b_n++; if(!gl(m_regel(n,x.data()),c))b_r++; }
      printf("konstant\tfaelle=%ld\tungleich_c_regel=%ld\tneu=%ld\teinfach=%ld\n",tot,b_r,b_n,b_e); }
    { double f[][5]={{1,NAN,2,3,4},{1,INFINITY,2,3,4},{1,INFINITY,-INFINITY,3,4},{1.7e308,1.7e308,-1.7e308,1e300,1e300},{-0.0,-0.0,-0.0,-0.0,-0.0},{1e308,-1e308,1e308,-1e308,1e308}}; const char*nm[]={"nan","inf","inf-inf","ueberlauf","minus_null","wechsel_1e308"};
      for(int j=0;j<6;j++) printf("sonder\t%s\tsumme_regel=%g\tsum2b8=%g\tmittel_regel=%g\tneu=%g\teinfach=%g\tvar_regel=%g\tneu=%g\n",nm[j],s_regel(5,f[j]),s_sum2b<8>(5,f[j]),m_regel(5,f[j]),m_neu(5,f[j]),m_einf(5,f[j]),v_regel(5,f[j]),v_neu2(5,f[j]));
      double e1[1]={3.5}; printf("sonder\tn=1\tmittel_regel=%g\tneu=%g\tvar_regel=%g\tneu=%g\n",m_regel(1,e1),m_neu(1,e1),v_regel(1,e1),v_neu2(1,e1)); printf("sonder\tn=0\tsumme_regel=%g\tsum2b8=%g\tmittel_regel=%g\tneu=%g\teinfach=%g\n",s_regel(0,e1),s_sum2b<8>(0,e1),m_regel(0,e1),m_neu(0,e1),m_einf(0,e1)); }
    // D Varianz: grosser Pegel, kleines Rauschen; kleine n
    for(double peg: {1e6,1e9,1e12}) for(int64_t n: {2LL,3LL,20LL,25200LL}){ double er=0,en=0; std::vector<double> x(n); for(int r=0;r<200;r++){ for(int64_t i=0;i<n;i++) x[i]=peg+1e-4*gauss(); __float128 qv=q_var(n,x.data()); if(qv==0) continue; er=std::max(er,rel(v_regel(n,x.data()),qv)); en=std::max(en,rel(v_neu2(n,x.data()),qv)); }
      printf("varianz_pegel\tpegel=%.0e\tn=%lld\tlaeufe=200\tmaxfehler_regel=%.2e\tneu=%.2e\n",peg,(long long)n,er,en); }
  } else {
    struct V{const char*name;fn f;}; V sv[]={{"naiv",s_naiv},{"regel",s_regel},{"sum2_eine_bahn",s_sum2},{"regel_8bahnen",s_regelb8},{"sum2b8",s_sum2b<8>}}; V mv[]={{"regel",m_regel},{"einfach",m_einf},{"neu",m_neu}}; V vv[]={{"regel",v_regel},{"neu2",v_neu2}};
    for(int64_t n: {2520LL,25200LL,1260000LL}){ std::vector<double> x(n); for(int64_t i=0;i<n;i++) x[i]=3e-4+1e-2*gauss();
      printf("zeit_us\tsumme\tn=%lld",(long long)n); for(auto&v:sv) printf("\t%s=%.2f",v.name,zeit_us(v.f,n,x.data())); printf("\n");
      printf("zeit_us\tmittel\tn=%lld",(long long)n); for(auto&v:mv) printf("\t%s=%.2f",v.name,zeit_us(v.f,n,x.data())); printf("\n");
      printf("zeit_us\tvarianz\tn=%lld",(long long)n); for(auto&v:vv) printf("\t%s=%.2f",v.name,zeit_us(v.f,n,x.data())); printf("\n"); } }
  return 0; }
