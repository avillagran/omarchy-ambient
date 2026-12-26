#!/bin/bash

# The player of the login intro (omarchy-ambient-vdirect --prepare, --hold-socket
# and --hold-cover) in a headless compositor of its own, in software: nothing
# here reaches the GPU or the desktop it runs on.

source "$(dirname "$0")/lib.sh"

player=$ROOT/build/omarchy-ambient-vdirect
for need in sway ffmpeg jq python3 /usr/bin/socat; do
  command -v "$need" >/dev/null || { echo "skip login intro tests: ${need##*/} missing"; finish_tests; exit; }
done
[[ -x $player ]] || { echo "skip login intro tests: build/omarchy-ambient-vdirect missing"; finish_tests; exit; }

clip=$scratch/clip.mp4
ffmpeg -v error -f lavfi -i testsrc2=size=320x180:rate=30:duration=8 -pix_fmt yuv420p -c:v libx264 -preset ultrafast "$clip" ||
  { echo "skip login intro tests: no libx264"; finish_tests; exit; }

export OMARCHY_AMBIENT_VDIRECT_PATH=shm OMARCHY_AMBIENT_VDIRECT_NO_EGL=1
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DISPLAY SWAYSOCK
printf 'output HEADLESS-1 mode 640x360@60Hz\nexec env >%s/where.tmp && mv %s/where.tmp %s/where\n' "$scratch" "$scratch" "$scratch" >"$scratch/sway.conf"
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman sway -d -c "$scratch/sway.conf" >"$scratch/sway.log" 2>&1 &
compositor=$!
trap 'kill $compositor $(jobs -p) 2>/dev/null; rm -rf "$scratch"' EXIT
eventually test -s "$scratch/where" || { echo "skip login intro tests: no headless compositor here"; finish_tests; exit; }
WAYLAND_DISPLAY=$(sed -n 's/^WAYLAND_DISPLAY=//p' "$scratch/where")
export WAYLAND_DISPLAY

start() { # start <name> [args]: a player of its own, on its own socket and layer namespace
  n=$1
  shift
  "$player" --namespace "$n" --mute --socket "$scratch/$n.sock" "$@" "$clip" >"$scratch/$n.log" 2>&1 &
  pids[$n]=$!
}
declare -A pids
tell() { printf '%s\n' "$2" | /usr/bin/socat -t 3 -T 3 - "UNIX-CONNECT:$scratch/$1.sock" 2>/dev/null; }
is() { [[ $(tell "$1" '{"cmd":"status"}' | jq -r "$2") == "$3" ]]; }
frames() { tell "$1" '{"cmd":"status"}' | jq -r .frames; }
moves() { local a; a=$(frames "$1"); sleep 0.3; (($(frames "$1") > a + 3)); }
still() { local a; a=$(frames "$1"); sleep 0.3; [[ $(frames "$1") == "$a" ]]; }
# The compositor logs every layer it is asked for: off screen means never asked.
on_screen() { grep -q "new layer surface: namespace $1 layer" "$scratch/sway.log"; }
off_screen() { ! on_screen "$1"; }
ended() { ! kill -0 "${pids[$1]}" 2>/dev/null; }
since() { printf '%s' "$(((${EPOCHREALTIME/./} - $1) / 1000))"; }

# What takes its time (nobody ever asks) starts first and is looked at last.
start unasked --once --prepare
start unasked-loop --loop --prepare
asked_at=${EPOCHREALTIME/./}

# ------------------------------------------------------------ prepared
start socket --once --prepare --hold-socket "$scratch/owed.sock" --hold-cover "$scratch/no-cover.sock"
eventually test -S "$scratch/socket.sock"
assert "a prepared clip says so" is socket .prepared true
assert "and that nothing of it is ready to be seen" is socket .ready false
sleep 0.6
assert "it is not on screen, not even in black" off_screen socket
assert "nor on the socket the shell will call" test ! -e "$scratch/owed.sock"
assert "what only a clip on screen can do is refused" bash -c "[[ '$(tell socket '{"cmd":"pause"}')' == *'not shown yet'* ]]"
at=${EPOCHREALTIME/./}
assert_eq "show is answered once frame 1 is up" "$(tell socket '{"cmd":"show","hold":"socket"}' | jq -r .shown)" true
took=$(since "$at")
assert "in a moment ($took ms)" test "$took" -lt 1000
assert "and it is" on_screen socket
assert "somebody listens where the shell will call" test -S "$scratch/owed.sock"
assert "it is held" is socket .held true
assert "on frame 1" is socket .frames 1
assert "which counts as past second 0, or Omarchy 4.6 would keep its cover up" is socket '.time_pos > 0' true
assert "and stays there" still socket
printf '{"cmd":"intro-play"}\n' | /usr/bin/socat -u - "UNIX-CONNECT:$scratch/owed.sock" 2>/dev/null
assert "it goes on when the shell calls" moves socket
assert "and leaves the shell's socket" test ! -e "$scratch/owed.sock"
tell socket '{"cmd":"quit"}' >/dev/null
assert "quit ends it" eventually ended socket

# ------------------------------------------------------------ the ways out of a hold
start silent --once --prepare --hold-socket "$scratch/silent-owed.sock"
eventually test -S "$scratch/silent.sock"
tell silent '{"cmd":"show","hold":"socket"}' >/dev/null
silent_at=${EPOCHREALTIME/./}

python3 - "$scratch/startup-cover.sock" "$scratch/cover-seen" <<'PY' &
import os, socket, sys, time
server = socket.socket(socket.AF_UNIX); server.bind(sys.argv[1]); server.listen(4)
client, _ = server.accept(); open(sys.argv[2], "w").close()
while not os.path.exists(sys.argv[1] + ".quit"): time.sleep(0.02)
PY
eventually test -S "$scratch/startup-cover.sock"
start cover --once --prepare --hold-socket "$scratch/owed.sock" --hold-cover "$scratch/startup-cover.sock"
eventually is cover .prepared true
tell cover '{"cmd":"show","hold":"cover"}' >/dev/null
assert "with a cover that is a program of its own, it waits for that one" eventually test -e "$scratch/cover-seen"
assert "held" is cover .held true
assert "on frame 1" still cover
assert "and does not listen for the other kind of shell" test ! -e "$scratch/owed.sock"
: >"$scratch/startup-cover.sock.quit"
assert "it goes on as the cover quits" eventually is cover .held false
assert "and moves" moves cover
tell cover '{"cmd":"quit"}' >/dev/null

start nocover --once --hold-cover "$scratch/no-cover.sock"
eventually test -S "$scratch/nocover.sock"
assert "a cover that is not there yet is waited for" is nocover .held true
nocover_at=${EPOCHREALTIME/./}

start asked --once --hold-socket "$scratch/owed.sock"
eventually test -S "$scratch/asked.sock"
assert_eq "one that was not prepared answers show too" "$(tell asked '{"cmd":"show","hold":"socket"}' | jq -r .shown)" true
assert "and is held as well" is asked .held true
printf '{"cmd":"intro-play"}\n' | /usr/bin/socat -u - "UNIX-CONNECT:$scratch/owed.sock" 2>/dev/null
assert "until the shell calls" moves asked
tell asked '{"cmd":"quit"}' >/dev/null
eventually ended asked

start free --once --prepare --hold-socket "$scratch/owed.sock" --hold-cover "$scratch/startup-cover.sock"
eventually test -S "$scratch/free.sock"
tell free '{"cmd":"show","hold":"none"}' >/dev/null
assert "shown with nothing to wait for, it plays" moves free
tell free '{"cmd":"quit"}' >/dev/null

/usr/bin/socat "UNIX-LISTEN:$scratch/owed.sock,fork" OPEN:/dev/null 2>/dev/null &
eventually test -S "$scratch/owed.sock"
start busy --once --prepare --hold-socket "$scratch/owed.sock"
eventually test -S "$scratch/busy.sock"
tell busy '{"cmd":"show","hold":"socket"}' >/dev/null
assert "a socket somebody answers on is not taken: it plays" moves busy
assert "and is left where it was" test -S "$scratch/owed.sock"
tell busy '{"cmd":"quit"}' >/dev/null

assert "a cover that never comes is given up" eventually is nocover .held false
took=$(since "$nocover_at")
assert "in about two seconds ($took ms)" test "$took" -lt 3500
tell nocover '{"cmd":"quit"}' >/dev/null
while (($(since "$silent_at") < 3300)); do sleep 0.1; done
assert "a shell that never calls holds it three seconds, no more" is silent .held false
assert "and nothing is left on the socket" test ! -e "$scratch/silent-owed.sock"
tell silent '{"cmd":"quit"}' >/dev/null

# ------------------------------------------------------------ never shown
start dropped --once --prepare
eventually test -S "$scratch/dropped.sock"
kill -TERM "${pids[dropped]}"
assert "a prepared clip stops when told" eventually ended dropped
assert "and takes its socket along" test ! -e "$scratch/dropped.sock"

printf 'not a clip\n' >"$scratch/bad.mp4"
stub other-engine ": >'$scratch/other-engine-ran'"
OMARCHY_AMBIENT_VDIRECT_FALLBACK=$scratch/stubs/other-engine \
  "$player" --once --prepare --mute --socket "$scratch/bad.sock" "$scratch/bad.mp4" >/dev/null 2>&1
assert_eq "a clip this engine cannot play ends with 75" "$?" 75
assert "and the other engine does not show it unasked" test ! -e "$scratch/other-engine-ran"

while (($(since "$asked_at") < 16500)); do sleep 0.1; done
assert "a clip nobody asked for is gone after 15 s" ended unasked
assert "without ever being seen" off_screen unasked
assert "but a loop, the background the user picked, plays then" is unasked-loop .ready true
assert "and moves" moves unasked-loop
tell unasked-loop '{"cmd":"quit"}' >/dev/null

finish_tests
