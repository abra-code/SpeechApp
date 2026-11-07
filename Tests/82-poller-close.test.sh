#!/bin/sh
# 82-poller-close.test.sh - the real window poller (speech.poll.sh) and a window closed under it.
# The other suites stand a recorder in for the poller and call its library by hand; this file runs
# the poller itself, with the fake speech tool and a stand-in omc_dialog_control that records what
# the poller tells the window. Closing is what speech.window.cancel does to the spool: it removes
# it. Wherever the close lands, the poller must end, leave no spool behind, and ask the closed
# window nothing: not the "Could not read the model catalog" alert, not the "No speech models yet"
# offer, whose one-per-run marker would also keep every later window from offering it. The Models
# window's poller (speech.models.poll.sh) is closed under the same way at the end.
. "${OMCTEST_LIB:?set OMCTEST_LIB, or run via: appletbuilder test}"
. "$OMCTEST_TESTS/lib.test.speech.sh"

POLL="$OMCTEST_APP/Contents/Resources/Scripts/speech.poll.sh"
sessions="$SPEECH_APP_SUPPORT/Sessions"
# What the stand-in was asked, one call per line. When POLLER_CLOSES names a spool, the stand-in
# removes it, once, at the first call that sets the options of view POLLER_CLOSES_AT_VIEW.
POLLER_UI_LOG="$OMCTEST_WORK/poller-ui.log"
POLLER_CLOSED_FLAG="$OMCTEST_WORK/poller-closed"
export POLLER_UI_LOG POLLER_CLOSED_FLAG

stand_in_dialog() {
    omc_stub omc_dialog_control <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$POLLER_UI_LOG"
if [ -n "$POLLER_CLOSES" ] && [ ! -f "$POLLER_CLOSED_FLAG" ] \
    && [ "$2" = "$POLLER_CLOSES_AT_VIEW" ] && [ "$3" = "${POLLER_CLOSES_AT_VERB:-omc_set_property}" ]; then
    /bin/rm -rf "$POLLER_CLOSES"
    : > "$POLLER_CLOSED_FLAG"
fi
exit 0
SH
}

# A new window, as the engine opens one, then the stand-in in place of the window.
open_window() {   # [init command, default speech.window.init]
    reset_state
    unset POLLER_CLOSES POLLER_CLOSES_AT_VIEW POLLER_CLOSES_AT_VERB
    /bin/rm -f "$POLLER_UI_LOG" "$POLLER_CLOSED_FLAG"
    omc_unstub omc_dialog_control
    omc_run "${1:-speech.window.init}"
    stand_in_dialog
}

# Run the poller in the background and wait up to <seconds> for it to end. Prints "ended", or
# "running" after stopping the one that did not end, so a broken poller fails its check instead of
# hanging the suite.
poller_pid=""
start_poller() {   # [poller script, default speech.poll.sh]
    /bin/sh "${1:-$POLL}" "$OMC_ACTIONUI_WINDOW_UUID" "$(spool)" < /dev/null > "$OMCTEST_WORK/poll.log" 2>&1 &
    poller_pid=$!
}
wait_poller() {   # <seconds>
    omc_wait_for "! /bin/kill -0 $poller_pid" "$1"
    local _ended=$?
    if [ "$_ended" -eq 0 ]; then
        printf 'ended'
        return 0
    fi
    /bin/kill -TERM "$poller_pid" 2>/dev/null
    wait "$poller_pid" 2>/dev/null
    printf 'running'
}
asked() { # <text> -> how many of the stand-in's calls mention it (0 when the poller made none)
    if [ -f "$POLLER_UI_LOG" ]; then
        /usr/bin/grep -c -- "$1" "$POLLER_UI_LOG" | /usr/bin/tr -d ' '
    else
        printf 0
    fi
}

# ------------------------------------------------------------------------------------------------
section "An open window: the poller sets it up, polls, and ends when the window closes"
open_window
start_poller
omc_wait_for "[ -f \"$(spool)/benchmark/actions.sig\" ]" 15
check "the poller set the window up and entered its loop" "0" "$?"
check "the window got its pickers" "yes" "$([ "$(asked "omc_set_property options")" -gt 0 ] 2>/dev/null && printf yes || printf no)"
omc_run speech.window.cancel
check "closed, the poller ends" "ended" "$(wait_poller 10)"
check_absent "and the spool is gone" "$(spool)"

section "A window closed while the poller reads the catalog"
open_window
FAKE_SPEECH_CATALOG_REMOVES="$(spool)"
export FAKE_SPEECH_CATALOG_REMOVES
start_poller
check "the poller ends" "ended" "$(wait_poller 10)"
check_absent "the spool stays gone" "$(spool)"
check "it asks the closed window nothing" "0" "$(asked omc_present_alert)"
check "and sets no status in it" "0" "$(asked 'Could not read the model catalog')"

section "A window closed while the poller sets up its tabs"
# The stand-in removes the spool when the poller fills the Benchmarks tab's Corpus picker: the
# catalog is read and the Live and Recordings tabs are set up, and the rest of the setup (the
# Benchmarks tab's model list and picker, the first-run offer) meets a closed window. That rest
# used to make the spool's folders again, so the poller polled the remade spool until the app quit.
open_window
POLLER_CLOSES="$(spool)"
POLLER_CLOSES_AT_VIEW="$BENCH_CORPUS_PICKER"
export POLLER_CLOSES POLLER_CLOSES_AT_VIEW
start_poller
check "the poller ends" "ended" "$(wait_poller 10)"
check_exists "the window was closed during the setup" "$POLLER_CLOSED_FLAG"
check_absent "the setup did not make the spool again" "$(spool)"
check_absent "no first-run marker for a window that is gone" "$sessions/models-offered"
check "and no offer asked of it" "0" "$(asked omc_present_alert)"
unset POLLER_CLOSES POLLER_CLOSES_AT_VIEW

section "A Models window closed while its poller fills it"
# The stand-in removes the spool when the poller shows the first section of cards, after the
# catalog is read. The rest of the tick (the downloads, the add status, the best-for-a-language
# box) used to make the spool's folders again, so the poller read the catalog into the remade
# spool and filled the closed window again every second until the app quit.
open_window speech.models.init
POLLER_CLOSES="$(spool)"
POLLER_CLOSES_AT_VIEW="$MODELS_BUILTIN_BOX"
POLLER_CLOSES_AT_VERB=omc_show
export POLLER_CLOSES POLLER_CLOSES_AT_VIEW POLLER_CLOSES_AT_VERB
start_poller "$OMCTEST_APP/Contents/Resources/Scripts/speech.models.poll.sh"
check "the poller ends" "ended" "$(wait_poller 10)"
check_exists "the window was closed while the poller filled it" "$POLLER_CLOSED_FLAG"
check_absent "the poller did not make the spool again" "$(spool)"
unset POLLER_CLOSES POLLER_CLOSES_AT_VIEW POLLER_CLOSES_AT_VERB

omc_unstub omc_dialog_control
reset_state
omctest_end
