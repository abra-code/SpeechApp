#!/bin/sh
# 85-bundled-mlx.test.sh - the MLX engine as Speech.app ships it, run for real.
#
# Every other suite stands a fake in for speech, and speech.itest.sh runs the real one with no
# model on disk, so until this file nothing ever started the bundled speech-mlx. That is how a
# Speech.app whose helper aborted at start-up shipped unnoticed: update_speech.sh copied the
# helper but not mlx-swift_Cmlx.bundle, which holds MLX's compiled Metal kernels, and every mlx.*
# row failed with "Failed to load the default metallib". The checks here run the bundle's own
# copies, from the bundle's own paths, which is the only place that mistake shows.
#
# The transcriptions need models, and this file's home is empty, so it reads the tester's own
# model store (SPEECH_TEST_MODELS_DIR overrides it), without writing to it: neither row below
# writes into its model folder when it loads. A row that is not installed is skipped with a note
# saying how to install it, rather than passed in silence. The speech it transcribes is made with
# say(1) at run time, so no recording is stored here.
. "${OMCTEST_LIB:?set OMCTEST_LIB, or run via: appletbuilder test}"
. "$OMCTEST_TESTS/lib.test.speech.sh"

SUPPORT="$OMCTEST_APP/Contents/Support"
HELPER="$SUPPORT/speech-mlx"
BUNDLED_SPEECH="$SUPPORT/speech"
# The tester's shell passes through to this file, and these would point the bundled speech at a
# helper or a catalog outside the bundle, which is the one thing this file must not allow.
unset SPEECH_MLX_BIN SPEECH_BUILTIN_CATALOG_DIR SPEECH_CATALOG_DIR

note() { # <text>
    printf 'note %s\n' "$1" >&2
}

section "The bundled MLX helper has what must sit beside it"
if [ ! -x "$HELPER" ]; then
    # update_speech.sh --without-mlx builds this on purpose, and the mlx.* rows then report
    # unavailable. What is left to test is that the helper's bundles went with it.
    note "no speech-mlx in the bundle (assembled with --without-mlx?) - only checking that its bundles are gone"
    check_absent "no MLX Metal kernels are left without the helper" "$SUPPORT/mlx-swift_Cmlx.bundle"
    omctest_end
fi
check_exists "MLX's Metal kernels are beside the helper" \
    "$SUPPORT/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib"

section "The bundled helper completes its handshake"
# The helper says it is ready before it reads a request, and loading the Metal library is part of
# getting there, so a missing or broken bundle fails here. A process with no GPU access dies
# earlier, inside MTLCopyAllDevices(), which says nothing about the bundle; that is a property of
# where this runs, so it ends the file with a note, as speech's test.sh and build-speech-mlx.sh do.
printf '{"op":"bye"}\n' | "$HELPER" > "$OMCTEST_WORK/mlx-hello.jsonl" 2> "$OMCTEST_WORK/mlx-hello.err"
hello_status=$?
/usr/bin/grep -q 'NSRangeException' "$OMCTEST_WORK/mlx-hello.err"
range_status=$?
/usr/bin/grep -qE 'MTLCopyAllDevices|mlx4core5metal6Device' "$OMCTEST_WORK/mlx-hello.err"
device_status=$?
if [ "$hello_status" -ne 0 ] && [ "$range_status" -eq 0 ] && [ "$device_status" -eq 0 ]; then
    note "this process cannot reach the GPU, so speech-mlx cannot start - skipping the rest"
    omctest_end
fi
check "the helper exits cleanly after bye" "0" "$hello_status"
check_grep "the helper said it is ready" '"event":"ready"' "$OMCTEST_WORK/mlx-hello.jsonl"
check "the helper wrote nothing to stderr" "" "$(/bin/cat "$OMCTEST_WORK/mlx-hello.err")"

section "The bundled speech transcribes through the bundled helper"
models_dir="$SPEECH_TEST_MODELS_DIR"
if [ -z "$models_dir" ]; then
    # HOME is this file's own, so the tester's home comes from the directory service.
    home_record="$(/usr/bin/dscl . -read "/Users/$(/usr/bin/id -un)" NFSHomeDirectory 2>/dev/null)"
    models_dir="${home_record#NFSHomeDirectory: }/Library/Application Support/Speech/Models"
fi
probe="$OMCTEST_WORK/mlx-probe.aiff"
# A pinned US English voice: the default is the tester's, and a Mac whose default voice speaks
# another language would fail the word checks for a reason that has nothing to do with the bundle.
/usr/bin/say -v Samantha -o "$probe" "The quick brown fox jumps over the lazy dog."
say_status=$?
if [ "$say_status" -ne 0 ] || [ ! -s "$probe" ]; then
    note "say(1) could not make the test speech with the Samantha voice (exit $say_status) - skipping the transcriptions"
    omctest_end
fi

# Transcribes the probe with <row> and checks the words come back. [language] is passed as given:
# a full tag such as en-US is what Speech.app sends, and a helper that passed it on unchanged to a
# model that takes only a bare code failed every Cohere Transcribe 2 transcription.
transcribe_probe() { # <row> [language]
    local _status_json
    _status_json="$(SPEECH_MODELS_DIR="$models_dir" "$BUNDLED_SPEECH" --json models status "$1" 2>/dev/null)"
    local _query_status=$?
    # A row that is not installed still answers with status 0 ("state":"missing"). Anything else,
    # such as a row renamed in the catalog, is a failure here, not a reason to skip.
    if [ "$_query_status" -ne 0 ]; then
        check "the bundled speech reports the state of $1" "0" "$_query_status"
        printf '       %s\n' "$_status_json" >&2
        return 0
    fi
    case "$_status_json" in
        *'"state":"installed"'*) ;;
        *)
            note "$1 is not installed in $models_dir - skipped; install it with: speech models download $1"
            return 0
            ;;
    esac
    local _out="$OMCTEST_WORK/transcribe-$1.txt"
    local _err="$OMCTEST_WORK/transcribe-$1.err"
    if [ -n "$2" ]; then
        SPEECH_MODELS_DIR="$models_dir" "$BUNDLED_SPEECH" transcribe --model "$1" --language "$2" "$probe" > "$_out" 2> "$_err"
    else
        SPEECH_MODELS_DIR="$models_dir" "$BUNDLED_SPEECH" transcribe --model "$1" "$probe" > "$_out" 2> "$_err"
    fi
    local _transcribe_status=$?
    check "$1${2:+ (--language $2)} transcribes the probe" "0" "$_transcribe_status"
    local _words
    _words="$(/usr/bin/tr '[:upper:]' '[:lower:]' < "$_out" | /usr/bin/tr -d '.,')"
    check "$1${2:+ (--language $2)} heard the words" "the quick brown fox jumps over the lazy dog" "$_words"
    if [ "$_transcribe_status" -ne 0 ]; then
        /usr/bin/sed 's/^/       /' "$_err" >&2
    fi
}

# The smallest MLX row: it proves the helper, its Metal kernels and a model load work together.
transcribe_probe "mlx.parakeet-tdt_ctc-110m"
# A row whose decoder reads the language, given the full tag Speech.app sends.
transcribe_probe "mlx.cohere-transcribe-2.0-nano@8bit" "en-US"

omctest_end
