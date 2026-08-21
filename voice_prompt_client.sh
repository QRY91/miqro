#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# miqro client v2 - sends audio to persistent whisper-server with VAD recording
# =============================================================================

# Configuration
WHISPER_SERVER="${WHISPER_SERVER:-http://127.0.0.1:7777}"
SAMPLE_RATE=16000
AUTO_TYPE=false
KEYSTROKE_DELAY=12
PREFIX_DELAY=0.3
BEEP=false
QUIET=false
TEMP_DIR="/tmp/miqro"

# VAD settings
MAX_DURATION=60        # Maximum recording time (seconds)
SILENCE_DURATION=1.5   # Silence duration to stop (seconds)
SILENCE_THRESHOLD="1%" # Volume threshold for silence detection

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -t|--auto-type) AUTO_TYPE=true; shift ;;
        --delay) KEYSTROKE_DELAY="$2"; shift 2 ;;
        --prefix-delay) PREFIX_DELAY="$2"; shift 2 ;;
        --beep) BEEP=true; shift ;;
        -q|--quiet) QUIET=true; shift ;;
        --max-duration) MAX_DURATION="$2"; shift 2 ;;
        --silence) SILENCE_DURATION="$2"; shift 2 ;;
        --threshold) SILENCE_THRESHOLD="$2"; shift 2 ;;
        -h|--help)
            echo "Usage: $0 [options]"
            echo ""
            echo "Options:"
            echo "  -t, --auto-type       Type transcribed text into active window"
            echo "  --delay <ms>          Keystroke delay in milliseconds (default: 12)"
            echo "  --prefix-delay <sec>  Delay before typing starts (default: 0.3)"
            echo "  --beep                Play audio feedback when recording starts/stops"
            echo "  -q, --quiet           Suppress terminal output"
            echo "  --max-duration <sec>  Maximum recording time (default: 60)"
            echo "  --silence <sec>       Silence duration to stop (default: 1.5)"
            echo "  --threshold <pct>     Volume threshold for silence (default: 1%)"
            echo "  -h, --help            Show this help message"
            exit 0
            ;;
        *) shift ;;
    esac
done

# Ensure temp directory exists
mkdir -p "$TEMP_DIR"

# -----------------------------------------------------------------------------
# Helper functions
# -----------------------------------------------------------------------------

log() {
    if [ "$QUIET" = false ]; then
        echo "$@"
    fi
}

notify() {
    notify-send -t 2000 "miqro" "$1" 2>/dev/null || true
}

play_beep() {
    if [ "$BEEP" = true ]; then
        case "$1" in
            start) paplay /usr/share/sounds/freedesktop/stereo/message.oga 2>/dev/null & ;;
            stop)  paplay /usr/share/sounds/freedesktop/stereo/complete.oga 2>/dev/null & ;;
        esac
    fi
}

check_server() {
    if ! curl -s --max-time 2 "$WHISPER_SERVER" > /dev/null 2>&1; then
        notify "Whisper server not running!"
        echo "Error: Whisper server not running at $WHISPER_SERVER" >&2
        echo "Start it with: systemctl --user start whisper-server" >&2
        exit 1
    fi
}

check_deps() {
    local missing=()
    command -v rec >/dev/null || missing+=("sox")
    command -v curl >/dev/null || missing+=("curl")
    command -v jq >/dev/null || missing+=("jq")
    command -v xclip >/dev/null || missing+=("xclip")
    [ "$AUTO_TYPE" = true ] && ! command -v xdotool >/dev/null && missing+=("xdotool")

    if [ ${#missing[@]} -gt 0 ]; then
        echo "Missing dependencies: ${missing[*]}" >&2
        echo "Install with: sudo dnf install ${missing[*]}" >&2
        exit 1
    fi
}

# -----------------------------------------------------------------------------
# Recording with VAD (sox silence detection)
# -----------------------------------------------------------------------------

record_audio() {
    local output_file="$1"

    play_beep start
    notify "Listening..."

    # Record with sox silence detection
    # - Waits for sound above threshold to start
    # - Stops after SILENCE_DURATION of quiet
    timeout "$MAX_DURATION" rec -q \
        -r $SAMPLE_RATE \
        -c 1 \
        -b 16 \
        "$output_file" \
        silence 1 0.1 "$SILENCE_THRESHOLD" \
        1 "$SILENCE_DURATION" "$SILENCE_THRESHOLD" \
        2>/dev/null || true

    play_beep stop

    # Verify we got audio
    if [ ! -f "$output_file" ] || [ ! -s "$output_file" ]; then
        notify "No audio captured"
        return 1
    fi

    return 0
}

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------

check_deps
check_server

# Generate temp filenames
AUDIO_FILE="$TEMP_DIR/recording_$$.wav"
TEXT_FILE="$TEMP_DIR/voice_text_$(date +%s).txt"

# Record audio with VAD
if ! record_audio "$AUDIO_FILE"; then
    exit 1
fi

# Get duration for feedback
DURATION=$(soxi -D "$AUDIO_FILE" 2>/dev/null | cut -d. -f1 || echo "?")
notify "Transcribing ${DURATION}s..."
log "Transcribing ${DURATION}s of audio..."

# Send to whisper-server
RESPONSE=$(curl -s -X POST "$WHISPER_SERVER/inference" \
    -H "Content-Type: multipart/form-data" \
    -F "file=@$AUDIO_FILE" \
    -F "response_format=json" \
    --max-time 30)

# Extract text from JSON response
TRANSCRIBED_TEXT=$(echo "$RESPONSE" | jq -r '.text // empty' 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

# Clean up audio file
rm -f "$AUDIO_FILE"

# Handle empty transcription
if [ -z "$TRANSCRIBED_TEXT" ]; then
    notify "No speech detected"
    log "No speech detected in recording"
    exit 0
fi

# Always copy to clipboard
echo -n "$TRANSCRIBED_TEXT" | xclip -selection clipboard
log "Copied to clipboard!"

# Save to file
echo "$TRANSCRIBED_TEXT" > "$TEXT_FILE"

# Auto-type if requested
if [ "$AUTO_TYPE" = true ]; then
    sleep "$PREFIX_DELAY"
    xdotool type --clearmodifiers --delay "$KEYSTROKE_DELAY" -- "$TRANSCRIBED_TEXT"
    log "Typed into active window"
fi

notify "Done: ${#TRANSCRIBED_TEXT} chars"

log ""
log "Transcribed text:"
log "===================="
log "$TRANSCRIBED_TEXT"
log "===================="
log ""
log "Saved to: $TEXT_FILE"
