#!/bin/bash

# voice_prompt.sh - miqro: micro voice-to-text for AI prompting
# Usage: ./voice_prompt.sh [options] [duration_in_seconds]
# Origin: QRY Labs ecosystem - born from context loss frustration
#
# Options:
#   -t, --auto-type       Type transcribed text into active window
#   --delay <ms>          Keystroke delay in milliseconds (default: 12)
#   --prefix-delay <sec>  Delay before typing starts (default: 0.3)
#   --beep                Play audio feedback when recording starts/stops
#   -q, --quiet           Suppress terminal output (for hotkey use)

# Defaults
AUTO_TYPE=false
KEYSTROKE_DELAY=12
PREFIX_DELAY=0.3
BEEP=false
QUIET=false
DURATION=10

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -t|--auto-type)
            AUTO_TYPE=true
            shift
            ;;
        --delay)
            KEYSTROKE_DELAY="$2"
            shift 2
            ;;
        --prefix-delay)
            PREFIX_DELAY="$2"
            shift 2
            ;;
        --beep)
            BEEP=true
            shift
            ;;
        -q|--quiet)
            QUIET=true
            shift
            ;;
        -h|--help)
            echo "Usage: $0 [options] [duration_in_seconds]"
            echo ""
            echo "Options:"
            echo "  -t, --auto-type       Type transcribed text into active window"
            echo "  --delay <ms>          Keystroke delay in milliseconds (default: 12)"
            echo "  --prefix-delay <sec>  Delay before typing starts (default: 0.3)"
            echo "  --beep                Play audio feedback when recording starts/stops"
            echo "  -q, --quiet           Suppress terminal output (for hotkey use)"
            echo "  -h, --help            Show this help message"
            exit 0
            ;;
        *)
            # Assume it's the duration if it's a number
            if [[ "$1" =~ ^[0-9]+$ ]]; then
                DURATION="$1"
            fi
            shift
            ;;
    esac
done

# Helper functions
log() {
    if [ "$QUIET" = false ]; then
        echo "$@"
    fi
}

notify() {
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -t 2000 "miqro" "$1" 2>/dev/null || true
    fi
}

play_beep() {
    local sound_type="$1"  # "start" or "stop"
    if [ "$BEEP" = true ]; then
        if [ "$sound_type" = "start" ]; then
            paplay /usr/share/sounds/freedesktop/stereo/message.oga 2>/dev/null &
        else
            paplay /usr/share/sounds/freedesktop/stereo/complete.oga 2>/dev/null &
        fi
    fi
}

# Dependency checks
check_deps() {
    local missing=()
    command -v sox >/dev/null || missing+=("sox")
    command -v whisper >/dev/null || missing+=("whisper")

    if [ "$AUTO_TYPE" = true ]; then
        command -v xdotool >/dev/null || missing+=("xdotool")
    fi
    command -v xclip >/dev/null || missing+=("xclip")

    if [ ${#missing[@]} -gt 0 ]; then
        notify "Missing dependencies: ${missing[*]}"
        echo "❌ Missing dependencies: ${missing[*]}" >&2
        exit 1
    fi
}

# Check display server for auto-type
check_display_server() {
    if [ "$AUTO_TYPE" = true ]; then
        if [ -z "$DISPLAY" ]; then
            notify "No display available"
            echo "❌ No display available for auto-type" >&2
            exit 1
        fi
        if [ "$XDG_SESSION_TYPE" = "wayland" ]; then
            notify "Wayland detected - auto-type may not work. Consider ydotool."
            log "⚠️  Wayland detected. xdotool may not work. Trying anyway..."
        fi
    fi
}

check_deps
check_display_server

AUDIO_FILE="/tmp/voice_input_$(date +%s).wav"
TEXT_FILE="/tmp/voice_text_$(date +%s).txt"

log "🎤 Recording for ${DURATION} seconds... Press Ctrl+C to stop early"

# Smart audio device detection with proper initialization timing
FOCUSRITE_DEVICE=""
HYPERX_DEVICE=""

# Check for Focusrite Scarlett
if arecord -l 2>/dev/null | grep -i "focusrite\|scarlett" >/dev/null; then
    CARD_NUM=$(arecord -l 2>/dev/null | grep -i "focusrite\|scarlett" | head -1 | sed 's/card \([0-9]\).*/\1/')
    if [ -n "$CARD_NUM" ]; then
        FOCUSRITE_DEVICE="hw:$CARD_NUM,0"
        log "🎵 Found Focusrite on $FOCUSRITE_DEVICE"
    fi
fi

# Check for HyperX
if arecord -l 2>/dev/null | grep -i "hyperx" >/dev/null; then
    CARD_NUM=$(arecord -l 2>/dev/null | grep -i "hyperx" | head -1 | sed 's/card \([0-9]\).*/\1/')
    if [ -n "$CARD_NUM" ]; then
        HYPERX_DEVICE="hw:$CARD_NUM,0"
        log "🎧 Found HyperX on $HYPERX_DEVICE"
    fi
fi

# Device selection with appropriate timing
if [ -n "$FOCUSRITE_DEVICE" ]; then
    DEVICE="$FOCUSRITE_DEVICE"
    DEVICE_NAME="Focusrite Scarlett"
    INIT_TIME=2.5
    log "🎵 Using Focusrite Scarlett (professional audio interface)"
elif [ -n "$HYPERX_DEVICE" ]; then
    DEVICE="$HYPERX_DEVICE"
    DEVICE_NAME="HyperX Cloud III Wireless"
    INIT_TIME=1.5
    log "🎧 Using HyperX Cloud III Wireless"
else
    DEVICE="default"
    DEVICE_NAME="Default Audio Device"
    INIT_TIME=0.5
    log "🔊 Using default audio device"
fi

# Device initialization with proper timing
log "⏳ Initializing $DEVICE_NAME..."
sleep $INIT_TIME

if [ "$QUIET" = false ]; then
    echo "Ready in:"
    sleep 0.5
    echo "3..."
    sleep 1
    echo "2..."
    sleep 1
    echo "1..."
    sleep 1
    echo "GO! 🔴"
fi

# Play start beep
play_beep "start"
notify "🎤 Listening..."

# Small delay for audio buffer stabilization
sleep 0.3

# Record with extra buffer time and gain boost
RECORD_DURATION=$((DURATION + 1))
if [ "$DEVICE" = "default" ]; then
    timeout $RECORD_DURATION sox -d -r 16000 -c 1 "$AUDIO_FILE" gain 10 2>/dev/null || true
else
    timeout $RECORD_DURATION sox -t alsa "$DEVICE" -r 16000 -c 1 "$AUDIO_FILE" gain 10 2>/dev/null || \
    timeout $RECORD_DURATION sox -d -r 16000 -c 1 "$AUDIO_FILE" gain 10 2>/dev/null || true
fi

# Play stop beep
play_beep "stop"

log "🔊 Used $DEVICE_NAME"

if [ ! -f "$AUDIO_FILE" ]; then
    notify "❌ No audio recorded"
    log "❌ No audio recorded"
    exit 1
fi

notify "⚙️ Transcribing..."
log "🧠 Transcribing with Whisper..."
# Check audio levels first
log "📊 Audio file size: $(ls -lh "$AUDIO_FILE" | awk '{print $5}')"

# Use small model for better accuracy on rambling speech
whisper "$AUDIO_FILE" --model small --language English --output_format txt --output_dir /tmp/ --verbose False --temperature 0.2 --condition_on_previous_text True

# Find the generated text file (whisper adds timestamp to filename)
WHISPER_OUTPUT=$(find /tmp -maxdepth 1 -name "voice_input_*.txt" -newer "$AUDIO_FILE" 2>/dev/null | head -1)

if [ -f "$WHISPER_OUTPUT" ]; then
    # Clean up the text and display
    TRANSCRIBED_TEXT=$(cat "$WHISPER_OUTPUT" | sed 's/^[[:space:]]*//' | sed 's/[[:space:]]*$//')

    # Handle empty transcription
    if [ -z "$TRANSCRIBED_TEXT" ]; then
        notify "No speech detected"
        log "⚠️  No speech detected in recording"
        rm -f "$AUDIO_FILE" "$WHISPER_OUTPUT"
        exit 0
    fi

    log ""
    log "📝 Transcribed text:"
    log "===================="
    log "$TRANSCRIBED_TEXT"
    log "===================="
    log ""

    # Always copy to clipboard as fallback
    if command -v xclip >/dev/null 2>&1; then
        echo -n "$TRANSCRIBED_TEXT" | xclip -selection clipboard
        log "📋 Copied to clipboard!"
    fi

    # Auto-type if requested
    if [ "$AUTO_TYPE" = true ]; then
        sleep "$PREFIX_DELAY"
        xdotool type --clearmodifiers --delay "$KEYSTROKE_DELAY" -- "$TRANSCRIBED_TEXT"
        log "⌨️  Typed into active window"
    fi

    # Notify completion
    notify "✅ Done: ${#TRANSCRIBED_TEXT} chars"

    # Save to a consistent filename for easy access
    echo "$TRANSCRIBED_TEXT" > "$TEXT_FILE"
    log "💾 Saved to: $TEXT_FILE"

    # Clean up audio and whisper's temp file
    rm -f "$AUDIO_FILE" "$WHISPER_OUTPUT"
else
    notify "❌ Transcription failed"
    log "❌ Transcription failed"
    rm -f "$AUDIO_FILE"
    exit 1
fi