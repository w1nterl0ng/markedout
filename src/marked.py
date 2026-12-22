import sys,json
from pathlib import Path
from prepare import recording
from engine import analyse
from export import render

def main():
    mode,audio,project,arg=sys.argv[1:]
    if mode=='export' and Path(audio).suffix.lower()=='.mp3':
        render(audio,json.loads(Path(project).read_text()),arg)
        return
    with recording(audio) as wav:
        if mode=='analyse':
            rows=analyse(wav,float(arg))
            Path(project).write_text(json.dumps(rows,indent=2))
        elif mode=='export':
            render(wav,json.loads(Path(project).read_text()),arg)
        else:raise ValueError('Unknown operation')

if __name__=='__main__':
    try:main()
    except Exception as exc:
        print('Error: '+str(exc),flush=True)
        sys.exit(1)
