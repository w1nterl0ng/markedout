"""Guitar Pro 8 export with bar-relative sync and embedded MP3 or 44.1 kHz PCM audio."""
from pathlib import Path
import json, tempfile, uuid, zipfile
import xml.etree.ElementTree as ET
import numpy as np
import soundfile as sf
import soxr

RATE=44100
TEMPLATE=Path(__file__).parent/'beatcop/assets/blank.gp'

def node(parent,tag,text=None,**kw):
    el=ET.SubElement(parent,tag,**kw)
    if text is not None:el.text=str(text)
    return el

def render(path,rows,out):
    path,out=Path(path),Path(out)
    if out.suffix.lower()!='.gp' or out.resolve()==path.resolve():
        raise ValueError('Choose a new Guitar Pro file.')
    if not rows:raise ValueError('No bars to export.')
    with tempfile.TemporaryDirectory(dir=out.parent) as folder:
        if path.suffix.lower()=='.mp3':
            audio=path
            info=sf.info(path)
            frames=round(info.frames*RATE/info.samplerate)
        else:
            audio=Path(folder)/'audio.wav'
            with sf.SoundFile(path) as source:
                if source.channels>2:raise ValueError('Use a mono or stereo recording.')
                resampler=soxr.ResampleStream(source.samplerate,RATE,source.channels)
                with sf.SoundFile(audio,'w',RATE,source.channels,subtype='PCM_16') as target:
                    for data in source.blocks(blocksize=262144,dtype='float32',always_2d=True):
                        target.write(resampler.resample_chunk(data,last=source.tell()==len(source)))
            frames=sf.info(audio).frames
        offsets=[round(row['start']*RATE) for row in rows]+[frames]
        if offsets[0]<0 or min(np.diff(offsets))<=0:
            raise ValueError('Bar times must increase and stay inside the audio.')
        uid=str(uuid.uuid4())
        asset='Content/Assets/'+uid+audio.suffix.lower()
        tmp=Path(folder)/'score.gp'
        with zipfile.ZipFile(TEMPLATE) as src,zipfile.ZipFile(tmp,'w',zipfile.ZIP_DEFLATED,compresslevel=1) as z:
            xml=src.read('Content/score.gpif').decode()
            # Preserve GP's CDATA for typography, instrument and mixer settings.
            root=ET.fromstring(xml)
            auto=root.find('MasterTrack/Automations')
            master=root.find('MasterBars')
            bars=root.find('Bars')
            for el in (auto,master,bars):el.clear()
            def automation(kind,index,visible):
                el=node(auto,'Automation')
                for key,val in [('Type',kind),('Linear','false'),('Bar',index),('Position',0),('Visible',str(visible).lower())]:
                    node(el,key,val)
                return node(el,'Value')
            last=None
            for j,row in enumerate(rows):
                num,den=row['num'],row['den']
                if not 1<=num<=32 or den not in (2,4,8,16):raise ValueError(f'Invalid meter at bar {j+1}')
                bpm=60*RATE*num*4/den/(offsets[j+1]-offsets[j])
                if not 10<=bpm<=400:raise ValueError(f'Check the time or meter at bar {j+1} ({bpm:.1f} BPM).')
                tempo=round(bpm)
                if tempo!=last:
                    automation('Tempo',j,j==0).text=f'{tempo} 2'
                last=tempo
                value=automation('SyncPoint',j,True)
                for key,val in [('BarIndex',j),('BarOccurrence',0),('ModifiedTempo',f'{bpm:.8f}'),('OriginalTempo',tempo),('FrameOffset',offsets[j]-offsets[0])]:
                    node(value,key,val)
                mb=node(master,'MasterBar')
                key=node(mb,'Key')
                node(key,'AccidentalCount',0)
                node(key,'Mode','Major')
                node(key,'TransposeAs','Sharps')
                node(mb,'Time',f'{num}/{den}')
                node(mb,'Bars',j)
                bar=node(bars,'Bar',id=str(j))
                node(bar,'Clef','G2')
                node(bar,'Voices','-1 -1 -1 -1')
            back=ET.Element('BackingTrack')
            for key,val in [('IconId',21),('Color','0 0 0'),('Name','Audio Track'),('ShortName','Audio'),('PlaybackState','Default')]:
                node(back,key,val)
            node(node(back,'ChannelStrip'),'Parameters',' '.join(['0.500000']*9+['0.000000','0.500000','1.000000','0.800000','0.500000','0.500000','0.500000']))
            for key,val in [('Enabled','true'),('Source','Local'),('AssetId',0),('YouTubeVideoUrl',''),('Filter',0),('FramesPerPixel',300),('FramePadding',-offsets[0]),('Semitones',0),('Cents',0)]:
                node(back,key,val)
            # GP8 stores the asset paths as CDATA before ScoreViews.
            def cdata(text):
                return '<![CDATA['+text.replace(']]>',']]]]><![CDATA[>')+']]>'
            original=path.resolve()
            asset_xml=('<Assets><Asset id="0">'
                       f'<OriginalFilePath>{cdata(str(original))}</OriginalFilePath>'
                       f'<OriginalFileSha1>{cdata(uid)}</OriginalFileSha1>'
                       f'<EmbeddedFilePath>{cdata(asset)}</EmbeddedFilePath>'
                       '</Asset></Assets>')
            def encode(el):return ET.tostring(el,encoding='unicode',short_empty_elements=False)
            for el in (auto,master,bars):
                begin=xml.index('<'+el.tag+'>')
                end='</'+el.tag+'>'
                # MasterBars also contains <Bars> elements.
                if el is bars:begin=xml.index('<Bars>',xml.index('</MasterBars>'))
                xml=xml[:begin]+encode(el)+xml[xml.index(end,begin)+len(end):]
            xml=xml.replace('</MasterTrack>','</MasterTrack>'+encode(back),1).replace('<ScoreViews>',asset_xml+'<ScoreViews>',1)
            from xml.sax.saxutils import escape
            xml=xml.replace('<Title><![CDATA[]]></Title>','<Title>'+escape(path.stem)+'</Title>',1)
            ET.fromstring(xml)
            for name in src.namelist():
                content=src.read(name)
                if name=='Content/score.gpif':content=xml.encode()
                if name=='Content/Preferences.json':content=content.replace(b'Visible":false',b'Visible":true')
                if name=='meta.json':content=json.dumps(dict(hasAudio=True,version='1.0.0')).encode()
                z.writestr(name,content)
                if name=='Content/':
                    z.writestr('Content/Assets/',b'')
                    z.write(audio,asset)
        tmp.replace(out)
