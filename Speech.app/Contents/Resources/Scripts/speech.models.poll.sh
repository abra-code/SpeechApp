# speech.models.poll.sh - the Models window's poller, one per open Models window. Not an OMC
# command: speech.models.init starts it with /bin/sh, and it runs until the window's spool is
# removed (window closed, app quit; spool_open) or the app itself is gone.
#   args: <window_uuid> <spool_dir>
#
# Each tick it reads the catalog again when models.changed says a model was downloaded or deleted
# (and on its first tick), rebuilds the cards when what they show changed, and puts each
# download's progress on its card (poll_models_window in lib.speech.models.sh). It is the only
# code that inserts or removes cards: handlers change one card's text and buttons, so two writers
# can never leave duplicate cards behind.
#
# A tick that the window's close lands in can make some of the spool's folders again (the
# best-for-a-language box's suggest/), but never app.pid, which only speech.models.init writes.
# So the loop goes by app.pid, and what is left of the spool without it goes when the loop ends. A
# poller whose app was killed keeps the spool for the next launch's sweep.

. "$OMC_APP_BUNDLE_PATH/Contents/Resources/Scripts/lib.speech.models.sh"

window_uuid="$1"
spool="$2"
[ -n "$window_uuid" ] && spool_open "$spool" || exit 0
app_pid="${OMC_APP_PROCESS_ID:-}"

while spool_open "$spool"; do
    if [ -n "$app_pid" ]; then
        pid_alive "$app_pid"
        app_status=$?
        [ "$app_status" -eq 0 ] || break
    fi
    poll_models_window "$spool"
    /bin/sleep 1
done

spool_open "$spool" || /bin/rm -rf "$spool"
exit 0
