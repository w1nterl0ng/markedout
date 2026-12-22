"""Audio-only inference. All times refer to the untrimmed recording."""
from pathlib import Path
import numpy as np
import soundfile as sf
from beatcop import BeatModel, detect_frames

def analyse(path, hint=0):
    x, sr = sf.read(path, dtype="float32", always_2d=True)
    x = x.mean(1)
    if len(x)<sr*5 or np.max(abs(x))<1e-6:
        raise ValueError("Choose a recording with at least five seconds of music.")
    model = BeatModel()
    print("Finding beats and downbeats…", flush=True)
    b,d = detect_frames(x,sr,model)
    print("Checking the pulse at a second speed…", flush=True)
    a,c = detect_frames(x,round(sr*.8),model)
    return make_map(x,sr,b,d,a,c,hint,model)

def peaks(x):
    return np.flatnonzero((x[1:-1]>x[:-2]) & (x[1:-1]>=x[2:]) & (x[1:-1]>2))+1

def period(b):
    gaps=np.diff(peaks(b))
    gaps=gaps[(gaps>=11)&(gaps<=65)]
    if len(gaps)<5:
        raise ValueError("No reliable pulse found. Try specifying the approximate BPM.")
    bins=np.arange(11,66)
    votes=np.exp(-.5*((gaps[:,None]-bins)/1.55)**2).sum(0)
    p=bins[votes.argmax()]
    return gaps[abs(gaps-p)<=2].mean()

def pulse(b,per):
    # Maximise total evidence, bridging missed beats and ignoring subdivisions.
    n=len(b)
    p=np.arange(round(per*.78),round(per*1.24)+1)
    score=np.zeros(n)
    prev=np.zeros(n,int)
    cost=((p-per)/(.088*per))**2
    reward=np.clip(b,-1,5)+1
    for j in range(n):
        q=score[j-p]-cost
        k=q.argmax()
        score[j]=q[k]+reward[j]
        prev[j]=j-p[k]
    j=score.argmax()
    t=[]
    while j>=0:
        t.append(j)
        j=prev[j]
    return np.array(t[::-1])

def near(x,t):
    return np.max(x[np.clip(t[:,None]+np.arange(-2,3),0,len(x)-1)],axis=1)

def group(t,d,c,per):
    # Decode complete bars jointly, charging for unnecessary changes of meter.
    v=near(d,t)
    w=near(c,np.rint(t/.8).astype(int))
    evidence=.72*np.tanh(v/4)+.28*np.tanh(w/4)
    widths=np.array([4,3,2,5,6,7])
    bias=np.array([0,1.1,1.45,4.1,1.38,2.25])
    n=len(t)
    score=np.full((n,len(widths)),-1e6)
    back=np.zeros_like(score,dtype=int)
    # Locate recurrent shortened bars. Compare local compression to neighbouring
    # bars at the same position in four-bar phrases.
    edge=np.pad(t,(0,3),mode="edge")
    short=np.clip((3*per-(edge[3:]-t))/per*9,0,1.4)
    lag=4*4-1
    x=np.pad(short,2*lag)
    neighbors=[x[r*lag:r*lag+n] for r in (0,1,3,4)]
    agreement=np.sort(neighbors,axis=0)
    support=agreement[-2]+.4*agreement[-1]
    repeated=np.maximum(0,short+support-1.55)*(support>0.65)
    evidence=.8*evidence+.1*(np.roll(evidence,1)+np.roll(evidence,-1))
    for j in range(n):
        for k,size in enumerate(widths):
            start=j-size
            if start<0:continue
            opts=score[start]-.74*(widths!=size)-1.6*((widths!=4) & (size!=4) & (widths!=size))
            if k:
                # Repeated downbeats in a stable non-4 meter should not pay
                # another meter-change penalty at each boundary.
                opts[k]+=bias[k]-.12 if evidence[start]>.45 and evidence[start+size]>.45 else -.5
            best=opts.max()
            if start<4:
                best=max(best,-.28*start)
            back[j,k]=opts.argmax()
            # Adjacent shortened intervals support a short bar in a repeated riff.

            bonus=min(4.6,repeated[start]*4.2) if size==3 and opts.argmax()!=1 else 0
            score[j,k]=best+evidence[start]-.32-bias[k]+bonus
    j,k=np.unravel_index(np.argmax(score[-7:]+np.arange(7)[:,None]*.42),score[-7:].shape)
    j+=n-7
    starts=[int(j)]
    while j>0:
        size=widths[k]
        k=back[j,k]
        j-=size
        starts.append(int(j))
        if j<4:break
    starts.reverse()
    # A regular meter with unambiguous downbeats may have a partial final
    # observation. Keep the established meter through that final bar.
    accents=np.flatnonzero(evidence>.45)
    if len(accents)>=5 and np.all(np.diff(accents)==accents[1]-accents[0]):
        width=int(accents[1]-accents[0])
        if width in widths and accents[0]<width and n-accents[-1]<=width:
            return list(range(int(accents[0]),n,width)),evidence
    # Preserve the cadence of a recurring shortened phrase through a fade.
    lengths=np.diff(starts)
    for i in range(12,len(lengths)-4):
        if (list(lengths[i-12:i])==[3,4,4,4]*3 and
            list(lengths[i:i+2])==[4,3] and short[starts[i]]>.35):
            starts[i+1]-=1
            lengths[i:i+2]=[3,4]
    return starts,evidence

def decode(b,d,a,c,duration,hint=0):
    if hint and not 50<=hint<=260:raise ValueError("Enter a tempo between 50 and 260 BPM.")
    per=3000/hint if hint else period(b)
    t=pulse(b,per)
    if len(t)<8:raise ValueError("Too few beats to mark out a score.")
    starts,ev=group(t,d,c,per)
    return t,starts,ev,per

def refine(x,sr,t):
    # Short-window positive spectral flux at 2.5 ms. A weak or missing attack
    # gets the recording's median offset rather than snapping to a stray hit.
    offsets=np.arange(-18,15)
    span=int(.02*sr)
    window=np.hanning(span)
    padded=np.pad(x,span)
    frames=np.lib.stride_tricks.sliding_window_view(padded,span)
    profile=[]
    for block in np.array_split(t,len(t)//100+1):
        idx=np.rint((block[:,None]/50+offsets/400)*sr).astype(int)+span//2
        amp=np.abs(np.fft.rfft(frames[idx.clip(0,len(frames)-1)]*window,axis=2))
        profile.extend(np.maximum(0,np.diff(np.sqrt(amp),axis=1)).sum(2))
    flux=np.asarray(profile)
    flux/=np.maximum(flux.mean(1,keepdims=True),1e-6)
    lag=offsets[1:]+1.5
    center=lag[np.argmax(np.minimum(flux,4).mean(0))]
    peak=(flux-((lag-center)/10)**2).argmax(1)
    weight=np.clip((flux.max(1)-1)/2,0,.85)
    times=t/50+(center+weight*(lag[peak]-center))/400
    times[0]=max(0,times[0])
    return times

def halftime(t,b,s,e):
    # Merge pairs only when alternating pulses disappear for a sustained
    # section. Choose the grouping with stronger downbeat support.
    mask=[]
    for j,k in zip(s,s[1:]):
        signal=b[t[j:k]]
        mask.append(k-j==4 and signal[::2].mean()>1 and signal[1::2].mean()<-3)
    edges=np.flatnonzero(np.diff([False,*mask,False]))
    merges=set()
    for left,right in edges.reshape(-1,2):
        if right-left<8:continue
        if e[s[left+1:right:2]].mean()>e[s[left:right:2]].mean():left+=1
        merges.update(s[left:right-1:2])
    return merges

def make_map(x,sr,b,d,a,c,hint=0,model=None):
    duration=len(x)/sr
    t,s,e,p=decode(b,d,a,c,duration,hint)
    structural=recurring_map(x,sr,t,b,e,model)
    if structural:
        s=structural
        t=np.append(t,round(50*duration))
        times=np.append(bass_attacks(x,sr,t[:-1]),duration)
        s=s+[len(t)-1]
    else:
        times=refine(x,sr,t)
    merges=halftime(t,b,s,e) if not hint and p<22 else set()
    rows=[]
    def add(start,num,flag=''):
        rows.append(dict(start=round(float(start),6),num=int(num),den=4,flag=flag))
    # Include pickup audio on the original timeline.
    start=times[s[0]]
    step=p/50
    if start>step*.72:
        count=max(1,round(start/step))
        for beat in range(0,count,4):
            add(start*beat/count,min(count-beat,4),'Lead-in')
    for i,(j,k) in enumerate(zip(s,s[1:])):
        if i and s[i-1] in merges:continue
        stride=2 if j in merges else 1
        if stride==2:k=s[i+2]
        grid=times[j:k:stride]
        delta=abs(grid-np.linspace(times[j],times[k],len(grid),endpoint=False)).max()
        flag='Timing' if delta>.044 else 'Weak pulse' if b[t[j:k:stride]].mean()<1 else 'Meter' if e[j]<-.15 else ''
        add(times[j],len(grid),flag)
        # Keep both candidate downbeat phases available to the local editor.
        # The original grouping and sync-point times stay unchanged.
        scores=e[j:k:stride]
        if len(scores)==len(grid) and np.isfinite(scores).all():
            rows[-1]["accents"]=[round(float(value),5) for value in scores]
    # Extrapolate the decay with full bars, retaining the complete audio.
    last=times[s[-1]]
    step=np.median(np.diff(times[-16:]))
    num=rows[-1]['num']
    count=round((duration-last)/(step*num))
    if count<1 and duration-last>.55*step*num:count=1
    for j in range(count):
        add(last+j*(duration-last)/count,num,'Ending')
    return rows

def recurring_map(x,sr,t,b,e,model):
    """Resolve ambiguous duple accents using returns of an opening motif.

    Only applies when multiple independent matches share a move to a held
    harmony and the lengths between returns support the same pickup.
    """
    if len(t)<32 or np.mean(e>0)<.46 or sr<8000:return None
    spectra=[]
    for beat in t:
        clip=x[round(sr*(beat/50)):round(sr*(beat/50+.29))]
        spec=abs(np.fft.rfft(clip*np.hanning(len(clip)),sr))[70:550]**.7
        spectra.append(spec/max(np.linalg.norm(spec),1e-8))
    y=np.stack(spectra)
    sim=np.array([np.mean((y[j:j+6]*y[:6]).sum(1)) for j in range(len(t)-6)])
    anchors=[]
    for j in np.flatnonzero(sim>.76):
        if j==np.argmax(sim[max(0,j-5):j+6])+max(0,j-5):anchors.append(int(j))
    if len(anchors)<3 or min(np.diff(anchors+[len(t)]))<10:return None
    change=1-(y*np.roll(y,1,axis=0)).sum(1)
    shape=np.mean([change[j:j+7] for j in anchors],axis=0)
    pickup=int(np.argmax(shape[2:5]-shape[3:6]))+2
    if shape[pickup]-shape[pickup+1]<.12:return None
    sections=list(zip(anchors,anchors[1:]+[len(t)]))
    if any((z-h-pickup)%2 for h,z in sections):return None
    # A faster listen separates competing accents in slow fingerpicked music.
    _,fast=detect_frames(x,round(sr*1.8),model)
    alt=near(fast,np.rint(t/1.8).astype(int))
    raw=.6*e+.8*change+.12*alt.clip(-4,5)
    score=raw.copy()
    for h,l in sections:
        family=[(k,z) for k,z in sections if np.mean((y[k:k+10]*y[h:h+10]).sum(1))>.75]
        for off in range(l-h):
            peers=[k+off for k,z in family if z-k>off and y[k+off]@y[h+off]>.55]
            if peers:score[h+off]=raw[peers].mean()
    result=[]
    for h,l in sections:
        result.append(h)
        first=h+pickup
        choices={first:(0,[])}
        for end in range(first+2,l+1,2):
            paths=[]
            for width in (4,2):
                j=end-width
                if j not in choices:continue
                cost,path=choices[j]
                # Prefer a full closing bar when pulse confidence dissipates.
                penalty=.94 if width==2 else 0
                if width==2 and end==len(t) and b[t[-4:]].mean()<1:penalty+=1.8
                paths.append((cost+score[j]-penalty,path+[j]))
            choices[end]=max(paths)
        result.extend(choices[l][1])
    return result

def bass_attacks(x,sr,t):
    """For acoustic arpeggios follow bass attacks before the treble pluck."""
    import soxr
    samples=soxr.resample(x,sr,12000)
    frames=np.lib.stride_tricks.sliding_window_view(np.pad(samples,360),720)[::60]
    mag=np.vstack([abs(np.fft.rfft(block*np.hanning(720),axis=1)[:,4:12])**.6
                   for block in np.array_split(frames,len(frames)//1600+1)])
    onset=np.maximum(np.diff(mag,axis=0),0).sum(1)
    onset=np.convolve(onset,np.exp(-.5*(np.arange(-6,7)/1.6)**2),'same')
    offsets=np.arange(-25,31)
    windows=onset[(4*t[:,None]+offsets).clip(0,len(onset)-1)]
    peak=windows.argmax(1)
    shift=offsets[peak]
    strong=(windows.max(1)>np.median(windows.max(1))*.28)&(peak>0)&(peak<len(offsets)-1)
    typical=np.median(shift[strong]) if strong.any() else 0
    return np.maximum(0,t/50+np.where(strong,shift,typical)*.005)
