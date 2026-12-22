# 临时资源1系列 · 从项目根目录运行。依赖 numpy、scipy、soundfile。
from pathlib import Path
out = Path('data')
import numpy as np, soundfile as sf
from scipy.signal import butter,sosfilt,fftconvolve
R=44100; pi=np.pi; rng=np.random.default_rng(117)
def times(d): return np.arange(round(d*R))/R
def freq(m):return 440*2**((m-69)/12)
def env(t,a,b):return np.minimum(1,t/a)*np.minimum(1,(t[-1]-t)/b)
def noise(t,f1,f2):
 x=sosfilt(butter(2,[f1,f2],'bandpass',fs=R,output='sos'),rng.standard_normal(len(t)));return x/(np.std(x)*3)
def osc(t,hz):return np.sin(2*pi*hz*t)
def chirp(t,start,end):return osc(t,start+(end-start)*t/t[-1]/2)
def add(o,x,a,v,pan=0):
 i=int(R*a);n=min(len(x),len(o)-i);o[i:i+n]+=x[:n,None]*v*np.sqrt([1-pan,1+pan])
def finish(name,o,room=.08,peak=.6,tail=.03):
 for i in [0,1]:
  t=times(room*5+.03);ir=rng.normal(size=len(t))*np.exp(-t/(room*.78))*(t>.021);ir/=np.linalg.norm(ir);o[:,i]+=fftconvolve(o[:,i],ir)[:len(o)]*.27
 o*=env(times(len(o)/R),.001,tail)[:,None];o/=abs(o).max();o=peak*np.tanh(o*1.4)/np.tanh(1.4)
 with sf.SoundFile(out/'audio'/name,'w',R,2) as fo:
  for z in range(0,len(o),4096):fo.write(o[z:z+4096])
def tone(t,f,typ):
 p=2*pi*f*t
 if typ=='harp':return (np.sin(p)+.46*np.sin(p*2.001)*np.exp(-6*t)+.26*np.sin(p*3.002)+.16*np.sin(p*5)*np.exp(-12*t)+.14*noise(t,1500,5500)*np.exp(-100*t))*env(t,.004,.08)*np.exp(-t*3.2)
 if typ=='bell':return (np.sin(p)+.34*np.sin(p*2.001)+.13*np.sin(p*4.03)+.15*np.sin(p*6.89)*np.exp(-14*t))*env(t,.003,.05)*np.exp(-t*4.1)
 if typ=='flute':
  p+=.6*np.sin(31*t)*np.minimum(1,3*t)-.8*np.minimum(t*27,1);return (np.sin(p)+.18*np.sin(p*2)+.14*np.sin(p*3)+.095*noise(t,2200,6600))*env(t,.065,.099)*(.83+.17*np.cos(t*11))
 if typ=='timp':return (np.sin(p+10*(1-np.exp(-44*t)))+.38*np.sin(p*1.53)+.6*noise(t,120,390)*np.exp(-t*12)+.24*noise(t,700,3700)*np.exp(-t*41))*np.exp(-8*t)*env(t,.002,.1)
 p=p+.25*np.sin(33*t);y=sum((np.sin(p*k*.997)+np.sin(p*k*1.003)+np.sin(p*k))*(.61**(k-1)) for k in range(1,8))/3
 return y*env(t,.024 if typ=='spicc' else .18,.087 if typ=='spicc' else .28)*(np.exp(-t*7) if typ=='spicc' else 1)
chords={'D':[38,54,57,62,64],'G':[31,50,55,59,62],'A':[33,52,57,61,64],'Bm':[35,50,54,59,62],'Em':[40,55,59,62,66],'F#':[30,49,54,58,61],'F':[29,48,53,57,60],'Dm':[38,53,57,62,64],'C':[36,52,55,60,62],'Bb':[34,50,53,58,62],'Eb':[39,51,55,58,62],'Am':[33,48,52,57,60]}
for ix,(name,bpm,harmony,mel) in enumerate([
 ('guild',84,'D G Bm A G D Em A D G A D',[[74,78,81],[83,81,78],[76,74,71],[73,76,69],[71,74,79],[78,76,74],[76,79,83],[81,0,76],[78,81,86],[83,81,79],[78,76,73],[74]]),
 ('trail',76,'Bm G D A Em Bm G F# Bm G A Bm',[[74,78,81],[83],[81,76,78],[76,73],[71,76,79],[78],[74,71,69],[70,73],[74,78,81],[79,74],[76,73],[71]]),
 ('battle',144,'Dm Bb C A Dm F Bb A Dm C Bb Dm',[[74,77,81,86],[82,81,77],[79,76,72,76],[81,85,81],[86,81,77,74],[77,81,84],[82,81,79,77],[76,73,69],[74,77,81,86],[84,79,76],[77,79,82,81],[74]]),
 ('ritual',108,'Dm Eb Dm A Bb C Eb A Dm Eb A Dm',[[62,65,69],[70,67,63],[65,64,62],[61],[65,70,74],[76,72,67],[70,75,79],[81,73],[74,77,81],[82,79,75],[76,73,69],[62]])]):
 beat=60/bpm;count=3 if ix<2 else 4;bars=48 if ix==2 else 36
 length=round(beat*count*bars*R)
 o=np.zeros((length+4*R,2))
 def put(pos,m,typ,dur,g,pan=0):
  t=times(dur*beat);add(o,tone(t,freq(m),typ),pos*beat,g,pan)
 for bar in range(bars):
  part,i=divmod(bar,12)
  c=harmony.split()[i]
  base=bar*count;b,*ch=chords[c];last=i==11
  if part==1:
   for j,k in enumerate([1,2,0,1]):
    put(base+j*count/4,ch[k]+12,'harp',1.6,.24,.32)
  if part>=2:
   put(base+count/2,ch[0]+12,'str',count/2+.2,.14,-.22)
   put(base,ch[2]+12,'bell',2,.11,.33)
  for k,m in enumerate(ch):put(base,m,'str',count+.36,.09 if ix<2 else .14,(-1)**k*.48)
  put(base,b,'harp' if ix==0 else 'str',count+.2,.39)
  if ix<2:
   for j,k in enumerate([0,1,2,3,2,1]):
    if (not last or j<3) and (ix==0 or j in [0,2,3,5]):put(base+j*.5,ch[k]+(12 if j==3 else 0),'harp',1.6,.26 if j%2==0 else .16,-.4)
   if i in (0,4,8,11):put(base,mel[i][0]+12,'bell',2,.13,.47)
  else:
   for j in range(8):
    if last and j>0:break
    if part==1 and j%2:continue
    put(base+j/2,[b,b+12,ch[0],b+12,ch[1],ch[0],b+12,ch[2]][j],'spicc',.6,.49 if j in [0,3,6] else .27,(-1)**j*.33)
    if j in ([0,3,4,7] if ix==2 else [0,5,6]):put(base+j/2,35 if not j else 41,'timp',1.4,.8 if not j else .51)
    if ix==2 and j in [2,6]:
     t=times(.21);add(o,noise(t,650,7600)*np.exp(-24*t),beat*(base+j/2),.54,.16)
   if ix==3:put(base,ch[1]+12,'bell',3,.34,-.3)
  seq=mel[i];rh=([1.5,1,.5] if ix==0 else [1,.5,1.5]) if count==3 else [1.5,.5,2];rh={1:[count],2:[2,count-2],3:rh,4:[.5,.5,1,2]}[len(seq)];off=0
  for j,m in enumerate(seq):
   if m:
    if part==1:
     put(base+off,m-12,'str',rh[j]+.22,.35,.13)
     if j%2==0:put(base+off,m,'bell',rh[j]+.22,.19,-.17)
    elif part==3:
     put(base+off,m,'harp',rh[j]+.23,.43,.18)
     put(base+off,m-12,'str',rh[j]+.26,.34,-.3)
    else:
     put(base+off,m,'flute' if ix!=3 else 'str',rh[j]+.07,.36 if ix!=3 else .46,.13)
     if part==2:put(base+off,m-12,'harp',rh[j]+.35,.23,-.22)
    if ix>=2:put(base+off,m-12,'spicc',rh[j]+.32,.45,-.13)
   off+=rh[j]
 # 末拍的余音与混响折回首拍，保留连续相位。
 for side in (0,1):
  t=times(1.7)
  ir=rng.normal(size=len(t))*np.exp(-t/.31)*(t>.026)
  ir/=np.linalg.norm(ir)
  o[:,side]+=fftconvolve(o[:,side],ir)[:len(o)]*.26
 o[:len(o)-length]+=o[length:]
 o=o[:length]
 o=.5*np.tanh(o*.172/np.sqrt(np.mean(o**2)))
 with sf.SoundFile(out/'audio'/(name+'.ogg'),'w',R,2) as fo:
  for z in range(0,len(o),4096): fo.write(o[z:z+4096])
 print(name,round(length/R,2),flush=True)
for id,d in [('nav',.075),('accept',.19),('cancel',.16),('error',.18),('page',.215),('buy',.34),('depart',.57),('guard',.72),('ranger',.69),('rogue',.52),('mage',.87),('priest',1.16),('miss',.45),('attack',.43),('move',.315),('end',.29),('alert',.62),('skill',.44),('aid',.62),('potion',.51),('device',.76),('victory',1.8),('defeat',1.81),('save',.39),('upgrade',.79),('rest',1.12),('shield',.59),('mark',.36),('ice',.72),('fire',.81),('step',.42)]:
 o=np.zeros((len(times(d)),2))
 def hit(a,f,l,v,pan=0,kind='bell',dec=0):
  t=times(l);add(o,tone(t,f,kind)*np.exp(-dec*t),a,v,pan)
 def rush(a,l,low,hi,v,p=0,atk=.4):
  t=times(l);add(o,noise(t,low,hi)*env(t,l*atk,l*(1-atk))**1.6,a,v,p)
 def sweep(a,l,f,g,v,p=0):
  t=times(l);add(o,chirp(t,f,g)*env(t,l*.28,l*.72)**1.3,a,v,p)
 motifs={'save':[587,784,1175],'end':[392,294],'alert':[294,277,294],
 'skill':[659,988,1318],'upgrade':[392,494,587,784,988],'device':[294,440,554,880],
 'aid':[523,659,1047],'rest':[440,370,294,220], 'victory':[294,370,440,587,740,880,1175],
 'defeat':[392,349,294,220,147],'mark':[1047,784,1318]}
 if id in motifs:
  notes=motifs[id]
  for j,f in enumerate(notes):
   a=j*d*.55/len(notes)
   hit(a,f,d-a,.7,0,'harp' if id in ['end','defeat','rest'] else 'bell',1.6/d)
   if d>.61:hit(a,f/2,d-a,.38,0,'str')
  if id in ['alert','end','device','defeat','victory']:hit(0,76,.36,.72,0,'timp')
 elif id in ['move','step']:
  for j in range(2):
   a=.135*j;hit(a,105+17*j,.16,.48,(-1)**j*.24,'timp',8);rush(a,.11,490,3990,.77,0,.08)
  if id=='step':rush(.01,.36,1100,6000,.84)
 elif id=='attack':
  sweep(0,.14,590,182,.24);rush(0,.17,440,5200,.72);hit(.13,96,.27,.82,0,'timp');rush(.13,.18,330,5900,1,0,.02);hit(.13,1157,.29,.19)
 elif id=='shield':
  hit(0,82,.26,.8,0,'timp');rush(0,.18,520,7300,1,0,.07)
  for f in [440,661,891,1820]:hit(.03,f,.53,.28)
 elif id=='potion':
  for j in range(4):sweep(.082*j,.084,330+110*j,700+143*j,.59,(-1)**j*.22)
  hit(.24,1568,.26,.24)
 elif id=='ice':
  for j in range(8):hit(j*.033,1046*2**(j/8),.42,.33,(-1)**j*.35)
  rush(.17,.42,2600,7600,.73,0,.11);hit(.19,144,.36,.5,0,'timp')
 elif id=='fire':
  rush(0,.69,70,1130,1.6,0,.32);rush(.18,.48,2500,6700,.47,0,.05);hit(.21,62,.55,.89,0,'timp')
 elif id in ['nav' ,'accept','cancel','error','buy','depart']:
  for j,f in enumerate({'nav':[805],'accept':[587,880],'cancel':[620,415],'error':[244,196],'buy':[1397,2093,1760],'depart':[587,740,880,1175]}[id]):
   a=j*(.05 if id!='depart' else .092);hit(a,f,d-a,1,0,'harp' if id in ['error','cancel','nav'] else 'bell',15 if d<.25 else 7)
  rush(0,.038,500,4300,1.3,0,.06)
 elif id=='page':rush(0,.19,520,5100,.7,-.2);rush(.08,.12,1900,8200,.55,.2);hit(.12,310,.09,.2,0,'harp')
 elif id in ['guard','rogue','miss']:
  heavy=id=='guard';a=.232 if heavy else .125
  rush(0,a+.05,180 if heavy else 950,5600,1,-.35,.66);sweep(.025,a,460 if heavy else 1210,96 if heavy else 371,.25,.25)
  if id!='miss':
   hit(a,67 if heavy else 125,.45,1,0,'timp');rush(a,.16,110,6300,1.8,.2,.015)
   for j,f in enumerate([670,1093,1880] if heavy else [1792,2908,3265]):hit(a+.005*j,f,.45,.33,.11,'bell',5)
  else:rush(.11,.26,330,2600,.32,.5)
 elif id=='ranger':
  sweep(0,.11,182,314,.18);hit(.097,261,.25,.65,-.32,'harp',9);rush(.09,.1,900,7000,1,-.3,.08);sweep(.11,.19,1690,643,.19,.23);rush(.11,.2,2500,8800,.71,.2);hit(.305,116,.28,.87,.18,'timp');rush(.3,.09,550,4500,1.5,.12,.06)
 elif id=='mage':
  for j,f in enumerate([440,659,880,1109]):hit(.042*j,f,.33,.38,(-1)**j*.4)
  sweep(.07,.21,260,1370,.36);sweep(.255,.25,1280,68,.38);rush(.21,.35,540,4300,.77);hit(.37,73,.4,1,0,'timp');hit(.36,1318,.46,.33,.35)
 else:
  for j,f in enumerate([523,659,784,1047,1568]):hit(j*.084,f,.81,.78 if j<4 else .34,(-1)**j*.32)
  for f in [392,523,659]:hit(.185,f,.91,.23,0,'flute')
  rush(0,.82,3900,8100,.11)
 finish(id+'.wav',o,.08 if d<.4 else .19,.14 if id=='nav' else .25 if id in ['accept','page','error','cancel','move','end'] else .39 if id in ['victory','defeat','priest','depart','rest'] else .48)
