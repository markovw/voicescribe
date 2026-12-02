# Changelog

## 2.5.1

- Ctrl-C now stops a `voicescribe` Deepgram run right away; before, the upload finished and the transcript was saved anyway.
- A missing option value (`-o ""`, `-o -q`) is reported as an error instead of writing to the current folder or a file named `-q`. `--` marks the end of options, for files whose names start with `-`.
- The installer no longer replaces a `~/.local/bin/voicescribe` link that points to another program, and a failure to create the link no longer fails the install.

## 2.5.0

- New `voicescribe transcribe <file>` command. It transcribes without the window and saves Markdown, plain text, subtitles or JSON to a file or folder you choose. Scripts and agents can call it.
- The installer and `build.sh` link the command to `~/.local/bin/voicescribe`.

## 2.4.0

- Transcribe several files or a whole folder at once: each file is saved automatically, already transcribed files are skipped, and failures do not stop the queue.
- Automatic saves can go to a remembered folder (Advanced → Automatic saving).
- The sidebar stays usable during a transcription: scroll it and open finished transcripts while the queue keeps running.
- New transcripts land in Done until you settle them (toolbar, context menu or Settle All); Settled is pinned at the bottom and expands in place.
- The running transcription is pinned in the sidebar with its file, stage and queue position; click it to return to the queue.
- The privacy note at the bottom of the sidebar no longer overlaps the list.

## 2.3.0

- Deepgram language picker has Automatic (now the default): the cloud detects the recording's language.
- A failed or stopped transcription leaves a note in the transcribe card saying nothing was saved, instead of disappearing silently.
- Quitting during a transcription asks for confirmation.
- The toolbar keeps a solid background, so scrolled content no longer slides under the window controls.
- Faster, smoother transcript scrolling on long recordings; the highlighted segment follows the video more closely and Follow Playback no longer overshoots.

## 2.2.1

- Clicking a segment highlights that segment right away; the highlight no longer jumps back or lands on the segment above while the video seeks.
- Overlapping segments from separate audio tracks keep the clicked one highlighted, then follow the most recently started one.

## 2.2.0

- Native macOS layout: sidebar, unified toolbar with Copy, Export, Settings and search, system controls and colors, light and dark appearance.
- Transcript controls shrink to icons on narrow windows instead of clipping or overflowing.
- Paste a copied audio or video file with Cmd+V right after finishing a transcript (previously ignored).
- Quick export ("Transcribe and save on drop") and its format are remembered across launches.
- The saved-file notice sits above the transcript; the processing details card opens with a click anywhere on it.

## 2.1.0

- Repeated audio sources in multi-track recordings are detected and skipped (Deepgram and local).
- "One speaker per audio track" is on by default for multi-track files.
- Local mode: long files no longer fail on AAC end-of-stream; Accurate (Qwen) is about twice as fast.
