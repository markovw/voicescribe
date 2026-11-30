# Changelog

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
