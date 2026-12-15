#pragma once

#include <QObject>
#include <QHash>
#include <QMap>
#include <QPointer>
#include <QSet>
#include <QQmlApplicationEngine>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <QVariant>
#include <QAudioOutput>
#include <QAudioDevice>
#include <QCameraDevice>
#include <QMediaPlayer>

#include "MediaLibraryModel.h"
#include "MeetingScheduleModel.h"
#include "CameraDeviceModel.h"
#include "BroadcastEngine.h"
#include "StagedMediaProxyModel.h"
#include "MediaAsset.h"
#include "VirtualCameraManager.h"
#include "PinnedFolderModel.h"
#include "AppUpdater.h"
#include "BgmStore.h"

class MediaExtractor;
class MediaThumbnailManager;
enum class MediaType;
class QMediaDevices;
class QQuickWindow;
class WorkbookManager;

/**
 * @brief The BroadcastController class acts as the central bridge between C++ and QML.
 * Owns all models, the broadcast engine, BGM player, and timer system.
 */
class BroadcastController final : public QObject
{
    Q_OBJECT

    // --- Models ---
    Q_PROPERTY(MediaLibraryModel *mediaLibrary READ mediaLibrary CONSTANT)
    Q_PROPERTY(MeetingScheduleModel *meetingSchedule READ meetingSchedule CONSTANT)
    Q_PROPERTY(CameraDeviceModel *cameraDevices READ cameraDevices CONSTANT)
    Q_PROPERTY(BroadcastEngine *broadcastEngine READ broadcastEngine CONSTANT)
    Q_PROPERTY(QCameraDevice programCameraDevice READ programCameraDevice WRITE setProgramCameraDevice NOTIFY programCameraDeviceChanged)
    Q_PROPERTY(QAudioDevice roomAudioOutputDevice READ roomAudioOutputDevice NOTIFY audioOutputDeviceChanged)
    Q_PROPERTY(QVariantList audioOutputDevices READ audioOutputDevices NOTIFY audioOutputDevicesChanged)
    Q_PROPERTY(QString audioOutputDeviceId READ audioOutputDeviceId NOTIFY audioOutputDeviceChanged)

    // --- State Properties ---
    Q_PROPERTY(QString selectedSegmentId READ selectedSegmentId WRITE selectSegment NOTIFY selectedSegmentIdChanged)
    Q_PROPERTY(QString meetingType READ meetingType WRITE setMeetingTypeStr NOTIFY meetingTypeChanged)
    Q_PROPERTY(QVariantMap currentLanguage READ currentLanguage WRITE setCurrentLanguage NOTIFY currentLanguageChanged)
    Q_PROPERTY(QString currentLanguageCode READ currentLanguageCode WRITE setCurrentLanguageCode NOTIFY currentLanguageCodeChanged)
    Q_PROPERTY(int masterVolume READ masterVolume WRITE setMasterVolume NOTIFY masterVolumeChanged)
    Q_PROPERTY(bool mixerMuted READ mixerMuted WRITE setMixerMuted NOTIFY mixerMutedChanged)
    Q_PROPERTY(bool isMeetingLive READ isMeetingLive WRITE setMeetingLive NOTIFY isMeetingLiveChanged)
    Q_PROPERTY(bool vcamEnabled READ vcamEnabled NOTIFY vcamEnabledChanged)
    // Webcam fallback is used by Zoom when no non-audio program asset is live.
    Q_PROPERTY(bool webcamFallbackEnabled READ webcamFallbackEnabled WRITE setWebcamFallbackEnabled NOTIFY webcamFallbackEnabledChanged)
    // Action-to-shortcut map for the operator’s custom key bindings.
    Q_PROPERTY(QVariantMap shortcutKeys READ shortcutKeys NOTIFY shortcutKeysChanged)
    Q_PROPERTY(bool feedExtended READ feedExtended NOTIFY feedExtendedChanged)
    Q_PROPERTY(bool hasSecondaryScreen READ hasSecondaryScreen NOTIFY hasSecondaryScreenChanged)
    Q_PROPERTY(QString scanStatus READ scanStatus NOTIFY scanStatusChanged)
    // Set after the initial media scan so the splash can wait for the library to settle.
    Q_PROPERTY(bool initialScanComplete READ initialScanComplete NOTIFY initialScanCompleteChanged)

    // --- Settings ---
    // -1 means auto-pick the best screen.
    Q_PROPERTY(int extendedFeedScreenIndex READ extendedFeedScreenIndex WRITE setExtendedFeedScreenIndex NOTIFY extendedFeedScreenIndexChanged)
    // The full-screen timer can live on a different screen than the extended feed.
    Q_PROPERTY(int timerScreenIndex READ timerScreenIndex WRITE setTimerScreenIndex NOTIFY timerScreenIndexChanged)
    Q_PROPERTY(bool bgmUseCustomFolder READ bgmUseCustomFolder WRITE setBgmUseCustomFolder NOTIFY bgmSettingsChanged)
    Q_PROPERTY(QString bgmCustomFolder READ bgmCustomFolder NOTIFY bgmSettingsChanged)
    // Standby background shown on the extended feed and Zoom webcam output.
    Q_PROPERTY(QString extendedFeedBackgroundPath READ extendedFeedBackgroundPath NOTIFY extendedFeedBackgroundChanged)
    Q_PROPERTY(QString extendedFeedBackgroundType READ extendedFeedBackgroundType NOTIFY extendedFeedBackgroundChanged)
    Q_PROPERTY(QString announcementTitle READ announcementTitle WRITE setAnnouncementTitle NOTIFY announcementChanged)
    Q_PROPERTY(QString announcementText READ announcementText WRITE setAnnouncementText NOTIFY announcementChanged)
    Q_PROPERTY(bool announcementVisible READ announcementVisible WRITE setAnnouncementVisible NOTIFY announcementChanged)
    Q_PROPERTY(QString workbookStatus READ workbookStatus NOTIFY workbookStatusChanged)
    Q_PROPERTY(bool previewPlaylistActive READ previewPlaylistActive NOTIFY previewPlaylistChanged)
    Q_PROPERTY(QString previewPlaylistFolderName READ previewPlaylistFolderName NOTIFY previewPlaylistChanged)
    // Live playlist advances straight into the program feed instead of preview.
    Q_PROPERTY(bool livePlaylistActive READ livePlaylistActive NOTIFY livePlaylistChanged)
    Q_PROPERTY(QString livePlaylistFolderName READ livePlaylistFolderName NOTIFY livePlaylistChanged)

    // --- Legacy Timer System Removed ---

    // --- BGM System ---
    Q_PROPERTY(QString bgmPath READ bgmPath NOTIFY bgmChanged)
    Q_PROPERTY(QString bgmCoverArt READ bgmCoverArt NOTIFY bgmChanged)
    Q_PROPERTY(bool isPlayingBgm READ isPlayingBgm NOTIFY bgmChanged)
    Q_PROPERTY(QString bgmTrackName READ bgmTrackName NOTIFY bgmChanged)
    Q_PROPERTY(int bgmCount READ bgmCount NOTIFY bgmChanged)
    Q_PROPERTY(bool bgmShuffle READ bgmShuffle WRITE setBgmShuffle NOTIFY bgmShuffleChanged)
    Q_PROPERTY(int bgmPositionMs READ bgmPositionMs NOTIFY bgmPositionChanged)
    Q_PROPERTY(int bgmDurationMs READ bgmDurationMs NOTIFY bgmDurationChanged)
    Q_PROPERTY(int bgmIndex READ bgmIndex NOTIFY bgmChanged)
    Q_PROPERTY(qreal bgmVolume READ bgmVolume WRITE setBgmVolume NOTIFY bgmVolumeChanged)
    Q_PROPERTY(int bgmRepeatMode READ bgmRepeatMode WRITE setBgmRepeatMode NOTIFY bgmRepeatModeChanged)
    Q_PROPERTY(QVariantList bgmPlaylistTracks READ bgmPlaylistTracks NOTIFY bgmPlaylistTracksChanged)
    Q_PROPERTY(QVariantList bgmLibraryTracks READ bgmLibraryTracks NOTIFY bgmLibraryChanged)
    Q_PROPERTY(QStringList bgmPlaylistNames READ bgmPlaylistNames NOTIFY bgmLibraryChanged)
    Q_PROPERTY(QString currentBgmPlaylistName READ currentBgmPlaylistName NOTIFY bgmLibraryChanged)
    Q_PROPERTY(QSortFilterProxyModel* stagedMediaProxy READ stagedMediaProxy CONSTANT)
    Q_PROPERTY(PinnedFolderModel* pinnedFolders READ pinnedFolders CONSTANT)
    Q_PROPERTY(AppUpdater* updater READ updater CONSTANT)

public:
    explicit BroadcastController(QQmlApplicationEngine *engine, QObject *parent = nullptr);
    ~BroadcastController() override;

    // Getters
    MediaLibraryModel *mediaLibrary() const { return m_libraryModel; }
    MeetingScheduleModel *meetingSchedule() const { return m_meetingModel; }
    CameraDeviceModel *cameraDevices() const { return m_cameraModel; }
    BroadcastEngine *broadcastEngine() const { return m_broadcastEngine; }
    QSortFilterProxyModel *stagedMediaProxy() const { return m_filterProxy; }
    PinnedFolderModel *pinnedFolders() const { return m_pinnedFolders; }
    AppUpdater *updater() const { return m_updater; }
    QCameraDevice programCameraDevice() const { return m_programCameraDevice; }
    QAudioDevice roomAudioOutputDevice() const { return m_roomAudioOutputDevice; }
    QVariantList audioOutputDevices() const;
    QString audioOutputDeviceId() const { return m_audioOutputDeviceId; }

    QString selectedSegmentId() const { return m_selectedSegmentId; }
    QString meetingType() const { return m_meetingType; }
    QVariantMap currentLanguage() const;
    Q_INVOKABLE void setCurrentLanguage(const QVariantMap &language);
    QString currentLanguageCode() const { return m_languageCode; }
    Q_INVOKABLE void setCurrentLanguageCode(const QString &lang);
    int masterVolume() const { return m_masterVolume; }
    bool mixerMuted() const { return m_mixerMuted; }
    bool isMeetingLive() const { return m_isMeetingLive; }
    bool vcamEnabled() const { return m_vcamEnabled; }
    bool webcamFallbackEnabled() const { return m_webcamFallbackEnabled; }
    void setWebcamFallbackEnabled(bool enabled);
    QVariantMap shortcutKeys() const { return m_shortcutKeys; }
    // Empty keySequence unbinds the action. If another action already owns
    // the requested key, that action is unbound first so no two actions can
    // ever share the same key (a Shortcut with a duplicate sequence would
    // fire both, ambiguously).
    Q_INVOKABLE void setShortcutKey(const QString &action, const QString &keySequence);
    Q_INVOKABLE void resetShortcutKeys();
    static QVariantMap defaultShortcutKeys();
    bool feedExtended() const { return m_feedExtended; }
    bool hasSecondaryScreen() const;
    QString scanStatus() const { return m_scanStatus; }
    bool initialScanComplete() const { return m_initialScanComplete; }

    int extendedFeedScreenIndex() const { return m_extendedFeedScreenIndex; }
    void setExtendedFeedScreenIndex(int index);
    int timerScreenIndex() const { return m_timerScreenIndex; }
    void setTimerScreenIndex(int index);
    Q_INVOKABLE void setTimerFullScreenActive(bool active);
    bool bgmUseCustomFolder() const { return m_bgmUseCustomFolder; }
    void setBgmUseCustomFolder(bool enabled);
    QString bgmCustomFolder() const { return m_bgmCustomFolder; }
    Q_INVOKABLE void browseBgmFolder();
    Q_INVOKABLE QVariantList availableScreens() const;
    Q_INVOKABLE void addCustomLanguage(const QString &name, const QString &code);
    Q_INVOKABLE void removeCustomLanguage(const QString &code);

    QString extendedFeedBackgroundPath() const { return m_extendedFeedBackgroundPath; }
    QString extendedFeedBackgroundType() const { return m_extendedFeedBackgroundType; }
    QString announcementTitle() const { return m_announcementTitle; }
    QString announcementText() const { return m_announcementText; }
    bool announcementVisible() const { return m_announcementVisible; }
    void setAnnouncementTitle(const QString &title);
    void setAnnouncementText(const QString &text);
    void setAnnouncementVisible(bool visible);
    Q_INVOKABLE void browseExtendedFeedBackground();
    Q_INVOKABLE void clearExtendedFeedBackground();

    QString workbookStatus() const;
    Q_INVOKABLE void refreshWorkbook();

    // Returns a QVariantMap with keys:
    //   "logTail"         – last N lines of app_log.txt as a single string
    //   "logPath"         – absolute path to the log file
    //   "audioOutputs"    – QVariantList of {id, label, isDefault, isCurrent}
    //   "currentDeviceId" – the saved m_audioOutputDeviceId (empty = "System default")
    //   "appVersion"      – MEDIAFLOW_VERSION string
    //   "platform"        – OS description string
    Q_INVOKABLE QVariantMap diagnostics(int logLines = 200) const;
    Q_INVOKABLE QVariantMap runReadinessCheck() const;
    Q_INVOKABLE QVariantMap saveSupportReport();
    Q_INVOKABLE QVariantMap exportMeetingProfile();
    Q_INVOKABLE QVariantMap importMeetingProfile();

    bool previewPlaylistActive() const { return !m_previewPlaylistIds.isEmpty(); }
    QString previewPlaylistFolderName() const { return m_previewPlaylistFolderName; }
    bool livePlaylistActive() const { return !m_livePlaylistIds.isEmpty(); }
    QString livePlaylistFolderName() const { return m_livePlaylistFolderName; }
    // Weeks found across every locally downloaded mwb/w publication, for the
    // week-picker dropdown; each entry is {"label", "iso"}.
    Q_INVOKABLE QVariantList availableWorkbookWeeks() const;
    // Pins the workbook to that week (an ISO date string from
    // availableWorkbookWeeks) instead of always matching today; an empty
    // string goes back to automatic (today-based) matching.
    Q_INVOKABLE void selectWorkbookWeek(const QString &isoDate);
    Q_INVOKABLE void lookupPublicTalk(int talkNumber);

    // --- Legacy Timer Getters Removed ---

    QString bgmPath() const;
    QString bgmCoverArt() const;
    bool isPlayingBgm() const;
    QString bgmTrackName() const;
    int bgmCount() const;
    bool bgmShuffle() const;
    void setBgmShuffle(bool enabled);
    int bgmPositionMs() const;
    int bgmDurationMs() const;
    int bgmIndex() const;
    qreal bgmVolume() const;
    void setBgmVolume(qreal volume);
    int bgmRepeatMode() const;
    void setBgmRepeatMode(int mode);
    QVariantList bgmPlaylistTracks() const;
    QVariantList bgmLibraryTracks() const;
    QStringList bgmPlaylistNames() const;
    QString currentBgmPlaylistName() const;
    BgmStore *bgmStore() const { return m_bgmStore; }

    // --- Sequence/Media API ---
    Q_INVOKABLE void selectSegment(const QString &id);
    Q_INVOKABLE void setSegmentCueState(const QString &segmentId, const QString &state);
    Q_INVOKABLE void bindMediaToSequence(const QString &mediaId);
    Q_INVOKABLE void removeMediaFromSequence(const QString &seqId, const QString &mediaId);
    Q_INVOKABLE void reorderSegmentMedia(const QString &fromMediaId, const QString &toMediaId);
    Q_INVOKABLE void browseAndAddMedia(const QString &seqId, const QString &mediaType);

    // --- General Actions ---
    Q_INVOKABLE void setMeetingTypeStr(const QString &type);
    Q_INVOKABLE void setMasterVolume(int v);
    Q_INVOKABLE void setMixerMuted(bool muted);
    Q_INVOKABLE void setMeetingLive(bool live);
    Q_INVOKABLE void toggleMeetingLive() { setMeetingLive(!m_isMeetingLive); }
    Q_INVOKABLE void setProgramCameraDevice(const QCameraDevice &device);
    Q_INVOKABLE void setAudioOutputDeviceId(const QString &deviceId);

    Q_INVOKABLE void requestScanJwMedia();
    Q_INVOKABLE void requestScanCustomFolder();
    Q_INVOKABLE QVariantMap findSong(int num, const QString &lang, bool prefVideo, const QString &track);
    Q_INVOKABLE QVariantMap getSong(int number, const QString &langCode) const;
    Q_INVOKABLE void stageMedia(const QString &assetId);
    // Continuous folder playback in Preview -- dragging a pinned folder onto
    // the Preview monitor stages its first video/image, then MonitorView
    // calls advancePreviewPlaylist() each time that item finishes (video
    // EndOfMedia, or a dwell timer for images), wrapping back to the start
    // so it keeps going until stopPreviewPlaylist() is called.
    Q_INVOKABLE void playPinnedFolderInPreview(const QString &folderId);
    Q_INVOKABLE void stopPreviewPlaylist();
    Q_INVOKABLE void advancePreviewPlaylist();
    // Same, but for Program: dragging a pinned folder onto either monitor
    // stages its first video/image and takes it live immediately
    // (crossfade), then MonitorView calls advanceLivePlaylist() to move to
    // the next one -- video EndOfMedia or a dwell timer for images, same as
    // the preview playlist above, see the Q_PROPERTY comments above.
    Q_INVOKABLE void playPinnedFolderLive(const QString &folderId);
    Q_INVOKABLE void stopLivePlaylist();
    Q_INVOKABLE void advanceLivePlaylist();
    Q_INVOKABLE void previewMediaByPath(const QString &path);
    Q_INVOKABLE void importMediaToFileSystem(const QString &category);
    Q_INVOKABLE QVariantMap addMediaToSegment(const QString &segmentId, const QString &mediaType);
    Q_INVOKABLE void findAndStageSong(int songNumber, const QString &languageCode, const QString &targetSegmentId);
    // Same resolve+link logic as findAndStageSong, minus the user-facing
    // "song not found" signal -- used by the automated weekly workbook
    // fetch (WorkbookManager), where a not-yet-imported video for an
    // upcoming week is expected/normal, not something to pop a warning
    // about every time it runs in the background.
    QString resolveWeeklySong(int songNumber, const QString &languageCode, const QString &targetSegmentId) {
        return resolveSongToSegment(songNumber, languageCode, targetSegmentId, false);
    }
    // resolveWeeklySong persists via saveState() internally (through
    // resolveSongToSegment); WorkbookManager's other writes -- segment
    // title, linked article images -- go straight through
    // MeetingScheduleModel/MediaLibraryModel and need this to actually be
    // remembered across a restart.
    void persistWorkbookChanges() { saveState(); }
    QString ensureWorkbookMedia(const QString &path);
    void setWorkbookMediaForSegment(const QString &segmentId, const QStringList &mediaIds);
    void setWorkbookScheduleRows(const QVariantList &rows);
    void clearWorkbookSongLinks();
    // Lets WorkbookManager tell us which on-disk folder holds the current
    // week's matched publication (mwb, w, or the standalone Congregation
    // Bible Study book), so addMediaToSegment can default the file picker
    // straight into it instead of the whole Publications root.
    void setWorkbookPublicationFolder(const QString &pubType, const QString &folderPath) {
        if (pubType == QStringLiteral("mwb")) m_mwbPublicationFolder = folderPath;
        else if (pubType == QStringLiteral("w")) m_watchtowerPublicationFolder = folderPath;
        else if (pubType == QStringLiteral("cbs")) m_cbsPublicationFolder = folderPath;
    }
    Q_INVOKABLE void renameCategory(const QString &oldName, const QString &newName);
    Q_INVOKABLE void removeMedia(const QString &id);
    Q_INVOKABLE QVariantList missingMedia() const;
    Q_INVOKABLE QVariantMap relinkMedia(const QString &id);
    Q_INVOKABLE QVariantMap removeMissingMedia(const QString &id);
    Q_INVOKABLE void openAudienceWindow();
    Q_INVOKABLE void closeAudienceWindow();
    Q_INVOKABLE void toggleAudienceWindow();
    Q_INVOKABLE void toggleZoomBroadcast();
    Q_INVOKABLE bool hasVirtualCameraDriver() const;
    // Closing Main.qml's window alone doesn't actually quit the app if
    // Extended Feed, the full-screen timer, or Zoom broadcasting left one
    // of their own top-level windows open -- Qt won't fire its "quit on
    // last window closed" behavior while any of them are still visible, so
    // the process (and everything it's still doing: sending frames to
    // Zoom, showing content on the audience screen) silently keeps running
    // in the background. The main-window close signal and aboutToQuit
    // cleanup call this to stop/hide them unconditionally.
    Q_INVOKABLE void shutdownAllOutputs();

    Q_INVOKABLE QVariantList getSupportedLanguages() const;
    Q_INVOKABLE QVariantMap getLanguageMap() const;
    // --- Legacy Timer Invokables Removed ---

    // --- BGM ---
    Q_INVOKABLE void toggleBgmPlayback();
    Q_INVOKABLE void nextBgm();
    Q_INVOKABLE void backBgm();
    Q_INVOKABLE void stopBgm();
    Q_INVOKABLE void fadeOutBgm(int durationMs = 2500);
    Q_INVOKABLE void scanBgmFolder();
    Q_INVOKABLE void addFilesToBgm(const QStringList &paths);
    Q_INVOKABLE void refreshBgmLibrary();
    Q_INVOKABLE bool createBgmPlaylist(const QString &name);
    Q_INVOKABLE void selectBgmPlaylist(const QString &name);
    Q_INVOKABLE void addBgmTracksToPlaylist(const QStringList &paths);
    Q_INVOKABLE void requestBgmThumbnail(const QString &path);
    Q_INVOKABLE void playBgmTrack(int index);
    Q_INVOKABLE void playBgmFile(const QString &path);
    Q_INVOKABLE void removeBgmTrack(int index);
    Q_INVOKABLE void clearBgmPlaylist();
    Q_INVOKABLE void browseAndAddBgmFiles();
    Q_INVOKABLE void toggleBgmShuffle() { setBgmShuffle(!bgmShuffle()); }
    Q_INVOKABLE void cycleBgmRepeatMode();
    Q_INVOKABLE void seekBgm(int ms);

    // --- Pinned Folders ---
    Q_INVOKABLE QString createPinnedFolder(const QString &name);
    Q_INVOKABLE void renamePinnedFolder(const QString &folderId, const QString &newName);
    Q_INVOKABLE void deletePinnedFolder(const QString &folderId);
    Q_INVOKABLE void pinMediaToFolder(const QString &folderId, const QString &mediaId);
    Q_INVOKABLE void unpinMediaFromFolder(const QString &folderId, const QString &mediaId);
    // Multi-select file picker -> imports each file and links it into the folder.
    Q_INVOKABLE void browseAndAddFilesToPinnedFolder(const QString &folderId);
    // For OS drag-and-drop: paths may be local paths or file:// URLs.
    Q_INVOKABLE void importFilesToPinnedFolder(const QString &folderId, const QStringList &pathsOrUrls);
    // OS drag-and-drop onto Quick Fetch: imports files (and the media inside
    // dropped folders) into the given category.
    Q_INVOKABLE void importDroppedFiles(const QString &category, const QStringList &pathsOrUrls);

signals:
    void selectedSegmentIdChanged();
    void meetingTypeChanged();
    void currentLanguageCodeChanged();
    void currentLanguageChanged();
    void masterVolumeChanged();
    void mixerMutedChanged();
    void isMeetingLiveChanged();
    void vcamEnabledChanged();
    void webcamFallbackEnabledChanged();
    void shortcutKeysChanged();
    void programCameraDeviceChanged();
    void audioOutputDevicesChanged();
    void audioOutputDeviceChanged();
    void scanStatusChanged();
    void initialScanCompleteChanged();
    void hasSecondaryScreenChanged();
    void extendedFeedScreenIndexChanged();
    void timerScreenIndexChanged();
    void bgmSettingsChanged();
    void extendedFeedBackgroundChanged();
    void announcementChanged();
    void workbookStatusChanged();
    void publicTalkResolved(int talkNumber, const QString &title, bool hasMedia);
    void previewPlaylistChanged();
    void livePlaylistChanged();
    void languagesChanged();
    void songNotFound(int songNumber);
    void songNotFoundInLanguage(int songNumber, const QString &languageName);
    void isProgramPausedChanged();
    void bgmChanged();
    void bgmLibraryChanged();
    void bgmPlaylistTracksChanged();
    void bgmTrackMetadataUpdated(const QString &path, const QString &title,
                                 const QString &thumbnailUrl);
    void bgmShuffleChanged();
    void bgmPositionChanged();
    void bgmDurationChanged();
    void bgmVolumeChanged();
    void bgmRepeatModeChanged();
    void feedExtendedChanged();

private slots:
    void updateScreenCount();
    void onMediaFound(MediaType type, const QString &name, const QString &absolutePath, const QDateTime &creationDate);
    void onScanFinished();

private:
    void ensureExtractor();
    void registerCameras();
    void applyAudioOutputDevice();
    void refreshAudioOutputDevices();
    void syncImportedBgmTracks();
    bool saveState();
    void loadState();
    bool openZoomWindow();
    void indexMediaAsset(const QVariantMap &asset);
    void clearMediaIndexes();
    void applyLanguageCode(const QString &languageCode, bool persist, bool reResolveSongs);
    QString languageName(const QString &languageCode) const;
    QString resolveSongToSegment(int songNumber, const QString &languageCode,
                                 const QString &targetSegmentId, bool warnOnMissing,
                                 bool persistState = true);
    void reResolveSongSegmentsForCurrentLanguage();
    // Builds a MediaAsset entry for one file, adds it to the library + index,
    // enqueues its thumbnail, and returns its new id. Shared by every
    // multi-file import path (browse dialogs and OS drag-and-drop).
    QString importOneFile(const QString &absolutePath, const QString &category);
    static QStringList expandDroppedMedia(const QStringList &pathsOrUrls);
    static QString normalizeDroppedPath(const QString &pathOrUrl);
    void flushPendingMediaBatch();

    QQmlApplicationEngine *m_engine;
    MediaLibraryModel *m_libraryModel = nullptr;
    QVariantList m_pendingMediaBatch;
    QSet<QString> m_pendingMediaPaths;
    QTimer *m_mediaBatchTimer = nullptr;
    StagedMediaProxyModel *m_filterProxy;
    MeetingScheduleModel *m_meetingModel = nullptr;
    CameraDeviceModel *m_cameraModel;
    BroadcastEngine *m_broadcastEngine;
    QMediaDevices *m_mediaDevices = nullptr;
    VirtualCameraManager *m_vcamManager;
    PinnedFolderModel *m_pinnedFolders = nullptr;
    AppUpdater *m_updater = nullptr;
    QVariantList m_profileMediaManifest;

    QString m_selectedSegmentId;
    QString m_meetingType = "midweek";
    QString m_languageCode = "E";
    int m_masterVolume = 100;
    bool m_mixerMuted = false;
    bool m_isMeetingLive = false;
    bool m_vcamEnabled = false;
    bool m_webcamFallbackEnabled = true;
    QVariantMap m_shortcutKeys = defaultShortcutKeys();
    bool m_feedExtended = false;
    QString m_scanStatus;
    bool m_initialScanComplete = false;
    QCameraDevice m_programCameraDevice;
    int m_extendedFeedScreenIndex = -1;
    int m_timerScreenIndex = -1;
    QPointer<QQuickWindow> m_timerWindow;
    bool m_bgmUseCustomFolder = false;
    QString m_bgmCustomFolder;
    QString m_extendedFeedBackgroundPath;
    QString m_extendedFeedBackgroundType;
    QString m_announcementTitle;
    QString m_announcementText;
    bool m_announcementVisible = false;
    WorkbookManager *m_workbookManager = nullptr;
    bool m_workbookAutoRefreshStarted = false;
    QStringList m_previewPlaylistIds;
    int m_previewPlaylistIndex = -1;
    QString m_previewPlaylistFolderName;
    QStringList m_livePlaylistIds;
    int m_livePlaylistIndex = -1;
    QString m_livePlaylistFolderName;
    QString m_mwbPublicationFolder;
    QString m_watchtowerPublicationFolder;
    QString m_cbsPublicationFolder;
    QVariantList m_customLanguages;
    QAudioDevice m_roomAudioOutputDevice;
    QString m_audioOutputDeviceId;

    // App-lifetime BGM service; independent of any BGM popup or view.
    BgmStore *m_bgmStore = nullptr;
    QSet<QString> m_bgmThumbnailRequests;

    // Thumbnail extractor
    MediaThumbnailManager *m_thumbManager = nullptr;

    MediaExtractor *m_extractor = nullptr;
    QPointer<QQuickWindow> m_audienceWindow;
    QPointer<QQuickWindow> m_zoomWindow;
    bool m_zoomWindowHidden = false;
    QTimer *m_duckingExemptionTimer = nullptr;
    QTimer *m_workbookRefreshTimer = nullptr;
    // Debounce timer for audio-output device list changes.  Windows fires
    // audioOutputsChanged multiple times in quick succession whenever a driver
    // is registered (e.g. OBS virtual-cam at install time) or Zoom joins/leaves
    // a call and momentarily reshuffles the default device.  Coalescing those
    // bursts with a short delay means we always read the settled default rather
    // than whatever transient device happened to be default mid-churn.
    QTimer *m_audioDeviceDebounceTimer = nullptr;
    QHash<QString, QVariantMap> m_mediaIndexByPath;
    QHash<QString, QVariantMap> m_songIndex;
};
