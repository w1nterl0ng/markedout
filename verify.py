"""Read the actual GP8 archives independently and verify the timeline."""
import io,json,zipfile,wave,sys
import xml.etree.ElementTree as ET
from pathlib import Path
import numpy as np
import soundfile as sf
sys.path.insert(0,'src')
from engine import group

def sync(root):
    return [a.find('Value') for a in root.findall('MasterTrack/Automations/Automation') if a.findtext('Type')=='SyncPoint']

def check(path):
    rows=json.loads(path.with_suffix('.json').read_text())
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None
        root=ET.fromstring(z.read('Content/score.gpif'))
        assert root.findtext('BackingTrack/Enabled')=='true'
        assert root.findtext('BackingTrack/AssetId')==root.find('Assets/Asset').get('id')
        with wave.open(io.BytesIO(z.read(root.findtext('Assets/Asset/EmbeddedFilePath')))) as f:
            assert f.getframerate()==44100 and f.getnchannels()==2
            frames=f.getnframes()
        assert abs(frames/44100-sf.info(Path.home()/'Downloads'/(path.stem+'.wav')).duration)<1/44100
    points=sync(root)
    assert len(points)==len(rows)==len(root.find('Bars'))==len(root.find('MasterBars'))
    assert not root.findall('.//Note') and not root.findall('.//Beat')
    pad=int(root.findtext('BackingTrack/FramePadding'))
    tempos={int(a.findtext('Bar')):int(a.findtext('Value').split()[0]) for a in root.findall('MasterTrack/Automations/Automation') if a.findtext('Type')=='Tempo'}
    offsets=[int(p.findtext('FrameOffset'))-pad for p in points]+[frames]
    assert min(np.diff(offsets))>0
    for i,(row,p,mb,bar) in enumerate(zip(rows,points,root.find('MasterBars'),root.find('Bars'))):
        assert mb.findtext('Bars')==bar.get('id')==str(i)==p.findtext('BarIndex')
        assert bar.findtext('Voices')=='-1 -1 -1 -1'
        assert mb.findtext('Time')==f"{row['num']}/{row['den']}"
        if i in tempos:tempo=tempos[i]
        assert int(p.findtext('OriginalTempo'))==tempo
        bpm=float(p.findtext('ModifiedTempo'))
        assert abs(bpm-tempo)<=.50001
        assert abs(offsets[i]-row['start']*44100)<=.501
        assert abs(offsets[i]+44100*240*row['num']/row['den']/bpm-offsets[i+1])<.01
    print(path,len(rows),'empty bars and sync points, verified through',round(frames/44100,3),'seconds')

for n in range(2,8):
    t=np.arange(0,120*25,25)
    d=np.full(3000,-10.)
    d[t[::n]]=10
    c=np.full(3750,-10.)
    c[np.rint(t[::n]/.8).astype(int)]=10
    starts,_=group(t,d,c,25)
    assert starts==list(range(0,len(t),n))
for i in (1,2):check(Path(f'results/song_0{i}.gp'))
with zipfile.ZipFile('../Blackbird.gp') as z:
    root=ET.fromstring(z.read('Content/score.gpif'))
reference=[m.findtext('Time') for m in root.find('MasterBars')]
rows=json.loads(Path('comparison.json').read_text())
assert reference==[f"{r['num']}/{r['den']}" for r in rows]
err=np.array([abs(int(p.findtext('FrameOffset'))/44100-r['start']) for p,r in zip(sync(root),rows)])
assert len(err)==len(rows) and err.max()<.04
print('Blackbird',len(rows),'meters matched, median / p95 / max bar difference in ms',np.round(np.percentile(err,[50,95,100])*1000,2))
