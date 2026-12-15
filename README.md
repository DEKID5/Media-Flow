# Media Flow (Qt 6)

Desktop media operator and audience display for Kingdom Hall–style workflows. Built with **C++** and **Qt 6 QML** (no Node.js, Electron, or Python runtime in this tree).

## Build

See [BUILD.md](BUILD.md).

## Features (current Qt port)

- JW Library `userData.db` discovery under `%LOCALAPPDATA%`, inspection via **QSqlDatabase** on a worker thread (temp copy when the live DB is locked).
- Recursive media scan of JW Library package paths and `Videos\JWLibrary`, with optional language suffix filter; import files and scan custom folders into the library.
- **Broadcast state** on `MediaFlow`: program + **preview** buses, transport pause, **midweek/weekend meeting schedule**, **live** toggle, **vcam mode**, **countdown timer**, **room volume + mute**, **BGM** (C++ `QMediaPlayer`), **camera** list with program-to-camera.
- Select the room audio output in **Settings → Audio**; the system default is followed unless a specific device is selected.
- **ffmpeg UDP bridge** (optional `ffmpeg` on PATH or `MEDIAFLOW_FFMPEG`) to feed OBS or other receivers; see [DESIGN.md](DESIGN.md).
- Operator + **audience** window (fullscreen on second screen when present); **Zoom** **Alt+S** on Windows.
- The operator window toggles borderless fullscreen with **F11**; press **Esc** to restore its previous window mode.
- Pre-show readiness checks summarize media scan, missing files, camera/audio availability, and audience display status.
- Search the media library by name, path, or category while retaining existing category and pin filters.
- Save and import versioned meeting profiles with schedules, pinned collections, language, and referenced media paths.
- Track cue readiness and completion in the run of show, with current on-air cue and elapsed time.
- Show an operator-edited announcement overlay on the audience and virtual-camera outputs.
- Find missing media, relink files, or remove stale entries and their schedule/collection references.
- Export an opt-in support report with readiness, device, workbook, and a bounded log excerpt; review it before sharing.

