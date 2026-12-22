"""Decode locally to a shared playback and analysis timeline."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
from contextlib import contextmanager
from tempfile import TemporaryDirectory


VIDEO = {".m4v", ".mp4", ".mov", ".mkv", ".avi", ".webm"}


def decode(source, destination, replace=False):
    if Path(source).suffix.lower() in VIDEO:
        args = command(source, destination, video=True)
        if replace:
            os.execv(args[0], args)
        subprocess.run(args, check=True)
        return
    # Common formats work from the bundled runtime with no external tools.
    import soundfile as sf
    try:
        with sf.SoundFile(source) as audio:
            with sf.SoundFile(destination, "x", audio.samplerate, audio.channels,
                              format="WAV", subtype="PCM_24") as output:
                for block in audio.blocks(blocksize=262144, dtype="float32"):
                    output.write(block)
        return
    except sf.LibsndfileError:
        if Path(destination).exists():
            raise
    if Path(source).suffix.lower() in (".m4a", ".aac", ".caf", ".aif", ".aiff", ".aifc"):
        args = ["/usr/bin/afconvert", "-f", "WAVE", "-d", "LEI24", str(source), str(destination)]
    else:
        args = command(source, destination)
    if replace:
        os.execv(args[0], args)
    subprocess.run(args, check=True)


def command(source, destination, video=False):
    ffmpeg = shutil.which("ffmpeg", path=os.defpath + ":/opt/homebrew/bin:/usr/local/bin") or shutil.which("ffmpeg")
    if not ffmpeg:
        raise RuntimeError("This format needs FFmpeg. Install it with Homebrew or try WAV or MP3.")
    # Keep the movie's time origin even when the audio starts later.
    timing = ["-copyts", "-start_at_zero"] if video else []
    mix = ["-af", "aresample=async=1:first_pts=0", "-ac", "2"] if video else []
    return [ffmpeg, "-nostdin", "-v", "error", "-xerror", "-n", "-protocol_whitelist", "file",
            *timing, "-i", str(Path(source).resolve()), "-map", "0:a:0", "-map_metadata", "-1",
            *mix, "-c:a", "pcm_s24le", str(destination)]


@contextmanager
def recording(source):
    source = Path(source)
    if source.suffix.lower() in (".wav", ".wave"):
        yield source
        return
    with TemporaryDirectory() as folder:
        wav = Path(folder) / (source.stem + ".wav")
        decode(source, wav)
        yield wav


if __name__ == "__main__":
    # Replace the helper so the app's Cancel button signals FFmpeg directly.
    decode(*sys.argv[1:], replace=True)
