#!/bin/bash
# Runs speak.py with a Python that has piper-tts: $RIAS_TRANSLATE_PYTHON,
# else ~/.config/rias-translate/python, else python3.
py=${RIAS_TRANSLATE_PYTHON:-$HOME/.config/rias-translate/python}
[[ -x $py ]] || py=python3
exec "$py" "$(dirname "$0")/speak.py" "$@"
