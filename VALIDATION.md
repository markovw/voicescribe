# Validation

## Unreleased: faster voice detection (branch perf/overlap-diarization)

Community voice clustering now moves its analysis window by 20% instead of 10%,
and Accurate runs voice detection beside Qwen/MOSS recognition instead of after
it. `zsh test.sh` passed with a new pipeline regression for the Accurate voice
timeline. On an M4 Pro with cached models, a synthetic 30-minute clip (the demo
repeated) ran end to end through the `dist/` binary:

- Fast, Parakeet, 2 speakers (Community): 21.6 s before, 12.9 s after.
- Accurate, Qwen3 1.7B, 2 speakers: 68.7 s before, 51.7 s after.
- Fast, Parakeet, detected speakers (Nemotron): 8.5 s before and after.

Text and speaker labels were identical before and after; 3 of 595 and 2 of 652
segments moved boundaries slightly. Community profiles at 10%, 20% and 30% steps
agreed frame for frame; 50% lost 26 s of speech.

Not checked: real recordings with overlapping speech, noisy audio or more than
two speakers, where the coarser step may change clustering.

## Release 2.5.1, build 9

This release fixes the `voicescribe` command. `zsh test.sh` passed with new
regressions for empty or missing option values, `--` and `-`. On a `dist/` build
run through a symlink, those bad arguments exited with status 2, a Parakeet run on
`-- -demo.mp4` exited 0, and SIGINT during an Accurate run exited 130 with no
output file. The link step of `install.sh` (bash) and `build.sh` (zsh) ran against
a temporary home folder: a foreign link and a regular file were kept, an earlier
VoiceScribe link, a dangling link and a missing path were linked, and `~/.local`
as a file printed a warning and exited 0.

Not checked: stopping a real Deepgram upload. A stub recognizer that runs the same
signal-handling code stopped with status 130 and saved nothing.

## Release 2.5.0, build 8

This release adds the `voicescribe` command. `zsh test.sh` passed with a new
regression for argument parsing and output paths. The checks below ran on a
`dist/` build through the `~/.local/bin/voicescribe` link, with
`examples/two-speakers-demo.mp4` as input.

- With the saved Deepgram setting, `-o out/` wrote `two-speakers-demo-transcribed.md` into that folder.
- `--mode fast --model parakeet -o nested/demo.md` created the missing folder and wrote that exact file in 17 seconds.
- SIGINT during an Accurate run exited with status 130. It left no output file and no temporary folder.
- The installed build ran the same Parakeet command from `~/.local/bin` and exited with status 0.

Not checked: the Homebrew `binary` stanza and a recording longer than one minute.

## Release 2.4.0, build 7

This release adds batch transcription with a remembered save folder, the queue view,
and the Done and Settled sidebar sections with browsing during a run. The 2026-11-30
sections below have the details. `zsh test.sh` passed with batch, browsing,
Done/Settled and legacy-library regressions. UI snapshots were checked off-screen.
The user ran a 47-file Deepgram batch on the earlier batch build and checked the
installed sidebar build.

## Release 2.3.0, build 6

This release adds automatic Deepgram language, a failure or stop note that stays
visible, a quit confirmation during a run, a solid toolbar, and faster transcript
scrolling and playback sync. The 2026-11-30 sections below have the details.
`zsh test.sh` passed with new query, preference and failure-note regressions. UI
snapshots were checked. The user checked the installed build and confirmed that
scrolling is smoother.

## Release 2.2.1, build 5

This release fixes the segment highlight after a click on a segment. Playback sync
ignores the player's stale position until the seek lands. When segments from
separate tracks overlap, the clicked segment stays highlighted, then the most
recently started one. `zsh test.sh` passed with a new overlap and seek regression.
The user checked the installed build on a real multi-track transcript and
confirmed the fix.

## Release 2.2.0, build 4

This release moves to a native macOS layout. It has a split view sidebar, a
unified toolbar with title, copy, export, settings and search, and system controls
and colors in light and dark mode. Transcript controls collapse to icons instead
of clipping. The details card has a trailing chevron and toggles on a click
anywhere in its row. Cmd+V pastes media after a finished transcript. The app
remembers the quick-export toggle and format across launches.

`zsh test.sh` passed, including new regressions for paste responder detection and
quick-export preferences. `scripts/snapshot-ui.sh` rendered the empty, setup,
transcript and saved states in dark mode, light mode and the 1000 pt minimum width
from a synthetic isolated library. The snapshots were checked visually. The user
checked the new layout and the quick-export toggle by hand. This release did not
rerun the full checklist in `docs/MANUAL_TESTING.md` or a fresh real transcription.

## Release 2.1.0, build 3

This release drops repeated audio sources in multi-track recordings in Deepgram
and local modes. "One speaker per audio track" is now on by default for multi-track
files. The release also includes the long-file reliability and Accurate speed work
below. `zsh test.sh` passed. `dist/VoiceScribe.app` was built, signed ad hoc and
packaged into `VoiceScribe.dmg`. The user ran the installed build with Deepgram on
a real 3-track meeting recording. The release author ran the same recording live
through the app's cloud path and got 2 sources, 1 redundant track skipped and no
repeats. This release did not rerun the full manual checklist in
`docs/MANUAL_TESTING.md`.

### Long-file reliability and Accurate speed

Verified on 2026-10-30 on an M4 Pro with 24 GB, with an isolated library,
synthetic recordings and cached models. The checks did not touch the installed app
or its history.

- Local extraction now decodes each track once to 16 kHz PCM WAV instead of
  re-encoding AAC. Before the change, a 5-minute synthetic video failed in
  `inspect-audio` with `OSStatus -39`, an AAC end-of-stream error in the engine
  decoder. It now completes, and so does a 60-minute video. Deepgram still
  receives M4A.
- Accurate decodes up to eight Qwen fragments of similar length per batch. It pads
  shorter rows with real neighbouring audio and never with appended silence,
  because 0.2 s of silence already changes Qwen output. WER over three chunkings
  was equivalent. English was 0.20% sequential and 0.24% batched over 2520 words.
  Russian was 9.06% and 8.55% over 1368 words, mostly from number and term
  normalisation such as "два ноль" against "2.0".
- Parakeet no longer joins a word to the number after it. "версии2.0" is now
  "версии 2.0" because Parakeet's standalone space token separates words.
  `verify-attribution` covers this case.
- Timings cover the whole pipeline, including extraction. On a 5-minute English
  file, Accurate with Qwen 1.7B went from 23.3 s to 12.3 s, and Fast with Parakeet
  took 1.9 s. On a 60-minute English file, Fast with Auto took 19.6 s, and
  Accurate with Qwen 1.7B took 116 s with a peak resident memory of 2.5 GB.
- `zsh test.sh` passes, including new PCM export and batched-runner tests.
  `zsh build.sh --no-install` builds and signs `dist/VoiceScribe.app`.

Not verified: real Russian conversations, the Qwen 0.6B model, whose weights were
not cached, and the app UI with this build.

## Release 2.0.0, build 2

This release adds the optional Deepgram cloud mode and the refactored sidebar. The
Deepgram section below has the details. `zsh test.sh` passed.
`dist/VoiceScribe.app` was built, signed ad hoc and packaged into
`VoiceScribe.dmg`. The sidebar layout and the Deepgram mode picker were checked by
hand in the installed build. The release author did not run a live Deepgram
transcription.

## Initial public release 1.0.0, build 1

The release keeps the existing history schema, preference keys, transcript
formats, model policy, source namespaces and track offsets. The source is now split
into domain rules, the transcription use case, infrastructure and SwiftUI layers.
The app shows library read failures, and restoring settings does not rewrite them.

### Automated results

- The release engine and the application build. Ad-hoc signature verification
  passes. The build keeps SwiftPM's native build system for the current toolchain.
- The ordinary `zsh test.sh` passes. It covers engine attribution, Core and export,
  native file drop, AAC end-of-file and channel inspection, and the six Python
  runner tests.
- New repository, preferences, view-model, pipeline and infrastructure suites
  pass. They cover legacy history, atomic writes, a failed Clear, edit and undo,
  request snapshots, progress cleanup, failed models, the Auto-only fallback and
  cancellation of an active process.
- The pipeline suite runs real AVFoundation extraction on the synthetic demo with
  controlled model outputs. It checks separate-source labels, warnings and cleanup.
- A separate smoke run passes the synthetic 31.42-second demo through the complete
  pipeline with real models. Parakeet produces 10 segments and Qwen produces 11.
  The text is nonempty, and timestamps are finite and ordered within each segment.
  These checks do not measure word accuracy or speaker recognition quality. The
  run uses the cached models and runtime and assigns one speaker per container
  track. It never reads or writes the normal transcript history.
- The frozen Python test environment bootstraps without a machine-specific Python
  path. The regular regression suite needs no speech weights.
- The public-file check passes for the source and the built app. It found no
  personal home paths, author addresses or matches for the checked token and key
  patterns. Third-party binary notices and upstream CI paths are unchanged.
- Shell syntax and whitespace checks pass. The app compiles for the macOS 14
  deployment target. Nobody has run it on macOS 14 itself.

### Manual and publication status

Native accessibility checks confirm that the app launches with an empty isolated
library and shows the model and file controls. On 2026-10-17 the user reported
normal operation after manual testing and approved release publication. The
[manual checklist](docs/MANUAL_TESTING.md) is kept for future checks. The
validation build starts with an isolated library and settings. Git excludes
personal recordings, transcripts, runtime caches and historical validation notes.

The public repository is a clean repository with a neutral commit author and no
inherited history. A private archive keeps the prior repository, its history and
old release assets. The initial public release contains only the reviewed source
and newly packaged artifacts. GitHub still shows the hosting account name.

## Deepgram mode

Automated checks passed. The live API is unverified.

Verified on 2026-10-29 on Apple Silicon with the macOS toolchain. `zsh test.sh`
passes in full and prints `Cloud tests passed`. `zsh build.sh --no-install` builds
and signs `dist/VoiceScribe.app`. The app was not launched, and no request went to
Deepgram.

`Tests/CloudTests.swift` uses fakes to cover the request query, response parsing,
offsets, per-source speakers, error messages, routing and key storage. The tests
make no network calls.

Manual checks to run before release:
- Save, replace and remove the API key. Relaunch and confirm that the key persists.
- Transcribe the synthetic demo in Russian and English. Check the speaker labels.
- A wrong key shows a readable 401 message. Offline use shows a connection
  message. Stop cancels the upload.
- A video with several audio tracks keeps per-source timing.
- Ad-hoc signing changes on every build, so macOS may ask once to allow Keychain
  access.
- The app sends stereo in one track as is. Deepgram is assumed to mix the
  channels. This assumption is not verified.

### Deepgram redundant tracks

Automated checks passed. The live API is unverified.

Verified on 2026-11-05. `zsh test.sh` passes in full. When a file has several
audio tracks and "One speaker per audio track" is off, the cloud path now runs the
engine's `inspect-audio` before upload, as local mode does. It drops duplicate
tracks and any track that is a full mix of the others. When the tracks are not
clearly independent, the app combines them into one source, so Deepgram numbers
speakers once for the whole recording. If inspection fails, the app uploads every
track. Stop cancels the inspection. With "One speaker per audio track" on, the app
also drops redundant tracks, but only when each remaining source is a whole
container track. A combined result keeps all tracks.

`Tests/InfrastructureTests.swift` runs the built engine on synthetic microphone,
remote and mix tracks plus a duplicate, and checks that only the two stems remain.
Plan mapping, fallback and cancellation tests use a fake runner.
`Tests/CloudTests.swift` checks that the app never uploads skipped tracks. A
manual check with synthetic AAC tracks at 48 kHz and 96 kbps also dropped the mix.

Manual check: run a real multi-track meeting recording from Zoom or OBS through
Deepgram. Confirm that the speaker list no longer repeats people under extra
"Source N" labels.

Live check on 2026-11-05 with the user's multi-track meeting, which has 3
container tracks, in Deepgram mode. The app skipped the full-mix track and showed
"2 sources · 1 redundant track skipped". Deepgram still splits each remaining
track into 3 clusters. Each track has one dominant voice plus short, sparse
fragments. A text comparison shows these fragments are backchannel or noise, not
echo.

"One speaker per audio track" is on by default for a fresh install. The app keeps
a saved choice. The setting applies only to files with several audio tracks. The
app always diarizes a single-track file in cloud and local modes, and the voice
model and speaker count stay editable.

### Repeated sources in stereo tracks, with a safety net (2026-11-05)

Regression: with "One speaker per audio track" on, the user's recording repeated
every line again. Its three container tracks are stereo, so inspection returns
channel files such as `track-N-channel-0.wav`. The cloud path mapped only mono
tracks back to their container tracks. It rejected the inspection result and
uploaded all three tracks, including the full mix.

Fix: each inspected source records its container track through
`AudioPlan.origin(of:)`, so the mapping holds for stereo channels. Local mode
also inspects with `automatic`. It keeps the result when each source is its own
track and otherwise uses every track as before. After recognition,
`RepeatedSources` drops a source when most of its words repeat other sources at
the same time. The threshold is 50% with at least 30 words. This check runs in
cloud and local modes and renumbers the remaining sources.

Checked on the user's file without network, with recorded uploads and replayed
text:
- With per-track on and off, the app made 2 uploads, `source-0.m4a` and
  `source-1.m4a`, and showed "1 redundant track skipped".
- An earlier duplicated run, replayed through the safety net, drops the mix, which
  has 6889 words with 93% repeated. The stems repeat 3–7% of their words and stay.
- Inspection of the 82-minute file takes about 100 s before upload.

Unverified: a live Deepgram request with this build.

### Paste copied media (2026-11-28)

Cmd+V with an audio or video file copied in Finder loads the file the same way as a
drop or Open file. Text fields such as search and the API key keep normal paste. The
app ignores paste during transcription and while the Clear library dialog is open.
`DropTests` checks that paste picks the first media file from the pasteboard and
ignores non-media files and plain text.

Unverified: a manual Cmd+V check in the installed app.

### Automatic cloud language, visible failures and a solid toolbar (2026-11-30)

Deepgram's language picker has a new Automatic option, which is the default and
sends `detect_language=true`. The stored language key is versioned, so earlier
fixed choices reset to Automatic. A failed or stopped run now leaves a note in the
transcribe card until the next action. Quitting during a run asks for
confirmation. The toolbar has a solid background, so scrolled content no longer
slides under the window controls. `CloudTests` and `StudioTests` cover the query,
the default and the failure note. UI snapshots were checked at 1000 pt and 1320 pt.

Unverified: a real Deepgram run with Automatic and the quit prompt during a live run.

### Faster transcript scrolling and playback sync (2026-11-30)

The playback position moved to a separate `PlaybackClock`. A 10 Hz AVPlayer time
observer feeds it in place of the old 0.4 s timer, so each tick redraws only the
player and the follow logic. Transcript rows take plain values and skip redraws
through `Equatable`. Each row opens the speaker menu through AppKit instead of
its own SwiftUI `Menu`. Follow Playback animates only short steps. It jumps
straight to distant segments, because animated long jumps overshoot in the lazy
row list. Tests and UI snapshots pass.

Unverified: fast scrolling and Follow Playback on a long real transcript.

### Batch transcription and save folder (2026-11-30)

Choose Files and drop accept several files or a folder. For a folder, the app takes
the top-level media files in Finder name order. It transcribes each file in turn
with the current engine and saves it automatically as
`<name>-transcribed.<format>`. It skips files whose transcript already exists in
the destination. Failures are listed and do not stop the queue. Stop ends the
batch. During a batch, a compact queue list shows done, current, waiting and failed
files with an overall progress bar. The Automatic saving setting under Advanced
sets a remembered save folder. The default folder is next to the source. `StudioTests` covers
ordering, skipping, failures and the folder preference. UI snapshots were checked.

Unverified: a real multi-file Deepgram batch.

### Done and Settled sidebar with browsing during a batch (2026-11-30)

The sidebar no longer locks while a transcription runs. New transcripts land in
Done with `settled: false` until the user settles them from the toolbar, the
context menu or Settle All. Settled is pinned at the bottom under the running job
and expands in place. Older libraries have no `settled` field and load as
settled. The running job is pinned at the bottom and shows the file, stage, batch
position and a Stop item in its menu. Opening another transcript keeps the queue
running behind it without replacing the window, and the pinned row returns to the
queue. The opaque footer stops list rows from showing through the privacy label.
`StudioTests` and `RepositoryTests` cover browsing mid-batch, Done and Settled
persistence and the legacy library. Snapshots include the new `browse` state. The
snapshot script now launches the app with `open -g -n` off-screen, without focus
or a Dock icon.

Unverified: a real long Deepgram batch while the user browses and edits another
transcript.
