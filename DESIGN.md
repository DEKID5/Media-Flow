# Design (Qt 6)

## Architecture

1. **QML** (`qml/`) — `ApplicationWindow` operator shell (`Main.qml`/`OperatorDashboard.qml`), a dynamically-created audience `Window` (`AudienceWindow.qml`), and a hidden off-screen `Window` used as the Zoom virtual-camera render source (`VirtualCameraWindow.qml`).
2. **`BroadcastController`** (`src/BroadcastController.*`) — registered as the `MediaFlowBackend` singleton: `Q_PROPERTY`s for UI binding, `Q_INVOKABLE` slots for actions, owns `MediaLibraryModel`, `MeetingScheduleModel`, `CameraDeviceModel`, `BroadcastEngine`, and `VirtualCameraManager`.
3. **Workers** — `MediaExtractor` (recursive JW Library filesystem scan + `QFileSystemWatcher`, background thread via `QtConcurrent`), `MediaThumbnailManager` (thumbnail generation, `QThreadPool` + a dedicated `QMediaPlayer`-based native fallback when `ffmpeg` isn't on `PATH`).
4. **Dual display** — the audience `QQuickWindow` is created dynamically, assigned to `QGuiApplication::screens().at(1)` when a second screen exists, then `showFullScreen()`; falls back to a normal window on a single-screen setup.

## Data paths (Windows)

JW Library UWP packages under `%LOCALAPPDATA%\Packages\…\LocalState`, plus `Videos\JWLibrary`.

## Operator / audience sync

All three windows (operator, audience, Zoom output) bind to the same `MediaFlowBackend` singleton and its `BroadcastEngine`: `Q_PROPERTY` values (program/preview asset, pause state, meeting schedule, vcam state, etc.) update every UI without a separate IPC channel.

## Audio routing

Exactly one player is ever audible at a time: the operator's PREVIEW/LIVE monitors (`MonitorView.qml`) are always muted (video confidence only); the **audience window** is the sole audio output, with its volume bound directly to the room **master volume**/**mute** controls. Background music auto-pauses whenever a program (video/audio) asset goes live, and stays paused until the operator resumes it, so it never plays under program audio.

## Zoom virtual camera

`VirtualCameraManager` captures `VirtualCameraWindow.qml`'s rendered frames (`QQuickWindow::afterRendering` → async PBO readback → RGBA→NV12 conversion) and feeds them directly into OBS Studio's own virtual-camera shared-memory queue via `ObsVirtualCamWriter`, a from-source port of `obs-studio`'s `plugins/win-dshow/shared-memory-queue.c` producer protocol. Installing OBS Studio once registers its "OBS Virtual Camera" driver; OBS Studio itself never needs to run — MediaFlow is its own producer. See [BUILD.md](BUILD.md) for details. `VirtualCameraWindow.qml` shows the live camera feed when nothing (or a camera "input" asset) is the program, and switches to the program video/image otherwise — matching what the audience actually sees.

## Zoom hotkey

Windows-only code in `zoomhotkey_win.cpp` locates a Zoom process window and synthesizes **Alt+S** with `SendInput`.

## Operator workflows

- **Readiness and diagnostics** — pre-show checks report scan completion, missing media, camera/audio availability, and audience display status. Support reports are saved only after operator confirmation and include at most 300 log lines / 1 MiB of log data; review local paths before sharing.
- **Meeting profiles** — versioned `.mfprofile` JSON files carry schedules, pinned collections, language, and media references, not media contents or venue-specific device settings. Import remaps media references to local library entries and reports unavailable paths.
- **Run of show** — cue-ready and complete states persist with schedule entries; `BroadcastEngine` take/cut signals drive current on-air cue tracking.
- **Audience graphics** — the shared announcement overlay is bound to the controller and rendered by both the audience and virtual-camera windows.
- **Media repair and search** — library search composes with existing filters. Relinking updates indexes and thumbnails; removal clears schedule and pinned-collection references before deleting the library entry.
