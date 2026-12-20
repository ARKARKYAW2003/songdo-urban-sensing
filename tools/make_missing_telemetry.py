"""Python mirror of the S2-5, S4 and S5 telemetry logic (numpy/scipy).
Used to pre-generate S2/S4/S5 JSON+CSV so the package is complete even before MATLAB is run.
Re-running the MATLAB scripts overwrites these with MATLAB's own values (same schema)."""
import json, csv, os, numpy as np
from scipy import signal
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'outputs'); os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(42)

def iso(dt): return dt.strftime('%Y-%m-%dT%H:%M:%S.') + '%03dZ' % (dt.microsecond // 1000)
from datetime import datetime, timedelta
def rec(ts, ch, raw, filt, unit, q='GOOD'):
    return dict(timestamp=iso(ts), channel=ch, raw_value=round(float(raw), 3), filtered_value=round(float(filt), 3), unit=unit, quality_flag=q)
def save(tag, sid, lat, lon, recs, gen, extra=None):
    pkt = dict(schema_version='1.0', generated_at=gen.strftime('%Y-%m-%dT%H:%M:%SZ'), station_id=sid, latitude=lat, longitude=lon, records=recs)
    if extra: pkt.update(extra)
    json.dump(pkt, open(os.path.join(OUT, f'{tag}_telemetry.json'), 'w'), indent=2)
    with open(os.path.join(OUT, f'{tag}_telemetry.csv'), 'w', newline='') as f:
        w = csv.writer(f); w.writerow(['timestamp','channel','raw_value','filtered_value','unit','quality_flag'])
        for r in recs: w.writerow([r[k] for k in ['timestamp','channel','raw_value','filtered_value','unit','quality_flag']])
    print(tag, len(recs), 'records')

gen = datetime(2026,10,25,0,0,0)

# ---------------- S2-5 ----------------
Fs=8000; T=60; t=np.arange(T*Fs)/Fs
bl,al = signal.butter(2, 900/(Fs/2))
p = signal.lfilter(bl,al,rng.standard_normal(t.size)); p = p*(1+0.4*np.sin(2*np.pi*0.07*t))
f1,f2,f3,f4 = 20.598997,107.65265,737.86223,12194.217
z=[0,0,0,0]; pl=[-2*np.pi*f1]*2+[-2*np.pi*f2,-2*np.pi*f3]+[-2*np.pi*f4]*2
k=(2*np.pi*f4)**2
za,pa,ka = signal.bilinear_zpk(z,pl,k,Fs)
sos = signal.zpk2sos(za,pa,ka)
w,h = signal.sosfreqz(sos, worN=[1000],fs=Fs); sos[0,:3]/= abs(h[0])
pA = signal.sosfilt(sos,p)
def leq(x): return 10*np.log10(np.mean(x**2)/(20e-6)**2)
pA = pA*10**((66.5-leq(pA))/20)
spl = np.array([leq(pA[i*800:(i+1)*800]) for i in range(T*10)])
leq1= np.array([leq(pA[i*Fs:(i+1)*Fs]) for i in range(T)])
t0=datetime(2026,10,2,12,0,0)
R=[rec(t0+timedelta(seconds=0.1*i),'SPL_DBA_100MS',spl[i],spl[i],'dBA') for i in range(100)]
R+=[rec(t0+timedelta(seconds=i),'LEQ_1S_DBA',leq1[i],leq1[i],'dBA') for i in range(10)]
R+=[rec(t0+timedelta(seconds=i),'EVENT_SIREN_FLAG',0,0,'flag') for i in range(10)]
print('S2 Lday=%.2f  spl range %.1f..%.1f'%(leq(pA),spl[:100].min(),spl[:100].max()))
save('S2','STATION_TECHNOPARK_ACOUSTIC',37.3820,126.6560,R,gen)

# ---------------- S5 ----------------
rho,g=1025,9.80665
t=np.arange(3600.0)
lvl=2.1+0.8*np.sin(2*np.pi*t/43200)
chop=0.25*np.sin(2*np.pi*0.4*t)+0.15*np.cos(2*np.pi*0.12*t)
pm=(rho*g*lvl)/100+(rho*g*chop)/100+0.05*rng.standard_normal(t.size)
N=61; M=30; n=np.arange(N)-M; wc=2*np.pi*0.05/1.0
h=(wc/np.pi)*np.sinc(wc*n/np.pi); w=0.5-0.5*np.cos(2*np.pi*np.arange(N)/(N-1)); b=h*w; b/=b.sum()
zi=signal.lfilter_zi(b,[1.0])*pm[0]
pf,_=signal.lfilter(b,[1.0],pm,zi=zi)
lev_raw=pm*100/(rho*g); lev_f=pf*100/(rho*g)
print('S5-1 steady error (t>120s): mean |est-true| = %.4f m (raw %.4f m)'%(np.mean(abs(lev_f[120:]-lvl[120:])),np.mean(abs(lev_raw[120:]-lvl[120:]))))
ts=np.arange(1801)
turb=2.0+0.003*ts+0.8*rng.standard_normal(ts.size)
i=np.arange(600,651); turb[i]+=18*np.exp(-((i-620)**2)/50)
i=np.arange(1200,1281); turb[i]+=35*np.exp(-((i-1230)**2)/100)
tf=np.zeros_like(turb); tf[0]=turb[0]
for k in range(1,turb.size):
    a=0.85 if turb[k]>tf[k-1] else 0.02
    tf[k]=a*turb[k]+(1-a)*tf[k-1]
th=np.linspace(0,24,1440); Tw=15+4*np.sin(2*np.pi*th/24-np.pi/2); S=28+3*((th>=10)&(th<=16))
sig=S*(1+0.021*(Tw-15))+0.2*rng.standard_normal(th.size); Se=sig/(1+0.021*(Tw-15))
print('S5-3 salinity err mean %.3f PSU (uncompensated %.3f)'%(np.mean(abs(Se-S)),np.mean(abs(sig-S))))
start=datetime(2026,10,22,15,0,0)
R=[]
for m in range(30):
    s=slice(60*m,60*m+60)
    lvr,lvf=lev_raw[s].mean(),lev_f[s].mean(); tur_r,tur_f=turb[s].mean(),tf[s].mean()
    tw_raw=Tw[m]+0.05*rng.standard_normal(); tw_f=np.mean(Tw[max(0,m-4):m+1])
    s_raw,s_f=sig[m],Se[m]
    q_lv='GOOD'; q_t='OUT_OF_RANGE' if tur_f>15 else 'GOOD'; q_s='OUT_OF_RANGE' if (s_f<26 or s_f>32) else 'GOOD'
    ts_=start+timedelta(minutes=m)
    R+= [rec(ts_,'WATER_LEVEL_M',lvr,lvf,'m',q_lv), rec(ts_,'WATER_TEMP_C',tw_raw,tw_f,'degC'),
         rec(ts_,'SALINITY_PSU',s_raw,s_f,'PSU',q_s), rec(ts_,'TURBIDITY_NTU',tur_r,tur_f,'NTU',q_t)]
print('S5 flags:',{q:sum(r['quality_flag']==q for r in R) for q in set(r['quality_flag'] for r in R)})
save('S5','STATION_WATERFRONT_CANAL',37.3980,126.6210,R,gen,dict(synthetic_data=True))

# ---------------- S4 (S4-5 telemetry part) ----------------
m=np.arange(180)
pm25_true=14+30*np.exp(-((m-70)/18.0)**2)
pm25_raw=pm25_true+1.2*rng.standard_normal(180); pm25_raw[45]+=60   # one injected spike -> SUSPECT_JUMP
pm10_raw=1.7*pm25_true+4+2.0*rng.standard_normal(180)
a=np.exp(-60/30.0); co2_t=420+90*np.exp(-((m-75)/20.0)**2)
co2=np.zeros(180); co2[0]=420
for k in range(1,180): co2[k]=a*co2[k-1]+(1-a)*co2_t[k-1]
co2_raw=co2+1.0*rng.standard_normal(180)
mm=lambda x: np.array([x[max(0,k-4):k+1].mean() for k in range(len(x))])
pm25_f,pm10_f,co2_f=mm(pm25_raw),mm(pm10_raw),mm(co2_raw)
def cai(c):
    lvl=1+(c>15)+(c>35)+(c>75); lo=[0,16,36,76][lvl-1]; hi=[15,35,75,500][lvl-1]; il=[0,51,101,251][lvl-1]; ih=[50,100,250,500][lvl-1]
    return min(max(il+(c-lo)*(ih-il)/(hi-lo),il),ih), lvl
def qf(x,prev,lo,hi,dmax):
    if np.isnan(x): return 'DROPOUT'
    if x<lo or x>hi: return 'OUT_OF_RANGE'
    if prev is not None and abs(x-prev)/60.0>dmax: return 'SUSPECT_JUMP'
    return 'GOOD'
start=datetime(2026,10,22,15,0,0); R=[]
for k in range(180):
    ts_=start+timedelta(minutes=k); p=lambda x: x[k-1] if k>0 else None
    sc,lv=cai(pm25_f[k])
    R+=[rec(ts_,'PM25_UG_M3',pm25_raw[k],pm25_f[k],'ug/m3',qf(pm25_raw[k],p(pm25_raw),0,1000,0.25)),
        rec(ts_,'PM10_UG_M3',pm10_raw[k],pm10_f[k],'ug/m3',qf(pm10_raw[k],p(pm10_raw),0,1500,0.5)),
        rec(ts_,'CO2_NDIR_PPM',co2_raw[k],co2_f[k],'ppm',qf(co2_raw[k],p(co2_raw),300,5000,5.0)),
        rec(ts_,'AQI_CAI_LEVEL',sc,lv,'index','GOOD')]
print('S4 flags:',{q:sum(r['quality_flag']==q for r in R) for q in set(r['quality_flag'] for r in R)})
save('S4','STATION_TECHNOPARK_AIRQUALITY',37.3812,126.6620,R,gen,dict(synthetic_data=True))
