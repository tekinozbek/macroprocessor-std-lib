#!/usr/bin/env bash
# In-game test: runs a separate copy of Factorio without a window, with its own config and write-data
# folder, so it doesn't touch your saves or a running game. It makes three runs at the same time:
#   save    builds processors in a new map, saves it, loads it and checks them
#   editor  opens the editor as a player would, on player.zip, an empty map that has a player
#   board   builds the in-game test board (tests/ingame) from its blueprints and waits for its lamps
# It needs Python 3 for the board.
#   bash tests/game.sh [path/to/factorio.exe] [path of the macroprocessor repo]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(dirname "$here")"
exe="${1:-/c/Program Files/Factorio/bin/x64/factorio.exe}"
macroprocessor="${2:-$repo/../macroprocessor}"
# Headless Factorio has no sound, and doesn't know this option.
audio=--disable-audio; [[ "$exe" == *.exe ]] || audio=
# (a folder of its own, so that two tests at the same time don't delete each other's results)
work="$(mktemp -d "${TMPDIR:-/tmp}/macroprocessor-std-lib-test.XXXXXX")"
win() { cygpath -m "$1" 2>/dev/null || echo "$1"; }

python=python; python -c "" 2>/dev/null || python=python3
(cd "$repo" && $python tests/ingame/make_board.py)

prepare() { # name of the run
  local dir="$work/$1"
  mkdir -p "$dir/mods/macroprocessor" "$dir/mods/macroprocessor-std-lib" "$dir/data"
  cat > "$dir/config.ini" <<INI
[path]
read-data=__PATH__executable__/../../data
write-data=$(win "$dir/data")
INI
  (cd "$repo" && tar cf - --exclude=./.git --exclude=./tests .) | tar xf - -C "$dir/mods/macroprocessor-std-lib"
  (cd "$macroprocessor" && tar cf - --exclude=./.git --exclude=./tests --exclude=./dist --exclude=./blender .) |
    tar xf - -C "$dir/mods/macroprocessor"
  # No script can click in a window, so the test copy lets the harness reach the mod's own handlers.
  cat >> "$dir/mods/macroprocessor/control.lua" <<'LUA'
remote.add_interface("std-lib-test-hook", {
  event = function(name, data)
    data.name = defines.events[name]
    script.get_event_handler(data.name)(data)
  end,
})
LUA
  cp -r "$here/std-lib-test" "$dir/mods/std-lib-test"
  if [ "$1" = board ]; then
    echo "return { \"$(cat "$here/ingame/blueprint.txt")\", \"$(cat "$here/ingame/blueprint_planets.txt")\" }"
  else echo "return {}"; fi > "$dir/mods/std-lib-test/blueprints.lua"
  cat > "$dir/mods/mod-list.json" <<JSON
{"mods":[{"name":"base","enabled":true},{"name":"quality","enabled":false},{"name":"recycler","enabled":false},
{"name":"elevated-rails","enabled":false},{"name":"space-age","enabled":false},
{"name":"macroprocessor","enabled":true},{"name":"macroprocessor-std-lib","enabled":true},{"name":"std-lib-test","enabled":true}]}
JSON
}
factorio() { # name of the run, options
  local dir="$work/$1"; shift
  "$exe" --config "$(win "$dir/config.ini")" --mod-directory "$(win "$dir/mods")" "$@" $audio >> "$dir/log.txt" 2>&1
}
run_save() {
  prepare save
  factorio save --create "$(win "$work/save/map.zip")" &&
    factorio save --benchmark "$(win "$work/save/map.zip")" --benchmark-ticks 6001
}
run_board() {
  prepare board
  factorio board --create "$(win "$work/board/map.zip")" &&
    factorio board --benchmark "$(win "$work/board/map.zip")" --benchmark-ticks 9001
}
run_editor() {
  prepare editor
  factorio editor --benchmark "$(win "$here/player.zip")" --benchmark-ticks 60
}
run_save & save=$!
run_editor & editor=$!
run_board & board=$!

# The game must also end without an error, not only write its result.
failed=0
wait $save || { echo "save: the game ended with an error"; failed=1; }
wait $editor || { echo "editor: the game ended with an error"; failed=1; }
wait $board || { echo "board: the game ended with an error"; failed=1; }
for run in save editor board; do
  echo "== $run"
  out="$work/$run/data/script-output/std-lib-test.txt"
  if [ -f "$out" ]; then cat "$out"; else echo "no results; see $work/$run/log.txt"; tail -40 "$work/$run/log.txt"; fi
  grep -qs "RESULT PASS $run" "$out" || failed=1
done
if [ $failed = 0 ]; then rm -rf "$work"; else echo "The files of the runs are in $work"; fi
exit $failed
