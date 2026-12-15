#include "BroadcastController.h"
#include "AppUpdater.h"
#include "WorkbookManager.h"
#include "JwLibraryPaths.h"
#include "MediaExtractor.h"
#include "MediaThumbnailManager.h"
#include "SongSearchUtils.h"
#include <QDir>
#include <QFileDialog>
#include <QFileInfo>
#include <QGuiApplication>
#include <QMediaDevices>
#include <QQuickWindow>
#include <QScreen>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlError>
#include <QDebug>
#include <QUuid>
#include <QBuffer>
#include <QCameraDevice>
#ifdef Q_OS_WIN
#include <windows.h>
#endif
#include <QTimer>
#include <QImageReader>
#include <QStandardPaths>
#include <QDirIterator>
#include <QRegularExpression>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QFile>
#include <QSaveFile>
#include <QRandomGenerator>
#include <QSet>
#include <QSettings>
#include <QMediaMetaData>
#include <QVariantAnimation>
#include <QSysInfo>
#include <algorithm>

#include <mmdeviceapi.h>
#include <audiopolicy.h>
#include <endpointvolume.h>
#include <wrl/client.h>

namespace {

// Keep room audio loud while Zoom is active. This app opts out of Windows communication ducking.
void exemptSessionsOnDevice(IMMDevice *device, DWORD myPid, bool verbose)
{
    using Microsoft::WRL::ComPtr;

    ComPtr<IAudioSessionManager2> sessionManager;
    HRESULT hr = device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, nullptr,
                                   reinterpret_cast<void **>(sessionManager.GetAddressOf()));
    if (FAILED(hr)) {
        if (verbose) qWarning() << "DUCKDIAG: Activate(IAudioSessionManager2) failed hr=" << Qt::hex << hr;
        return;
    }

    ComPtr<IAudioSessionEnumerator> sessionEnumerator;
    if (FAILED(sessionManager->GetSessionEnumerator(&sessionEnumerator))) {
        if (verbose) qWarning() << "DUCKDIAG: GetSessionEnumerator failed";
        return;
    }

    int count = 0;
    sessionEnumerator->GetCount(&count);
    for (int i = 0; i < count; ++i) {
        ComPtr<IAudioSessionControl> session;
        if (FAILED(sessionEnumerator->GetSession(i, &session)) || !session)
            continue;
        ComPtr<IAudioSessionControl2> session2;
        if (FAILED(session.As(&session2)) || !session2)
            continue;
        DWORD pid = 0;
        if (SUCCEEDED(session2->GetProcessId(&pid)) && pid == myPid) {
            HRESULT dhr = session2->SetDuckingPreference(TRUE); // TRUE = opt out of ducking
            if (verbose) {
                float sessionVolume = -1.0f;
                ComPtr<ISimpleAudioVolume> simpleVolume;
                if (SUCCEEDED(session.As(&simpleVolume)))
                    simpleVolume->GetMasterVolume(&sessionVolume);
                AudioSessionState state = AudioSessionStateInactive;
                session2->GetState(&state);
                qWarning() << "DUCKDIAG: session matched pid, SetDuckingPreference hr=" << Qt::hex << dhr
                           << "sessionVolume=" << sessionVolume << "state=" << (int)state;
            }
        }
    }
}

// Recheck active audio endpoints regularly so new sessions are still exempted after a media change.
void exemptProcessAudioFromDucking(bool verbose = false)
{
    using Microsoft::WRL::ComPtr;

    const bool comInitializedHere = SUCCEEDED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED));

    ComPtr<IMMDeviceEnumerator> enumerator;
    HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                   IID_PPV_ARGS(&enumerator));
    if (SUCCEEDED(hr)) {
        const DWORD myPid = GetCurrentProcessId();
        ComPtr<IMMDeviceCollection> devices;
        if (SUCCEEDED(enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &devices))) {
            UINT deviceCount = 0;
            devices->GetCount(&deviceCount);
            if (verbose) qWarning() << "DUCKDIAG: active render devices=" << deviceCount;
            for (UINT i = 0; i < deviceCount; ++i) {
                ComPtr<IMMDevice> device;
                if (SUCCEEDED(devices->Item(i, &device)) && device) {
                    if (verbose) {
                        wchar_t *devId = nullptr;
                        if (SUCCEEDED(device->GetId(&devId))) {
                            qWarning() << "DUCKDIAG: device" << i << "id=" << QString::fromWCharArray(devId);
                            CoTaskMemFree(devId);
                        }
                        ComPtr<IAudioEndpointVolume> epVolume;
                        if (SUCCEEDED(device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                                                        reinterpret_cast<void **>(epVolume.GetAddressOf())))) {
                            float level = -1.0f; BOOL muted = FALSE;
                            epVolume->GetMasterVolumeLevelScalar(&level);
                            epVolume->GetMute(&muted);
                            qWarning() << "DUCKDIAG: device" << i << "masterVolume=" << level << "muted=" << (bool)muted;
                        }
                    }
                    exemptSessionsOnDevice(device.Get(), myPid, verbose);
                }
            }
        } else if (verbose) {
            qWarning() << "DUCKDIAG: EnumAudioEndpoints failed";
        }
    } else if (verbose) {
        qWarning() << "DUCKDIAG: CoCreateInstance(MMDeviceEnumerator) failed hr=" << Qt::hex << hr;
    }

    if (comInitializedHere)
        CoUninitialize();
}

} // namespace

namespace {

QString normalizedMediaPath(const QString &path)
{
    return QFileInfo(path).absoluteFilePath().toLower();
}

QString songIndexKey(const QString &languageCode, int songNumber, const QString &type = {}, const QString &track = {})
{
    return QStringLiteral("%1|%2|%3|%4")
        .arg(SongSearchUtils::normalizeLanguageCode(languageCode),
             QString::number(songNumber),
             type.isEmpty() ? QStringLiteral("*") : type.toLower(),
             track.isEmpty() ? QStringLiteral("*") : track.toLower());
}

QVariantMap parseSongMetadata(const QString &filePath)
{
    const QFileInfo fi(filePath);
    const QString fileName = fi.fileName();

    static const QRegularExpression jwSongRegex(
        QStringLiteral("^sjj([mc])_([A-Z]+)_(\\d{1,3})(?:_r(\\d+)P)?"),
        QRegularExpression::CaseInsensitiveOption);
    QRegularExpressionMatch match = jwSongRegex.match(fileName);

    QVariantMap metadata;
    if (match.hasMatch()) {
        metadata.insert(QStringLiteral("isSong"), true);
        metadata.insert(QStringLiteral("trackType"),
                        match.captured(1).compare(QStringLiteral("m"), Qt::CaseInsensitive) == 0
                            ? QStringLiteral("vocal")
                            : QStringLiteral("instrumental"));
        metadata.insert(QStringLiteral("languageCode"), SongSearchUtils::normalizeLanguageCode(match.captured(2)));
        metadata.insert(QStringLiteral("songNumber"), match.captured(3).toInt());
        if (!match.captured(4).isEmpty())
            metadata.insert(QStringLiteral("resolution"), match.captured(4).toInt());
        return metadata;
    }

    static const QRegularExpression altSongRegex(
        QStringLiteral("^(?:snnw|snn|sjj)_([A-Z]+)_(\\d{1,3})"),
        QRegularExpression::CaseInsensitiveOption);
    match = altSongRegex.match(fileName);
    if (match.hasMatch()) {
        metadata.insert(QStringLiteral("isSong"), true);
        metadata.insert(QStringLiteral("trackType"), QStringLiteral("vocal"));
        metadata.insert(QStringLiteral("languageCode"), SongSearchUtils::normalizeLanguageCode(match.captured(1)));
        metadata.insert(QStringLiteral("songNumber"), match.captured(2).toInt());
    }

    return metadata;
}

int mediaRank(const QVariantMap &asset)
{
    int rank = 0;
    if (asset.value(QStringLiteral("type")).toString() == QStringLiteral("video"))
        rank += 1000;
    else if (asset.value(QStringLiteral("type")).toString() == QStringLiteral("audio"))
        rank += 500;

    if (asset.value(QStringLiteral("trackType")).toString() == QStringLiteral("vocal"))
        rank += 100;

    rank += asset.value(QStringLiteral("resolution")).toInt();
    return rank;
}

} // namespace

// ──────────────────────────────────────────────────────────────────
//  Constructor / Destructor
// ──────────────────────────────────────────────────────────────────

BroadcastController::BroadcastController(QQmlApplicationEngine *engine, QObject *parent)
    : QObject(parent)
    , m_engine(engine)
    , m_libraryModel(new MediaLibraryModel(this))
    , m_filterProxy(new StagedMediaProxyModel(this))
    , m_meetingModel(new MeetingScheduleModel(this))
    , m_cameraModel(new CameraDeviceModel(this))
    , m_broadcastEngine(new BroadcastEngine(this))
    , m_vcamManager(new VirtualCameraManager(this))
    , m_pinnedFolders(new PinnedFolderModel(this))
{
    m_updater = new AppUpdater(QStringLiteral(MEDIAFLOW_VERSION), this);
    m_programCameraDevice = QMediaDevices::defaultVideoInput();
    m_roomAudioOutputDevice = QMediaDevices::defaultAudioOutput();
    m_bgmStore = new BgmStore(this);
    m_bgmStore->setAudioDevice(m_roomAudioOutputDevice);
    m_bgmStore->setPlaylistsFromPaths(
        {{QStringLiteral("My Playlist"), {}}}, QStringLiteral("My Playlist"));
    m_filterProxy->setSourceModel(m_libraryModel);

    m_mediaBatchTimer = new QTimer(this);
    m_mediaBatchTimer->setInterval(30);
    m_mediaBatchTimer->setSingleShot(true);
    connect(m_mediaBatchTimer, &QTimer::timeout, this, &BroadcastController::flushPendingMediaBatch);

    connect(m_libraryModel, &QAbstractItemModel::rowsInserted, this, [this]() {
        syncImportedBgmTracks();
        emit bgmLibraryChanged();
    });
    connect(m_libraryModel, &QAbstractItemModel::modelReset, this, [this]() {
        syncImportedBgmTracks();
        emit bgmLibraryChanged();
    });
    connect(m_libraryModel, &QAbstractItemModel::rowsRemoved, this, [this]() {
        syncImportedBgmTracks();
        emit bgmLibraryChanged();
    });
    connect(m_libraryModel, &QAbstractItemModel::dataChanged, this, [this]() {
        syncImportedBgmTracks();
        emit bgmLibraryChanged();
    });

    // ── Screen Monitoring ──
    connect(qGuiApp, &QGuiApplication::screenAdded, this, &BroadcastController::updateScreenCount);
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, &BroadcastController::updateScreenCount);

    // ── Relay Engine signals ──
    connect(m_broadcastEngine, &BroadcastEngine::isProgramPausedChanged,
            this, &BroadcastController::isProgramPausedChanged);

    // masterVolume/mixerMuted now drive BroadcastEngine's own shared
    // program audio outputs directly (the single, centralized audio path
    // every output window's decoded sink shares), instead of each window
    // computing its own room-volume expression against these properties.
    connect(this, &BroadcastController::masterVolumeChanged, this, [this]() {
        m_broadcastEngine->setProgramVolume(m_masterVolume);
    });
    connect(this, &BroadcastController::mixerMutedChanged, this, [this]() {
        m_broadcastEngine->setProgramMuted(m_mixerMuted);
    });

    // Centralized decode means EndOfMedia detection now lives on the
    // engine's own program players (see BroadcastEngine::programEndOfMedia)
    // instead of each output window's local MediaPlayer -- this replaces
    // the identical branch that used to live in MonitorView.qml's LIVE
    // instance onMediaStatusChanged handlers.
    connect(m_broadcastEngine, &BroadcastEngine::programEndOfMedia, this, [this]() {
        if (livePlaylistActive())
            advanceLivePlaylist();
        else
            m_broadcastEngine->clearLive();
    });
    connect(m_broadcastEngine, &BroadcastEngine::takeExecuted, this, [this]() {
        if (m_meetingModel)
            m_meetingModel->setLiveSegmentForId(m_selectedSegmentId);
    });
    connect(m_broadcastEngine, &BroadcastEngine::cutExecuted, this, [this]() {
        if (m_meetingModel)
            m_meetingModel->clearLiveSegment();
    });

    // ── Auto-pause BGM when a program (video/audio) goes live ──
    // Keeps audio to a single channel: opening/closing music plays only
    // when no program video/audio is live, matching real meeting AV practice.
    connect(m_broadcastEngine, &BroadcastEngine::programAssetChanged, this, [this]() {
        const MediaAsset &a = m_broadcastEngine->programAsset();
        if (a.type == QStringLiteral("image")) {
            const QList<QMediaPlayer *> players = {
                m_broadcastEngine->programPlayerA(),
                m_broadcastEngine->programPlayerB()
            };
            for (QMediaPlayer *player : players) {
                player->stop();
                player->setSource(QUrl());
            }
        }
        if (!a.absolutePath.isEmpty() && (a.type == QStringLiteral("video") || a.type == QStringLiteral("audio"))) {
            if (isPlayingBgm())
                toggleBgmPlayback();
        }
    });

    registerCameras();

    connect(m_bgmStore, &BgmStore::playbackStateChanged, this, [this]() {
        emit bgmChanged();
    });
    connect(m_bgmStore, &BgmStore::viewStateChanged, this, [this]() {
        emit bgmLibraryChanged();
        emit bgmPlaylistTracksChanged();
    });
    connect(m_bgmStore, &BgmStore::libraryChanged, this, &BroadcastController::bgmLibraryChanged);
    connect(m_bgmStore, &BgmStore::playlistsChanged, this, &BroadcastController::bgmLibraryChanged);
    connect(m_bgmStore, &BgmStore::playlistTracksChanged, this, &BroadcastController::bgmPlaylistTracksChanged);
    connect(m_bgmStore, &BgmStore::positionChanged, this, &BroadcastController::bgmPositionChanged);
    connect(m_bgmStore, &BgmStore::durationChanged, this, &BroadcastController::bgmDurationChanged);
    connect(m_bgmStore, &BgmStore::volumeChanged, this, &BroadcastController::bgmVolumeChanged);
    connect(m_bgmStore, &BgmStore::shuffleChanged, this, &BroadcastController::bgmShuffleChanged);
    connect(m_bgmStore, &BgmStore::repeatModeChanged, this, &BroadcastController::bgmRepeatModeChanged);
    connect(m_bgmStore, &BgmStore::trackMetadataUpdated,
            this, &BroadcastController::bgmTrackMetadataUpdated);
    connect(m_bgmStore, &BgmStore::playbackError, this, [](const QString &message) {
        qWarning() << "Background music playback error:" << message;
    });

    for (const auto &playerInfo : {
             qMakePair(m_broadcastEngine->programPlayerA(), QStringLiteral("Program A")),
             qMakePair(m_broadcastEngine->programPlayerB(), QStringLiteral("Program B"))
         }) {
        connect(playerInfo.first, &QMediaPlayer::errorOccurred, this,
                [playerName = playerInfo.second](QMediaPlayer::Error error, const QString &message) {
            qWarning() << playerName << "playback error" << error << message;
        });
    }

    m_mediaDevices = new QMediaDevices(this);
    // Debounce audio-device list changes.  On a fresh install the OBS virtual-
    // cam regsvr32 registrations fire audioOutputsChanged several times in rapid
    // succession, and Windows may briefly promote HDMI (or another device) to
    // the system default mid-churn before settling back to the actual default.
    // Waiting 500 ms after the last change means applyAudioOutputDevice() always
    // sees the final, stable device list rather than a transient mid-install state.
    m_audioDeviceDebounceTimer = new QTimer(this);
    m_audioDeviceDebounceTimer->setSingleShot(true);
    m_audioDeviceDebounceTimer->setInterval(500);
    connect(m_audioDeviceDebounceTimer, &QTimer::timeout,
            this, &BroadcastController::refreshAudioOutputDevices);
    connect(m_mediaDevices, &QMediaDevices::audioOutputsChanged,
            this, [this]() { m_audioDeviceDebounceTimer->start(); });
    applyAudioOutputDevice();

    exemptProcessAudioFromDucking();
    m_duckingExemptionTimer = new QTimer(this);
    m_duckingExemptionTimer->setInterval(2000);
    connect(m_duckingExemptionTimer, &QTimer::timeout, this, [] { exemptProcessAudioFromDucking(); });
    m_workbookRefreshTimer = new QTimer(this);
    m_workbookRefreshTimer->setSingleShot(true);
    m_workbookRefreshTimer->setInterval(100);
    connect(m_workbookRefreshTimer, &QTimer::timeout, this, [this]() {
        if (m_workbookManager)
            m_workbookManager->refreshNow();
    });

    // ── Media Thumbnail Manager (Async/Hash-cached) ──
    m_thumbManager = new MediaThumbnailManager(this);
    connect(m_thumbManager, &MediaThumbnailManager::thumbnailReady, this, [this](const QString &id, const QString &cachePath, const QString &title) {
        const QString bgmThumbnailPrefix = QStringLiteral("bgm-track:");
        if (id.startsWith(bgmThumbnailPrefix)) {
            const QString path = id.mid(bgmThumbnailPrefix.size());
            QString thumbnailUrl;
            if (!cachePath.isEmpty()) {
                thumbnailUrl = QUrl::fromLocalFile(cachePath).toString();
            }
            const QString trackTitle = title.trimmed();
            m_bgmStore->setTrackArtwork(path, thumbnailUrl, trackTitle);
            return;
        }
        if (id == QStringLiteral("bgm-cover")) {
            m_bgmStore->setTrackArtwork(bgmPath(), QUrl::fromLocalFile(cachePath).toString());
            emit bgmChanged();
            return;
        }
        m_libraryModel->updateThumbnail(id, QUrl::fromLocalFile(cachePath).toString());
        if (!title.isEmpty()) {
            m_libraryModel->updateName(id, title);
            saveState();
        }
        indexMediaAsset(m_libraryModel->getRowById(id));
    });

    // ── Initial Load ──
    loadState();

    // Startup prefetch: build the media/song indexes in the background without blocking launch.
    requestScanJwMedia();

    // Auto-fetch the weekly workbook once local media is indexed (so the
    // song-number-to-local-file auto-link actually has something to find),
    // then keep checking periodically -- see WorkbookManager::startAutoRefresh.
    m_workbookManager = new WorkbookManager(this, this);
    connect(m_workbookManager, &WorkbookManager::statusChanged, this, &BroadcastController::workbookStatusChanged);
    connect(m_workbookManager, &WorkbookManager::publicTalkResolved, this, &BroadcastController::publicTalkResolved);
    connect(m_extractor, &MediaExtractor::scanFinished, m_workbookManager, [this]() {
        if (!m_workbookAutoRefreshStarted) {
            m_workbookAutoRefreshStarted = true;
            m_workbookManager->startAutoRefresh();
        }
    });
}

BroadcastController::~BroadcastController()
{
    shutdownAllOutputs();
    saveState();
}

void BroadcastController::registerCameras()
{
    const QList<QCameraDevice> cameras = QMediaDevices::videoInputs();
    QVariantList inputAssets;
    for (const QCameraDevice &cam : cameras) {
        QVariantMap m;
        m.insert("id", QString::fromUtf8(cam.id()));
        m.insert("name", cam.description());
        m.insert("type", "input");
        m.insert("absolutePath", QString::fromUtf8(cam.id()));
        m.insert("thumbnailPath", "qrc:/MediaFlow/qml/assets/cam_placeholder.png");
        m.insert("category", "Cameras");
        m.insert("isStaged", true);
        inputAssets.append(m);
    }
    m_libraryModel->appendFromVariantList(inputAssets);
}

void BroadcastController::selectSegment(const QString &id)
{
    m_selectedSegmentId = id;
    emit selectedSegmentIdChanged();

    if (id.isEmpty()) {
        m_filterProxy->setStagedIds({});
        return;
    }

    int row = m_meetingModel->rowOfId(id);
    if (row != -1) {
        QStringList ids = m_meetingModel->data(m_meetingModel->index(row, 0), MeetingScheduleModel::AssociatedMediaIdsRole).toStringList();
        m_filterProxy->setStagedIds(ids);
        m_filterProxy->setSelectedSegmentId(m_selectedSegmentId);
    }
}

void BroadcastController::bindMediaToSequence(const QString &mediaId)
{
    if (m_selectedSegmentId.isEmpty()) return;
    int row = m_meetingModel->rowOfId(m_selectedSegmentId);
    if (row != -1) {
        m_meetingModel->addLinkedMedia(row, mediaId);
        selectSegment(m_selectedSegmentId);
        saveState();
    }
}

void BroadcastController::setSegmentCueState(const QString &segmentId, const QString &state)
{
    if (state != QStringLiteral("pending")
        && state != QStringLiteral("ready")
        && state != QStringLiteral("complete")) {
        qWarning() << "BroadcastController: ignoring invalid cue state" << state;
        return;
    }
    if (!m_meetingModel || m_meetingModel->rowOfId(segmentId) < 0)
        return;
    m_meetingModel->setCueStateForId(segmentId, state);
    saveState();
}

QString BroadcastController::ensureWorkbookMedia(const QString &path)
{
    const QFileInfo fileInfo(path);
    if (!fileInfo.exists() || !fileInfo.isFile()) {
        qWarning() << "WorkbookManager: workbook media file is unavailable:" << path;
        return {};
    }

    const QString absolutePath = fileInfo.absoluteFilePath();
    QString mediaId = m_libraryModel->idOfPath(absolutePath);
    if (!mediaId.isEmpty()) {
        if (!m_libraryModel->getRowById(mediaId).value(QStringLiteral("isImported")).toBool()) {
            m_libraryModel->markImported(mediaId, QStringLiteral("Meeting"));
            saveState();
        }
        return mediaId;
    }

    const QString canonicalPath = fileInfo.canonicalFilePath();
    if (!canonicalPath.isEmpty()) {
        for (int row = 0; row < m_libraryModel->rowCount(); ++row) {
            const QModelIndex index = m_libraryModel->index(row, 0);
            const QString indexedPath = m_libraryModel->data(index, MediaLibraryModel::PathRole).toString();
            if (QFileInfo(indexedPath).canonicalFilePath() != canonicalPath)
                continue;
            mediaId = m_libraryModel->data(index, MediaLibraryModel::IdRole).toString();
            if (!m_libraryModel->getRowById(mediaId).value(QStringLiteral("isImported")).toBool()) {
                m_libraryModel->markImported(mediaId, QStringLiteral("Meeting"));
                saveState();
            }
            return mediaId;
        }
    }

    return importOneFile(absolutePath, QStringLiteral("Meeting"));
}

void BroadcastController::setWorkbookMediaForSegment(const QString &segmentId,
                                                       const QStringList &mediaIds)
{
    m_meetingModel->setWorkbookMediaForId(segmentId, mediaIds);
    if (segmentId == m_selectedSegmentId)
        selectSegment(segmentId);
}

void BroadcastController::setWorkbookScheduleRows(const QVariantList &rows)
{
    m_meetingModel->setWorkbookScheduleRows(rows);
    if (m_meetingType != QStringLiteral("midweek"))
        return;

    if (!m_selectedSegmentId.isEmpty()
        && m_meetingModel->rowOfId(m_selectedSegmentId) == -1)
        m_selectedSegmentId.clear();
    if (m_selectedSegmentId.isEmpty()) {
        emit selectedSegmentIdChanged();
        m_filterProxy->setStagedIds({});
    } else {
        selectSegment(m_selectedSegmentId);
    }
    saveState();
}

void BroadcastController::clearWorkbookSongLinks()
{
    for (const QString &segmentId : {QStringLiteral("m1"), QStringLiteral("m7"),
                                     QStringLiteral("m11")}) {
        m_meetingModel->setSongNumberForId(segmentId, 0);
        m_meetingModel->setLinkedMediaForId(segmentId, {});
        if (segmentId == m_selectedSegmentId)
            selectSegment(segmentId);
    }
    saveState();
}

void BroadcastController::removeMediaFromSequence(const QString &seqId, const QString &mediaId)
{
    int row = m_meetingModel->rowOfId(seqId);
    if (row != -1) {
        m_meetingModel->removeLinkedMedia(row, mediaId);
        if (seqId == m_selectedSegmentId) selectSegment(seqId);
        saveState();
    }
}

void BroadcastController::reorderSegmentMedia(const QString &fromMediaId, const QString &toMediaId)
{
    if (m_selectedSegmentId.isEmpty() || fromMediaId == toMediaId) return;
    int row = m_meetingModel->rowOfId(m_selectedSegmentId);
    if (row == -1) return;
    QStringList ids = m_meetingModel->data(m_meetingModel->index(row, 0), MeetingScheduleModel::AssociatedMediaIdsRole).toStringList();
    const int fromIndex = ids.indexOf(fromMediaId);
    const int toIndex = ids.indexOf(toMediaId);
    if (fromIndex == -1 || toIndex == -1) return;
    m_meetingModel->moveLinkedMedia(row, fromIndex, toIndex);
    selectSegment(m_selectedSegmentId);
    saveState();
}

void BroadcastController::setMeetingTypeStr(const QString &type)
{
    if (m_meetingType != type) {
        m_meetingType = type;
        if (m_meetingModel) m_meetingModel->loadMeeting(type);
        m_selectedSegmentId = "";
        emit selectedSegmentIdChanged();
        emit meetingTypeChanged();
        saveState();
    }
}

QVariantMap BroadcastController::currentLanguage() const
{
    const QString code = SongSearchUtils::normalizeLanguageCode(m_languageCode);
    return QVariantMap{{QStringLiteral("name"), SongSearchUtils::languageNameForCode(code)},
                       {QStringLiteral("code"), code}};
}

void BroadcastController::setCurrentLanguage(const QVariantMap &language)
{
    const QString code = language.value(QStringLiteral("code")).toString();
    setCurrentLanguageCode(code.isEmpty() ? language.value(QStringLiteral("name")).toString() : code);
}

void BroadcastController::setCurrentLanguageCode(const QString &lang)
{
    applyLanguageCode(lang, true, true);
}

void BroadcastController::setMasterVolume(int v)
{
    v = qBound(0, v, 100);
    if (m_masterVolume != v) {
        m_masterVolume = v;
        emit masterVolumeChanged();
    }
}

void BroadcastController::setMixerMuted(bool muted) {
    if (m_mixerMuted == muted) return;
    m_mixerMuted = muted;
    emit mixerMutedChanged();
}

void BroadcastController::setProgramCameraDevice(const QCameraDevice &device) {
    if (m_programCameraDevice == device) return;
    m_programCameraDevice = device;
    emit programCameraDeviceChanged();
}

QVariantList BroadcastController::audioOutputDevices() const
{
    QVariantList devices;
    const QAudioDevice defaultDevice = QMediaDevices::defaultAudioOutput();
    const QString defaultName = defaultDevice.isNull()
        ? tr("Unavailable")
        : defaultDevice.description();
    devices.append(QVariantMap{
        {QStringLiteral("id"), QString()},
        {QStringLiteral("label"), tr("System default — %1").arg(defaultName)}
    });
    for (const QAudioDevice &device : QMediaDevices::audioOutputs()) {
        devices.append(QVariantMap{
            {QStringLiteral("id"), QString::fromLatin1(device.id())},
            {QStringLiteral("label"), device.description()}
        });
    }
    return devices;
}

void BroadcastController::setAudioOutputDeviceId(const QString &deviceId)
{
    if (deviceId == m_audioOutputDeviceId) {
        applyAudioOutputDevice();
        return;
    }
    if (!deviceId.isEmpty()) {
        const QList<QAudioDevice> devices = QMediaDevices::audioOutputs();
        const auto it = std::find_if(devices.cbegin(), devices.cend(),
                                     [&deviceId](const QAudioDevice &device) {
            return QString::fromLatin1(device.id()) == deviceId;
        });
        if (it == devices.cend()) {
            qWarning() << "Ignoring unavailable audio output device selection:" << deviceId;
            return;
        }
    }

    m_audioOutputDeviceId = deviceId;
    applyAudioOutputDevice();
    emit audioOutputDeviceChanged();
    emit audioOutputDevicesChanged();
    saveState();
}

void BroadcastController::applyAudioOutputDevice()
{
    QAudioDevice output = QMediaDevices::defaultAudioOutput();
    if (!m_audioOutputDeviceId.isEmpty()) {
        const QList<QAudioDevice> devices = QMediaDevices::audioOutputs();
        const auto it = std::find_if(devices.cbegin(), devices.cend(),
                                     [this](const QAudioDevice &device) {
            return QString::fromLatin1(device.id()) == m_audioOutputDeviceId;
        });
        if (it == devices.cend()) {
            qWarning() << "Selected audio output is unavailable; using the system default:"
                       << m_audioOutputDeviceId;
            m_audioOutputDeviceId.clear();
        } else {
            output = *it;
        }
    }

    const QList<QMediaPlayer *> players = {
        m_broadcastEngine->programPlayerA(),
        m_broadcastEngine->programPlayerB()
    };
    for (QMediaPlayer *player : players) {
        if (QAudioOutput *audio = player->audioOutput()) {
            audio->setDevice(output);
        } else {
            qWarning() << "Program player has no audio output; cannot route audio.";
        }
    }
    if (m_bgmStore)
        m_bgmStore->setAudioDevice(output);
    m_roomAudioOutputDevice = output;

    if (output.isNull())
        qWarning() << "No audio output devices are currently available.";
    else
        qInfo() << "MediaFlow audio output:" << output.description()
                << "(mode:" << (m_audioOutputDeviceId.isEmpty() ? QStringLiteral("system-default") : QStringLiteral("manual"))
                << "| sysDefault:" << QMediaDevices::defaultAudioOutput().description() << ")";
}

void BroadcastController::refreshAudioOutputDevices()
{
    const QString previousDeviceId = m_audioOutputDeviceId;
    applyAudioOutputDevice();
    emit audioOutputDevicesChanged();
    emit audioOutputDeviceChanged();
    if (previousDeviceId != m_audioOutputDeviceId)
        saveState();
}

QVariantMap BroadcastController::diagnostics(int logLines) const
{
    const QString logPath =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/app_log.txt");
    QString logTail;
    QFile logFile(logPath);
    if (logFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        constexpr qint64 maxLogBytes = 1024 * 1024;
        const qint64 offset = qMax<qint64>(0, logFile.size() - maxLogBytes);
        if (!logFile.seek(offset)) {
            logTail = tr("(Could not seek to the end of the log file.)");
        } else {
            QByteArray contents = logFile.read(maxLogBytes);
            if (offset > 0) {
                const qsizetype firstLineEnd = contents.indexOf('\n');
                if (firstLineEnd >= 0)
                    contents.remove(0, firstLineEnd + 1);
            }
            const QStringList lines = QString::fromUtf8(contents).split(QLatin1Char('\n'));
            const int boundedLineCount = qBound(0, logLines, 1000);
            const int start = qMax(0, lines.size() - boundedLineCount);
            logTail = QStringList(lines.mid(start)).join(QLatin1Char('\n'));
        }
    } else {
        logTail = QStringLiteral("(Log file not found: %1)").arg(logPath);
    }

    const QAudioDevice defaultDevice = QMediaDevices::defaultAudioOutput();
    const QString defaultId = QString::fromLatin1(defaultDevice.id());
    QVariantList outputList;
    for (const QAudioDevice &dev : QMediaDevices::audioOutputs()) {
        const QString devId = QString::fromLatin1(dev.id());
        outputList.append(QVariantMap{
            { QStringLiteral("id"),        devId },
            { QStringLiteral("label"),     dev.description() },
            { QStringLiteral("isDefault"), devId == defaultId },
            { QStringLiteral("isCurrent"), devId == m_audioOutputDeviceId
                                           || (m_audioOutputDeviceId.isEmpty() && devId == defaultId) }
        });
    }

    const QString platform =
        QSysInfo::prettyProductName()
        + QStringLiteral(" (") + QSysInfo::currentCpuArchitecture() + QStringLiteral(")");

    return QVariantMap{
        { QStringLiteral("logTail"),         logTail },
        { QStringLiteral("logPath"),         logPath },
        { QStringLiteral("audioOutputs"),    outputList },
        { QStringLiteral("currentDeviceId"), m_audioOutputDeviceId },
        { QStringLiteral("appVersion"),      QStringLiteral(MEDIAFLOW_VERSION) },
        { QStringLiteral("platform"),        platform }
    };
}

QVariantMap BroadcastController::saveSupportReport()
{
    const QString filePath = QFileDialog::getSaveFileName(
        nullptr, tr("Save MediaFlow Support Report"),
        QStringLiteral("MediaFlow-Support-Report.txt"), tr("Text files (*.txt)"));
    if (filePath.isEmpty())
        return {{QStringLiteral("status"), QStringLiteral("cancelled")}};

    const QVariantMap diagnosticData = diagnostics(300);
    const QVariantMap readinessData = runReadinessCheck();
    QStringList report{
        QStringLiteral("=== MediaFlow Support Report ==="),
        tr("Version: %1").arg(diagnosticData.value(QStringLiteral("appVersion")).toString()),
        tr("Platform: %1").arg(diagnosticData.value(QStringLiteral("platform")).toString()),
        tr("Meeting type: %1").arg(m_meetingType),
        tr("Media scan: %1").arg(m_scanStatus),
        tr("Workbook: %1").arg(workbookStatus()),
        tr("Log path: %1").arg(diagnosticData.value(QStringLiteral("logPath")).toString()),
        QString(),
        QStringLiteral("--- Readiness ---"),
        readinessData.value(QStringLiteral("summary")).toString()
    };
    for (const QVariant &value : readinessData.value(QStringLiteral("checks")).toList()) {
        const QVariantMap check = value.toMap();
        report.append(QStringLiteral("[%1] %2: %3")
                          .arg(check.value(QStringLiteral("status")).toString(),
                               check.value(QStringLiteral("label")).toString(),
                               check.value(QStringLiteral("detail")).toString()));
    }

    report.append(QString());
    report.append(QStringLiteral("--- Cameras ---"));
    for (int i = 0; i < m_cameraModel->rowCount(); ++i)
        report.append(m_cameraModel->nameAt(i));

    report.append(QString());
    report.append(QStringLiteral("--- Audio outputs ---"));
    for (const QVariant &value : diagnosticData.value(QStringLiteral("audioOutputs")).toList()) {
        const QVariantMap output = value.toMap();
        QStringList flags;
        if (output.value(QStringLiteral("isDefault")).toBool())
            flags.append(tr("SYSTEM DEFAULT"));
        if (output.value(QStringLiteral("isCurrent")).toBool())
            flags.append(tr("IN USE"));
        report.append(QStringLiteral("[%1] %2")
                          .arg(flags.join(QStringLiteral(", ")),
                               output.value(QStringLiteral("label")).toString()));
    }

    report.append(QString());
    report.append(QStringLiteral("--- Recent application log (last 300 lines) ---"));
    report.append(diagnosticData.value(QStringLiteral("logTail")).toString());
    report.append(QString());
    report.append(tr("Review this report for local paths or other sensitive details before sharing it."));

    QSaveFile file(filePath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        qWarning() << "BroadcastController: couldn't open support report for writing:"
                   << filePath << file.errorString();
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("Could not write the report: %1").arg(file.errorString())}};
    }
    const QByteArray contents = report.join(QLatin1Char('\n')).toUtf8();
    if (file.write(contents) != contents.size() || !file.commit()) {
        qWarning() << "BroadcastController: couldn't save support report:"
                   << filePath << file.errorString();
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("Could not save the report: %1").arg(file.errorString())}};
    }
    return {{QStringLiteral("status"), QStringLiteral("success")},
            {QStringLiteral("message"), tr("Support report saved to %1").arg(filePath)}};
}

QVariantMap BroadcastController::runReadinessCheck() const
{
    QVariantList checks;
    int warningCount = 0;
    int errorCount = 0;

    const auto addCheck = [&checks, &warningCount, &errorCount](
                              const QString &label, const QString &status, const QString &detail) {
        checks.append(QVariantMap{
            {QStringLiteral("label"), label},
            {QStringLiteral("status"), status},
            {QStringLiteral("detail"), detail}
        });
        if (status == QStringLiteral("warning"))
            ++warningCount;
        else if (status == QStringLiteral("error"))
            ++errorCount;
    };

    if (m_initialScanComplete) {
        addCheck(tr("Media discovery"), QStringLiteral("ready"), tr("The initial media scan is complete."));
    } else {
        addCheck(tr("Media discovery"), QStringLiteral("warning"),
                 m_scanStatus.isEmpty() ? tr("The initial media scan has not completed.")
                                        : m_scanStatus);
    }

    if (m_roomAudioOutputDevice.isNull()) {
        addCheck(tr("Room audio output"), QStringLiteral("error"),
                 tr("No audio output is available. Connect or enable an audio device."));
    } else {
        addCheck(tr("Room audio output"), QStringLiteral("ready"),
                 tr("Using %1.").arg(m_roomAudioOutputDevice.description()));
    }

    const QVariantList schedule = m_meetingModel
        ? m_meetingModel->getFullState(m_meetingType) : QVariantList{};
    const QList<QCameraDevice> cameras = QMediaDevices::videoInputs();
    QStringList unavailableMedia;
    int linkedCount = 0;

    for (const QVariant &rowValue : schedule) {
        const QVariantMap row = rowValue.toMap();
        const QString segmentTitle = row.value(QStringLiteral("title")).toString();
        const QStringList mediaIds = row.value(QStringLiteral("mediaIds")).toStringList();
        for (const QString &mediaId : mediaIds) {
            if (mediaId.isEmpty())
                continue;
            ++linkedCount;

            const QVariantMap media = m_libraryModel->getRowById(mediaId);
            if (media.isEmpty()) {
                unavailableMedia.append(tr("%1: linked media reference is missing")
                                            .arg(segmentTitle));
                continue;
            }

            const QString name = media.value(QStringLiteral("name")).toString();
            const QString type = media.value(QStringLiteral("type")).toString();
            const QString path = media.value(QStringLiteral("absolutePath")).toString();
            if (type == QStringLiteral("input")) {
                const bool cameraAvailable = std::any_of(
                    cameras.cbegin(), cameras.cend(), [&path](const QCameraDevice &camera) {
                        return QString::fromUtf8(camera.id()) == path;
                    });
                if (!cameraAvailable) {
                    unavailableMedia.append(tr("%1: camera input “%2” is unavailable")
                                                .arg(segmentTitle, name));
                }
                continue;
            }

            const QFileInfo fileInfo(path);
            if (!fileInfo.isFile() || !fileInfo.isReadable()) {
                unavailableMedia.append(tr("%1: media file “%2” is missing or unreadable")
                                            .arg(segmentTitle, name));
            }
        }
    }

    if (linkedCount == 0) {
        addCheck(tr("Scheduled media"), QStringLiteral("info"),
                 tr("No media is linked to the %1 schedule.").arg(m_meetingType));
    } else if (unavailableMedia.isEmpty()) {
        addCheck(tr("Scheduled media"), QStringLiteral("ready"),
                 tr("All %1 linked media items are available.").arg(linkedCount));
    } else {
        addCheck(tr("Scheduled media"), QStringLiteral("error"),
                 tr("%1 of %2 linked items need attention:\n%3")
                     .arg(unavailableMedia.size())
                     .arg(linkedCount)
                     .arg(unavailableMedia.join(QLatin1Char('\n'))));
    }

    const QList<QScreen *> screens = QGuiApplication::screens();
    if (m_feedExtended && screens.size() < 2) {
        addCheck(tr("Audience display"), QStringLiteral("warning"),
                 tr("The extended feed is open, but no second display is connected."));
    } else if (m_feedExtended) {
        addCheck(tr("Audience display"), QStringLiteral("ready"),
                 tr("A second display is connected for the extended feed."));
    }

    const QString overallStatus = errorCount > 0 ? QStringLiteral("error")
        : warningCount > 0 ? QStringLiteral("warning") : QStringLiteral("ready");
    const QString summary = tr("%1 checks complete: %2 warning(s), %3 issue(s).")
        .arg(checks.size())
        .arg(warningCount)
        .arg(errorCount);
    return {
        {QStringLiteral("overallStatus"), overallStatus},
        {QStringLiteral("summary"), summary},
        {QStringLiteral("checks"), checks}
    };
}

QVariantMap BroadcastController::exportMeetingProfile()
{
    const QString filePath = QFileDialog::getSaveFileName(
        nullptr, tr("Export Meeting Profile"), QStringLiteral("MediaFlow-Meeting.mfprofile"),
        tr("MediaFlow meeting profiles (*.mfprofile);;JSON files (*.json)"));
    if (filePath.isEmpty())
        return {{QStringLiteral("status"), QStringLiteral("cancelled")}};

    QJsonObject state;
    state.insert(QStringLiteral("midweek"),
                 QJsonArray::fromVariantList(m_meetingModel->getFullState(QStringLiteral("midweek"))));
    state.insert(QStringLiteral("weekend"),
                 QJsonArray::fromVariantList(m_meetingModel->getFullState(QStringLiteral("weekend"))));
    state.insert(QStringLiteral("pinnedFolders"),
                 QJsonArray::fromVariantList(m_pinnedFolders->getFullState()));
    state.insert(QStringLiteral("meetingType"), m_meetingType);
    state.insert(QStringLiteral("currentLanguageCode"),
                 SongSearchUtils::normalizeLanguageCode(m_languageCode));

    QStringList mediaIds;
    QSet<QString> seenIds;
    const auto collectMediaIds = [&mediaIds, &seenIds](const QVariantList &rows) {
        for (const QVariant &rowValue : rows) {
            const QStringList ids = rowValue.toMap().value(QStringLiteral("mediaIds")).toStringList();
            for (const QString &id : ids) {
                if (!id.isEmpty() && !seenIds.contains(id)) {
                    seenIds.insert(id);
                    mediaIds.append(id);
                }
            }
        }
    };
    collectMediaIds(m_meetingModel->getFullState(QStringLiteral("midweek")));
    collectMediaIds(m_meetingModel->getFullState(QStringLiteral("weekend")));
    for (const QVariant &folderValue : m_pinnedFolders->getFullState()) {
        const QStringList ids = folderValue.toMap().value(QStringLiteral("mediaIds")).toStringList();
        for (const QString &id : ids) {
            if (!id.isEmpty() && !seenIds.contains(id)) {
                seenIds.insert(id);
                mediaIds.append(id);
            }
        }
    }

    QVariantList mediaManifest;
    for (const QString &id : mediaIds) {
        const QVariantMap media = m_libraryModel->getRowById(id);
        if (!media.isEmpty())
            mediaManifest.append(media);
    }

    QJsonObject profile{
        {QStringLiteral("format"), QStringLiteral("MediaFlowMeetingProfile")},
        {QStringLiteral("formatVersion"), 1},
        {QStringLiteral("appVersion"), QStringLiteral(MEDIAFLOW_VERSION)},
        {QStringLiteral("state"), state},
        {QStringLiteral("media"), QJsonArray::fromVariantList(mediaManifest)}
    };

    QSaveFile file(filePath);
    if (!file.open(QIODevice::WriteOnly)) {
        qWarning() << "BroadcastController: couldn't open meeting profile for writing:"
                   << filePath << file.errorString();
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("Could not write the profile: %1").arg(file.errorString())}};
    }
    file.write(QJsonDocument(profile).toJson(QJsonDocument::Indented));
    if (!file.commit()) {
        qWarning() << "BroadcastController: couldn't save meeting profile:"
                   << filePath << file.errorString();
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("Could not save the profile: %1").arg(file.errorString())}};
    }
    return {{QStringLiteral("status"), QStringLiteral("success")},
            {QStringLiteral("message"), tr("Meeting profile exported to %1").arg(filePath)}};
}

QVariantMap BroadcastController::importMeetingProfile()
{
    const QString filePath = QFileDialog::getOpenFileName(
        nullptr, tr("Import Meeting Profile"), QString(),
        tr("MediaFlow meeting profiles (*.mfprofile *.json);;All files (*)"));
    if (filePath.isEmpty())
        return {{QStringLiteral("status"), QStringLiteral("cancelled")}};

    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly)) {
        qWarning() << "BroadcastController: couldn't open meeting profile:" << filePath
                   << file.errorString();
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("Could not read the profile: %1").arg(file.errorString())}};
    }
    if (file.size() > 20 * 1024 * 1024) {
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("The profile is larger than the 20 MB limit.")}};
    }

    QJsonParseError parseError;
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll(), &parseError);
    if (parseError.error != QJsonParseError::NoError || !document.isObject()) {
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("The selected file is not valid profile JSON.")}};
    }

    const QJsonObject profile = document.object();
    const QJsonObject state = profile.value(QStringLiteral("state")).toObject();
    const QJsonArray mediaArray = profile.value(QStringLiteral("media")).toArray();
    const QString meetingType = state.value(QStringLiteral("meetingType")).toString();
    if (profile.value(QStringLiteral("format")).toString()
            != QStringLiteral("MediaFlowMeetingProfile")
        || profile.value(QStringLiteral("formatVersion")).toInt() != 1
        || !state.value(QStringLiteral("midweek")).isArray()
        || !state.value(QStringLiteral("weekend")).isArray()
        || !state.value(QStringLiteral("pinnedFolders")).isArray()
        || !profile.value(QStringLiteral("media")).isArray()
        || (meetingType != QStringLiteral("midweek") && meetingType != QStringLiteral("weekend"))
        || mediaArray.size() > 10000) {
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("The file is not a supported MediaFlow meeting profile.")}};
    }

    QVariantList importedManifest;
    QHash<QString, QString> mediaIdMap;
    QHash<QString, QString> currentIdByPath;
    QHash<QString, QString> currentInputIdByPath;
    for (int i = 0; i < m_libraryModel->rowCount(); ++i) {
        const MediaLibraryModel::Row &row = m_libraryModel->rowAt(i);
        if (row.type == QStringLiteral("input"))
            currentInputIdByPath.insert(normalizedMediaPath(row.path), row.id);
        else
            currentIdByPath.insert(normalizedMediaPath(row.path), row.id);
    }

    QSet<QString> profileIds;
    QSet<QString> appendedPaths;
    const QSet<QString> supportedTypes{
        QStringLiteral("video"), QStringLiteral("audio"),
        QStringLiteral("image"), QStringLiteral("input")
    };
    QVariantList mediaToAppend;
    const QList<QCameraDevice> availableCameras = QMediaDevices::videoInputs();
    int unavailableCount = 0;
    for (const QJsonValue &value : mediaArray) {
        if (!value.isObject()) {
            return {{QStringLiteral("status"), QStringLiteral("error")},
                    {QStringLiteral("message"), tr("The profile contains an invalid media entry.")}};
        }
        QVariantMap media = value.toObject().toVariantMap();
        const QString oldId = media.value(QStringLiteral("id")).toString();
        const QString type = media.value(QStringLiteral("type")).toString();
        const QString path = media.value(QStringLiteral("absolutePath")).toString();
        if (oldId.isEmpty() || !supportedTypes.contains(type) || path.isEmpty()
            || profileIds.contains(oldId)) {
            return {{QStringLiteral("status"), QStringLiteral("error")},
                    {QStringLiteral("message"),
                     tr("The profile contains invalid, unsupported, or duplicate media entries.")}};
        }
        profileIds.insert(oldId);

        const QString pathKey = normalizedMediaPath(path);
        QHash<QString, QString> &pathMap = type == QStringLiteral("input")
            ? currentInputIdByPath : currentIdByPath;
        const bool pathAlreadyKnown = pathMap.contains(pathKey);
        QString currentId = pathMap.value(pathKey);
        if (currentId.isEmpty() && type == QStringLiteral("input")) {
            const QVariantMap existingInput = m_libraryModel->getRowById(oldId);
            if (existingInput.value(QStringLiteral("type")).toString() == QStringLiteral("input")
                && normalizedMediaPath(existingInput.value(QStringLiteral("absolutePath")).toString())
                    == pathKey)
                currentId = oldId;
        }
        if (currentId.isEmpty())
            currentId = oldId;

        const QVariantMap idCollision = m_libraryModel->getRowById(currentId);
        if (!idCollision.isEmpty()
            && (normalizedMediaPath(idCollision.value(QStringLiteral("absolutePath")).toString())
                    != pathKey
                || idCollision.value(QStringLiteral("type")).toString() != type)) {
            currentId = QUuid::createUuid().toString(QUuid::WithoutBraces);
        }
        if (!pathMap.contains(pathKey))
            pathMap.insert(pathKey, currentId);

        mediaIdMap.insert(oldId, currentId);
        media.insert(QStringLiteral("id"), currentId);
        importedManifest.append(media);

        const QFileInfo fileInfo(path);
        const bool available = type == QStringLiteral("input")
            ? std::any_of(availableCameras.cbegin(), availableCameras.cend(),
                          [&path](const QCameraDevice &camera) {
                              return QString::fromUtf8(camera.id()) == path;
                          })
            : fileInfo.isFile() && fileInfo.isReadable();
        if (!available)
            ++unavailableCount;

        if (type != QStringLiteral("input")
            && !pathAlreadyKnown
            && !appendedPaths.contains(normalizedMediaPath(path))) {
            mediaToAppend.append(media);
            appendedPaths.insert(normalizedMediaPath(path));
        }
    }

    const auto remapRows = [&mediaIdMap](const QJsonArray &array) {
        QVariantList rows = array.toVariantList();
        for (QVariant &rowValue : rows) {
            QVariantMap row = rowValue.toMap();
            for (const QString &key : {QStringLiteral("mediaIds"), QStringLiteral("workbookMediaIds")}) {
                QStringList ids = row.value(key).toStringList();
                for (QString &id : ids) {
                    if (mediaIdMap.contains(id))
                        id = mediaIdMap.value(id);
                }
                row.insert(key, ids);
            }
            rowValue = row;
        }
        return rows;
    };

    QVariantList midweek = remapRows(state.value(QStringLiteral("midweek")).toArray());
    QVariantList weekend = remapRows(state.value(QStringLiteral("weekend")).toArray());
    QVariantList pinnedFolders = state.value(QStringLiteral("pinnedFolders")).toArray().toVariantList();
    for (QVariant &folderValue : pinnedFolders) {
        QVariantMap folder = folderValue.toMap();
        QStringList ids = folder.value(QStringLiteral("mediaIds")).toStringList();
        for (QString &id : ids) {
            if (mediaIdMap.contains(id))
                id = mediaIdMap.value(id);
        }
        folder.insert(QStringLiteral("mediaIds"), ids);
        folderValue = folder;
    }

    const QString previousMeetingType = m_meetingType;
    m_libraryModel->appendFromVariantList(mediaToAppend);
    for (const QVariant &value : mediaToAppend)
        indexMediaAsset(value.toMap());
    m_profileMediaManifest = importedManifest;
    m_meetingModel->setFullState(QStringLiteral("midweek"), midweek);
    m_meetingModel->setFullState(QStringLiteral("weekend"), weekend);
    m_pinnedFolders->setFullState(pinnedFolders);
    m_meetingType = meetingType;
    m_meetingModel->loadMeeting(m_meetingType);
    applyLanguageCode(state.value(QStringLiteral("currentLanguageCode")).toString(m_languageCode),
                      false, false);
    if (previousMeetingType != m_meetingType)
        emit meetingTypeChanged();
    const QVariantList activeSchedule = m_meetingModel->getFullState(m_meetingType);
    if (!activeSchedule.isEmpty())
        selectSegment(activeSchedule.first().toMap().value(QStringLiteral("id")).toString());
    else
        selectSegment(QString());

    const bool saved = saveState();
    const QString message = saved
        ? tr("Profile imported. %1 media path(s) are unavailable and will need relinking.")
              .arg(unavailableCount)
        : tr("Profile applied for this session, but could not be saved. Check the app log.");
    return {{QStringLiteral("status"), saved ? QStringLiteral("success") : QStringLiteral("warning")},
            {QStringLiteral("message"), message},
            {QStringLiteral("unavailableCount"), unavailableCount}};
}

void BroadcastController::setMeetingLive(bool live)
{
    if (m_isMeetingLive != live) {
        m_isMeetingLive = live;
        emit isMeetingLiveChanged();
    }
}

// BGM
void BroadcastController::scanBgmFolder()
{
    QStringList bgmDirs;
    if (m_bgmUseCustomFolder && !m_bgmCustomFolder.isEmpty()) {
        bgmDirs << m_bgmCustomFolder;
    } else {
        QString home = QStandardPaths::writableLocation(QStandardPaths::HomeLocation);
        bgmDirs << home + "/Music/MediaFlow/BGM";
        bgmDirs << home + "/Music";
        bgmDirs << home + "/Videos/JWLibrary";
    }

    const QStringList audioFilters = {
        "*.mp3", "*.m4a", "*.wav", "*.flac", "*.ogg", "*.aac", "*.wma"
    };

    QStringList discovered;
    for (const QString &dir : bgmDirs) {
        if (!QDir(dir).exists()) continue;
        QDirIterator it(dir, audioFilters, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext())
            discovered.append(it.next());
    }
    m_bgmStore->addPathsToLibrary(discovered);
    emit bgmChanged();
    emit bgmLibraryChanged();
    saveState();
}

void BroadcastController::refreshBgmLibrary()
{
    if (m_bgmStore->bgmLibraryTracks().isEmpty()) {
        scanBgmFolder();
    }
}

bool BroadcastController::createBgmPlaylist(const QString &name)
{
    const bool created = m_bgmStore->createBgmPlaylist(name);
    if (created)
        saveState();
    return created;
}

void BroadcastController::selectBgmPlaylist(const QString &name)
{
    m_bgmStore->selectBgmPlaylist(name);
    saveState();
}

void BroadcastController::addBgmTracksToPlaylist(const QStringList &paths)
{
    m_bgmStore->addBgmTracksToPlaylist(paths);
    saveState();
}

void BroadcastController::addFilesToBgm(const QStringList &paths)
{
    m_bgmStore->addPathsToLibrary(paths, true);
    saveState();
}

void BroadcastController::playBgmTrack(int index)
{
    m_bgmStore->playBgmTrack(index);
}

void BroadcastController::playBgmFile(const QString &path)
{
    m_bgmStore->playBgmFile(path);
    saveState();
}

void BroadcastController::removeBgmTrack(int index)
{
    m_bgmStore->removeBgmTrack(index);
    saveState();
}

void BroadcastController::clearBgmPlaylist()
{
    m_bgmStore->clearBgmPlaylist();
    saveState();
}

void BroadcastController::browseAndAddBgmFiles()
{
    const QString startDir = m_bgmCustomFolder.isEmpty()
        ? QStandardPaths::writableLocation(QStandardPaths::MusicLocation)
        : m_bgmCustomFolder;
    const QStringList files = QFileDialog::getOpenFileNames(
        nullptr, tr("Add Music"), startDir,
        tr("Audio Files (*.mp3 *.m4a *.wav *.flac *.ogg *.aac *.wma)"));
    if (!files.isEmpty())
        addFilesToBgm(files);
}

void BroadcastController::setBgmUseCustomFolder(bool enabled)
{
    if (m_bgmUseCustomFolder == enabled) return;
    m_bgmUseCustomFolder = enabled;
    emit bgmSettingsChanged();
    scanBgmFolder();
    saveState();
}

void BroadcastController::browseBgmFolder()
{
    const QString startDir = m_bgmCustomFolder.isEmpty()
        ? QStandardPaths::writableLocation(QStandardPaths::MusicLocation)
        : m_bgmCustomFolder;
    const QString dir = QFileDialog::getExistingDirectory(nullptr, tr("Choose Background Music Folder"), startDir);
    if (dir.isEmpty()) return;
    m_bgmCustomFolder = dir;
    m_bgmUseCustomFolder = true;
    emit bgmSettingsChanged();
    scanBgmFolder();
    saveState();
}

void BroadcastController::browseExtendedFeedBackground()
{
    const QString filter = tr("Images and Videos (*.jpg *.jpeg *.png *.webp *.mp4 *.m4v *.mov *.mkv *.mpeg *.mpg)");
    const QString startDir = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    const QString file = QFileDialog::getOpenFileName(nullptr, tr("Choose Extended Feed Background"), startDir, filter);
    if (file.isEmpty()) return;

    static const QStringList imageExt = {"jpg", "jpeg", "png", "webp"};
    const QString ext = QFileInfo(file).suffix().toLower();
    m_extendedFeedBackgroundPath = file;
    m_extendedFeedBackgroundType = imageExt.contains(ext) ? QStringLiteral("image") : QStringLiteral("video");
    emit extendedFeedBackgroundChanged();
    saveState();
}

void BroadcastController::setAnnouncementTitle(const QString &title)
{
    if (m_announcementTitle == title)
        return;
    m_announcementTitle = title;
    emit announcementChanged();
}

void BroadcastController::setAnnouncementText(const QString &text)
{
    if (m_announcementText == text)
        return;
    m_announcementText = text;
    emit announcementChanged();
}

void BroadcastController::setAnnouncementVisible(bool visible)
{
    if (visible && m_announcementTitle.trimmed().isEmpty()
        && m_announcementText.trimmed().isEmpty()) {
        qWarning() << "BroadcastController: cannot show an empty announcement.";
        return;
    }
    if (m_announcementVisible == visible)
        return;
    m_announcementVisible = visible;
    emit announcementChanged();
}

QString BroadcastController::workbookStatus() const
{
    return m_workbookManager ? m_workbookManager->status() : QString();
}

void BroadcastController::refreshWorkbook()
{
    if (m_workbookManager) m_workbookManager->refreshNow();
}

QVariantList BroadcastController::availableWorkbookWeeks() const
{
    return m_workbookManager ? m_workbookManager->availableWeeks() : QVariantList();
}

void BroadcastController::selectWorkbookWeek(const QString &isoDate)
{
    if (!m_workbookManager) return;
    const QDate date = isoDate.isEmpty() ? QDate() : QDate::fromString(isoDate, Qt::ISODate);
    m_workbookManager->selectWeek(date);
}

void BroadcastController::lookupPublicTalk(int talkNumber)
{
    if (m_workbookManager)
        m_workbookManager->lookupPublicTalk(talkNumber);
}

void BroadcastController::clearExtendedFeedBackground()
{
    if (m_extendedFeedBackgroundPath.isEmpty()) return;
    m_extendedFeedBackgroundPath.clear();
    m_extendedFeedBackgroundType.clear();
    emit extendedFeedBackgroundChanged();
    saveState();
}

void BroadcastController::toggleBgmPlayback()
{
    if (m_bgmStore->bgmCount() == 0 && m_bgmStore->bgmLibraryTracks().isEmpty())
        scanBgmFolder();
    m_bgmStore->toggleBgmPlayback();
}

void BroadcastController::nextBgm()
{
    m_bgmStore->nextBgm();
}

void BroadcastController::backBgm()
{
    m_bgmStore->backBgm();
}

void BroadcastController::stopBgm()
{
    m_bgmStore->stopBgm();
}

void BroadcastController::fadeOutBgm(int durationMs)
{
    m_bgmStore->fadeOutBgm(durationMs);
}

void BroadcastController::setBgmShuffle(bool enabled)
{
    m_bgmStore->setShuffle(enabled);
    saveState();
}

bool BroadcastController::bgmShuffle() const
{
    return m_bgmStore->shuffle();
}

qreal BroadcastController::bgmVolume() const
{
    return m_bgmStore->volume();
}

void BroadcastController::setBgmVolume(qreal volume)
{
    m_bgmStore->setVolume(volume);
    saveState();
}

int BroadcastController::bgmRepeatMode() const
{
    return m_bgmStore->repeatMode();
}

void BroadcastController::setBgmRepeatMode(int mode)
{
    m_bgmStore->setRepeatMode(mode);
    saveState();
}

void BroadcastController::cycleBgmRepeatMode()
{
    setBgmRepeatMode((bgmRepeatMode() + 1) % 3);
}

int BroadcastController::bgmPositionMs() const
{
    return m_bgmStore->bgmPositionMs();
}

int BroadcastController::bgmDurationMs() const
{
    return m_bgmStore->bgmDurationMs();
}

QVariantList BroadcastController::bgmPlaylistTracks() const
{
    return m_bgmStore->bgmPlaylistTracks();
}

QVariantList BroadcastController::bgmLibraryTracks() const
{
    return m_bgmStore->bgmLibraryTracks();
}

QStringList BroadcastController::bgmPlaylistNames() const
{
    return m_bgmStore->bgmPlaylistNames();
}

QString BroadcastController::currentBgmPlaylistName() const
{
    return m_bgmStore->currentBgmPlaylistName();
}

void BroadcastController::requestBgmThumbnail(const QString &path)
{
    if (!m_thumbManager || path.isEmpty()
        || !m_bgmStore->artworkForPath(path).isEmpty()
        || m_bgmThumbnailRequests.contains(path)) {
        return;
    }

    m_bgmThumbnailRequests.insert(path);
    m_thumbManager->enqueue(QStringLiteral("bgm-track:") + path, path,
                            QStringLiteral("audio"));
}

void BroadcastController::seekBgm(int ms)
{
    m_bgmStore->seekBgm(ms);
}

QString BroadcastController::bgmPath() const
{
    return m_bgmStore->bgmPath();
}

QString BroadcastController::bgmCoverArt() const
{
    return m_bgmStore->bgmCoverArt();
}

bool BroadcastController::isPlayingBgm() const
{
    return m_bgmStore->isPlayingBgm();
}

QString BroadcastController::bgmTrackName() const
{
    return m_bgmStore->bgmTrackName();
}

int BroadcastController::bgmCount() const
{
    return m_bgmStore->bgmCount();
}

int BroadcastController::bgmIndex() const
{
    return m_bgmStore->bgmIndex();
}

void BroadcastController::syncImportedBgmTracks()
{
    if (!m_bgmStore || !m_libraryModel)
        return;
    QVariantList tracks;
    tracks.reserve(m_libraryModel->rowCount());
    for (int i = 0; i < m_libraryModel->rowCount(); ++i) {
        const QModelIndex index = m_libraryModel->index(i);
        if (m_libraryModel->data(index, MediaLibraryModel::TypeRole).toString()
            != QStringLiteral("audio")) {
            continue;
        }
        tracks.append(QVariantMap{
            {QStringLiteral("path"), m_libraryModel->data(index, MediaLibraryModel::PathRole).toString()},
            {QStringLiteral("name"), m_libraryModel->data(index, MediaLibraryModel::NameRole).toString()},
            {QStringLiteral("thumbnailPath"), m_libraryModel->data(index, MediaLibraryModel::ThumbnailRole).toString()}
        });
    }
    m_bgmStore->setImportedLibraryTracks(tracks);
}

void BroadcastController::requestScanJwMedia()
{
    ensureExtractor();
    m_scanStatus = tr("Scanning JW Library assets...");
    emit scanStatusChanged();
    m_extractor->startScan();
}

void BroadcastController::requestScanCustomFolder()
{
    QString dir = QFileDialog::getExistingDirectory(nullptr, tr("Select Media Folder"), "");
    if (dir.isEmpty()) return;
    ensureExtractor();
    m_scanStatus = tr("Scanning custom folder...");
    emit scanStatusChanged();
    m_extractor->scanDirectory(dir);
}

void BroadcastController::stageMedia(const QString &assetId)
{
    for (int i = 0; i < m_libraryModel->rowCount(); ++i) {
        QModelIndex idx = m_libraryModel->index(i);
        if (m_libraryModel->data(idx, MediaLibraryModel::IdRole).toString() == assetId) {
            MediaAsset asset;
            asset.id = assetId;
            asset.absolutePath = m_libraryModel->data(idx, MediaLibraryModel::PathRole).toString();
            asset.type = m_libraryModel->data(idx, MediaLibraryModel::TypeRole).toString();
            asset.name = m_libraryModel->data(idx, MediaLibraryModel::NameRole).toString();
            asset.thumbnailPath = m_libraryModel->data(idx, MediaLibraryModel::ThumbnailRole).toString();
            m_broadcastEngine->setPreviewAsset(asset);
            break;
        }
    }
}

void BroadcastController::playPinnedFolderInPreview(const QString &folderId)
{
    if (!m_pinnedFolders) return;

    QStringList playable;
    for (const QString &id : m_pinnedFolders->mediaIdsForFolder(folderId)) {
        const QVariantMap row = m_libraryModel->getRowById(id);
        const QString type = row.value(QStringLiteral("type")).toString();
        if (type == QStringLiteral("video") || type == QStringLiteral("image"))
            playable << id;
    }
    if (playable.isEmpty()) return;

    m_previewPlaylistIds = playable;
    m_previewPlaylistIndex = 0;
    m_previewPlaylistFolderName = m_pinnedFolders->nameForFolder(folderId);
    emit previewPlaylistChanged();
    stageMedia(m_previewPlaylistIds.first());
}

void BroadcastController::stopPreviewPlaylist()
{
    if (m_previewPlaylistIds.isEmpty()) return;
    m_previewPlaylistIds.clear();
    m_previewPlaylistIndex = -1;
    m_previewPlaylistFolderName.clear();
    emit previewPlaylistChanged();
}

void BroadcastController::advancePreviewPlaylist()
{
    if (m_previewPlaylistIds.isEmpty()) return;
    m_previewPlaylistIndex = (m_previewPlaylistIndex + 1) % m_previewPlaylistIds.size();
    stageMedia(m_previewPlaylistIds.at(m_previewPlaylistIndex));
}

void BroadcastController::playPinnedFolderLive(const QString &folderId)
{
    if (!m_pinnedFolders || !m_broadcastEngine) return;

    QStringList playable;
    for (const QString &id : m_pinnedFolders->mediaIdsForFolder(folderId)) {
        const QVariantMap row = m_libraryModel->getRowById(id);
        const QString type = row.value(QStringLiteral("type")).toString();
        if (type == QStringLiteral("video") || type == QStringLiteral("image"))
            playable << id;
    }
    if (playable.isEmpty()) return;

    m_livePlaylistIds = playable;
    m_livePlaylistIndex = 0;
    m_livePlaylistFolderName = m_pinnedFolders->nameForFolder(folderId);
    emit livePlaylistChanged();
    stageMedia(m_livePlaylistIds.first());
    m_broadcastEngine->takeLive();
}

void BroadcastController::stopLivePlaylist()
{
    if (m_livePlaylistIds.isEmpty()) return;
    m_livePlaylistIds.clear();
    m_livePlaylistIndex = -1;
    m_livePlaylistFolderName.clear();
    emit livePlaylistChanged();
}

void BroadcastController::advanceLivePlaylist()
{
    if (m_livePlaylistIds.isEmpty() || !m_broadcastEngine) return;
    m_livePlaylistIndex = (m_livePlaylistIndex + 1) % m_livePlaylistIds.size();
    stageMedia(m_livePlaylistIds.at(m_livePlaylistIndex));
    m_broadcastEngine->takeLive();
}

void BroadcastController::findAndStageSong(int songNumber, const QString &languageCode, const QString &targetSegmentId)
{
    const QString lang = languageCode.isEmpty() ? m_languageCode : languageCode;
    resolveSongToSegment(songNumber, lang, targetSegmentId, true);
}

void BroadcastController::renameCategory(const QString &oldName, const QString &newName) { m_libraryModel->renameCategory(oldName, newName); saveState(); }
void BroadcastController::removeMedia(const QString &id) { m_libraryModel->removeMedia(id); saveState(); }

QVariantList BroadcastController::missingMedia() const
{
    QVariantList missing;
    for (int i = 0; i < m_libraryModel->rowCount(); ++i) {
        const MediaLibraryModel::Row &row = m_libraryModel->rowAt(i);
        if (row.type == QStringLiteral("input"))
            continue;
        const QFileInfo fileInfo(row.path);
        if (fileInfo.isFile() && fileInfo.isReadable())
            continue;
        missing.append(QVariantMap{
            {QStringLiteral("id"), row.id},
            {QStringLiteral("name"), row.name},
            {QStringLiteral("path"), row.path},
            {QStringLiteral("type"), row.type},
            {QStringLiteral("category"), row.category}
        });
    }
    return missing;
}

QVariantMap BroadcastController::relinkMedia(const QString &id)
{
    const QVariantMap media = m_libraryModel->getRowById(id);
    if (media.isEmpty() || media.value(QStringLiteral("type")).toString() == QStringLiteral("input")) {
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("This media item cannot be relinked.")}};
    }

    const QString type = media.value(QStringLiteral("type")).toString();
    const QString filter = type == QStringLiteral("video")
        ? tr("Video files (*.mp4 *.m4v *.mov *.mkv *.avi *.mpeg *.mpg)")
        : type == QStringLiteral("image")
            ? tr("Image files (*.jpg *.jpeg *.png *.webp)")
            : tr("Audio files (*.mp3 *.m4a *.wav)");
    const QString selectedPath = QFileDialog::getOpenFileName(
        nullptr, tr("Relink %1").arg(media.value(QStringLiteral("name")).toString()),
        QFileInfo(media.value(QStringLiteral("absolutePath")).toString()).absolutePath(), filter);
    if (selectedPath.isEmpty())
        return {{QStringLiteral("status"), QStringLiteral("cancelled")}};

    const QFileInfo fileInfo(selectedPath);
    if (!fileInfo.isFile() || !fileInfo.isReadable()) {
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("The selected file is missing or unreadable.")}};
    }

    const QString suffix = fileInfo.suffix().toLower();
    const QStringList extensions = type == QStringLiteral("video")
        ? QStringList{QStringLiteral("mp4"), QStringLiteral("m4v"), QStringLiteral("mov"),
                      QStringLiteral("mkv"), QStringLiteral("avi"), QStringLiteral("mpeg"),
                      QStringLiteral("mpg")}
        : type == QStringLiteral("image")
            ? QStringList{QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("png"),
                          QStringLiteral("webp")}
            : QStringList{QStringLiteral("mp3"), QStringLiteral("m4a"), QStringLiteral("wav")};
    if (!extensions.contains(suffix)) {
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("The selected file is not a supported %1.").arg(type)}};
    }

    const QString newPath = fileInfo.absoluteFilePath();
    for (int i = 0; i < m_libraryModel->rowCount(); ++i) {
        const MediaLibraryModel::Row &row = m_libraryModel->rowAt(i);
        if (row.id != id && normalizedMediaPath(row.path) == normalizedMediaPath(newPath)) {
            return {{QStringLiteral("status"), QStringLiteral("error")},
                    {QStringLiteral("message"), tr("That file is already in the media library.")}};
        }
    }

    if (!m_libraryModel->updatePath(id, newPath)) {
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("Could not update the media-library entry.")}};
    }
    m_libraryModel->updateName(id, fileInfo.completeBaseName());
    const QString thumbnailPath = type == QStringLiteral("image")
        ? QUrl::fromLocalFile(newPath).toString() : QString();
    m_libraryModel->updateThumbnail(id, thumbnailPath);
    for (QVariant &value : m_profileMediaManifest) {
        QVariantMap item = value.toMap();
        if (item.value(QStringLiteral("id")).toString() != id)
            continue;
        item.insert(QStringLiteral("absolutePath"), newPath);
        item.insert(QStringLiteral("name"), fileInfo.completeBaseName());
        item.insert(QStringLiteral("thumbnailPath"), thumbnailPath);
        value = item;
    }
    clearMediaIndexes();
    for (int i = 0; i < m_libraryModel->rowCount(); ++i) {
        const QString assetId = m_libraryModel->rowAt(i).id;
        indexMediaAsset(m_libraryModel->getRowById(assetId));
    }
    if (type != QStringLiteral("image") && m_thumbManager)
        m_thumbManager->enqueue(id, newPath, type);

    const bool saved = saveState();
    return {{QStringLiteral("status"), saved ? QStringLiteral("success") : QStringLiteral("warning")},
            {QStringLiteral("message"), saved
                 ? tr("Media relinked successfully.")
                 : tr("Media relinked for this session, but could not be saved.")}};
}

QVariantMap BroadcastController::removeMissingMedia(const QString &id)
{
    const QVariantMap media = m_libraryModel->getRowById(id);
    if (media.isEmpty() || media.value(QStringLiteral("type")).toString() == QStringLiteral("input"))
        return {{QStringLiteral("status"), QStringLiteral("error")},
                {QStringLiteral("message"), tr("The media-library entry no longer exists.")}};

    const QFileInfo fileInfo(media.value(QStringLiteral("absolutePath")).toString());
    if (fileInfo.isFile() && fileInfo.isReadable())
        return {{QStringLiteral("status"), QStringLiteral("warning")},
                {QStringLiteral("message"), tr("The file is available now; refresh the missing-media list.")}};

    for (const QString &meetingType : {QStringLiteral("midweek"), QStringLiteral("weekend")}) {
        QVariantList rows = m_meetingModel->getFullState(meetingType);
        for (QVariant &value : rows) {
            QVariantMap row = value.toMap();
            QStringList mediaIds = row.value(QStringLiteral("mediaIds")).toStringList();
            mediaIds.removeAll(id);
            row.insert(QStringLiteral("mediaIds"), mediaIds);
            QStringList workbookMediaIds = row.value(QStringLiteral("workbookMediaIds")).toStringList();
            workbookMediaIds.removeAll(id);
            row.insert(QStringLiteral("workbookMediaIds"), workbookMediaIds);
            value = row;
        }
        m_meetingModel->setFullState(meetingType, rows);
    }
    for (const QVariant &value : m_pinnedFolders->getFullState())
        m_pinnedFolders->removeMedia(value.toMap().value(QStringLiteral("id")).toString(), id);
    m_profileMediaManifest.erase(
        std::remove_if(m_profileMediaManifest.begin(), m_profileMediaManifest.end(),
                       [&id](const QVariant &value) {
                           return value.toMap().value(QStringLiteral("id")).toString() == id;
                       }),
        m_profileMediaManifest.end());
    m_libraryModel->removeMedia(id);
    clearMediaIndexes();
    for (int i = 0; i < m_libraryModel->rowCount(); ++i) {
        const QString assetId = m_libraryModel->rowAt(i).id;
        indexMediaAsset(m_libraryModel->getRowById(assetId));
    }
    if (!m_selectedSegmentId.isEmpty())
        selectSegment(m_selectedSegmentId);

    const bool saved = saveState();
    return {{QStringLiteral("status"), saved ? QStringLiteral("success") : QStringLiteral("warning")},
            {QStringLiteral("message"), saved
                 ? tr("Missing media removed and its schedule and collection links cleared.")
                 : tr("Media removed for this session, but could not be saved.")}};
}

bool BroadcastController::hasSecondaryScreen() const { return QGuiApplication::screens().size() > 1; }
void BroadcastController::updateScreenCount() { emit hasSecondaryScreenChanged(); if (m_feedExtended) openAudienceWindow(); }

void BroadcastController::setExtendedFeedScreenIndex(int index)
{
    if (m_extendedFeedScreenIndex == index) return;
    m_extendedFeedScreenIndex = index;
    emit extendedFeedScreenIndexChanged();
    saveState();
    if (m_feedExtended) openAudienceWindow();
}

QVariantList BroadcastController::availableScreens() const
{
    QVariantList result;
    const QList<QScreen *> screens = QGuiApplication::screens();
    QScreen *primary = QGuiApplication::primaryScreen();
    for (int i = 0; i < screens.size(); ++i) {
        QVariantMap m;
        m.insert("index", i);
        QScreen *s = screens.at(i);
        QString label = s->name();
        if (label.isEmpty()) label = tr("Display %1").arg(i + 1);
        const QString resolution = QStringLiteral("%1 \u00d7 %2")
                                       .arg(s->geometry().width())
                                       .arg(s->geometry().height());
        m.insert("name", QStringLiteral("%1 (%2\u00d7%3)").arg(label).arg(s->geometry().width()).arg(s->geometry().height()));
        m.insert("shortName", tr("Display %1").arg(i + 1));
        m.insert("resolution", resolution);
        m.insert("isPrimary", s == primary);
        result << m;
    }
    return result;
}

QVariantMap BroadcastController::findSong(int num, const QString &lang, bool prefVideo, const QString &track)
{
    const QString type = prefVideo ? QStringLiteral("video") : QStringLiteral("audio");
    QVariantMap result = m_songIndex.value(songIndexKey(lang, num, type, track));
    if (result.isEmpty())
        result = m_songIndex.value(songIndexKey(lang, num, type));
    if (result.isEmpty())
        result = getSong(num, lang);

    if (!result.value(QStringLiteral("found")).toBool())
        return result;

    result.insert(QStringLiteral("preferredType"), type);
    result.insert(QStringLiteral("preferredTrack"), track);
    return result;
}

QVariantMap BroadcastController::getSong(int number, const QString &langCode) const
{
    QVariantMap result = m_songIndex.value(songIndexKey(langCode, number));
    if (result.isEmpty()) {
        result.insert(QStringLiteral("found"), false);
        result.insert(QStringLiteral("code"), SongSearchUtils::normalizeLanguageCode(langCode));
        result.insert(QStringLiteral("songNumber"), number);
        result.insert(QStringLiteral("languageName"), SongSearchUtils::languageNameForCode(langCode));
        return result;
    }

    result.insert(QStringLiteral("found"), true);
    if (!result.contains(QStringLiteral("path")))
        result.insert(QStringLiteral("path"), result.value(QStringLiteral("absolutePath")));
    return result;
}


// Shows a borderless output window covering `screen`, but deliberately NOT via
// showFullScreen() and one pixel short of the screen's height. Windows treats
// an OpenGL window that exactly covers a monitor as fullscreen and switches
// its presentation path; every time another window of the app (the operator
// UI) then gets activated or clicked, that monitor blinks black or the video
// stutters. A plain frameless window that doesn't quite cover the monitor
// keeps the normal composited path, so the operator can freely multitask.
static void showBorderlessOnScreen(QQuickWindow *window, QScreen *screen)
{
    const QRect g = screen->geometry();
    window->setScreen(screen);
    window->setGeometry(g.x(), g.y(), g.width(), g.height() - 1);
    window->show();
}

void BroadcastController::openAudienceWindow()
{
    const QList<QScreen *> screens = QGuiApplication::screens();
    QScreen *targetScreen = nullptr;
    if (m_extendedFeedScreenIndex >= 0 && m_extendedFeedScreenIndex < screens.size())
        targetScreen = screens.at(m_extendedFeedScreenIndex);
    if (!targetScreen)
        targetScreen = screens.size() > 1 ? screens.at(1) : QGuiApplication::primaryScreen();

    if (!m_audienceWindow) {
        QQmlComponent component(m_engine, QUrl(QStringLiteral("qrc:/MediaFlow/qml/AudienceWindow.qml")));
        if (component.status() != QQmlComponent::Ready) {
            qWarning() << "AudienceWindow component failed:" << component.errors();
            m_feedExtended = false;
            emit feedExtendedChanged();
            return;
        }
        QObject *created = component.create();
        m_audienceWindow = qobject_cast<QQuickWindow *>(created);
        if (!m_audienceWindow) {
            qWarning() << "AudienceWindow did not create a QQuickWindow:" << created;
            if (created)
                created->deleteLater();
            m_feedExtended = false;
            emit feedExtendedChanged();
            return;
        }
    }

    if (m_audienceWindow) {
        m_audienceWindow->hide();
        if (targetScreen)
            m_audienceWindow->setScreen(targetScreen);
        if (screens.size() > 1) {
            showBorderlessOnScreen(m_audienceWindow, targetScreen);
        } else {
            // No raise()/requestActivate() here either -- a pure display
            // output never needs OS input focus (see AudienceWindow.qml's
            // Qt.WindowDoesNotAcceptFocus), and requesting it anyway forces
            // an OS-level activation event that can stall every other
            // top-level window's rendering for a frame or two.
            m_audienceWindow->resize(1280, 720);
            m_audienceWindow->show();
        }
        m_feedExtended = true;
        emit feedExtendedChanged();
    }
}

void BroadcastController::closeAudienceWindow() { if (m_audienceWindow) m_audienceWindow->hide(); m_feedExtended = false; emit feedExtendedChanged(); }
void BroadcastController::toggleAudienceWindow() { if (m_feedExtended) closeAudienceWindow(); else openAudienceWindow(); }

void BroadcastController::setTimerScreenIndex(int index)
{
    if (m_timerScreenIndex == index) return;
    m_timerScreenIndex = index;
    emit timerScreenIndexChanged();
    saveState();
    // Re-place the window immediately if it's already up, rather than
    // waiting for the next toggle, so picking a screen while the timer is
    // already showing takes effect right away.
    if (m_timerWindow && m_timerWindow->isVisible())
        setTimerFullScreenActive(true);
}

void BroadcastController::setTimerFullScreenActive(bool active)
{
    if (!active) {
        if (m_timerWindow) m_timerWindow->hide();
        return;
    }

    const QList<QScreen *> screens = QGuiApplication::screens();
    QScreen *targetScreen = nullptr;
    if (m_timerScreenIndex >= 0 && m_timerScreenIndex < screens.size())
        targetScreen = screens.at(m_timerScreenIndex);

    if (!targetScreen) {
        // No dedicated screen chosen (or the previously chosen one is no
        // longer connected) -- this used to silently guess screens.at(1),
        // which could land the countdown on the operator's own display in
        // front of everyone. Require an explicit pick in Settings instead;
        // TimerPanel's confirmation dialog is what normally prevents
        // reaching this path at all.
        qWarning() << "Full-screen timer: no dedicated screen configured (Settings > Displays > Timer).";
        return;
    }

    if (!m_timerWindow) {
        QQmlComponent component(m_engine, QUrl(QStringLiteral("qrc:/MediaFlow/qml/TimerWindow.qml")));
        if (component.status() != QQmlComponent::Ready) {
            qWarning() << "TimerWindow component failed:" << component.errors();
            return;
        }
        QObject *created = component.create();
        m_timerWindow = qobject_cast<QQuickWindow *>(created);
        if (!m_timerWindow) {
            qWarning() << "TimerWindow did not create a QQuickWindow:" << created;
            if (created) created->deleteLater();
            return;
        }
    }

    m_timerWindow->hide();
    showBorderlessOnScreen(m_timerWindow, targetScreen);
}

bool BroadcastController::openZoomWindow()
{
    if (!m_zoomWindow) {
        QQmlComponent component(m_engine, QUrl(QStringLiteral("qrc:/MediaFlow/qml/VirtualCameraWindow.qml")));
        if (component.status() != QQmlComponent::Ready) {
            qWarning() << "VirtualCameraWindow component failed:" << component.errors();
            return false;
        }

        QObject *created = component.create();
        m_zoomWindow = qobject_cast<QQuickWindow *>(created);
        if (!m_zoomWindow) {
            qWarning() << "VirtualCameraWindow did not create a QQuickWindow:" << created;
            if (created)
                created->deleteLater();
            return false;
        }
    }

    // Must be positioned on an actual monitor -- Qt Quick never fires
    // afterRendering for a window entirely outside every screen's bounds
    // (confirmed live: the previous (-10000,-10000) placement left
    // VirtualCameraManager::onAfterRendering never firing at all, so no
    // frame was ever captured, regardless of the shared-memory protocol
    // underneath). WindowStaysOnBottomHint (set in VirtualCameraWindow.qml)
    // keeps it out of the operator's way while still rendering.
    //
    // Sized so the window is exactly 1920x1080 *device* pixels: the capture
    // reads back size()*devicePixelRatio(), so a plain 1920x1080 logical
    // window on a 125%/150% display would be 2400x1350/2880x1620 pixels and
    // need a slow CPU downscale on every frame.
    const qreal zoomDpr = qMax<qreal>(1.0, m_zoomWindow->devicePixelRatio());
    m_zoomWindow->setGeometry(0, 0, qRound(1920 / zoomDpr), qRound(1080 / zoomDpr));
    m_zoomWindow->show();
    m_zoomWindow->lower();

#ifdef Q_OS_WIN
    // Being on-screen (required above) still means whatever's behind every
    // other window shows this window's own content through any gap on the
    // operator's own desktop -- confirmed live. WS_EX_LAYERED + alpha=0
    // makes DWM composite it as fully transparent (nothing drawn to the
    // display) without touching the window's own GL backbuffer, which
    // VirtualCameraManager::onAfterRendering reads via glReadPixels
    // directly from the GL context, not from what DWM shows -- so capture
    // keeps working exactly as before, just invisible to the operator.
    // Applied once per window instance (winId() is stable once created).
    if (!m_zoomWindowHidden) {
        HWND hwnd = reinterpret_cast<HWND>(m_zoomWindow->winId());
        LONG_PTR exStyle = GetWindowLongPtr(hwnd, GWL_EXSTYLE);
        SetWindowLongPtr(hwnd, GWL_EXSTYLE, exStyle | WS_EX_LAYERED);
        SetLayeredWindowAttributes(hwnd, 0, 0, LWA_ALPHA);
        m_zoomWindowHidden = true;
    }
#endif
    return true;
}

void BroadcastController::setWebcamFallbackEnabled(bool enabled)
{
    if (m_webcamFallbackEnabled == enabled) return;
    m_webcamFallbackEnabled = enabled;
    emit webcamFallbackEnabledChanged();
    saveState();
}

QVariantMap BroadcastController::defaultShortcutKeys()
{
    return QVariantMap{
        {QStringLiteral("cut"), QStringLiteral("C")},
        {QStringLiteral("take"), QStringLiteral("T")},
        {QStringLiteral("pauseProgram"), QStringLiteral("P")},
        {QStringLiteral("goLive"), QStringLiteral("G")},
        {QStringLiteral("broadcastZoom"), QStringLiteral("Z")},
        {QStringLiteral("webcamToggle"), QStringLiteral("W")},
        {QStringLiteral("extendFeed"), QStringLiteral("F")},
    };
}

void BroadcastController::setShortcutKey(const QString &action, const QString &keySequence)
{
    if (!m_shortcutKeys.contains(action)) return;
    if (m_shortcutKeys.value(action).toString() == keySequence) return;

    if (!keySequence.isEmpty()) {
        // No two actions may share a key -- a Shortcut item with a
        // duplicate sequence would fire both bindings on one keypress.
        for (auto it = m_shortcutKeys.begin(); it != m_shortcutKeys.end(); ++it) {
            if (it.key() != action && it.value().toString() == keySequence)
                it.value() = QString();
        }
    }
    m_shortcutKeys[action] = keySequence;
    emit shortcutKeysChanged();
    saveState();
}

void BroadcastController::resetShortcutKeys()
{
    m_shortcutKeys = defaultShortcutKeys();
    emit shortcutKeysChanged();
    saveState();
}

bool BroadcastController::hasVirtualCameraDriver() const
{
    // MediaFlow feeds VirtualCameraManager's output directly into OBS
    // Studio's own virtual-camera shared-memory protocol (see
    // ObsVirtualCamWriter) -- installing OBS Studio once registers its
    // DirectShow filter ("OBS Virtual Camera") system-wide; OBS Studio
    // itself never needs to run. Qt6's QMediaDevices enumerates cameras via
    // Windows Media Foundation, which doesn't reliably surface classic
    // DirectShow-only capture filters (confirmed with the previous
    // UnityCapture-based driver: correctly registered, verified in the
    // registry, yet never appeared in QMediaDevices::videoInputs()). So
    // check what the question is actually asking -- "is the driver
    // installed" -- directly against the registry's DirectShow video
    // capture sources category, which is authoritative regardless of what
    // any particular app's camera picker shows.
    QSettings reg(QStringLiteral("HKEY_LOCAL_MACHINE\\SOFTWARE\\Classes\\CLSID\\{860BB310-5D01-11d0-BD3B-00A0C911CE86}\\Instance"),
                  QSettings::NativeFormat);
    const QStringList instances = reg.childGroups();
    for (const QString &instance : instances) {
        const QString friendlyName = reg.value(instance + QStringLiteral("/FriendlyName")).toString();
        if (friendlyName.contains(QStringLiteral("OBS Virtual Camera"), Qt::CaseInsensitive))
            return true;
    }

    return false;
}

void BroadcastController::toggleZoomBroadcast() { 
    qDebug() << "toggleZoomBroadcast() clicked!";
    if (m_vcamManager->isBroadcasting()) {
        m_vcamManager->stop();
        if (m_zoomWindow)
            m_zoomWindow->hide();
        m_duckingExemptionTimer->stop();
    } else {
        if (!hasVirtualCameraDriver()) {
            qWarning() << "OBS Virtual Camera is not installed or not detected.";
        } else if (openZoomWindow() && m_zoomWindow) {
            m_vcamManager->start(m_zoomWindow.data());
            // Re-apply the ducking exemption -- Zoom joining/activating its
            // call session is exactly the trigger Windows watches for, and
            // it can (re-)apply ducking to sessions right around that point.
            // Kept running every 2s for as long as broadcasting is on (not
            // just once) because a Cut/Take to a new video or a fresh BGM
            // track can tear down and recreate the underlying WASAPI audio
            // session, which comes back in the default (duckable) state.
            exemptProcessAudioFromDucking();
            m_duckingExemptionTimer->start();
        }
    }
    m_vcamEnabled = m_vcamManager->isBroadcasting();
    emit vcamEnabledChanged();
}

void BroadcastController::shutdownAllOutputs()
{
    if (m_vcamManager)
        m_vcamManager->stop();
    if (m_duckingExemptionTimer)
        m_duckingExemptionTimer->stop();
    if (m_bgmStore)
        m_bgmStore->shutdown();
    if (m_zoomWindow) m_zoomWindow->hide();
    if (m_audienceWindow) m_audienceWindow->hide();
    if (m_timerWindow) m_timerWindow->hide();
    m_vcamEnabled = false;
    m_feedExtended = false;
    emit vcamEnabledChanged();
    emit feedExtendedChanged();
}

void BroadcastController::clearMediaIndexes()
{
    m_mediaIndexByPath.clear();
    m_songIndex.clear();
}

void BroadcastController::indexMediaAsset(const QVariantMap &asset)
{
    const QString path = asset.value(QStringLiteral("absolutePath")).toString();
    if (path.isEmpty())
        return;

    QVariantMap indexed = asset;
    const QVariantMap songMetadata = parseSongMetadata(path);
    for (auto it = songMetadata.cbegin(); it != songMetadata.cend(); ++it)
        indexed.insert(it.key(), it.value());

    if (!indexed.contains(QStringLiteral("path")))
        indexed.insert(QStringLiteral("path"), path);
    if (!indexed.contains(QStringLiteral("name")) || indexed.value(QStringLiteral("name")).toString().isEmpty())
        indexed.insert(QStringLiteral("name"), QFileInfo(path).fileName());

    m_mediaIndexByPath.insert(normalizedMediaPath(path), indexed);

    if (!indexed.value(QStringLiteral("isSong")).toBool())
        return;

    const QString languageCode = indexed.value(QStringLiteral("languageCode")).toString();
    const int songNumber = indexed.value(QStringLiteral("songNumber")).toInt();
    const QString type = indexed.value(QStringLiteral("type")).toString();
    const QString track = indexed.value(QStringLiteral("trackType")).toString();
    if (languageCode.isEmpty() || songNumber <= 0)
        return;

    indexed.insert(QStringLiteral("found"), true);
    indexed.insert(QStringLiteral("code"), languageCode);
    indexed.insert(QStringLiteral("languageName"), SongSearchUtils::languageNameForCode(languageCode));

    const QStringList keys{
        songIndexKey(languageCode, songNumber),
        songIndexKey(languageCode, songNumber, type),
        songIndexKey(languageCode, songNumber, type, track),
        songIndexKey(languageCode, songNumber, QString(), track)
    };

    for (const QString &key : keys) {
        const QVariantMap existing = m_songIndex.value(key);
        if (existing.isEmpty() || mediaRank(indexed) > mediaRank(existing))
            m_songIndex.insert(key, indexed);
    }
}

void BroadcastController::flushPendingMediaBatch()
{
    if (m_mediaBatchTimer && m_mediaBatchTimer->isActive())
        m_mediaBatchTimer->stop();
    if (m_pendingMediaBatch.isEmpty())
        return;
    m_libraryModel->appendFromVariantList(m_pendingMediaBatch);
    m_pendingMediaBatch.clear();
    m_pendingMediaPaths.clear();
}

void BroadcastController::onMediaFound(MediaType type, const QString &name, const QString &absolutePath, const QDateTime &creationDate)
{
    Q_UNUSED(creationDate);
    if (m_libraryModel->containsPath(absolutePath) || m_pendingMediaPaths.contains(absolutePath)) {
        if (m_libraryModel->containsPath(absolutePath))
            indexMediaAsset(m_libraryModel->getRowById(m_libraryModel->idOfPath(absolutePath)));
        return;
    }

    QVariantMap m;
    QString id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m.insert("id", id);

    QString cleanName = name;
    
    // Pattern: sjjm_E_012 -> Song 12
    QRegularExpression songRegex("sjjm_[^_]+_(\\d+)", QRegularExpression::CaseInsensitiveOption);
    auto match = songRegex.match(cleanName);
    if (match.hasMatch()) {
        cleanName = "Song " + QString::number(match.captured(1).toInt());
    } else {
        // Strip resolution and common suffixes
        cleanName.remove(QRegularExpression("_r?\\d+P$", QRegularExpression::CaseInsensitiveOption));
        cleanName.remove(QRegularExpression("_univ$", QRegularExpression::CaseInsensitiveOption));
        cleanName.remove(QRegularExpression("^\\d+_"));
        cleanName.replace('_', ' ');
        cleanName = cleanName.trimmed();
    }
    m.insert("name", cleanName);

    QString typeStr;
    switch (type) {
        case MediaType::Video: typeStr = "video"; break;
        case MediaType::Image: typeStr = "image"; break;
        case MediaType::Audio: typeStr = "audio"; break;
        case MediaType::Input: typeStr = "input"; break;
    }
    m.insert("type", typeStr);
    m.insert("absolutePath", absolutePath);
    m.insert("category", "General");
    m.insert("thumbnailPath", (type == MediaType::Image) ? QUrl::fromLocalFile(absolutePath).toString() : "");
    m.insert("isStaged", false);
    const QVariantMap songMetadata = parseSongMetadata(absolutePath);
    for (auto it = songMetadata.cbegin(); it != songMetadata.cend(); ++it)
        m.insert(it.key(), it.value());

    indexMediaAsset(m);
    if (m_thumbManager && type != MediaType::Image) m_thumbManager->enqueue(id, absolutePath, typeStr);

    m_pendingMediaBatch.append(m);
    m_pendingMediaPaths.insert(absolutePath);
    if (m_pendingMediaBatch.size() >= 50) {
        flushPendingMediaBatch();
    } else if (m_mediaBatchTimer && !m_mediaBatchTimer->isActive()) {
        m_mediaBatchTimer->start();
    }
}

void BroadcastController::onScanFinished()
{
    flushPendingMediaBatch();
    m_scanStatus = tr("Scan complete.");
    emit scanStatusChanged();
    emit bgmLibraryChanged();
    if (!m_initialScanComplete) {
        m_initialScanComplete = true;
        emit initialScanCompleteChanged();
    }
}

bool BroadcastController::saveState()
{
    QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (!QDir().mkpath(path)) {
        qWarning() << "BroadcastController: couldn't create application state directory:" << path;
        return false;
    }
    QSaveFile file(path + "/app_state.json");
    if (!file.open(QIODevice::WriteOnly)) {
        qWarning() << "BroadcastController: couldn't open application state file:"
                   << file.fileName() << file.errorString();
        return false;
    }
    QJsonObject root;
    root["midweek"] = QJsonArray::fromVariantList(m_meetingModel->getFullState("midweek"));
    root["weekend"] = QJsonArray::fromVariantList(m_meetingModel->getFullState("weekend"));
    QVariantList importedItems;
    for (int i = 0; i < m_libraryModel->rowCount(); ++i) {
        QVariantMap m = m_libraryModel->getRowById(m_libraryModel->data(m_libraryModel->index(i), MediaLibraryModel::IdRole).toString());
        if (m["isImported"].toBool()) importedItems << m;
    }
    root["importedMedia"] = QJsonArray::fromVariantList(importedItems);
    root["profileMedia"] = QJsonArray::fromVariantList(m_profileMediaManifest);
    root["pinnedFolders"] = QJsonArray::fromVariantList(m_pinnedFolders->getFullState());
    root["meetingType"] = m_meetingType;
    const QString code = SongSearchUtils::normalizeLanguageCode(m_languageCode);
    root["currentLanguageCode"] = code;
    root["currentLanguageName"] = SongSearchUtils::languageNameForCode(code);
    root["extendedFeedScreenIndex"] = m_extendedFeedScreenIndex;
    root["timerScreenIndex"] = m_timerScreenIndex;
    root["webcamFallbackEnabled"] = m_webcamFallbackEnabled;
    root["audioOutputDeviceId"] = m_audioOutputDeviceId;
    root["shortcutKeys"] = QJsonObject::fromVariantMap(m_shortcutKeys);
    root["bgmUseCustomFolder"] = m_bgmUseCustomFolder;
    root["bgmCustomFolder"] = m_bgmCustomFolder;
    root["bgmVolume"] = m_bgmStore->volume();
    root["bgmMuted"] = m_bgmStore->muted();
    root["bgmShuffle"] = m_bgmStore->shuffle();
    root["bgmRepeatMode"] = m_bgmStore->repeatMode();
    const QMap<QString, QStringList> bgmPlaylists = m_bgmStore->playlistsAsPaths();
    root["bgmPlaylist"] = QJsonArray::fromStringList(
        bgmPlaylists.value(m_bgmStore->currentBgmPlaylistName()));
    QJsonObject savedBgmPlaylists;
    for (auto it = bgmPlaylists.cbegin(); it != bgmPlaylists.cend(); ++it)
        savedBgmPlaylists.insert(it.key(), QJsonArray::fromStringList(it.value()));
    root["bgmPlaylists"] = savedBgmPlaylists;
    root["currentBgmPlaylist"] = m_bgmStore->currentBgmPlaylistName();
    root["bgmLibrary"] = QJsonArray::fromStringList(m_bgmStore->localLibraryPaths());
    root["bgmViewState"] = QJsonObject::fromVariantMap(m_bgmStore->viewState());
    root["extendedFeedBackgroundPath"] = m_extendedFeedBackgroundPath;
    root["extendedFeedBackgroundType"] = m_extendedFeedBackgroundType;
    root["customLanguages"] = QJsonArray::fromVariantList(m_customLanguages);
    const QByteArray state = QJsonDocument(root).toJson();
    if (file.write(state) != state.size() || !file.commit()) {
        qWarning() << "BroadcastController: couldn't save application state:"
                   << file.fileName() << file.errorString();
        return false;
    }
    return true;
}

void BroadcastController::loadState()
{
    QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/app_state.json";
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        // No saved state yet (first run). Still populate the default meeting
        // schedule so the operator doesn't see an empty SEQUENCE panel.
        if (m_meetingModel) m_meetingModel->loadMeeting(m_meetingType);
        applyLanguageCode(m_languageCode, false, false);
        return;
    }
    QJsonParseError parseError;
    QJsonObject root = QJsonDocument::fromJson(file.readAll(), &parseError).object();
    if (parseError.error != QJsonParseError::NoError) {
        if (m_meetingModel) m_meetingModel->loadMeeting(m_meetingType);
        applyLanguageCode(m_languageCode, false, false);
        return;
    }
    const QVariantList importedMedia = root["importedMedia"].toArray().toVariantList();
    m_profileMediaManifest = root["profileMedia"].toArray().toVariantList();
    QVariantList persistedMedia = importedMedia;
    QSet<QString> persistedIds;
    QSet<QString> persistedPaths;
    for (const QVariant &item : importedMedia) {
        const QVariantMap media = item.toMap();
        persistedIds.insert(media.value(QStringLiteral("id")).toString());
        persistedPaths.insert(normalizedMediaPath(media.value(QStringLiteral("absolutePath")).toString()));
    }
    for (const QVariant &item : m_profileMediaManifest) {
        const QVariantMap media = item.toMap();
        const QString id = media.value(QStringLiteral("id")).toString();
        const QString mediaPath = media.value(QStringLiteral("absolutePath")).toString();
        const QString pathKey = normalizedMediaPath(mediaPath);
        if (!id.isEmpty() && !persistedIds.contains(id) && !persistedPaths.contains(pathKey)) {
            persistedMedia.append(item);
            persistedIds.insert(id);
            persistedPaths.insert(pathKey);
        }
    }
    m_libraryModel->appendFromVariantList(persistedMedia);
    for (const QVariant &item : persistedMedia) {
        const QVariantMap media = item.toMap();
        const QString id = media.value(QStringLiteral("id")).toString();
        const QString path = media.value(QStringLiteral("absolutePath")).toString();
        const QString type = media.value(QStringLiteral("type")).toString();
        indexMediaAsset(media);
        if (type != QStringLiteral("video") && type != QStringLiteral("audio"))
            continue;

        const QUrl thumbnailUrl(media.value(QStringLiteral("thumbnailPath")).toString());
        const QString thumbnailPath = thumbnailUrl.isLocalFile()
            ? thumbnailUrl.toLocalFile()
            : media.value(QStringLiteral("thumbnailPath")).toString();
        if (!QFileInfo::exists(thumbnailPath))
            m_libraryModel->updateThumbnail(id, {});
        if (QFileInfo::exists(path) && m_thumbManager)
            m_thumbManager->enqueue(id, path, type);
        else
            qWarning() << "BroadcastController: skipping thumbnail regeneration for unavailable imported media:"
                       << path;
    }
    m_pinnedFolders->setFullState(root["pinnedFolders"].toArray().toVariantList());
    m_meetingModel->setFullState("midweek", root["midweek"].toArray().toVariantList());
    m_meetingModel->setFullState("weekend", root["weekend"].toArray().toVariantList());
    m_meetingType = root["meetingType"].toString("midweek");
    const QString loadedLanguage = root["currentLanguageCode"].toString(root["languageCode"].toString("E"));
    m_extendedFeedScreenIndex = root["extendedFeedScreenIndex"].toInt(-1);
    m_timerScreenIndex = root["timerScreenIndex"].toInt(-1);
    m_webcamFallbackEnabled = root["webcamFallbackEnabled"].toBool(true);
    m_audioOutputDeviceId = root["audioOutputDeviceId"].toString();
    applyAudioOutputDevice();
    // Merge over the defaults rather than replacing wholesale, so an action
    // added in a later version still gets a sensible default key even when
    // loading an older save file that predates it.
    const QVariantMap savedShortcuts = root["shortcutKeys"].toObject().toVariantMap();
    if (!savedShortcuts.isEmpty()) {
        QVariantMap merged = defaultShortcutKeys();
        for (auto it = savedShortcuts.cbegin(); it != savedShortcuts.cend(); ++it)
            if (merged.contains(it.key())) merged[it.key()] = it.value();
        m_shortcutKeys = merged;
    }
    m_bgmUseCustomFolder = root["bgmUseCustomFolder"].toBool(false);
    m_bgmCustomFolder = root["bgmCustomFolder"].toString();
    if (root.contains("bgmVolume")) {
        m_bgmStore->setVolume(qBound(0.0, root["bgmVolume"].toDouble(0.6), 1.0));
    }
    if (root.contains("bgmMuted"))
        m_bgmStore->setMuted(root["bgmMuted"].toBool(false));
    m_bgmStore->setShuffle(root["bgmShuffle"].toBool(false));
    if (root.contains("bgmRepeatMode")) {
        m_bgmStore->setRepeatMode(qBound(0, root["bgmRepeatMode"].toInt(0), 2));
    }
    QMap<QString, QStringList> savedPlaylists;
    const QJsonObject savedBgmPlaylists = root["bgmPlaylists"].toObject();
    for (auto playlistIt = savedBgmPlaylists.constBegin();
         playlistIt != savedBgmPlaylists.constEnd(); ++playlistIt) {
        QStringList tracks;
        for (const QJsonValue &value : playlistIt.value().toArray()) {
            const QString trackPath = value.toString();
            if (QFileInfo(trackPath).isFile() && !tracks.contains(trackPath))
                tracks.append(trackPath);
        }
        savedPlaylists.insert(playlistIt.key(), tracks);
    }

    QString currentPlaylistName = root["currentBgmPlaylist"].toString();
    if (currentPlaylistName.isEmpty() || !savedPlaylists.contains(currentPlaylistName)) {
        QStringList savedLegacyPlaylist;
        for (const QJsonValue &value : root["bgmPlaylist"].toArray())
            savedLegacyPlaylist.append(value.toString());
        QStringList legacyTracks;
        for (const QString &trackPath : savedLegacyPlaylist) {
            if (QFileInfo(trackPath).isFile() && !legacyTracks.contains(trackPath))
                legacyTracks.append(trackPath);
        }
        if (!savedPlaylists.isEmpty()) {
            currentPlaylistName = savedPlaylists.firstKey();
        } else {
            currentPlaylistName = QStringLiteral("My Playlist");
            savedPlaylists.insert(currentPlaylistName, legacyTracks);
        }
    }

    QStringList localLibraryPaths;
    const QJsonArray savedBgmLibrary = root["bgmLibrary"].toArray();
    for (const QJsonValue &value : savedBgmLibrary) {
        const QString trackPath = value.toString();
        if (QFileInfo::exists(trackPath) && !localLibraryPaths.contains(trackPath))
            localLibraryPaths.append(trackPath);
    }
    for (auto playlistIt = savedPlaylists.cbegin();
         playlistIt != savedPlaylists.cend(); ++playlistIt) {
        for (const QString &trackPath : playlistIt.value()) {
            if (!localLibraryPaths.contains(trackPath))
                localLibraryPaths.append(trackPath);
        }
    }
    m_bgmStore->setLocalLibraryPaths(localLibraryPaths);
    m_bgmStore->setPlaylistsFromPaths(savedPlaylists, currentPlaylistName);
    const QVariantMap savedBgmViewState = root["bgmViewState"].toObject().toVariantMap();
    const QString savedActiveTab =
        savedBgmViewState.value(QStringLiteral("activeTab")).toString();
    if (savedActiveTab == QStringLiteral("ALBUMS")) {
        m_bgmStore->viewAlbums();
    } else {
        const QString tab = savedBgmViewState.value(QStringLiteral("activeTab")).toString();
        if (tab == QStringLiteral("LIBRARY"))
            m_bgmStore->setActiveTab(tab);
        else
            m_bgmStore->viewPlaylist(currentPlaylistName);
    }
    syncImportedBgmTracks();
    emit bgmLibraryChanged();
    m_extendedFeedBackgroundPath = root["extendedFeedBackgroundPath"].toString();
    m_extendedFeedBackgroundType = root["extendedFeedBackgroundType"].toString();
    m_customLanguages = root["customLanguages"].toArray().toVariantList();

    // Sync models with loaded state
    if (m_meetingModel) m_meetingModel->loadMeeting(m_meetingType);
    applyLanguageCode(loadedLanguage, false, false);

    emit meetingTypeChanged();
    if (!m_selectedSegmentId.isEmpty()) selectSegment(m_selectedSegmentId);
}

void BroadcastController::ensureExtractor() { if (!m_extractor) { m_extractor = new MediaExtractor(this); connect(m_extractor, &MediaExtractor::mediaFound, this, &BroadcastController::onMediaFound); connect(m_extractor, &MediaExtractor::scanFinished, this, &BroadcastController::onScanFinished); } }

// Legacy Timer System Removed in favor of TimerController


// Media Actions
QString BroadcastController::importOneFile(const QString &absolutePath, const QString &category)
{
    const QFileInfo fi(absolutePath);
    const QString ext = fi.suffix().toLower();
    QString type;
    if (ext == "mp3" || ext == "m4a" || ext == "wav") type = QStringLiteral("audio");
    else if (ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "webp") type = QStringLiteral("image");
    else type = QStringLiteral("video");

    const QString id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    QVariantMap m;
    m.insert("id", id);
    m.insert("name", fi.completeBaseName());
    m.insert("type", type);
    m.insert("absolutePath", absolutePath);
    m.insert("category", category);
    m.insert("isImported", true);
    m.insert("thumbnailPath", (type == QStringLiteral("image")) ? QUrl::fromLocalFile(absolutePath).toString() : "");

    m_libraryModel->appendFromVariantList({m});
    indexMediaAsset(m);
    if (m_thumbManager && type != QStringLiteral("image")) m_thumbManager->enqueue(id, absolutePath, type);
    return id;
}

void BroadcastController::browseAndAddMedia(const QString &seqId, const QString &mediaType) {
    QString filter = (mediaType == "video") ? "Videos (*.mp4 *.m4v *.mov *.mkv *.mpeg *.mpg)" : "Images (*.jpg *.png *.jpeg *.webp)";
    // Multi-select: an operator adding B-roll or a set of slides typically wants
    // several files in one pass rather than repeating this dialog per file.
    QStringList files = QFileDialog::getOpenFileNames(nullptr, tr("Select Media"), "", filter);
    if (files.isEmpty()) return;

    for (const QString &file : files) {
        const QString id = importOneFile(file, QStringLiteral("Imported"));
        if (!seqId.isEmpty()) bindMediaToSequence(id);
    }
    saveState();
}

void BroadcastController::previewMediaByPath(const QString &path) {
    MediaAsset asset;
    asset.absolutePath = path;
    asset.name = QFileInfo(path).fileName();
    const QString suffix = QFileInfo(path).suffix().toLower();
    static const QStringList videoExt = {"mp4", "m4v", "mov", "mkv", "avi", "mpeg", "mpg"};
    asset.type = videoExt.contains(suffix) ? "video" : "image";
    m_broadcastEngine->setPreviewAsset(asset);
}

void BroadcastController::importMediaToFileSystem(const QString &category) {
    QString jwVideos = QDir::homePath() + "/Videos/JWLibrary";
    QString startDir = QDir(jwVideos).exists() ? jwVideos : QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);

    QStringList files = QFileDialog::getOpenFileNames(nullptr, tr("Import Media"), startDir, "Media Files (*.mp4 *.m4v *.mov *.mkv *.mpeg *.mpg *.jpg *.png *.jpeg *.webp *.mp3 *.m4a)");
    if (files.isEmpty()) return;

    for (const QString &file : files)
        importOneFile(file, category);
    saveState();
}

QVariantMap BroadcastController::addMediaToSegment(const QString &segmentId, const QString &mediaType)
{
    QString startDir;
    QString filter;

    // User-requested paths
    QString jwVideos = QDir::homePath() + "/Videos/JWLibrary";
    const QStringList jwPublicationsDirs = JwLibraryPaths::publicationsDirs();
    QString jwImages = jwPublicationsDirs.isEmpty() ? QString() : jwPublicationsDirs.first();

    if (mediaType == "image") {
        // Prefer this week's own matched publication folder (set by
        // WorkbookManager once it's resolved the current mwb/Watchtower
        // issue locally) so the operator lands directly among that week's
        // article images instead of the whole, unsorted Publications root.
        QString weekFolder;
        bool isBibleStudySegment = segmentId == QStringLiteral("m9");
        if (segmentId.startsWith(QStringLiteral("mwb_"))) {
            bool numberOk = false;
            const int assignmentNumber =
                segmentId.section(QLatin1Char('_'), -1).toInt(&numberOk);
            isBibleStudySegment = numberOk && assignmentNumber >= 8 && assignmentNumber <= 9;
        }
        if (isBibleStudySegment)
            weekFolder = m_cbsPublicationFolder;
        else if (segmentId.startsWith(QStringLiteral("m")))
            weekFolder = m_mwbPublicationFolder;
        else if (segmentId == QStringLiteral("w4") || segmentId == QStringLiteral("w5"))
            weekFolder = m_watchtowerPublicationFolder;

        if (!weekFolder.isEmpty() && QDir(weekFolder).exists())
            startDir = weekFolder;
        else if (!jwImages.isEmpty() && QDir(jwImages).exists())
            startDir = jwImages;
        else
            startDir = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
        filter = "Images (*.jpg *.jpeg *.png *.webp)";
    } else {
        startDir = QDir(jwVideos).exists() ? jwVideos : QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);
        filter = "Videos (*.mp4 *.m4v *.mov *.avi *.mkv *.mpeg *.mpg)";
    }

    // Multi-select: linking several videos/images to one segment in one go.
    QStringList files = QFileDialog::getOpenFileNames(nullptr, tr("Select Media"), startDir, filter);
    if (files.isEmpty()) return {};

    const int row = m_meetingModel->rowOfId(segmentId);
    QVariantMap firstResult;
    for (const QString &file : files) {
        const QString id = importOneFile(file, QStringLiteral("Meeting"));
        if (row != -1)
            m_meetingModel->addLinkedMedia(row, id);
        if (firstResult.isEmpty())
            firstResult = m_libraryModel->getRowById(id);
    }
    if (row != -1) {
        saveState();
        // addLinkedMedia() above only updates MeetingScheduleModel -- it does
        // not refresh StagedMediaProxyModel's stagedIds, which is what
        // Active Media actually filters against. Without this, newly added
        // media shows up in the Sequence chips (which read linkedMediaIds
        // directly) but never appears in Active Media itself, since the
        // proxy's stagedIds is stale until something re-selects the segment.
        if (segmentId == m_selectedSegmentId)
            selectSegment(segmentId);
    }

    return firstResult;
}

QVariantList BroadcastController::getSupportedLanguages() const {
    QVariantList result = SongSearchUtils::supportedLanguages();
    result.append(m_customLanguages);
    return result;
}

void BroadcastController::addCustomLanguage(const QString &name, const QString &code)
{
    const QString trimmedName = name.trimmed();
    const QString upperCode = code.trimmed().toUpper();
    if (trimmedName.isEmpty() || upperCode.isEmpty() || upperCode.length() > 3)
        return;

    // Reject duplicates against both built-ins and existing customs -- the
    // filename marker filter matches by code, so two languages sharing one
    // would be indistinguishable in Active Media.
    for (const auto &v : getSupportedLanguages()) {
        if (v.toMap().value("code").toString().compare(upperCode, Qt::CaseInsensitive) == 0)
            return;
    }

    QVariantMap lang;
    lang.insert("name", trimmedName);
    lang.insert("code", upperCode);
    m_customLanguages.append(lang);
    emit languagesChanged();
    saveState();
}

void BroadcastController::removeCustomLanguage(const QString &code)
{
    for (int i = 0; i < m_customLanguages.size(); ++i) {
        if (m_customLanguages.at(i).toMap().value("code").toString().compare(code, Qt::CaseInsensitive) == 0) {
            m_customLanguages.removeAt(i);
            emit languagesChanged();
            saveState();
            return;
        }
    }
}

QVariantMap BroadcastController::getLanguageMap() const {
    QVariantMap map;
    for (const auto &v : getSupportedLanguages()) {
        QVariantMap m = v.toMap();
        map.insert(m["code"].toString(), m["name"].toString());
    }
    return map;
}

void BroadcastController::applyLanguageCode(const QString &languageCode, bool persist, bool reResolveSongs)
{
    const QString normalized = SongSearchUtils::normalizeLanguageCode(languageCode);
    const bool changed = m_languageCode != normalized;

    m_languageCode = normalized;
    if (m_filterProxy)
        m_filterProxy->setLanguageCode(normalized);

    if (changed) {
        emit currentLanguageCodeChanged();
        emit currentLanguageChanged();
        if (reResolveSongs) {
            reResolveSongSegmentsForCurrentLanguage();
            if (m_workbookManager && m_meetingModel) {
                const int ptNumber = m_meetingModel->talkOutlineNumberForId(QStringLiteral("w2"));
                if (ptNumber > 0)
                    m_workbookManager->lookupPublicTalk(ptNumber);
            }
            // Song numbers alone aren't language-specific, but the Watchtower
            // title/images and the "week folder" addMediaToSegment defaults
            // into are matched from a specific language's own local
            // publication folder -- re-run the whole workbook lookup so all
            // of that also moves over to the newly selected language.
            if (m_workbookRefreshTimer)
                m_workbookRefreshTimer->start();
        }
    }

    if (persist)
        saveState();
}

QString BroadcastController::languageName(const QString &languageCode) const
{
    return SongSearchUtils::languageNameForCode(languageCode);
}

QString BroadcastController::resolveSongToSegment(int songNumber, const QString &languageCode,
                                                  const QString &targetSegmentId, bool warnOnMissing,
                                                  bool persistState)
{
    const QString code = SongSearchUtils::normalizeLanguageCode(languageCode);
    const QVariantMap result = getSong(songNumber, code);

    // Uses the *ForId MeetingScheduleModel methods (search both midweek and
    // weekend lists directly by id) rather than rowOfId()+setSongNumber(row,
    // ...)/setLinkedMedia(row, ...), which only ever touch activeRows() --
    // the currently-selected tab. Without this, resolving a song for a
    // segment on the tab the operator doesn't currently have open would
    // silently do nothing (rowOfId returns -1 there). Fixes this for both
    // the manual song-search popup and the automated workbook fetch, which
    // both go through this one function.
    if (!result.value(QStringLiteral("found")).toBool()) {
        m_meetingModel->setSongNumberForId(targetSegmentId, songNumber);
        // Don't leave the previous language's file silently linked —
        // it would otherwise still be eligible to go live.
        m_meetingModel->setLinkedMediaForId(targetSegmentId, {});
        if (targetSegmentId == m_selectedSegmentId)
            selectSegment(targetSegmentId);
        if (persistState)
            saveState();
        if (warnOnMissing) {
            emit songNotFoundInLanguage(songNumber, SongSearchUtils::languageNameForCode(code));
        }
        return {};
    }

    QString id = result.value(QStringLiteral("id")).toString();
    const QString path = result.value(QStringLiteral("absolutePath")).toString();
    if (id.isEmpty() && !path.isEmpty())
        id = m_libraryModel->idOfPath(path);
    if (id.isEmpty())
        return {};

    // Replaces (not appends) -- a song segment holds exactly one video, the
    // current best match for this song number/language. Auto-discovered
    // (non-imported) library entries get a fresh random id every scan (see
    // BroadcastController::onMediaFound), so appending here would leave
    // every previous restart's now-stale id for the *same* underlying file
    // sitting in the list forever, since its id never matches the new one
    // for the dedup check in addLinkedMediaForId to catch -- confirmed
    // live: repeated restarts piled up half a dozen broken-thumbnail
    // entries on Opening Song.
    m_meetingModel->setLinkedMediaForId(targetSegmentId, {id});
    m_meetingModel->setSongNumberForId(targetSegmentId, songNumber);
    if (targetSegmentId == m_selectedSegmentId)
        selectSegment(targetSegmentId);
    if (persistState)
        saveState();

    return id;
}

void BroadcastController::reResolveSongSegmentsForCurrentLanguage()
{
    if (!m_meetingModel)
        return;

    for (const QString &segId : {QStringLiteral("m1"), QStringLiteral("m7"), QStringLiteral("m11"),
                                 QStringLiteral("w1"), QStringLiteral("w3"), QStringLiteral("w6")}) {
        const int songNumber = m_meetingModel->songNumberForId(segId);
        if (songNumber > 0)
            resolveSongToSegment(songNumber, m_languageCode, segId, true, false);
    }
    saveState();
}

// ──────────────────────────────────────────────────────────────────
//  Pinned Folders
// ──────────────────────────────────────────────────────────────────

QString BroadcastController::normalizeDroppedPath(const QString &pathOrUrl)
{
    // OS drag-and-drop delivers file:// URLs; a plain local path is also
    // accepted so QML can pass either without caring which.
    const QUrl url(pathOrUrl);
    if (url.isLocalFile())
        return url.toLocalFile();
    return pathOrUrl;
}

QString BroadcastController::createPinnedFolder(const QString &name)
{
    const QString id = m_pinnedFolders->createFolder(name);
    saveState();
    return id;
}

void BroadcastController::renamePinnedFolder(const QString &folderId, const QString &newName)
{
    m_pinnedFolders->renameFolder(folderId, newName);
    saveState();
}

void BroadcastController::deletePinnedFolder(const QString &folderId)
{
    const QString folderName = m_pinnedFolders->nameForFolder(folderId);
    if (folderName.isEmpty())
        return;

    m_pinnedFolders->deleteFolder(folderId);
    m_libraryModel->renameCategory(folderName, QStringLiteral("General"));
    saveState();
}

void BroadcastController::pinMediaToFolder(const QString &folderId, const QString &mediaId)
{
    m_pinnedFolders->addMedia(folderId, mediaId);
    saveState();
}

void BroadcastController::unpinMediaFromFolder(const QString &folderId, const QString &mediaId)
{
    m_pinnedFolders->removeMedia(folderId, mediaId);
    saveState();
}

void BroadcastController::browseAndAddFilesToPinnedFolder(const QString &folderId)
{
    QString jwVideos = QDir::homePath() + "/Videos/JWLibrary";
    QString startDir = QDir(jwVideos).exists() ? jwVideos : QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);

    QStringList files = QFileDialog::getOpenFileNames(nullptr, tr("Add Files to Pin"), startDir,
        "Media Files (*.mp4 *.m4v *.mov *.mkv *.mpeg *.mpg *.jpg *.png *.jpeg *.webp *.mp3 *.m4a)");
    if (files.isEmpty()) return;

    const QString folderName = m_pinnedFolders->nameForFolder(folderId);
    for (const QString &file : files) {
        const QString id = importOneFile(file, folderName.isEmpty() ? QStringLiteral("Pinned") : folderName);
        m_pinnedFolders->addMedia(folderId, id);
    }
    saveState();
}

QStringList BroadcastController::expandDroppedMedia(const QStringList &pathsOrUrls)
{
    static const QStringList mediaGlobs = {"*.mp4", "*.m4v", "*.mov", "*.mkv", "*.mpeg", "*.mpg", "*.jpg", "*.jpeg", "*.png", "*.webp", "*.mp3", "*.m4a"};
    QStringList out;
    for (const QString &raw : pathsOrUrls) {
        const QString path = normalizeDroppedPath(raw);
        if (path.isEmpty() || !QFileInfo::exists(path)) continue;
        if (QFileInfo(path).isDir()) {
            QDirIterator it(path, mediaGlobs, QDir::Files, QDirIterator::Subdirectories);
            while (it.hasNext()) out << it.next();
        } else {
            out << path;
        }
    }
    return out;
}

void BroadcastController::importDroppedFiles(const QString &category, const QStringList &pathsOrUrls)
{
    const QStringList files = expandDroppedMedia(pathsOrUrls);
    if (files.isEmpty()) return;
    for (const QString &path : files) {
        if (m_libraryModel->idOfPath(path).isEmpty())
            importOneFile(path, category.isEmpty() ? QStringLiteral("General") : category);
    }
    saveState();
}

void BroadcastController::importFilesToPinnedFolder(const QString &folderId, const QStringList &pathsOrUrls)
{
    if (pathsOrUrls.isEmpty()) return;
    const QString folderName = m_pinnedFolders->nameForFolder(folderId);

    for (const QString &path : expandDroppedMedia(pathsOrUrls)) {
        // Dropping a file MediaFlow already knows about just pins the existing
        // asset instead of duplicating it in the library.
        const QString existingId = m_libraryModel->idOfPath(path);
        const QString id = existingId.isEmpty()
            ? importOneFile(path, folderName.isEmpty() ? QStringLiteral("Pinned") : folderName)
            : existingId;
        m_pinnedFolders->addMedia(folderId, id);
    }
    saveState();
}
