# Maakt de achtergrondmuziek van het moordspel. Vanuit de hoofdmap: python3 Tests/moordmuziek.py
import numpy as np, subprocess
SR=48000; F=2667; N=F*1152; rng=np.random.default_rng(7); T=np.arange(N)/SR; DUR=N/SR
def cyc(f): return round(f*DUR)/DUR
def lfo(n,ph=0,lo=0,hi=1): return lo+(hi-lo)*(.5+.5*np.sin(2*np.pi*n*T/DUR+ph))
def ruis(lo,hi,tilt=-1):
    f=np.fft.rfftfreq(N,1/SR); a=np.zeros_like(f); m=(f>lo*.3)&(f<hi*4); a[m]=(f[m]/lo)**tilt/(1+(lo/f[m])**4)/(1+(f[m]/hi)**6)
    x=np.fft.irfft(a*np.exp(2j*np.pi*rng.random(len(f))),N); return x/np.abs(x).max()
def zet(buf,t,x,pan=0.0,g=1.0):
    i=(int(t*SR)+np.arange(len(x)))%N; buf[0][i]+=x*g*np.sqrt(.5*(1-pan)); buf[1][i]+=x*g*np.sqrt(.5*(1+pan))
def hz(m): return 440*2**((m-69)/12)
def noot(m,d=3,soort='piano'):
    t=np.arange(int(d*SR))/SR; f=hz(m)
    if soort=='piano': x=sum(np.sin(2*np.pi*f*k*t*(1+.0004*k*k))*np.exp(-t*(1.1+.7*k))/k**1.5 for k in range(1,8))
    elif soort=='doos': x=sum(a*np.sin(2*np.pi*f*r*t)*np.exp(-t*dd) for r,a,dd in((1,1,2.2),(2.76,.35,4),(5.4,.15,8)))
    elif soort=='gitaar': x=sum(np.sin(2*np.pi*f*k*t)*np.exp(-t*(1.4+.9*k))*np.sin(k*.7)/k for k in range(1,10))
    elif soort=='klok': x=sum(a*np.sin(2*np.pi*f*r*t)*np.exp(-t*dd) for r,a,dd in((.5,.6,.5),(1,1,.8),(1.19,.6,1),(1.5,.4,1.3),(2,.5,1.8),(2.7,.2,3)))
    elif soort=='strijk': x=sum(np.sin(2*np.pi*f*k*t+.006*k*np.sin(2*np.pi*5*t)*f/5)/k**1.6 for k in range(1,9))*np.sin(np.pi*np.minimum(t/d,1))**1.2
    a=np.minimum(t/.006,1)*np.minimum((d-t)/.05,1); return x*a
def drone(tonen,g=1):
    b=np.zeros((2,N))
    for j,m in enumerate(tonen):
        for det,pan in((-.12,-.6),(.12,.6),(0,0)):
            f=hz(m); x=sum(np.sin(2*np.pi*cyc((f+det)*k)*T+rng.random()*6)/k**1.8 for k in range(1,6))*lfo(2+j,j*2.1,.35,1); b[0]+=x*np.sqrt(.5*(1-pan)); b[1]+=x*np.sqrt(.5*(1+pan))
    return b*g/len(tonen)
def zaal(b,s=2.5,mix=.35):
    n=int(s*SR); uit=[]
    for c in b:
        ir=rng.standard_normal(n)*np.exp(-np.arange(n)/SR*5/s); k=np.fft.rfft(ir,N); f=np.fft.rfftfreq(N,1/SR); k*=1/(1+(f/3500)**2); w=np.fft.irfft(np.fft.rfft(c)*k,N); uit.append(c*(1-mix)+w/ (np.sqrt(np.mean(w**2))+1e-9)*np.sqrt(np.mean(c**2))*mix)
    return np.array(uit)
def tik(d=.03,f=2600): t=np.arange(int(d*SR))/SR; return np.sin(2*np.pi*f*t)*np.exp(-t*220)+.4*rng.standard_normal(len(t))*np.exp(-t*500)
def bons(f=52,d=.35): t=np.arange(int(d*SR))/SR; return np.sin(2*np.pi*(f*t+18*(1-np.exp(-t*25))/25*2))*np.exp(-t*11)
def nieuw(): return np.zeros((2,N))
def storm():
    b=drone([33,40,45],.5); w=ruis(180,900,-1); w2=ruis(250,1400,-1); b[0]+=w*lfo(5,0,.15,1)*lfo(13,1,.6,1)*1.5; b[1]+=w2*lfo(5,1.2,.15,1)*lfo(11,2,.6,1)*1.5; z=ruis(60,300,-1)*lfo(9,2,.1,1)**2; b+=z*1.3
    m=nieuw()
    for i,(t,n) in enumerate([(2,57),(6,60),(10,59),(14,52),(20,57),(24,64),(28,62),(33,59),(40,57),(44,53),(48,52),(55,45)]): zet(m,t,noot(n,5),(-1)**i*.3,.55)
    for t in(17,37,58): zet(m,t,noot(50,6,'klok'),.2,.35)
    return b+zaal(m,3.5,.5)
def spannend():
    b=drone([31,38,43],.6); m=nieuw()
    for i in range(int(DUR/2)): zet(m,i*DUR/round(DUR/2),bons(),0,.9); zet(m,i*DUR/round(DUR/2)+.28,bons(48),0,.55)
    for i,(t,n) in enumerate([(4,55),(4.5,58),(5,57),(12,55),(12.5,58),(13,61),(20,55),(20.5,58),(21,57),(21.5,54),(30,62),(30.5,61),(31,57),(38,55),(38.5,58),(39,61),(46,67),(46.5,66),(47,62),(54,55),(54.5,54),(55,50)]): zet(m,t,noot(n,4),(i%3-1)*.4,.5)
    s=nieuw()
    for t,n in((8,67),(16,66),(24,70),(34,69),(42,67),(50,73),(58,66)): zet(s,t,noot(n,6,'strijk'),.3 if t%4 else -.3,.16)
    return b+zaal(m,2,.3)+zaal(s,3,.5)
def doosje():
    b=drone([48,55],.10); m=nieuw(); st=DUR/96  # driekwartsmaat
    mel=[72,None,75,74,None,72,71,None,74,72,None,67,68,None,72,71,None,68,67,None,None,None,None,None,72,None,75,74,None,77,75,None,74,72,None,75,74,None,71,72,None,68,67,None,None,None,None,None]*2
    bas=[48,53,55,48,53,50,55,48]*4
    for i,n in enumerate(mel):
        if n: zet(m,i*st+rng.normal(0,.012)%DUR,noot(n+12,3,'doos'),.25,.5)
        if i%3==0: zet(m,i*st,noot(bas[i//3]+12,3,'doos'),-.3,.35)
        else: zet(m,i*st,noot(bas[i//3]+24+(3 if i%3==1 else 7),2,'doos'),-.1,.15)
    return b+zaal(m,2.2,.35)
def trein():
    b=drone([36,43,48],.35); r=ruis(80,500,-1)*lfo(4,0,.6,1); b+=r*.8; m=nieuw(); k=round(DUR/1.6)
    for i in range(k):
        t=i*DUR/k
        for dt,g in((0,1),(.16,.8),(.62,.55),(.78,.45)): zet(m,t+dt,bons(90,.12),-.2,.6*g); zet(m,t+dt,tik(.05,900),.2,.18*g)
    for i,(t,n) in enumerate([(3,60),(6.4,63),(9.6,62),(12.8,55),(19.2,60),(22.4,67),(25.6,65),(28.8,63),(35.2,68),(38.4,67),(41.6,63),(44.8,62),(51.2,60),(54.4,56),(57.6,55)]): zet(m,t,noot(n,5),(-1)**i*.35,.5)
    f=nieuw()
    for n in(75,79,82): zet(f,47,noot(n,2.4,'strijk'),-.7,.05)
    return b+zaal(m,1.5,.25)+zaal(f,4,.85)
def spook():
    b=drone([34,41,46.5],.5); w=ruis(300,800,-1); b[0]+=w*lfo(7,0,.05,.8); b[1]+=w*lfo(7,2,.05,.8); m=nieuw()
    for i,(t,n) in enumerate([(1,70),(3,77),(5,76),(11,70),(13,73),(15,69),(22,82),(24,81),(26,77),(34,70),(36,77),(38,76),(45,74),(47,73),(49,69),(57,65)]): zet(m,t,noot(n,5,'doos'),(i%3-1)*.6,.32)
    for t,n in((8,58),(19,57),(30,64),(41,63),(53,58)): zet(m,t,noot(n+12,7,'strijk'),(-.6 if n%2 else .6),.13)
    for t in(0,32): zet(m,t,noot(46,8,'klok'),0,.5)
    return b+zaal(m,4.5,.6)
def nacht():
    b=drone([40,47],.10); t=T; kr=nieuw()
    for f,p,pan in((4300,90,-.6),(4750,70,.5),(3900,55,.1)):
        o=np.clip(np.sin(2*np.pi*round(p*DUR/20)*20/DUR*t),0,1)**3*(np.sin(2*np.pi*round(DUR/2.3)*t/DUR+p)>.1); x=np.sin(2*np.pi*cyc(f)*t)*o; x=np.convolve(x,np.ones(8)/8,'same'); kr+=np.array([x*np.sqrt(.5*(1-pan)),x*np.sqrt(.5*(1+pan))])*.05
    m=nieuw(); st=DUR/80; akk=[(40,52,55,59),(45,52,57,60),(38,50,54,57),(43,50,55,59),(40,52,55,59),(36,52,55,60),(47,51,54,59),(40,52,55,59)]
    for i in range(80):
        a=akk[(i//10)%8]; p=[0,1,2,3,2,None,1,2,None,None][i%10]
        if p is not None: zet(m,i*st+.01*(i%3),noot(a[p],3,'gitaar'),-.15+.1*p,.55)
    for tt,n in((6,64),(7,67),(8,66),(22,71),(23,69),(24,67),(38,64),(39,67),(40,71),(54,66),(55,64)): zet(m,tt*DUR/64,noot(n,3,'gitaar'),.35,.4)
    return b+kr+zaal(m,1.6,.25)
def klok():
    b=drone([29,36,42],.5)*lfo(1,-1.5,.6,1); m=nieuw(); k=round(DUR)
    for i in range(k): zet(m,i*DUR/k,tik(.04,2300 if i%2 else 1800),.3 if i%2 else -.3,.55); zet(m,i*DUR/k,bons(50),0,.8); zet(m,i*DUR/k+.24,bons(46),0,.5)
    for t,n in((4,66),(12,67),(20,66),(28,70),(36,69),(44,72),(52,73)): zet(m,t,noot(n+6,7,'strijk'),0,.10)
    return b+zaal(m,2,.3)

def bas(m,d=.7): t=np.arange(int(d*SR))/SR; f=hz(m); return sum(np.sin(2*np.pi*f*k*t)*np.exp(-t*(3+k))/k**1.3 for k in range(1,6))*np.minimum(t/.008,1)*np.minimum((d-t)/.05,1)
def veeg(d=.18,g=1): t=np.arange(int(d*SR))/SR; x=rng.standard_normal(len(t)); x=np.diff(x,prepend=0); return x*np.exp(-t*22)*g
def pizz(m,d=.8): t=np.arange(int(d*SR))/SR; f=hz(m); return sum(np.sin(2*np.pi*f*k*t)*np.exp(-t*(7+2*k))/k for k in range(1,7))
def orgelnoot(m,d): t=np.arange(int(d*SR))/SR; f=hz(m); return sum(a*np.sin(2*np.pi*f*r*t+.02*np.sin(2*np.pi*5.5*t)) for r,a in((.5,.5),(1,1),(2,.6),(3,.25),(4,.35),(8,.1)))*np.minimum(t/.03,1)*np.minimum((d-t)/.12,1)
def verhoor():
    b=drone([36],.06); m=nieuw(); n=112; st=DUR/n; lijn=[38,41,45,44,43,46,50,49,45,48,52,51,38,45,41,37]
    for i in range(n):
        zet(m,i*st,bas(lijn[i%16]+(12 if i%32>27 else 0)),0,1.0); zet(m,i*st,veeg(.2,.25),.4,.5)
        if i%2: zet(m,i*st,veeg(.07,.4),.4,.6); zet(m,i*st+st*.66,veeg(.06,.25),.3,.5)
    for i,(t,x) in enumerate([(2,(65,69,72)),(6.5,(64,67,70)),(10,(65,70,74)),(18,(69,)),(18.7,(72,)),(19.3,(70,)),(20,(68,)),(26,(65,69,74)),(30.5,(64,68,71)),(38,(77,)),(38.6,(76,)),(39.2,(74,)),(40,(69,)),(46,(65,69,72)),(52,(62,65,69)),(57,(64,67,73))]):
        for y in x: zet(m,t,noot(y,3,'doos'),-.35,.30)
    return b+zaal(m,1.3,.2)
def jacht():
    b=drone([33,40],.35); m=nieuw(); n=256; st=DUR/n; ak=[45,45,48,45,43,43,46,41]
    for i in range(n):
        a=ak[(i//32)%8]; zet(m,i*st,pizz(a+[0,12,7,12,3,12,7,15][i%8],.5),(-1)**i*.35,.5*(1.25 if i%8==0 else .8))
        if i%4==0: zet(m,i*st,bons(55,.25),0,.9)
        if i%8==4: zet(m,i*st,veeg(.12,.5),.2,.6)
    for i in range(8):
        for y in (0,3,7): zet(m,i*DUR/8,noot(ak[i]+24+y,DUR/8,'strijk'),(y-3)*.12,.06+.03*(i%4))
    return b+zaal(m,1.6,.25)
def orgel():
    m=nieuw(); st=DUR/16; ak=[(50,57,62,65),(49,57,64,67),(50,57,62,65),(46,53,62,65),(43,50,58,62),(45,52,61,64),(50,57,62,65),(45,52,57,61)]*2
    for i,a in enumerate(ak):
        for y in a: zet(m,i*st,orgelnoot(y,st+.15),0,.16)
        zet(m,i*st,orgelnoot(a[0]-12,st+.1),0,.2)
        for k in range(8): zet(m,i*st+k*st/8,orgelnoot(a[[1,2,3,2,3,2,1,2][k]]+12,st/8),(k%2-.5)*.5,.09)
    return zaal(m,4.5,.55)+drone([26],.05)
def mysterie():
    b=drone([41,48],.12); m=nieuw(); n=128; st=DUR/n; pat=[0,None,7,None,3,None,8,7,None,3,None,2,0,None,None,None]; w=[53,53,49,48]
    for i in range(n):
        p=pat[i%16]
        if p is not None: zet(m,i*st,pizz(w[(i//32)%4]+p+(12 if (i//16)%2 else 0),.9),((i*7)%5-2)*.2,.8)
    for t,y in((7,84),(15.5,80),(23,79),(31,87),(39,84),(47,83),(55,80)): zet(m,t,noot(y,5,'klok'),.4,.12); zet(m,t+.5,noot(y+3,5,'klok'),-.4,.08)
    for i in range(32): zet(m,i*DUR/32,tik(.03,1500),.5,.15)
    return b+zaal(m,2,.35)
def feest():
    m=nieuw(); n=144; st=DUR/n; ak=[(48,64,67,72),(45,64,69,72),(50,65,69,74),(43,65,71,74)]
    for i in range(n):
        a=ak[(i//4)%4]; zet(m,i*st,bas(a[0]-(0 if i%2==0 else 5),.35),0,1.0)
        if i%2:
            for y in a[1:]: zet(m,i*st,noot(y,.6,'piano'),-.25,.28)
            zet(m,i*st,veeg(.09,.6),.3,.7)
        zet(m,i*st+st*.66,veeg(.04,.3),.3,.5)
    mel=[(0,76),(1,79),(1.66,76),(2,72),(4,76),(5,81),(5.66,79),(6,76),(8,77),(9,81),(9.66,77),(10,74),(12,83),(13,81),(13.66,79),(14,74),(15,71)]
    for r in range(9):
        for k,(q,y) in enumerate(mel):
            if (r%3==2 and k%2): continue
            zet(m,(r*16+q)*st,noot(y+(0 if r%2==0 else 0),1.2,'doos' if r%2 else 'piano'),.2,.5)
    return zaal(m,1,.18)
def fade(x,a=.01,z=.05): k=len(x); e=np.ones(k); n=int(a*SR); e[:n]=np.linspace(0,1,n); n=int(z*SR); e[-n:]*=np.linspace(1,0,n); return x*e
def filt(x,lo,hi):
    f=np.fft.rfftfreq(len(x),1/SR); X=np.fft.rfft(x); X*=1/(1+(f/hi)**4)*(f/lo)**2/(1+(f/lo)**2) ; return np.fft.irfft(X,len(x))
SL=417*1152  # tien tellen aanloop: eerst stil, dan het effect alleen, dan komt de muziek op
def leeg(): return np.zeros(SL)
def leg(b,t,x,g=1): i=int(t*SR); e=min(SL,i+len(x)); b[i:e]+=x[:e-i]*g
def st_donder():
    b=leeg()
    for t0,g in((.6,1),(3.4,.6)):
        d=4; t=np.arange(int(d*SR))/SR; x=filt(rng.standard_normal(len(t)),30,220)*np.exp(-t*1.1)*(1+.8*np.interp(t,np.arange(0,d+.1,.1),rng.random(41+0)[:41])); x/=np.abs(x).max(); k=filt(rng.standard_normal(int(.35*SR)),300,5000); k=k/np.abs(k).max()*np.exp(-np.arange(len(k))/SR*14); leg(b,t0+.12,fade(x),g); leg(b,t0,k,.55*g)
    return b
def st_klok():
    b=leeg()
    for i in range(4): leg(b,.3+i*1.7,noot(52,6,'klok'),.5)
    return b
def st_stappen():
    b=leeg()
    for i in range(11): t=np.arange(int(.16*SR))/SR; x=filt(rng.standard_normal(len(t)),90,900)*np.exp(-t*38); x=x/np.abs(x).max(); leg(b,.4+i*.62+(.03 if i%2 else 0),x,.25+.065*i); leg(b,.47+i*.62,x[:len(x)//2],.12+.03*i)
    return b
def st_deur():
    b=leeg(); d=3.2; t=np.arange(int(d*SR))/SR; f=140+90*np.sin(2*np.pi*.35*t)+40*np.interp(t,np.linspace(0,d,25),rng.random(25)); ph=np.cumsum(f)/SR; x=(np.mod(ph,1)<.12)*1.0; x=filt(x-x.mean(),500,2600); x=x/np.abs(x).max()*np.interp(t,(0,.3,2.6,3.2),(0,.8,1,0)); leg(b,.4,x,.6)
    k=filt(rng.standard_normal(int(.5*SR)),50,500); k=k/np.abs(k).max()*np.exp(-np.arange(len(k))/SR*13); leg(b,4.4,k,1); return b
def st_glas():
    b=leeg(); k=rng.standard_normal(int(.2*SR))*np.exp(-np.arange(int(.2*SR))/SR*30); leg(b,.6,k/np.abs(k).max(),.5)
    for i in range(38): f=rng.uniform(2200,7800); t=np.arange(int(.5*SR))/SR; leg(b,.6+rng.exponential(.35),np.sin(2*np.pi*f*t)*np.exp(-t*rng.uniform(9,25)),rng.uniform(.05,.22))
    return b
def st_fluit():
    b=leeg()
    for t0,d in((.5,.9),(1.8,2.6)):
        t=np.arange(int(d*SR))/SR; x=sum(np.sin(2*np.pi*f*t*(1+.004*np.sin(2*np.pi*5*t))) for f in(311,370,466,554))+.5*filt(rng.standard_normal(len(t)),600,3000); leg(b,t0,fade(x/np.abs(x).max(),.12,.35),.55)
    return b
def st_telefoon():
    b=leeg()
    for t0 in(.4,3.0,5.6): d=1.5; t=np.arange(int(d*SR))/SR; x=(np.sin(2*np.pi*1180*t)+np.sin(2*np.pi*1490*t))*(.5+.5*np.sign(np.sin(2*np.pi*22*t))); leg(b,t0,fade(filt(x,300,4000),.01,.25),.2)
    return b
def st_alarm():
    b=leeg()
    for i in range(6): t=np.arange(int(.9*SR))/SR; f=520+380*t/.9; leg(b,.4+i*.95,fade(np.sin(2*np.pi*np.cumsum(f)/SR)+.3*np.sin(4*np.pi*np.cumsum(f)/SR),.02,.08),.28-.03*i)
    return b
def st_uil():
    b=leeg()
    for t0 in(.5,4.2):
        for dt,d in((0,.35),(.6,.22),(.9,.22),(1.25,.9)): t=np.arange(int(d*SR))/SR; f=370-25*t/d; leg(b,t0+dt,fade(np.sin(2*np.pi*np.cumsum(f)/SR)+.15*np.sin(4*np.pi*np.cumsum(f)/SR),.06,.1),.4)
    return b
def st_kat():
    b=leeg()
    for t0,g in((.5,1),(2.6,.7)):
        d=1.1; t=np.arange(int(d*SR))/SR; f=np.interp(t,(0,.25,.7,1.1),(480,760,690,430)); ph=np.cumsum(f)/SR; vorm=np.interp(t,(0,.35,1.1),(900,2100,1000)); x=sum(np.sin(2*np.pi*k*ph)*np.exp(-((k*f-vorm)/650)**2) for k in range(1,9)); leg(b,t0,fade(x/np.abs(x).max(),.08,.3),.45*g)
    return b
def st_trom():
    b=leeg(); d=4.6; t=np.arange(int(d*SR))/SR; x=filt(rng.standard_normal(len(t)),180,3800)*(.55+.45*np.sin(2*np.pi*23*t))*np.interp(t,(0,4.5,4.6),(.08,1,0)); leg(b,.3,x/np.abs(x).max(),.6); leg(b,5.0,bons(48,1.2),1.2); k=rng.standard_normal(int(2.6*SR))*np.exp(-np.arange(int(2.6*SR))/SR*2.2); leg(b,5.0,filt(k,2500,12000),.35); return b
def st_hart():
    b=leeg()
    for i in range(9): leg(b,.3+i*.82,bons(46,.4),.5+.07*i); leg(b,.55+i*.82,bons(42,.4),.35+.05*i)
    return b
# Echte opnames uit ESC-50 (freesound.org), alleen clips die in het publieke domein staan (CC0). Zie geluid/BRONNEN.txt.
import os
ESC=os.environ.get('ESC','/tmp/esc/')
def opname(naam,van=0,tot=5):
    f=ESC+naam+'.wav'; os.makedirs(ESC,exist_ok=True)
    if not os.path.exists(f): subprocess.run(['curl','-sSfL','-o',f,'https://raw.githubusercontent.com/karolpiczak/ESC-50/master/audio/'+naam+'.wav'],check=True)
    x=np.frombuffer(subprocess.run(['ffmpeg','-v','error','-i',f,'-f','f32le','-ac','1','-ar','48000','-'],capture_output=True).stdout,'<f4')[int(van*SR):int(tot*SR)].copy()
    return fade(x/np.abs(x).max(),.01,.12)
B=1.2
def mix(*l):
    b=leeg()
    for t,x,g in l: leg(b,B+t,x,g)
    return b
synth={n:globals()['st_'+n] for n in('fluit','trom','hart')}
def later(n): b=leeg(); x=synth[n](); x=x/np.abs(x).max(); k=int((B-.3)*SR); b[k:]=x[:SL-k]; return b
def st_donder(): return mix((0,opname('4-156993-A-19',.75),1),(3.3,opname('5-156999-A-19',1.05),.9))
def st_klok(): x=opname('5-219044-A-46',1.45,3.9); return mix((0,x,1),(2.0,x,1),(4.0,x,1))
def st_stappen(): return mix((0,opname('5-51149-A-25',0,3.9),1),(3.95,opname('5-51149-A-25',.7,2.4),.8))
def st_deur(): return mix((0,opname('4-107120-A-33',0,2.2),1),(2.6,opname('5-173568-A-33',0,1.0),.8),(3.9,opname('2-133889-A-30',.1,.45),1),(3.9,bons(48,.6),.9))
def st_glas(): return mix((0,opname('2-112213-A-39',.42,2.4),1),(2.1,opname('2-112213-A-39',2.7,4.5),.8))
def st_fluit(): b=later('fluit'); leg(b,B,opname('1-88409-A-45'),.35); return b
def st_alarm(): return mix((0,opname('2-70936-A-42'),1))
def st_kat(): return mix((0,opname('2-110011-A-5',0,1.4),1),(1.9,opname('5-214759-A-5',0,.95),.8),(3.4,opname('5-256452-A-5',0,1.1),1))
def st_telefoon(): x=opname('2-102435-A-37',.4,1.7); return mix((0,x,1),(2.1,x,1),(4.2,x,1))
def st_kraai(): return mix((0,opname('4-138344-A-9',0,2.4),1),(2.5,opname('4-173865-A-9',0,2.8),.7))
def st_klop(): return mix((0,opname('2-133889-A-30',.1,2.2),1),(2.7,opname('1-81001-A-30',0,1.8),.9))
def st_lach(): return mix((.2,opname('4-167571-A-26',0,2.4),1))
def st_trom(): b=later('trom')*.8; leg(b,B+4.9,opname('5-221567-A-22',0,5),.9); return b
def st_hart(): return later('hart')
UIT='server/samen/geluid/'
def mp3(x):
    d=subprocess.run(['ffmpeg','-v','error','-f','f32le','-ar','48000','-ac','2','-i','-','-c:a','libmp3lame','-b:a','80k','-reservoir','0','-write_xing','0','-id3v2_version','0','-f','mp3','-'],input=x.T.astype('<f4').tobytes(),capture_output=True).stdout
    assert all(d[i*240]==0xff for i in range(len(d)//240)); return d
THEMAS=dict(storm=storm,spannend=spannend,doosje=doosje,trein=trein,spook=spook,nacht=nacht,klok=klok,verhoor=verhoor,jacht=jacht,orgel=orgel,mysterie=mysterie,feest=feest)
# Welk geluid er bij welke muziek voor de aanloop zit. Klopt met moordspel.mjs, toets.mjs kijkt het na.
PAREN='storm-donder jacht-stappen mysterie-deur jacht-glas jacht-klok doosje-deur mysterie-telefoon jacht-alarm trein-fluit mysterie-stappen spannend-glas spannend-klok spannend-stappen spook-kraai spook-klok orgel-donder orgel-klok spannend-deur spannend-alarm doosje-kat mysterie-kat jacht-telefoon nacht-kraai mysterie-klop jacht-donder jacht-lach verhoor-klop verhoor-telefoon klok-hart feest-trom spook-donder'.split()
if __name__=='__main__':
    klaar={}
    for naam,f in THEMAS.items():
        b=f(); b=b/np.sqrt(np.mean(b**2))*10**(-17.5/20); klaar[naam]=b=np.tanh(b/.8)*.8
        open(UIT+naam+'.mp3','wb').write(mp3(np.tile(b,3))[F*240:2*F*240])
    for p in PAREN:
        t,g=p.split('-'); b=klaar[t]; a=globals()['st_'+g](); a=a/np.abs(a).max()*.92; a=np.tanh(a*1.6)/np.tanh(1.6)*.92*dict(alarm=.38,fluit=.5,klop=.8,kat=.85).get(g,1)
        k=b[:,-SL:]*np.interp(np.arange(SL)/SR,(0,5.2,8.5,SL/SR),(0,0,1,1))**1.5; x=np.concatenate([np.tanh((k+a)/.95)*.95,b[:,:SR*2]],1); open(UIT+p+'.mp3','wb').write(mp3(x)[:417*240])
    print(len(THEMAS),'stukken,',len(PAREN),'aanlopen')
