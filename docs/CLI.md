# Command-line guide for agents

`voicescribe transcribe` turns one audio or video file into a transcript file.

```sh
voicescribe transcribe <input> -o <output.md> --mode fast --model parakeet -q
```

The command prints only the absolute path of the saved file on stdout. Progress and errors go to stderr. The exit status is 0 when the file is saved, 1 when transcription fails, 2 for invalid arguments and 130 when the run is stopped. Run one file at a time.

## Options

| Option | Values | Behavior |
| --- | --- | --- |
| `-o PATH` | file or folder | The command writes a file path exactly and replaces an existing file. It treats an existing folder, or a path that ends in `/`, as a folder and saves `<name>-transcribed.md` there. A second transcript of the same source gets `-2` instead of overwriting. Without `-o`, the file goes to the app's save folder or the source's folder. |
| `-f FORMAT` | `md` `txt` `srt` `vtt` `json` | The default is `md`, or the extension of the `-o` file. |
| `--mode` | `fast` `accurate` `deepgram` | `fast` and `accurate` run on this Mac. `deepgram` uploads the audio to Deepgram. Always pass a mode. |
| `--model` | `auto` `parakeet` `qwen-small` `qwen` `moss` | The model for `fast` and `accurate`. `deepgram` ignores it. |
| `--speakers N` | 0 to 10 | The number of speakers when you know it. 0 detects them. |
| `--language` | `auto` `en` `ru` `multi` | The language for `deepgram`. The local models ignore it. |
| `--vocabulary TEXT` | text | Names and terms the model should prefer. |
| `-q` | | Turns off progress output. |
| `--` | | Ends the options. Put it last, right before a file whose name starts with `-`. |

Options you leave out take the values saved in the VoiceScribe app.

## Choosing a model

- For clear English, use `--mode fast --model parakeet`. It is the fastest model.
- For noisy audio, accents or other languages, use `--mode accurate --model qwen`.
- If you are unsure, use `--mode fast --model auto`. The app measures the audio and picks a model.
- `moss` is experimental. It is for overlapping speech.

## Markdown output

The file starts with a `# <title>` heading, a `Duration:` line and a `## Speakers` list. The `## Transcript` section follows. Each speaker turn has a heading such as `### 00:00:04.160–00:00:07.200 · Speaker 1 [Speaker 1]`, and its text is quoted with `>`.
