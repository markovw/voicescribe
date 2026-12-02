# voicescribe CLI (for agents)

Transcribe one audio or video file on this Mac and save the transcript.

```sh
voicescribe transcribe <input> -o <output.md> --mode fast --model parakeet -q
```

- stdout: the absolute path of the saved file, nothing else.
- stderr: progress and errors.
- Exit codes: 0 saved, 1 failed, 2 bad arguments, 130 stopped.
- Run one file at a time. `parakeet` is the fastest model; `qwen` is slower but more accurate.

## Options

| Option | Values | Notes |
| --- | --- | --- |
| `-o PATH` | file or folder | A file path is written exactly and replaced if it exists. An existing folder or a path ending in `/` gets `<name>-transcribed.md`, with `-2` and so on added instead of overwriting. If you leave it out, the app's save folder is used, or the folder of the source. |
| `-f FORMAT` | `md` `txt` `srt` `vtt` `json` | Default `md`, or the extension of the `-o` file. |
| `--mode` | `fast` `accurate` `cloud` | `fast` and `accurate` run locally. `cloud` uploads the audio to Deepgram. Always set this option. |
| `--model` | `automatic` `parakeet` `qwenSmall` `qwen` `moss` | Applies to the local modes and is ignored with `cloud`. |
| `--speakers N` | `0`–`10` | Use it when you know the speaker count. `0` means automatic. |
| `--language` | `auto` `en` `ru` `multi` | Applies to `cloud` only. |
| `--vocabulary TEXT` | free text | Names and terms the model should prefer. |
| `-q` | | Turns off progress output. |

Any option you don't set takes the value saved in the VoiceScribe app.

## Choosing a model

- English, clean audio: `--mode fast --model parakeet`. This is the fastest.
- Hard audio, accents, or other languages: `--mode accurate --model qwen`.
- Unsure: `--mode fast --model automatic`. The app analyses the audio and picks a model.
- `moss` is experimental and meant for overlapping speech.

## Markdown output

The file starts with `# <title>`, a `Duration:` line and a `## Speakers` list. A `## Transcript` section follows, with one `### HH:MM:SS.mmm–HH:MM:SS.mmm · Speaker N [Speaker N]` heading per turn and the text quoted with `>`.
