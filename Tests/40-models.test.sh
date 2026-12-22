#!/bin/sh
# 40-models.test.sh - the Models window: a card per transcriber row in three sections, with the
# catalog's helper rows left out, a download through its worker with progress on the card, a failed
# and a stopped download, delete with its alert and its refusals, the information sheet, and a
# Speech window taking the new model list.
# The fake speech (helpers/fake-speech.sh) answers catalog and models from a writable catalog copy;
# the real download worker runs.
. "${OMCTEST_LIB:?set OMCTEST_LIB, or run via: appletbuilder test}"
. "$OMCTEST_TESTS/lib.test.speech.sh"

us="$(printf '\037')"
catalog_copy="$OMCTEST_WORK/catalog.json"

# The ids the Models window mints at run time: one card per transcriber row of the fixture - seven
# of its eight rows, the helper being left out - each with its parts (Show included).
card_ids=""
for row in 1 2 3 4 5 6 7; do
    for offset in 0 1 2 3 4 5 6 7; do
        card_ids="$card_ids $((2000 + row * 10 + offset))"
    done
done
ui_declare_ids $card_ids

open_models_window() {
    reset_state
    /bin/cp -f "$OMCTEST_FIXTURES/catalog.json" "$catalog_copy"
    FAKE_SPEECH_CATALOG="$catalog_copy"
    export FAKE_SPEECH_CATALOG
    alerts_reset
    alert_answers_reset
    omc_run speech.models.init
}

tick() { models_call poll_models_window "$(spool)"; }

list_field() { /usr/bin/awk -F"$us" -v row="$1" -v col="$2" 'NR == row { print $col; exit }' "$(spool)/cards.list"; }   # $1 = row, $2 = field
card_container() { /usr/bin/awk -F"$us" -v row="$1" 'NR == row { print $1; exit }' "$(spool)/cards.json"; }
card_json() { /usr/bin/awk -F"$us" -v row="$1" 'NR == row { print $3; exit }' "$(spool)/cards.json"; }
download_dir() { printf '%s/Downloads/%s' "$SPEECH_APP_SUPPORT" "$(/sbin/md5 -q -s "$1")"; }
download_lines() { /bin/cat "$FAKE_SPEECH_LOG" 2>/dev/null | /usr/bin/grep -c -- "--json models download $1"; }

# ------------------------------------------------------------------------------------------------
section "Opening the Models window makes its spool and starts its poller"
open_models_window
check_status "init exits cleanly" 0
check_exists "the window's spool exists" "$(spool)"
check "the spool is a Models window's" "models" "$(/bin/cat "$(spool)/kind" 2>/dev/null)"
check "the status says the list is being read" "Reading the model list..." "$(ui_value "$MODELS_STATUS")"
check "the poller got the window and the spool" "$OMC_ACTIONUI_WINDOW_UUID
$(spool)" "$(/bin/cat "$SPEECH_TEST_RECORD_DIR/poller.args" 2>/dev/null)"

section "A card id maps back to its row, and nothing else does"
check "a card's download button is row 3" "3" "$(models_call card_row_of 2034)"
check "the card base itself is not a row" "" "$(models_call card_row_of 2000)"
check "the information sheet's text is not a row" "" "$(models_call card_row_of 4010)"
check "a malformed id is not a row" "" "$(models_call card_row_of 20x4)"

section "The first tick builds one card per transcriber row, in three sections"
tick
check "seven cards were inserted" "7" "$(ui_calls 'omc_insert_element')"
check "their ids are tracked for removal" "7" "$(/usr/bin/awk 'END { print NR }' "$(spool)/cards.ids")"
check "the status is cleared" "" "$(ui_value "$MODELS_STATUS")"
check "Built into macOS is shown" "1" "$(ui_visible "$MODELS_BUILTIN_BOX")"
check "Downloaded is shown" "1" "$(ui_visible "$MODELS_INSTALLED_BOX")"
check "Available to download is shown" "1" "$(ui_visible "$MODELS_AVAILABLE_BOX")"
check "Apple's row is built in" "$MODELS_BUILTIN_LIST" "$(card_container 1)"
check "a missing row is available to download" "$MODELS_AVAILABLE_LIST" "$(card_container 3)"
check "an installed row is downloaded" "$MODELS_INSTALLED_LIST" "$(card_container 5)"
check "a partial download is available to download" "$MODELS_AVAILABLE_LIST" "$(card_container 7)"
check "every card is valid JSON with its id" "2010 2020 2030 2040 2050 2060 2070" \
    "$(for r in 1 2 3 4 5 6 7; do card_json "$r" | /usr/bin/jq -r '.id'; done | /usr/bin/tr '\n' ' ' | /usr/bin/sed 's/ $//')"
check "Apple's title has no engine marker" "Apple dictation (built in)" \
    "$(card_json 1 | /usr/bin/jq -r '.children[0].children[0].children[0].properties.text')"
check "a label with quotes survives, with ggml's squared G" "Nemotron \"streaming\" (Q8_0) $ggml_mark" \
    "$(card_json 6 | /usr/bin/jq -r '.children[0].children[0].children[0].properties.text')"
check "the detail line counts languages and says what it transcribes" "2 languages - Recordings and live" \
    "$(card_json 3 | /usr/bin/jq -r '.children[0].children[1].properties.text')"
# The helper rows back `--segment vad` and `--vocab`, which this app never passes, so a card for one
# would offer a download nothing here can use. The fixture carries one to prove the filter does it.
check "the catalog the window read has a helper row" "1" \
    "$(/usr/bin/jq '[.rows[] | select(.role == "helper")] | length' "$(spool)/catalog.json")"
check "and it is left out of the cards" "0" \
    "$(/usr/bin/grep -c 'fluid.parakeet-ctc-110m' "$(spool)/cards.list")"
check "so the rows after it keep contiguous ids" "ggml.whisper-large-v3-turbo@q8_0" "$(list_field 5 1)"
check "built in" "Built into macOS" "$(list_field 1 9)"
check "not downloaded, with its size" "Not downloaded - 483 MB" "$(list_field 3 9)"
check "installed, with its size" "Installed - 886 MB" "$(list_field 5 9)"
check "installed but not runnable here" "Installed - 2.5 GB. This Mac cannot run it with this version of Speech." "$(list_field 4 9)"
check "a partial download" "Download interrupted - 300 MB of 1.1 GB kept. Download again to resume." "$(list_field 7 9)"
check "a partial download offers Resume" "Resume" \
    "$(card_json 7 | /usr/bin/jq -r '.children[0].children[2].children[3].properties.title')"
check "a missing row can be downloaded, not deleted" "1 0" "$(list_field 3 10) $(list_field 3 11)"
check "a partial row can be resumed and deleted" "1 1" "$(list_field 7 10) $(list_field 7 11)"
check "an installed row can be deleted, not downloaded" "0 1" "$(list_field 5 10) $(list_field 5 11)"
check "an installed row offers Show as a folder icon, then the trash" \
    "2057 folder null speech.models.show null 2055 trash null speech.models.delete false" \
    "$(card_json 5 | /usr/bin/jq -r '[.children[0].children[2].children[2:][] | .id, .properties.systemImage, .properties.title, .properties.actionID, .properties.hidden] | map(tostring) | join(" ")')"
check "and has no Download button" "0" \
    "$(card_json 5 | /usr/bin/jq '[.. | objects | select(.id? == 2054)] | length')"
check "a missing row offers Download last, not Show" "2034 Download" \
    "$(card_json 3 | /usr/bin/jq -r '.children[0].children[2].children[3] | [.id, .properties.title] | map(tostring) | join(" ")')"
check "Apple's row can be neither" "0 0" "$(list_field 1 10) $(list_field 1 11)"
check "Apple's row hides the trash button" "true" \
    "$(card_json 1 | /usr/bin/jq -r '.children[0].children[2].children[2].properties.hidden')"

section "A missing row with files on disk offers delete, not download"
# A raw line still starts with L, so each cards.list field is one column further along.
incomplete="$(printf '%s' '{"rows":[{"id":"ggml.x@q8_0","label":"X","engine":"ggml","state":"missing","available":true,"installed_bytes":5000,"size_bytes":900000}]}' \
    | /usr/bin/jq -r --argjson base 2000 --argjson builtin 1102 --argjson installed 1202 --argjson available 1302 \
        -f "$OMCTEST_APP/Contents/Resources/Scripts/speech.models.jq" \
    | /usr/bin/awk -F"$us" '$1 == "L" { print $10 "|" $11 " " $12; exit }')"
check "its state says to delete it first, with download off and delete on" \
    "Incomplete - 5 KB on disk that cannot be used. Delete it, then download again.|0 1" "$incomplete"

section "A tick with nothing changed touches no card"
tick
check "no more cards were inserted" "7" "$(ui_calls 'omc_insert_element')"
check "none were removed" "0" "$(ui_calls 'omc_remove_element')"

# ------------------------------------------------------------------------------------------------
section "Download runs the worker, and the finished download moves the card"
omc_trigger 2034
omc_run speech.models.download
check_status "download exits cleanly" 0
check "the card says it is starting" "Starting the download..." "$(ui_value 2033)"
check "its Download button is disabled" "0" "$(ui_enabled 2034)"
dl="$(download_dir fluid.parakeet-v3@int8)"
check "the worker finished and removed its directory" "yes" \
    "$(omc_wait_for "[ ! -d \"$dl\" ]" && echo yes || echo no)"
check "speech was asked to download the row" "1" "$(download_lines fluid.parakeet-v3@int8)"
check_exists "every window was told the models changed" "$SPEECH_APP_SUPPORT/models.changed"
tick
check "the old cards were removed" "7" "$(ui_calls 'omc_remove_element')"
check "and new ones inserted" "14" "$(ui_calls 'omc_insert_element')"
check "the row is now downloaded" "$MODELS_INSTALLED_LIST" "$(card_container 3)"
check "with its size" "Installed - 483 MB" "$(list_field 3 9)"
check "its Download button became the Show icon" "2037 folder" \
    "$(card_json 3 | /usr/bin/jq -r '.children[0].children[2].children[2] | [.id, .properties.systemImage] | map(tostring) | join(" ")')"

section "A failed download keeps speech's reason on its card"
open_models_window
tick
FAKE_SPEECH_DOWNLOAD=fail
export FAKE_SPEECH_DOWNLOAD
omc_trigger 2034
omc_run speech.models.download
dl="$(download_dir fluid.parakeet-v3@int8)"
check "the worker recorded a failure" "yes" \
    "$(omc_wait_for "[ \"\$(/bin/cat \"$dl/state\" 2>/dev/null)\" = failed ]" && echo yes || echo no)"
tick
check "the card shows the reason" "Download failed: The network connection was lost." "$(ui_value 2033)"
check "and Download is offered again" "1" "$(ui_enabled 2034)"
check "the row is still available to download" "$MODELS_AVAILABLE_LIST" "$(card_container 3)"
unset FAKE_SPEECH_DOWNLOAD
omc_trigger 2034
omc_run speech.models.download
check "the retry succeeds and clears the failure" "yes" \
    "$(omc_wait_for "[ ! -d \"$dl\" ]" && echo yes || echo no)"

section "Progress while downloading; a second click and delete wait for it; a stopped download says nothing"
open_models_window
tick
FAKE_SPEECH_DOWNLOAD=hang
export FAKE_SPEECH_DOWNLOAD
dl="$(download_dir ggml.canary-1b-v2@q8_0)"
omc_trigger 2074
omc_run speech.models.download
check "the fake reported progress" "yes" \
    "$(omc_wait_for "[ -s \"$dl/events.jsonl\" ]" && echo yes || echo no)"
tick
check "the card shows the progress" "Downloading 120 MB of 480 MB (25%)" "$(ui_value 2073)"
check "Resume is disabled" "0" "$(ui_enabled 2074)"
check "delete is disabled" "0" "$(ui_enabled 2075)"
tick
check "an unchanged tick writes the progress once" "1" "$(ui_calls 'Downloading 120 MB of 480 MB (25%)')"
omc_trigger 2074
omc_run speech.models.download
check "a second click starts no second download" "1" "$(download_lines ggml.canary-1b-v2@q8_0)"
alerts_before="$(ui_calls omc_present_alert)"
omc_trigger 2075
omc_run speech.models.delete
check "delete says to wait" "Canary 1B v2 (Q8_0) is downloading. Wait for the download to end, then delete it." "$(ui_value "$MODELS_STATUS")"
check "and asks nothing" "$alerts_before" "$(ui_calls omc_present_alert)"
worker_pid="$(/bin/cat "$dl/worker.pid" 2>/dev/null)"
/bin/kill -TERM "$worker_pid" 2>/dev/null
check "a signaled worker stops speech and removes its directory" "yes" \
    "$(omc_wait_for "[ ! -d \"$dl\" ]" && echo yes || echo no)"
check "no fake speech is left running" "0" "$(/usr/bin/pgrep -f "$SPEECH_BIN" 2>/dev/null | /usr/bin/awk 'END { print NR }')"
# The catalog did not change (the fake got no further), so no card is rebuilt: the card itself has
# to get its catalog state back.
tick
check "the card gets its catalog state back" "Download interrupted - 300 MB of 1.1 GB kept. Download again to resume." "$(ui_value 2073)"
check "Resume is offered again" "1" "$(ui_enabled 2074)"
check "and so is delete" "1" "$(ui_enabled 2075)"
unset FAKE_SPEECH_DOWNLOAD
reap_fake

section "A FluidAudio download counts files, not bytes: the card shows its percent and file count"
open_models_window
tick
FAKE_SPEECH_DOWNLOAD=hang-files
export FAKE_SPEECH_DOWNLOAD
dl="$(download_dir fluid.parakeet-v3@int8)"
omc_trigger 2034
omc_run speech.models.download
check "the fake reported progress" "yes" \
    "$(omc_wait_for "[ -s \"$dl/events.jsonl\" ]" && echo yes || echo no)"
tick
check "the card shows the percent and the files, not 0 bytes" "Downloading... 39% (5 of 16 files)" "$(ui_value 2033)"
worker_pid="$(/bin/cat "$dl/worker.pid" 2>/dev/null)"
/bin/kill -TERM "$worker_pid" 2>/dev/null
check "the worker stops" "yes" \
    "$(omc_wait_for "[ ! -d \"$dl\" ]" && echo yes || echo no)"
check "no fake speech is left running" "0" "$(/usr/bin/pgrep -f "$SPEECH_BIN" 2>/dev/null | /usr/bin/awk 'END { print NR }')"
unset FAKE_SPEECH_DOWNLOAD
reap_fake

# ------------------------------------------------------------------------------------------------
section "Delete asks first, then deletes, and the card moves"
open_models_window
tick
omc_trigger 2055
omc_run speech.models.delete
check "the alert names the model" "Delete Whisper large-v3-turbo (Q8_0)?" "$(ui_alert_title)"
check "and the space" "This removes 886 MB from this Mac. You can download it again later." "$(ui_alert_message)"
check "Delete confirms" "speech.models.delete.confirm" "$(ui_alert_action Delete)"
check "the model waits in pending.delete" "ggml.whisper-large-v3-turbo@q8_0" "$(/bin/cat "$(spool)/pending.delete" 2>/dev/null)"
check "speech was not asked yet" "0" "$(/bin/cat "$FAKE_SPEECH_LOG" 2>/dev/null | /usr/bin/grep -c 'models delete')"
omc_run speech.models.delete.confirm
check_status "confirm exits cleanly" 0
check "speech deleted the row" "1" "$(/bin/cat "$FAKE_SPEECH_LOG" 2>/dev/null | /usr/bin/grep -c -- '--json models delete ggml.whisper-large-v3-turbo@q8_0')"
check "the status says so" "Deleted Whisper large-v3-turbo (Q8_0)." "$(ui_value "$MODELS_STATUS")"
check_absent "the pending model is consumed" "$(spool)/pending.delete"
tick
check "the row is available to download again" "$MODELS_AVAILABLE_LIST" "$(card_container 5)"
check "the status survives the tick" "Deleted Whisper large-v3-turbo (Q8_0)." "$(ui_value "$MODELS_STATUS")"

section "A confirm with nothing pending does nothing"
/bin/rm -f "$FAKE_SPEECH_LOG"
omc_run speech.models.delete.confirm
check "speech was not asked" "0" "$(/bin/cat "$FAKE_SPEECH_LOG" 2>/dev/null | /usr/bin/grep -c 'models delete')"

section "Delete is refused while a window transcribes with the model"
open_models_window
tick
other="$SPEECH_APP_SUPPORT/Sessions/another-window"
/bin/mkdir -p "$other/recordings" "$other/live/run-1"
printf 'running' > "$other/recordings/batch"
printf 'ggml.nemotron-3.5-asr-streaming-0.6b@q8_0' > "$other/recordings/batch.model"
printf 'run-1' > "$other/live/current"
printf 'running' > "$other/live/run-1/state"
printf 'ggml.whisper-large-v3-turbo@q8_0' > "$other/live/run-1/model"
alerts_before="$(ui_calls omc_present_alert)"
omc_trigger 2065
omc_run speech.models.delete
check "a batch using the model refuses" "Nemotron \"streaming\" (Q8_0) is transcribing in a Speech window. Stop it there, then delete it." "$(ui_value "$MODELS_STATUS")"
check "without asking" "$alerts_before" "$(ui_calls omc_present_alert)"
omc_trigger 2055
omc_run speech.models.delete
check "a live run using the model refuses" "Whisper large-v3-turbo (Q8_0) is transcribing in a Speech window. Stop it there, then delete it." "$(ui_value "$MODELS_STATUS")"
printf 'ggml.whisper-large-v3-turbo@q8_0' > "$(spool)/pending.delete"
omc_run speech.models.delete.confirm
check "a confirm that finds the model in use refuses too" "0" "$(/bin/cat "$FAKE_SPEECH_LOG" 2>/dev/null | /usr/bin/grep -c 'models delete')"
printf 'done' > "$other/live/run-1/state"
omc_trigger 2055
omc_run speech.models.delete
check "a finished run no longer refuses" "Delete Whisper large-v3-turbo (Q8_0)?" "$(ui_alert_title)"
/bin/rm -rf "$other"

section "A delete that fails says why"
open_models_window
tick
FAKE_SPEECH_DELETE=fail
export FAKE_SPEECH_DELETE
printf 'mlx.qwen3-asr-1.7b@8bit' > "$(spool)/pending.delete"
omc_run speech.models.delete.confirm
check_status "confirm reports the failure" 1
check "the status carries speech's reason" "Could not delete Qwen3-ASR 1.7B (MLX, 8-bit): error: cannot remove the model files: permission denied" "$(ui_value "$MODELS_STATUS")"
check_absent "no window is told the models changed" "$SPEECH_APP_SUPPORT/models.changed"
# A row the window does not list has no card to read a label or a delete flag from, so a confirm
# naming one does nothing at all rather than deleting behind the user's back.
printf 'fluid.parakeet-ctc-110m' > "$(spool)/pending.delete"
omc_run speech.models.delete.confirm
check_status "a confirm naming an unlisted helper exits cleanly" 0
check "and speech was not asked to delete it" "0" \
    "$(/bin/cat "$FAKE_SPEECH_LOG" 2>/dev/null | /usr/bin/grep -c -- '--json models delete fluid.parakeet-ctc-110m')"
check_absent "the pending model is consumed either way" "$(spool)/pending.delete"
unset FAKE_SPEECH_DELETE

# ------------------------------------------------------------------------------------------------
section "The information sheet shows the catalog's details and the family's page"
open_models_window
tick
omc_trigger 2056
omc_run speech.models.info
check "the sheet is presented" "1" "$(ui_calls 'omc_present_modal speech.model.info')"
info="$(ui_value "$MODEL_INFO_TEXT")"
check "as Markdown" "markdown" "$(ui_content_type "$MODEL_INFO_TEXT")"
check_contains() { case "$3" in *"$2"*) check "$1" yes yes ;; *) check "$1" "$2" "$3" ;; esac; }
check_contains "the title, with its underscore escaped so Markdown leaves it alone" "### Whisper large-v3-turbo (Q8\\_0)" "$info"
check_contains "the engine" "- **Engine:** transcribe.cpp (ggml)" "$info"
check_contains "the status" "- **Status:** Installed - 886 MB" "$info"
check_contains "the languages by name" "- **Languages:** English, Polish" "$info"
check_contains "the parameters" "- **Parameters:** 809 million" "$info"
check_contains "the source as a link" "- **Source:** [ggml-org/whisper-large-v3-turbo](https://huggingface.co/ggml-org/whisper-large-v3-turbo)" "$info"
check_contains "the precision as a code span, so q8_0 keeps its underscore" "- **Precision:** \`q8_0\`" "$info"
check_contains "where its files are" "- **Location:** \`/nonexistent/Models/ggml.whisper-large-v3-turbo@q8_0\`" "$info"
check_contains "the family page" "$(/usr/bin/head -1 "$OMCTEST_APP/Contents/Resources/Reference/models/whisper.md")" "$info"
omc_trigger 2016
omc_run speech.models.info
info="$(ui_value "$MODEL_INFO_TEXT")"
case "$info" in *Location*|*"Downloads to"*) location=yes ;; *) location=no ;; esac
check "Apple's row has no location" "no" "$location"
omc_run speech.models.info.close
check "Close dismisses the sheet" "1" "$(ui_calls 'omc_dismiss_modal')"

# ------------------------------------------------------------------------------------------------
section "Show selects an installed model's folder in the Finder, and says when it is gone"
open_models_window
tick
models_root="$OMCTEST_WORK/Models"
/bin/mkdir -p "$models_root/ggml.whisper-large-v3-turbo@q8_0"
FAKE_SPEECH_MODELS_DIR="$models_root"
export FAKE_SPEECH_MODELS_DIR
/bin/rm -f "$FAKE_OPEN_LOG"
omc_trigger 2057
omc_run speech.models.show
check_status "show exits cleanly" 0
check "the Finder selects the model's folder" "-R $models_root/ggml.whisper-large-v3-turbo@q8_0" "$(/bin/cat "$FAKE_OPEN_LOG" 2>/dev/null)"
/bin/rm -rf "$models_root/ggml.whisper-large-v3-turbo@q8_0" "$FAKE_OPEN_LOG"
omc_trigger 2057
omc_run speech.models.show
check "a folder that is gone opens nothing" "" "$(/bin/cat "$FAKE_OPEN_LOG" 2>/dev/null)"
check "and the status says so" "The files of Whisper large-v3-turbo (Q8_0) are not on this Mac." "$(ui_value "$MODELS_STATUS")"
/bin/mkdir -p "$models_root/fluid.parakeet-v3@int8"
/bin/rm -f "$FAKE_OPEN_LOG"
omc_trigger 2037
omc_run speech.models.show
check "a row that is not installed opens nothing" "" "$(/bin/cat "$FAKE_OPEN_LOG" 2>/dev/null)"
unset FAKE_SPEECH_MODELS_DIR

# ------------------------------------------------------------------------------------------------
section "Done closes the window, and closing it removes the spool"
omc_run speech.models.done
check "Done ends the window" "1" "$(ui_calls 'omc_terminate_cancel')"
omc_run speech.models.cancel
check_absent "the spool is gone" "$(spool)"

section "A Speech window takes the new model list, and a busy tab waits for its run to end"
open_models_window
omc_window_switch main
omc_run speech.window.init
load_window_models
check "Live does not offer the missing model" "" "$(/usr/bin/grep -F 'fluid.parakeet-v3@int8' "$(live_pane)/models.tsv")"
printf 'running' > "$(rec_pane)/batch"
printf 'apple.transcriber' > "$(rec_pane)/batch.model"
FAKE_SPEECH_DOWNLOAD=ok
/usr/bin/jq '(.rows[] | select(.id == "fluid.parakeet-v3@int8")) |= (.state = "installed")' "$catalog_copy" > "$catalog_copy.tmp"
/bin/mv -f "$catalog_copy.tmp" "$catalog_copy"
lib_call bump_models_stamp
lib_call reload_models_if_changed "$(spool)"
check "the idle Live tab offers the new model" "fluid.parakeet-v3@int8" "$(/usr/bin/cut -f1 "$(live_pane)/models.tsv" | /usr/bin/grep -F 'fluid.parakeet-v3@int8')"
case "$(ui_prop "$LIVE_MODEL_PICKER" options)" in *"Parakeet v3 (int8) $fluid_mark"*) offered=yes ;; *) offered=no ;; esac
check "in its picker" "yes" "$offered"
check "the busy Recordings tab keeps its list" "" "$(/usr/bin/grep -F 'fluid.parakeet-v3@int8' "$(rec_pane)/models.tsv")"
check_exists "and waits to take the new one" "$(rec_pane)/models.pending"
lib_call reload_models_if_changed "$(spool)"
check "a second tick still waits while the batch runs" "" "$(/usr/bin/grep -F 'fluid.parakeet-v3@int8' "$(rec_pane)/models.tsv")"
/bin/rm -f "$(rec_pane)/batch"
lib_call reload_models_if_changed "$(spool)"
check "once the batch ends, Recordings offers it" "fluid.parakeet-v3@int8" "$(/usr/bin/cut -f1 "$(rec_pane)/models.tsv" | /usr/bin/grep -F 'fluid.parakeet-v3@int8')"
check_absent "and nothing is pending" "$(rec_pane)/models.pending"
unset FAKE_SPEECH_DOWNLOAD

section "A download that does not fit is refused, counting what is already on disk"
# The stand-in reader says how much is free, the way Finder counts it.
free_says() { printf 'function run(argv) { return "%s"; }\n' "$1" > "$OMCTEST_WORK/reader.js"; }
SPEECH_VOLUME_READER_JS="$OMCTEST_WORK/reader.js"
export SPEECH_VOLUME_READER_JS
open_models_window
tick
free_says 500000000
omc_trigger 2034
omc_run speech.models.download
check_status "a refused download exits cleanly" 0
check "the status says what it needs and what is free" \
    "Parakeet v3 (int8) needs about 532 MB free to download, and this Mac has 500 MB free." "$(ui_value "$MODELS_STATUS")"
check "no download was started" "0" "$(download_lines fluid.parakeet-v3@int8)"
check "no download directory was made" "yes" \
    "$([ ! -d "$(download_dir fluid.parakeet-v3@int8)" ] && echo yes || echo no)"
check "the card was not touched" "" "$(ui_value 2033)$(ui_enabled 2034)"
# Canary: 1.14 GB in all, 300 MB of it already here, so about 929 MB more is needed.
free_says 900000000
omc_trigger 2074
omc_run speech.models.download
check "a resume counts only what is still to come" \
    "Canary 1B v2 (Q8_0) needs about 929 MB free to download, and this Mac has 900 MB free." "$(ui_value "$MODELS_STATUS")"
check "  and starts nothing" "0" "$(download_lines ggml.canary-1b-v2@q8_0)"
free_says 1000000000
omc_trigger 2074
omc_run speech.models.download
check "with room for it, the resume starts" "Starting the download..." "$(ui_value 2073)"
check "  and the refusal leaves the status line" "" "$(ui_value "$MODELS_STATUS")"
dl="$(download_dir ggml.canary-1b-v2@q8_0)"
check "and finishes" "yes" "$(omc_wait_for "[ ! -d \"$dl\" ]" && echo yes || echo no)"
free_says ''
open_models_window
tick
omc_trigger 2034
omc_run speech.models.download
check "free space read by df when Finder's figure is missing: this Mac has room" "Starting the download..." "$(ui_value 2033)"
dl="$(download_dir fluid.parakeet-v3@int8)"
check "  and the download finishes" "yes" "$(omc_wait_for "[ ! -d \"$dl\" ]" && echo yes || echo no)"
unset SPEECH_VOLUME_READER_JS

check "no writes to undeclared view ids" "" "$(ui_unknown_writes)"
reap_fake
omctest_end
