"""Read back real GP8 archives exported from the Swift regrouping tests."""
import io
import json
from pathlib import Path
import sys
import tempfile
import wave
import xml.etree.ElementTree as ET
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
from export import render


def check(score, rows, frames):
    with zipfile.ZipFile(score) as archive:
        assert archive.testzip() is None
        root = ET.fromstring(archive.read("Content/score.gpif"))
        assert root.findtext("BackingTrack/Enabled") == "true"
        asset = root.findtext("Assets/Asset/EmbeddedFilePath")
        with wave.open(io.BytesIO(archive.read(asset))) as audio:
            assert audio.getframerate() == 44100
            assert audio.getnframes() == frames
    master = root.find("MasterBars")
    automations = root.findall("MasterTrack/Automations/Automation")
    points = [a.find("Value") for a in automations if a.findtext("Type") == "SyncPoint"]
    tempos = {int(a.findtext("Bar")): int(a.findtext("Value").split()[0])
              for a in automations if a.findtext("Type") == "Tempo"}
    assert len(master) == len(points) == len(root.find("Bars")) == len(rows)
    pad = int(root.findtext("BackingTrack/FramePadding"))
    offsets = [int(p.findtext("FrameOffset")) - pad for p in points] + [frames]
    for i, (bar, row, point) in enumerate(zip(master, rows, points)):
        assert bar.findtext("Time") == f"{row['num']}/{row['den']}"
        assert bar.findtext("Bars") == point.findtext("BarIndex") == str(i)
        assert abs(offsets[i] - 44100 * row["start"]) <= 0.50001
        if "lockedEnd" in row:
            assert abs(offsets[i + 1] - 44100 * row["lockedEnd"]) <= 0.50001
        if i in tempos:
            tempo = tempos[i]
        assert int(point.findtext("OriginalTempo")) == tempo
        actual = float(point.findtext("ModifiedTempo"))
        assert abs(actual - tempo) <= 0.50001
        span = 44100 * 240 * row["num"] / (row["den"] * actual)
        assert abs(offsets[i] + span - offsets[i + 1]) < 0.01


def exercise(folder):
    files = list(Path(folder).glob("case-*.json"))
    assert len(files) >= 50
    total = 0
    with tempfile.TemporaryDirectory() as work:
        source = Path(work) / "pulse.wav"
        score = Path(work) / "test.gp"
        for path in files:
            fixture = json.loads(path.read_text())
            frames = round(fixture["duration"] * 44100)
            with wave.open(str(source), "wb") as audio:
                audio.setparams((1, 2, 44100, 0, "NONE", "not compressed"))
                audio.writeframes(bytes(frames * 2))
            render(source, fixture["bars"], score)
            check(score, fixture["bars"], frames)
            total += len(fixture["bars"])
    print(f"GP8 export passed for {len(files)} archives, {total} measures and sync points")


def check_mp3():
    import numpy as np
    import soundfile as sf
    import subprocess
    with tempfile.TemporaryDirectory() as work:
        folder = Path(work)
        source = folder / "R&B – take 1.MP3"
        score = folder / "portable.gp"
        project = folder / "map.json"
        sf.write(source, 0.3*np.sin(np.arange(96000)*0.07), 48000, format="MP3")
        project.write_text(json.dumps([dict(start=0, num=4, den=4)]))
        subprocess.run([sys.executable, str(Path(__file__).resolve().parents[1]/"launch.py"),
                        "export", str(source), str(project), str(score)], check=True)
        with zipfile.ZipFile(score) as z:
            root = ET.fromstring(z.read("Content/score.gpif"))
            asset = root.find("Assets/Asset")
            assert asset.get("id") == root.findtext("BackingTrack/AssetId")
            assert asset.findtext("OriginalFilePath") == str(source.resolve())
            path = asset.findtext("EmbeddedFilePath")
            assert "Content/Assets/" in z.namelist() and path.endswith(".mp3")
            assert z.read(path) == source.read_bytes()
            assert not any(n.endswith(".wav") for n in z.namelist())
            assert abs(float(root.findtext(".//ModifiedTempo"))-120)<0.1
        print("GP8 original MP3 and 48 kHz sync passed")


if __name__ == "__main__":
    check_mp3()
    exercise(sys.argv[1])
