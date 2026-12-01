"""Render the v1 synthetic clips with an offline eSpeak NG installation."""

from pathlib import Path
from subprocess import run
from wave import open as open_wave

from app.learning.subject_bank_v1 import AUDIO

if __name__ == "__main__":
    target = Path(__file__).resolve().parents[1] / "backend" / "app" / "learning" / "audio"
    target.mkdir(exist_ok=True)
    for clip, voices in AUDIO.items():
        for voice, speech in voices.items():
            wav = target / f"{clip}-{voice}.wav"
            variant = {"en": "en-us", "cmn": "cmn-latn-pinyin", "yue": "yue"}[voice]
            result = run(
                ["espeak-ng", "-v", variant, "-s", "135", "-w", str(wav), "-x", "--stdin"],
                input=speech.encode(),
                capture_output=True,
                check=True,
            )
            with open_wave(str(wav)) as stream:
                seconds = stream.getnframes() / stream.getframerate()
                assert 0.3 <= seconds <= 10 and stream.getnchannels() == 1
            print(f"{wav.name}: {seconds:.2f}s {result.stdout.decode().strip()}")
