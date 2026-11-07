# Tests/speech.itest.sh - Speech through the real engine (appletbuilder itest, OMC 5.5).
#
# The omctest suites (*.test.sh) run Speech's handlers one at a time with a stand-in speech tool;
# this file launches the applet itself and drives it over the bridge, with the real speech tool
# reading its real catalog. Nothing here transcribes, records or downloads: the applet's HOME is the
# test's own, so no model is on disk and only the models built into macOS can run, and the one
# recording the test adds is a copy of a short system sound.

eval "$(/usr/bin/sed -n 's/^\([A-Z][A-Z_]*\)=\([0-9][0-9]*\)$/\1=\2/p' \
    "$ITEST_APP/Contents/Resources/Scripts/lib.speech.sh")"
check "the view ids imported from lib.speech.sh" "5 125 160 161 310 920" \
    "$TAB_VIEW $REC_MODEL_PICKER $REC_TABLE $REC_ADD_BTN $REC_STATUS $MODELS_DONE_BTN"

SESSIONS="$ITEST_HOME/Library/Application Support/Speech/Sessions"
RECORDING="$ITEST_WORK/itest-frog.aiff"
/bin/cp /System/Library/Sounds/Frog.aiff "$RECORDING"

# Waits up to <seconds> for <path> to exist; status 0 when it does.
wait_for_file() { # <path> <seconds>
    local _deadline=$(( SECONDS + $2 ))
    while [ "$SECONDS" -lt "$_deadline" ]; do
        [ -e "$1" ] && return 0
        /bin/sleep 0.25
    done
    [ -e "$1" ]
}
# Waits up to <seconds> for <path> to be gone; status 0 when it is.
wait_for_gone() { # <path> <seconds>
    local _deadline=$(( SECONDS + $2 ))
    while [ "$SECONDS" -lt "$_deadline" ]; do
        [ -e "$1" ] || return 0
        /bin/sleep 0.25
    done
    [ ! -e "$1" ]
}
# How many of this run's window pollers are running (each one names its spool in its argv).
pollers() {
    /bin/ps -axo args= | /usr/bin/grep -F -- "$SESSIONS" | /usr/bin/grep -c -e 'speech.poll.sh' -e 'speech.models.poll.sh'
}
has_window() { # <window> -> yes or no
    case "$(itest_windows)" in
        *"$1"*) printf yes ;;
        *) printf no ;;
    esac
}
# Waits up to <seconds> for exactly <count> pollers to be running; a poller notices its spool is
# gone on its next tick, a second at most.
wait_for_pollers() { # <count> <seconds>
    local _deadline=$(( SECONDS + $2 ))
    while [ "$SECONDS" -lt "$_deadline" ]; do
        [ "$(pollers)" = "$1" ] && return 0
        /bin/sleep 0.25
    done
    return 1
}
rows() { # <window> -> the recordings table's rows, as the bridge gives them (JSON)
    itest_call actionui.getRows "{\"window\": \"$1\", \"viewID\": $REC_TABLE}"
}

section "A bare launch opens an empty Speech window whose poller reads the real catalog"
# The engine runs the main command on a bare launch, as it does for a user; Speech.main chains to
# speech.new.
itest_wait_idle
window="$(itest_windows)"
check "the launch opened one window" "1" "$(printf '%s\n' "$window" | /usr/bin/awk 'NF { n++ } END { print n + 0 }')"
spool="$SESSIONS/$window"
check "speech.window.init made the window's spool" "yes" "$([ -d "$spool/recordings" ] && printf yes || printf no)"
# The poller's setup ends with the Models-window offer, after the pickers; the Benchmarks tab's
# actions.sig is written on its loop's first tick, after that.
wait_for_file "$spool/benchmark/actions.sig" 30
check "the poller set the window up and entered its loop" "0" "$?"
check "the poller read the catalog and settled the Recordings model" "apple.transcriber" \
    "$(/bin/cat "$spool/recordings/model.id" 2>/dev/null)"
check "with no model on disk, only the two models built into macOS are offered" \
    "$(printf 'apple.dictation\napple.transcriber')" "$(/usr/bin/cut -f1 "$spool/recordings/models.tsv" 2>/dev/null)"
check "the picker is on its row" "2" "$(itest_value "$window" "$REC_MODEL_PICKER")"
check "a Mac with a runnable model is not offered the Models window" "no" \
    "$([ -d "$SESSIONS/models-offered" ] && printf yes || printf no)"
check "the recordings list starts empty" "0" "$(/usr/bin/awk 'NF { n++ } END { print n + 0 }' "$spool/recordings/list.tsv")"

section "Add takes a recording through the open panel"
itest_panels_clear
itest_answer_open "$RECORDING"
check "the add button fires speech.open" "speech.open" "$(itest_click "$window" "$REC_ADD_BTN")"
itest_wait_idle
check "an open panel" "open" "$(itest_panel last kind)"
check "the recording joined the window's list" "$RECORDING" "$(/bin/cat "$spool/recordings/list.tsv" 2>/dev/null)"
table="$(rows "$window")"
check_contains "the table names it" "itest-frog.aiff" "$table"
check_contains "with its length, from afinfo" '"itest-frog.aiff", "0:00"' "$table"
check "the Recordings tab came forward" "1" "$(itest_value "$window" "$TAB_VIEW")"
check "nothing started transcribing" "no" "$([ -d "$spool/recordings/items" ] && printf yes || printf no)"
itest_answer_open "$RECORDING"
itest_click "$window" "$REC_ADD_BTN" > /dev/null
itest_wait_idle
check "adding it again adds nothing" "1" "$(/usr/bin/awk 'NF { n++ } END { print n + 0 }' "$spool/recordings/list.tsv")"
check_contains "and says so" "Nothing was added" "$(itest_value "$window" "$REC_STATUS")"

section "A recording opened with the app gets a window of its own"
before="$(itest_windows)"
# A stale value first, so "used up" below cannot pass on a pasteboard the test cannot read.
itest_set_pasteboard "stale" SPEECH_OPEN_PATH
check "the test reads the run's handoff pasteboard" "stale" "$(itest_pasteboard SPEECH_OPEN_PATH)"
itest_run Speech --file "$RECORDING" > /dev/null
itest_wait_idle
second="$(itest_new_window "$before")"
check "Speech.main routed it to a new window" "yes" "$([ -n "$second" ] && printf yes || printf no)"
check "which lists it" "$RECORDING" "$(/bin/cat "$SESSIONS/$second/recordings/list.tsv" 2>/dev/null)"
check "on its Recordings tab" "1" "$(itest_value "$second" "$TAB_VIEW")"
check "and the handoff was used up" "" "$(itest_pasteboard SPEECH_OPEN_PATH)"

section "Closing a window ends its poller and removes its spool"
# Closed once the window's poller has set the window up and entered its loop (the Benchmarks tab's
# actions.sig is written on the loop's first tick), so this is the close from the loop; a close
# during the setup has its own section below.
wait_for_file "$SESSIONS/$second/benchmark/actions.sig" 30
check "its poller finished its first pass first" "0" "$?"
itest_close "$second" > /dev/null
itest_wait_idle
wait_for_gone "$SESSIONS/$second" 10
check "speech.window.cancel removed the spool" "0" "$?"
check "the window is gone" "no" "$(has_window "$second")"

section "The Models window lists the built-in models and nothing downloaded"
before="$(itest_windows)"
itest_run speech.models > /dev/null
itest_wait_idle
models="$(itest_new_window "$before")"
check "speech.models opened its window" "yes" "$([ -n "$models" ] && printf yes || printf no)"
# render.sig, not loaded: the poller marks the catalog loaded before it inserts the cards.
wait_for_file "$SESSIONS/$models/render.sig" 30
check "its poller read the catalog and put the cards in the window" "0" "$?"
cards="$SESSIONS/$models/cards.list"
# cards.list: one row per card, fields joined by the unit separator; 1 id, 7 state.
US="$(printf '\037')"
row="$(/usr/bin/awk -F"$US" '$1 == "apple.transcriber" { print NR; exit }' "$cards" 2>/dev/null)"
check "Apple long-form has a card" "yes" "$([ -n "$row" ] && printf yes || printf no)"
if [ -n "$row" ]; then
    check "which says it is built in" "Built into macOS" "$(itest_value "$models" "$(( MODEL_CARD_BASE + row * 10 + CARD_STATE ))")"
fi
check "no card is installed" "0" "$(/usr/bin/awk -F"$US" '$7 == "installed" { n++ } END { print n + 0 }' "$cards" 2>/dev/null)"
check_contains "and others can be downloaded" "missing" "$(/usr/bin/cut -d"$US" -f7 "$cards" 2>/dev/null | /usr/bin/sort -u)"
check "the status line is clear" "" "$(itest_value "$models" "$MODELS_STATUS")"
check "Done fires speech.models.done" "speech.models.done" "$(itest_click "$models" "$MODELS_DONE_BTN")"
itest_wait_idle
wait_for_gone "$SESSIONS/$models" 10
check "which closes the window, and speech.models.cancel removes its spool" "0" "$?"

section "A window closed while its poller is still setting it up"
# Closed as soon as the engine is idle, which is before the poller has read the catalog and filled
# the pickers (a second or so). Wherever in the setup the close lands, the poller must end and the
# setup must not make the spool again. 82-poller-close.test.sh pins the exact moments.
before="$(itest_windows)"
itest_run speech.new > /dev/null
itest_wait_idle
third="$(itest_new_window "$before")"
check "speech.new opened a window" "yes" "$([ -n "$third" ] && printf yes || printf no)"
check "closed before its poller's first pass" "no" \
    "$([ -f "$SESSIONS/$third/benchmark/actions.sig" ] && printf yes || printf no)"
itest_close "$third" > /dev/null
itest_wait_idle
# Past the whole setup: a poller that made the spool again would have done it by then.
/bin/sleep 3
check "the spool is gone and stays gone" "no" "$([ -e "$SESSIONS/$third" ] && printf yes || printf no)"
check "no poller is left for it" "0" "$(/bin/ps -axo args= | /usr/bin/grep -F -- "$SESSIONS/$third" | /usr/bin/grep -c 'speech.poll.sh')"

section "Quitting stops every poller and removes the sessions"
wait_for_pollers 1 10
check "one window poller is left, the first window's" "1" "$(pollers)"
itest_quit
check "app.will.terminate removed the sessions" "no" "$([ -d "$SESSIONS" ] && printf yes || printf no)"
wait_for_pollers 0 10
check "no poller is left running" "0" "$(pollers)"
check "no speech process from this run is left" "0" \
    "$(/bin/ps -axo args= | /usr/bin/grep -F -- "$ITEST_APP/Contents/Support/speech" | /usr/bin/grep -vc grep)"
