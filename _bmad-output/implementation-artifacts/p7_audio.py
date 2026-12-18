# 原创合成音频样片。使用 Python、numpy 与 soundfile 在项目根目录运行。
from pathlib import Path
import numpy as np
import soundfile as sf

OUT = Path('data/audio')
OUT.mkdir(exist_ok=True)
RATE = 44100
rng = np.random.default_rng(701)

def note(midi, seconds, voice='pluck'):
    t = np.arange(round(RATE * seconds)) / RATE
    phase = 2*np.pi*440*2**((midi-69)/12)*t
    attack, decay = 0.006, 4
    if voice == 'pad':
        attack, decay = .32, 1.7
        wave = .55*np.sin(phase) + .28*np.sin(phase*1.004) + .17*np.sin(phase*2.001)
    elif voice == 'drum':
        wave = np.sin(phase*(1+.9*np.exp(-24*t))) + rng.normal(0,.19,t.size)
        attack, decay = .002, 6
    elif voice == 'air':
        wave = np.convolve(rng.normal(0,1,t.size),np.ones(8)/4,'same') + .35*np.sin(phase)
    else:
        wave = np.sin(phase) + np.exp(-5*t)*(.33*np.sin(phase*2)+.15*np.sin(phase*3.005))
    return wave * np.minimum(t/attack,1)*np.exp(-decay*t/seconds)*np.minimum((seconds-t)/.06,1)

def put(track, start, wave, gain):
    offset = round(start * RATE) % len(track)
    n = min(len(wave), len(track)-offset)
    track[offset:offset+n] += wave[:n] * gain
    track[:len(wave)-n] += wave[n:] * gain

# 四种节奏与调式，跨小节的尾音折回开头，循环播放。
for index,(name,root,scale,sequence,motif) in enumerate([
    ('guild',50,[0,2,4,7,9],[0,3,4,1,0,4,3,0],[4,6,7,9,8,6,4,3]),
    ('trail',45,[0,3,5,7,10],[0,2,3,1,4,2,3,0],[5,8,7,6,8,10,7,5]),
    ('battle',43,[0,2,3,7,10],[0,1,2,0,4,2,1,0],[5,5,8,7,6,8,6,3]),
    ('ritual',38,[0,1,5,7,8],[0,1,0,4,2,3,1,0],[8,6,5,3,6,5,4,1])]):
    beat = [.625,.7,.5,.55][index]
    track = np.zeros(round(RATE*beat*128))
    def pitch(k): return root + scale[k%5] + (k//5)*12
    for bar in range(32):
        a = sequence[bar%8]
        for tone in [a-5,a,a+3]: put(track,bar*4*beat,note(pitch(tone),5.4*beat,'pad'),.095)
        for i,k in enumerate([a,a+3,a+5,a+3,a+2,a+5,a+3,a+5]):
            if i%2 and index<2 and (i+bar)%3: continue
            put(track,(4*bar+i/2)*beat,note(pitch(k),beat*1.7),.09 if i else .135)
        for i in range(2):
            n = motif[(2*bar+i)%8] + [0,2,1,0][bar//8]
            if (bar+i)%5: put(track,(4*bar+2*i)*beat,note(pitch(n+2),2.6*beat),.14)
        if index>=2:
            for i in [0,1.5,2,3.5] if index==2 else [0,2,2.75,3]:
                put(track,(4*bar+i)*beat,note(38 if i==0 else 44,.25,'drum'),.22)
    with sf.SoundFile(OUT/(name+'.ogg'), 'w', RATE, 1, subtype='VORBIS') as output:
        for pos in range(0,len(track),4096): output.write(track[pos:pos+4096])
    assert sf.info(OUT/(name+'.ogg')).frames == len(track)

for name,notes in dict(nav=[76],accept=[67,74],cancel=[64,57],save=[74,78,81],error=[46,45],
    move=[45,50],attack=[59,38],skill=[69,76,83],aid=[72,79,84],potion=[67,71,76],
    end=[55,50],alert=[48,54,48],victory=[62,69,74,78,81],defeat=[55,51,48,43],
    buy=[83,88],rest=[62,66,69,74],upgrade=[69,73,76,81],depart=[64,71,76],
    device=[52,59,64,71],page=[60]).items():
    length = .09 if name=='nav' else .27
    data = np.zeros(round(RATE*(length+.073*len(notes))))
    voice = 'air' if name in ['page','attack'] else 'drum' if name in ['move','end','alert'] else 'pluck'
    for i,m in enumerate(notes): put(data,.073*i,note(m,length,voice),.24)
    sf.write(OUT/(name+'.wav'),data,RATE)
