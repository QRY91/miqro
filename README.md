# miqro 🎤

Local voice-to-text for hands-free prompting. Speak, it transcribes on
your machine with whisper.cpp, and either copies the text to the
clipboard or types it straight into the focused window — which is how
it feeds Claude Code from a global hotkey.

No cloud, no accounts. Two scripts, one optional server.

## How it works (the current rig)

```
hotkey → miqro-claude → voice_prompt_client.sh → whisper-server (:7777) → xdotool types it
```

- **`voice_prompt_client.sh`** — the daily driver. Records with `sox`
  using voice-activity detection (stops after 1.5 s of silence, max 60 s),
  POSTs the audio to a persistent **whisper-server** at
  `http://127.0.0.1:7777/inference`, then copies the text (`xclip`)
  or types it into the active window (`xdotool`). Optional beep
  (`paplay`) at start/stop. Fast because the model stays loaded.
- **`miqro-claude`** — a 12-line wrapper that runs the client with the
  flags tuned for Claude Code: `--auto-type --delay 12 --prefix-delay
  0.3 --beep --quiet`. Bind it to a global hotkey and talk.
- **`voice_prompt.sh`** — the original standalone script (fixed-duration
  recording, loads whisper per call). Slower; kept as the
  no-server fallback. Same flags.

```
voice_prompt_client.sh [options]
  -t, --auto-type        type transcribed text into the active window
  --delay <ms>           keystroke delay (default 12)
  --prefix-delay <sec>   delay before typing starts (default 0.3)
  --beep                 audio feedback on start/stop
  -q, --quiet            no terminal output (for hotkey use)
  --max-duration <sec>   recording cap (default 60)
  --silence <sec>        silence that ends the recording (default 1.5)
  --threshold <pct>      silence volume threshold (default 1%)
```

`WHISPER_SERVER` env var overrides the server URL.

## Requirements

`sox`, `curl`, `xclip`, `xdotool` (X11), `paplay` for the beep, and a
running whisper.cpp `whisper-server` for the client path (the standalone
script needs `whisper-cli` and a model instead). A decent microphone
matters more than anything else.

## Status

Used daily, maintained rarely. `web/` is an old Astro landing page;
`ORIGIN_STORY.md` is how this started (June 2025: built a working tool,
promptly lost the conversation that built it — the context-loss problem
the rest of the tool family exists to solve).
