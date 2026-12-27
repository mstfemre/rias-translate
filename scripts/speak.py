#!/usr/bin/env python3
"""Reads English text aloud with the local Piper voice; SIGTERM stops it at once."""
import os
import signal
import subprocess
import sys

# Voice model: $RIAS_TRANSLATE_VOICE, or ~/.config/rias-translate/voice.onnx (with its .onnx.json beside it)
VOICE = os.environ.get("RIAS_TRANSLATE_VOICE") or os.path.expanduser("~/.config/rias-translate/voice.onnx")
from piper_tts import PiperVoice

voice = PiperVoice.load(VOICE)
player = subprocess.Popen(["pw-play", "--raw", "--rate", str(voice.config.sample_rate), "--channels", "1",
                           "--format", "s16", "-"], stdin=subprocess.PIPE)


def stop(*_):
    player.kill()
    os._exit(0)


signal.signal(signal.SIGTERM, stop)
player.stdin.write(b"\0" * 4000)  # the first milliseconds get lost while the output wakes up
for chunk in voice.synthesize(sys.argv[1]):
    player.stdin.write(chunk.audio_int16_bytes)
player.stdin.close()
sys.exit(player.wait())
