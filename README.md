# VoiceScribe

Local audio and video transcription with speaker diarization.

- Runs on Apple Silicon Macs with macOS 14 or later.
- Fast mode picks the model automatically. Accurate mode lets you choose it.
- Models are Parakeet, Qwen3 ASR and an experimental MOSS model.
- Handles mixed and separate audio tracks and exports text and subtitles.

## Installation

Download the DMG from [Releases](../../releases) and drag the app into Applications. The app is ad-hoc signed and not notarized by Apple.

Models download on first use. Fast and Accurate modes run locally on your Mac.

Deepgram mode is optional. Choose **Deepgram**, open the model menu and paste your
API key. The app stores the key in the macOS Keychain. It uploads only the
extracted audio track to Deepgram Nova-3, with speaker labels on and Russian,
English or mixed language. Deepgram bills usage to your account. The app sends
vocabulary terms as Deepgram keyterms.

## Command line

The installer and `zsh build.sh` link `~/.local/bin/voicescribe` to the app, so
scripts and agents can transcribe without the window:

```sh
voicescribe transcribe ~/Inbox/talk.mov -o ~/Notes/talk.md
voicescribe transcribe talk.mov -o ~/Notes/ --mode accurate --speakers 2
```

The command prints the saved file path on stdout and progress on stderr. It
exits 0 on success, 1 on failure, 2 on bad arguments and 130 when stopped. Unset
options use the app's saved settings, so pass `--mode fast` or `--mode accurate`
to keep audio on the Mac when the app is set to Deepgram. An existing folder or a
path ending in `/` gets `<name>-transcribed.md` without overwriting. Any other
path is the exact output file. `voicescribe --help` lists every option; [docs/CLI.md](docs/CLI.md) is a short guide to hand an agent.

## Development

```sh
zsh build.sh               # build and install; quit the app first
zsh build.sh --no-install  # build without replacing an installed app
zsh test.sh                # regression tests
zsh package-dmg.sh         # create a DMG
```

[Validation](VALIDATION.md) · [Model research](docs/research/transcription-models-2026-10-04.md) · [Licenses](Licenses/ATTRIBUTIONS.md)

Tests use temporary storage and synthetic media. On the first run, the bundled `uv`
prepares a frozen Python test environment with NumPy and SoundFile. Tests need no
speech weights. Set `VOICESCRIBE_TEST_PYTHON` to use an existing compatible
interpreter instead.

## Architecture

SwiftUI views bind to the main-actor `Studio` view model. `Studio` calls
`TranscriptionServicing` for transcription, `TranscriptRepository` for persistence
and `PreferencesStoring` for settings. `AppDependencies` connects the production
adapters. Tests inject isolated storage and controlled services.

The transcription pipeline runs track extraction, model selection, recognition
and assembly for one operation. Process execution, AVFoundation export and the
Python runtime each have their own adapter. Domain types do not import SwiftUI or
AVFoundation. The app still reads version 1 history and preference keys.

An optional smoke test runs the real models. After a build,
`zsh scripts/smoke-local-models.sh` runs the cached Parakeet and Qwen weights in
the installed runtime on the synthetic demo. The runtime files must match the
candidate build. The script never opens history.

See [architecture](docs/ARCHITECTURE.md) and [manual validation](docs/MANUAL_TESTING.md).
