#!/bin/bash
# copy          copies the focused window's selection; prints the pointer, the window, then the text
# paste ADDR T  pastes T over the selection if that window still has focus (exit 4 if not)
# restore       puts the clipboard back
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}" PATH="${OMARCHY_PATH:-/usr/share/omarchy}/bin:$PATH"
keep="${XDG_RUNTIME_DIR:?}/rias-translate-clipboard"
umask 077

window() { hyprctl activewindow -j | jq -r '.address // ""'; }

restore() {
  [[ -d $keep ]] || return 0
  if [[ -s $keep/data ]]; then wl-copy --type "$(<"$keep/type")" < "$keep/data"; else wl-copy --clear; fi
  rm -rf "$keep"
}

case $1 in
copy)
  rm -rf "$keep"; mkdir "$keep"
  types=$(wl-paste --list-types 2>/dev/null)
  # Copied files offer their names as plain text too: the file list goes first.
  for type in image/png text/uri-list 'text/plain;charset=utf-8' text/plain; do
    if grep -qxF "$type" <<<"$types"; then
      printf '%s' "$type" > "$keep/type"
      timeout 2 wl-paste --no-newline --type "$type" > "$keep/data" 2>/dev/null
      break
    fi
  done
  address=$(window)
  # The watcher reports the clipboard once as it is, then once per copy. Emptying
  # the clipboard first won't do: the clipboard manager puts the old text back.
  timeout 3 wl-paste --watch sh -c 'cat >/dev/null; echo' > "$keep/events" 2>/dev/null &
  watcher=$!
  events() { wc -l < "$keep/events"; }
  for _ in {1..20}; do (( $(events) > 0 )) && break; sleep 0.02; done
  before=$(events)
  hyprctl dispatch 'o.rias_copy' >/dev/null
  text=""
  for _ in {1..30}; do
    sleep 0.03
    (( $(events) > before )) || continue
    text=$(timeout 1 wl-paste --no-newline --type text 2>/dev/null; printf x)
    text=${text%x}
    break
  done
  kill "$watcher" 2>/dev/null
  hyprctl cursorpos
  printf '%s\n%s' "$address" "$text" | head -c 40000
  ;;
paste)
  if [[ $(window) != "$2" ]]; then restore; exit 4; fi
  omarchy-clipboard-paste-text --universal "$3"
  sleep 0.5 # the window reads the clipboard after the key press
  restore
  ;;
restore) restore ;;
esac
