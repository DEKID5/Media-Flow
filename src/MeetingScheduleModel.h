#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QString>
#include <QStringList>
#include <QVector>
#include <QVariantList>

/**
 * @brief The MeetingScheduleModel class (SequenceModel)
 * Holds two separate chronological meeting sequences: midweek and weekend.
 * Switching tabs swaps the active data but preserves both in memory.
 */
class MeetingScheduleModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString activeMeetingType READ activeMeetingType NOTIFY meetingTypeChanged)
    Q_PROPERTY(QString onAirTitle READ onAirTitle NOTIFY cueOverviewChanged)
    Q_PROPERTY(QString nextCueTitle READ nextCueTitle NOTIFY cueOverviewChanged)
    Q_PROPERTY(qint64 onAirSinceMs READ onAirSinceMs NOTIFY cueOverviewChanged)

public:
    struct MeetingRow {
        QString id;
        QString time;
        QString title;
        QString type;      // "song", "talk", "generic"
        bool isSong = false;
        bool isLive = false;
        int songNumber = 0;
        QStringList linkedMediaIds;
        // Default segment length in minutes (e.g. Public Talk = 30,
        // Watchtower Study = 60) -- derived from this segment's own
        // scheduled start time and the next segment's, so it's always
        // internally consistent with the schedule shown. 0 for songs, which
        // don't need a countdown. Clicking the segment loads this into
        // TimerBackend so the dedicated full-screen timer reflects it.
        int durationMinutes = 0;
        QStringList workbookMediaIds;
        // PUBLIC TALK segment (w2) only: the assigned talk outline number
        // (1–220). 0 = not set. Persisted so it survives an app restart.
        int talkOutlineNumber = 0;
        bool cueReady = false;
        bool cueComplete = false;
    };

    enum Roles {
        IdRole = Qt::UserRole + 1,
        TimeRole,
        TitleRole,
        TypeRole,
        IsSongRole,
        IsLiveRole,
        AssociatedMediaIdsRole,
        SongNumberRole,
        DurationMinutesRole,
        TalkOutlineNumberRole,
        CueReadyRole,
        CueCompleteRole
    };

    explicit MeetingScheduleModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString activeMeetingType() const { return m_activeType; }
    QString onAirTitle() const;
    QString nextCueTitle() const;
    qint64 onAirSinceMs() const { return m_onAirSinceMs; }

    // --- Actions ---
    void loadMeeting(const QString &meetingType);
    void setLinkedMedia(int row, const QStringList &mediaIds);
    void addLinkedMedia(int row, const QString &mediaId);
    // Cross-tab-safe variants, matching setSongNumberForId's rationale.
    void addLinkedMediaForId(const QString &id, const QString &mediaId);
    void setLinkedMediaForId(const QString &id, const QStringList &mediaIds);
    Q_INVOKABLE void removeLinkedMedia(int row, const QString &mediaId);
    Q_INVOKABLE void moveLinkedMedia(int row, int fromIndex, int toIndex);
    Q_INVOKABLE void clearAllMedia();
    Q_INVOKABLE void updateSegmentTitle(const QString &id, const QString &newTitle);
    void setSongNumber(int row, int songNum);
    // Unlike setSongNumber(row, ...), which only ever touches activeRows()
    // (whichever tab the operator currently has open), this looks the row
    // up by id across *both* midweek and weekend lists directly -- same
    // pattern updateSegmentTitle already uses -- so automated workbook data
    // can be applied to the tab that isn't currently on screen without
    // needing to switch tabs first.
    void setSongNumberForId(const QString &id, int songNum);
    void setWorkbookMediaForId(const QString &id, const QStringList &mediaIds);
    // Sets the assigned talk outline number for the PUBLIC TALK segment (w2).
    // Cross-tab-safe (searches both midweek and weekend rows).
    void setTalkOutlineNumberForId(const QString &id, int number);
    void setWorkbookScheduleRows(const QVariantList &rows);
    void setIsLive(int row, bool live);
    void setCueStateForId(const QString &id, const QString &state);
    void setLiveSegmentForId(const QString &id);
    void clearLiveSegment();
    void setActiveRow(int row);

    /**
     * @brief Clears all linked media from all segments in the active schedule.
     */
    QString rowIdAt(int row) const;
    int rowOfId(const QString &id) const;
    int talkOutlineNumberForId(const QString &id) const;
    int songNumberForId(const QString &id) const;
 
    QVariantList getFullState(const QString &type) const;
    void setFullState(const QString &type, const QVariantList &data);
    

signals:
    void meetingTypeChanged();
    void cueOverviewChanged();

private:
    void ensurePopulated(const QString &type);
    static QVector<MeetingRow> defaultRows(const QString &type);

    QVector<MeetingRow> m_midweekRows;
    QVector<MeetingRow> m_weekendRows;
    QString m_activeType = "midweek";
    QString m_onAirSegmentId;
    qint64 m_onAirSinceMs = 0;

    QVector<MeetingRow> &activeRows();
    const QVector<MeetingRow> &activeRows() const;
};
