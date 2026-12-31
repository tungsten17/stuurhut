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
for naam,f in dict(storm=storm,spannend=spannend,doosje=doosje,trein=trein,spook=spook,nacht=nacht,klok=klok).items():
    b=f(); b=b/np.sqrt(np.mean(b**2))*10**(-23/20); b=np.tanh(b/.75)*.75; x=np.tile(b,3).T.astype('<f4')
    r=subprocess.run(['ffmpeg','-v','error','-f','f32le','-ar','48000','-ac','2','-i','-','-c:a','libmp3lame','-b:a','80k','-reservoir','0','-write_xing','0','-id3v2_version','0','-f','mp3','-'],input=x.tobytes(),capture_output=True); d=r.stdout
    assert d[0]==0xff and len(d)//240>3*F-2 and all(d[i*240]==0xff for i in range(3*F)),(naam,r.stderr[:200],len(d))
    open(f'server/samen/geluid/{naam}.mp3','wb').write(d[F*240:2*F*240]); print(naam,round(np.abs(b).max(),2),len(d)//3)
