<img src="docs/MarkedOut.png" width="112" alt="Marked Out">

# Marked Out

Map a song’s measures, tempo changes and sections by ear with a little help from automatic beat detection. Review the timing against the recording, then export a synchronized score to Guitar Pro 8 or take your markers into Transcribe!.

**[Download the Mac beta](https://w1nterl0ng.github.io/markedout/)** · [All releases](https://github.com/w1nterl0ng/markedout/releases) · [Report an issue](https://github.com/w1nterl0ng/markedout/issues/new)

## Install the beta

Requires an **Apple Silicon Mac (M1 or newer) running macOS 15 or later**. The ZIP contains the app, its audio analysis model and Python runtime. Audio processing runs locally.

1. Download the ZIP, expand it and drag **Marked Out.app** into Applications.
2. Open the app. This beta is ad hoc signed and has not been notarized by Apple. If macOS blocks it, verify the download came from this repository. If you trust it, use **System Settings → Privacy & Security → Open Anyway** after the first launch attempt. Leave system-wide security settings enabled.
3. Check the version beside the app name when reporting feedback. To update, quit the app and replace it with the newer copy.

## Map your first recording

1. **Open Media** and select a mono or stereo recording with at least five seconds of music. Try WAV, MP3, FLAC, AIFF, Ogg, Opus, CAF, M4A or AAC. Video imports (M4V, MP4, MOV, MKV, AVI and WebM) and WMA require FFmpeg, available with `brew install ffmpeg`. Marked Out uses the first audio track and leaves the movie unchanged. Reopen the original movie when loading a saved map.
2. Leave **Auto BPM** blank or enter an approximate tempo. Click **Analyze**. Listen with **Click** enabled and turn on **Beats** to see subdivisions.
3. Click the waveform to seek or a numbered beat to hear it. Set **First bar** to 0 for a pickup, or enter another starting number. Press Return to apply.
4. Right-click a beat to split a measure. Use **Regroup** when the following bar lines need to move too. For example, shorten a 4/4 bar to 2/4 and continue in 4/4. Review the proposed changes and listen at both ends before applying.
5. Lock reviewed measures and mark section starts. Regrouping stops at the next lock or section. Reanalysis preserves locked bars, regrouped passages and section starts.
6. **Save map** writes an editable JSON file. Keep the original audio alongside it. To resume, choose the same audio and open the map. Save your work before quitting or updating.

## Shortcuts

| Action | Shortcut |
| --- | --- |
| Play or pause | Space |
| Previous / next beat | ← / → |
| Previous / next measure | ⌥ ← / → |
| Previous / next section | ⌘ ← / → |
| Add, rename or remove a section | S |
| Lock or unlock this measure | L |
| Zoom or adjust waveform height | ⌘ Scroll or ⇧ ⌘ Scroll |
| Fit the recording | ⌘ 0 |
| Show all shortcuts | ⌘ ? |

## Export and review

- **Guitar Pro 8** generates empty measures with tempo and audio sync points. It embeds the original MP3 or a WAV for other inputs. It does not transcribe guitar notes or tablature.
- **Transcribe!** exports an XSC file with section names, measure markers and subdivisions. Keep the referenced audio available. Uneven beats use individual markers.
- **Save map** separately to retain your locks and edits across sessions. Undo and redo are available only in the current session.

Automatic meter detection can miss pickups, tempo changes and unusual phrasing. Check the click and exported audio sync before relying on the result. For bugs, include the beta version, macOS version, chip, audio format, affected measure and what you expected. Issues are public. Please keep private recordings and file paths out of reports.

## Build from source

On Apple Silicon, install Xcode Command Line Tools and uv. From the repository root run

```sh
uv venv --python 3.14.10
uv pip install -r requirements.txt
uv run --python 3.12 --with torch --with "beat_this @ git+https://github.com/CPJKU/beat_this" --with onnxscript python scripts/export_onnx.py
./build.sh
scripts/test-meter.sh
```

The local build uses the adjacent .venv, source files and models directory. For a standalone ZIP, set VERSION to MAJOR.MINOR.PATCH-beta.N, rebuild, then run `scripts/package.sh`. Run `scripts/test-package.sh /path/to/music.mp3` with a short music sample to test the extracted release. Release archives and SHA-256 checksums appear under .build/releases.

## Credits

Beat detection uses [Beat This!](https://github.com/CPJKU/beat_this) by the Institute of Computational Perception, JKU Linz. See the [model license](src/beatcop/BeatThis.LICENSE) and [score template license](src/beatcop/assets/blank.gp.LICENSE). The bundle includes CPython, NumPy, ONNX Runtime, SoundFile, libsndfile and soxr. Dependency notices are included under Contents/Resources/runtime. Marked Out is independent of Guitar Pro and Transcribe!.
