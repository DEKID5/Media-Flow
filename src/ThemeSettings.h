#pragma once

#include <QObject>
#include <QString>

class ThemeSettings final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString presetId READ presetId NOTIFY presetChanged)
    Q_PROPERTY(QString fontSizeId READ fontSizeId NOTIFY fontSizeChanged)

public:
    explicit ThemeSettings(QObject *parent = nullptr);

    QString presetId() const { return m_presetId; }
    Q_INVOKABLE void setPresetId(const QString &presetId);

    QString fontSizeId() const { return m_fontSizeId; }
    Q_INVOKABLE void setFontSizeId(const QString &fontSizeId);

signals:
    void presetChanged();
    void fontSizeChanged();

private:
    static bool isValidPreset(const QString &presetId);
    static bool isValidFontSize(const QString &fontSizeId);

    QString m_presetId;
    QString m_fontSizeId;
};
