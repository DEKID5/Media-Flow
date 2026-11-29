#include "ThemeSettings.h"

#include <QDebug>
#include <QSettings>

namespace {
const QString kPresetSetting = QStringLiteral("appearance/preset");
const QString kDefaultPreset = QStringLiteral("midnight");
const QString kFontSizeSetting = QStringLiteral("appearance/fontSize");
const QString kDefaultFontSize = QStringLiteral("default");
}

ThemeSettings::ThemeSettings(QObject *parent)
    : QObject(parent)
    , m_presetId(QSettings().value(kPresetSetting, kDefaultPreset).toString())
    , m_fontSizeId(QSettings().value(kFontSizeSetting, kDefaultFontSize).toString())
{
    if (!isValidPreset(m_presetId)) {
        qWarning() << "Unknown saved appearance preset" << m_presetId << "- restoring default";
        m_presetId = kDefaultPreset;
        QSettings settings;
        settings.setValue(kPresetSetting, m_presetId);
        settings.sync();
        if (settings.status() != QSettings::NoError)
            qWarning() << "Could not persist the default appearance preset:" << settings.status();
    }

    if (!isValidFontSize(m_fontSizeId)) {
        qWarning() << "Unknown saved font size preset" << m_fontSizeId << "- restoring default";
        m_fontSizeId = kDefaultFontSize;
        QSettings settings;
        settings.setValue(kFontSizeSetting, m_fontSizeId);
        settings.sync();
        if (settings.status() != QSettings::NoError)
            qWarning() << "Could not persist the default font size preset:" << settings.status();
    }
}

void ThemeSettings::setPresetId(const QString &presetId)
{
    if (!isValidPreset(presetId)) {
        qWarning() << "Ignoring unknown appearance preset:" << presetId;
        return;
    }
    if (m_presetId == presetId)
        return;

    QSettings settings;
    settings.setValue(kPresetSetting, presetId);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        qWarning() << "Could not save appearance preset:" << settings.status();
        return;
    }

    m_presetId = presetId;
    emit presetChanged();
}

bool ThemeSettings::isValidPreset(const QString &presetId)
{
    return presetId == QLatin1String("midnight")
        || presetId == QLatin1String("graphite")
        || presetId == QLatin1String("plum")
        || presetId == QLatin1String("amber");
}

void ThemeSettings::setFontSizeId(const QString &fontSizeId)
{
    if (!isValidFontSize(fontSizeId)) {
        qWarning() << "Ignoring unknown font size preset:" << fontSizeId;
        return;
    }
    if (m_fontSizeId == fontSizeId)
        return;

    QSettings settings;
    settings.setValue(kFontSizeSetting, fontSizeId);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        qWarning() << "Could not save font size preset:" << settings.status();
        return;
    }

    m_fontSizeId = fontSizeId;
    emit fontSizeChanged();
}

bool ThemeSettings::isValidFontSize(const QString &fontSizeId)
{
    return fontSizeId == QLatin1String("compact")
        || fontSizeId == QLatin1String("default")
        || fontSizeId == QLatin1String("large")
        || fontSizeId == QLatin1String("extra-large");
}
