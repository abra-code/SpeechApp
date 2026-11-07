# speech.poll.sh - the window poller, one per open window. Not an OMC command: speech.window.init
# starts it with /bin/sh, and it runs until the window's spool is removed (window closed, app
# quit; spool_open) or the app itself is gone.
#   args: <window_uuid> <spool_dir>
#
# The first thing it does is read the catalog, so the window can appear before that work is
# done, and it reads it again whenever a model is downloaded or deleted (reload_models_if_changed).
# Each tick it also serves both tabs: it reads the current run's new events into the
# segment table, re-renders the transcript when the table changed, settles a run whose process
# has exited, moves a batch of recordings on to the next one, and brings every control's enabled
# state in line with the spool (poll_live and poll_recordings in lib.speech.sh).
#
# A SIGKILLed app runs no cleanup, so the poller watches the app's pid as well as the spool:
# without that, it would poll a spool nobody will ever remove, forever.

. "$OMC_APP_BUNDLE_PATH/Contents/Resources/Scripts/lib.speech.benchmark.sh"

window_uuid="$1"
spool="$2"
[ -n "$window_uuid" ] && spool_open "$spool" || exit 0
app_pid="${OMC_APP_PROCESS_ID:-}"

# The window can be closed at any moment, its setup included: speech.window.cancel removes the
# spool, app.pid with it. Then the poller says nothing more to the window and ends. A step that
# ran after the removal may have made some of the spool's folders again (the length cache, a run
# folder), so what is left of it without app.pid goes too. A poller whose app was killed keeps
# the spool for the next launch's sweep.
end_poller() {
    spool_open "$spool" || /bin/rm -rf "$spool"
    exit 0
}

# The value of models.changed is taken before the catalog is read, so a download that finishes
# during the read still brings a second one.
write_state "$spool/models.seen" "$(models_stamp)"
load_models "$spool"
load_status=$?
spool_open "$spool" || end_poller
if [ "$load_status" -ne 0 ]; then
    reason="$(/usr/bin/head -3 "$spool/catalog.err" 2>/dev/null)"
    for pane in live recordings benchmark; do
        use_pane "$pane"
        set_status "Could not read the model catalog: ${reason:-speech did not answer}"
    done
    spool_open "$spool" || end_poller
    present_alert "Could not read the model catalog" "${reason:-The speech tool inside Speech.app did not answer. Reinstalling the app may help.}"
    exit 1
fi
use_pane live
populate_model_picker "$spool/live"
use_pane recordings
populate_model_picker "$spool/recordings"
spool_open "$spool" || end_poller
setup_benchmark "$spool"
spool_open "$spool" || end_poller
offer_models_window "$spool"

while spool_open "$spool"; do
    if [ -n "$app_pid" ]; then
        pid_alive "$app_pid"
        app_status=$?
        [ "$app_status" -eq 0 ] || break
    fi
    reload_models_if_changed "$spool"
    poll_live "$spool"
    poll_recordings "$spool"
    poll_benchmark "$spool"
    /bin/sleep 0.5
done

end_poller
