# Rias Translate

An English ⇄ Turkish translator plugin for the [Omarchy](https://omarchy.org) shell.

- **Bar panel** — type or paste text and get the translation (Translate, Words, History, Glossary and Document tabs).
- **Selection card** — select text anywhere and the translation shows up beside the pointer; it can also replace the selection in place.
- **Screen OCR** — pick an area of the screen and translate the text in it.
- **History, glossary, context** — keeps past translations, syncs your glossary to DeepL, and sends an optional context hint.
- **Document translation** — translates whole files (docx, pptx, xlsx, pdf, odt, txt, html, srt…) through DeepL and saves `name.TR.ext` next to the original.
- **DeepL usage** — shows how much of your monthly quota is left.
- **Read aloud** — speaks English text with a local Piper voice.

Translations go to DeepL when a key is set, otherwise to Google Translate.

## Install

```bash
git clone https://github.com/mstfemre/rias-translate ~/.config/omarchy/plugins/rias.translate
```

Then add it to the bar from the shell's plugin settings.

### DeepL key (optional)

Put your key in `~/.config/rias-translate/deepl.key` or set `DEEPL_AUTH_KEY`. Free keys end in `:fx`.

### Dependencies

- `python3` (standard library only for DeepL)
- `wl-clipboard`, `jq`, `hyprctl` — selection card
- `grim`, `imagemagick`, `tesseract` + `tesseract-data-eng` — screen OCR
- `piper-tts` + `pipewire` (`pw-play`) — read aloud; put a Piper voice at `~/.config/rias-translate/voice.onnx` (plus `voice.onnx.json`) or set `RIAS_TRANSLATE_VOICE`. If piper-tts lives in a virtualenv, point `~/.config/rias-translate/python` at it (a small `exec /path/to/venv/bin/python "$@"` script; a plain symlink loses the venv) or set `RIAS_TRANSLATE_PYTHON`

## Tests

```bash
python3 -m unittest discover tests
```

## License

MIT
