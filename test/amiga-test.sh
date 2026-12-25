#!/bin/bash

# The Amiga source starts FS-UAE without the sound server when it stops
# answering, starts a looped demo over when its time is up, and gives the sound
# to one monitor when it is not muted.

source "$(dirname "$0")/lib.sh"

export OMARCHY_AMBIENT_DATA=$scratch/data OMARCHY_AMBIENT_RUNTIME=$scratch/runtime OMARCHY_AMBIENT_PLACEMENT=background
demo=$OMARCHY_AMBIENT_DATA/demos/0001-Demo
mkdir -p "$demo/variants/a/state"
echo '{"variants":[{"config":"variants/a/demo.fs-uae"}]}' >"$demo/config.json"
touch "$demo/variants/a/demo.fs-uae" "$demo/variants/a/state/Saved State 1.uss"
stub omarchy-ambient 'echo "${ALSOFT_DRIVERS-unset} $*" >"'"$scratch"'/launch"'

stub paplay 'exit 0'
"$ROOT/sources/amiga/run"
assert_eq "with a sound server that answers, FS-UAE keeps its audio driver" "$(cut -d' ' -f1 "$scratch/launch")" "unset"
assert "and the demo plays muted" grep -q -- '--volume=0' "$scratch/launch"

stub paplay 'sleep 10'
start=$SECONDS
"$ROOT/sources/amiga/run"
assert_eq "with a sound server that hangs, FS-UAE runs with the null audio driver" "$(cut -d' ' -f1 "$scratch/launch")" "null"
assert "after waiting at most a few seconds" test $((SECONDS - start)) -le 4

# A demo of two seconds, in programs of their own. Each launch writes a line.
stub paplay 'exit 0'
echo '{"variants":[{"config":"variants/a/demo.fs-uae","playback":{"duration_seconds":2}}]}' >"$demo/config.json"
stub omarchy-ambient 'echo "$$ $*" >>"$FAKE_LAUNCHES"; exec sleep 30'
export OMARCHY_AMBIENT_SETTING_TRANSITION_SECONDS=1

# background <name> [setting=value...]: its own launches file and runtime.
background() {
  local name=$1
  shift
  env FAKE_LAUNCHES="$scratch/$name" OMARCHY_AMBIENT_RUNTIME="$scratch/runtime-$name" "$@" setsid "$ROOT/sources/amiga/run" &
  programs+=($!)
}
programs=()
alive() { kill -0 "$(sed -n "$2s/ .*//p" "$scratch/$1")" 2>/dev/null; }
sounds() { grep -c -- '--volume=100' "$scratch/$1"; }

background loop
background once OMARCHY_AMBIENT_SETTING_LOOP=off
background first OMARCHY_AMBIENT_SETTING_MUTE=off OMARCHY_AMBIENT_SETTING_LOOP=off
sleep 0.7
background second OMARCHY_AMBIENT_SETTING_MUTE=off OMARCHY_AMBIENT_SETTING_LOOP=off
sleep 3.4
assert "a demo starts over when its time is up" test "$(wc -l <"$scratch/loop")" -ge 2
assert "and the one before it ends" bash -c '! kill -0 "$1" 2>/dev/null' _ "$(sed -n '1s/ .*//p' "$scratch/loop")"
assert_eq "with loop=off it runs on" "$(wc -l <"$scratch/once")" "1"
assert "and still runs" alive once 1
assert_eq "it is muted unless told otherwise" "$(sounds loop)$(sounds once)" "00"
assert_eq "with mute=off the first monitor sounds" "$(sounds first)" "1"
assert_eq "and only that one" "$(sounds second)" "0"
for pid in "${programs[@]}"; do kill -- -"$pid" 2>/dev/null; done
wait "${programs[@]}" 2>/dev/null

background third OMARCHY_AMBIENT_SETTING_MUTE=off
sleep 1
assert_eq "once they are gone the sound is free again" "$(sounds third)" "1"
kill -- -"${programs[-1]}" 2>/dev/null

# A demo that ends by itself is left to the supervisor, not started in a loop.
stub omarchy-ambient 'echo "$$" >>"$FAKE_LAUNCHES"; exit 3'
FAKE_LAUNCHES=$scratch/dead "$ROOT/sources/amiga/run"
assert_eq "a program that dies ends the source" "$? $(wc -l <"$scratch/dead")" "3 1"

finish_tests
