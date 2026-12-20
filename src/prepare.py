"""Decode locally to a shared playback and analysis timeline."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
from contextlib import contextmanager
from tempfile import TemporaryDirectory


def command(source, destination):
    ffmpeg = shutil.which("ffmpeg", path=os.defpath + ":/opt/homebrew/bin:/usr/local/bin") or shutil.which("ffmpeg")
    if not ffmpeg:
        raise RuntimeError("Install FFmpeg with Homebrew to open non-WAV recordings.")
    return [ffmpeg, "-nostdin", "-v", "error", "-xerror", "-n", "-protocol_whitelist", "file",
            "-i", str(Path(source).resolve()), "-map", "0:a:0", "-map_metadata", "-1",
            "-c:a", "pcm_s24le", str(destination)]


@contextmanager
def recording(source):
    source = Path(source)
    if source.suffix.lower() in (".wav", ".wave"):
        yield source
        return
    with TemporaryDirectory() as folder:
        wav = Path(folder) / (source.stem + ".wav")
        subprocess.run(command(source, wav), check=True)
        yield wav


if __name__ == "__main__":
    # Replace the helper so the app's Cancel button signals FFmpeg directly.
    args = command(*sys.argv[1:])
    os.execv(args[0], args)
