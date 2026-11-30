#!/bin/zsh
# Capture the main window in fixed states with a synthetic, isolated library.
# Usage: zsh scripts/snapshot-ui.sh [output-dir] [app]
# Needs Screen Recording permission for the terminal. Does not touch a running
# VoiceScribe or the user's library: it starts its own process and stops only that.
# The window opens off-screen without a Dock icon or focus, so it never covers other work.
set -euo pipefail
ROOT="${0:A:h:h}"
OUT="${1:-$ROOT/work/ui-snapshots}"
APP="${2:-/Applications/VoiceScribe.app}"
SOURCE="$ROOT/examples/two-speakers-demo.mp4"
LIBRARY=$(mktemp -d "${TMPDIR:-/tmp}/voicescribe-ui.XXXXXX")
trap 'rm -rf "$LIBRARY"' EXIT
mkdir -p "$OUT"

python3 - "$LIBRARY/history.json" "$SOURCE" <<'PY'
import json, sys, uuid
path, source = sys.argv[1], sys.argv[2]
lines = [("Speaker 1", "Thanks for joining. Let's go through the plan for the next release."),
         ("Speaker 2", "Sure. The import flow is done, and paste now works after a transcript."),
         ("Speaker 1", "Great. What about the layout changes we discussed last week?"),
         ("Speaker 2", "The sidebar and toolbar follow the system style, and the saved state sits on top."),
         ("Unknown", "Background noise and a short overlap here."),
         ("Speaker 1", "Perfect, let's review it on a real recording tomorrow.")]
segments = [{"id": str(uuid.uuid4()).upper(), "start": i * 6.0, "end": i * 6.0 + 5.5, "text": t,
             "speaker": sp, "needsReview": i == 4} for i, (sp, t) in enumerate(lines)]
doc = {"id": str(uuid.uuid4()).upper(), "title": "weekly-sync", "sourcePath": source, "created": 786000000,
       "duration": 36.0, "segments": segments, "names": {"Speaker 1": "Anna", "Speaker 2": "Mark"},
       "processingDuration": 79, "modelSummary": "Deepgram Nova-3 · Russian", "settled": False}
older = dict(doc, id=str(uuid.uuid4()).upper(), title="intro-call", created=785990000, settled=True)
json.dump([doc, older], open(path, "w"))
PY

window_id() {
  swift -e '
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
let w = list.first { ($0[kCGWindowOwnerPID as String] as? Int) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
    && (($0[kCGWindowBounds as String] as? [String: Double])?["Height"] ?? 0) > 300 }
print(w?[kCGWindowNumber as String] as? Int ?? "")' "$1"
}

capture() { # state appearance [width]
  local state=$1 appearance=$2 width=${3:-1320} args=(-sidebarSettledOpen YES)
  [[ $appearance == light ]] && args+=(-NSRequiresAquaSystemAppearance YES)
  # `open -g -n` starts a separate instance without activating it, so focus stays put.
  local before=" $(pgrep -x VoiceScribe | tr '\n' ' ') " pid="" id=""
  open -g -n --env VOICESCRIBE_LIBRARY_DIR="$LIBRARY" --env VOICESCRIBE_UI_STATE="$state" \
    --env VOICESCRIBE_UI_SOURCE="$SOURCE" --env VOICESCRIBE_UI_WIDTH="$width" "${APP:A}" --args "${args[@]}"
  for _ in {1..30}; do
    for p in $(pgrep -x VoiceScribe); do [[ $before == *" $p "* ]] || pid=$p; done
    [[ -n $pid ]] && break; sleep 0.2
  done
  [[ -n $pid ]] || { echo "Could not start $state ($appearance)" >&2; return; }
  for _ in {1..30}; do id=$(window_id $pid); [[ -n $id ]] && break; sleep 0.3; done
  sleep 1.5
  if [[ -n $id ]]; then screencapture -x -o -l"$id" "$OUT/$state-$appearance-$width.png"; echo "$OUT/$state-$appearance-$width.png"
  else echo "No window for $state ($appearance)" >&2; fi
  kill $pid 2>/dev/null; while kill -0 $pid 2>/dev/null; do sleep 0.1; done
}

# Default size, then the minimum window width to catch clipped or overflowing controls.
for state in empty setup document saved batch browse; do capture $state dark; done
capture document light
for state in setup document saved batch browse; do capture $state dark 1000; done
