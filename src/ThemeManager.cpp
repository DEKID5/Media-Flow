#include "ThemeManager.h"

#include <QDebug>
#include <QSettings>

namespace {
const QString kThemeSetting = QStringLiteral("appearance/themeMode");
}

ThemeManager::ThemeManager(QObject *parent)
    : QObject(parent)
{
    const QString savedMode = QSettings().value(kThemeSetting, QStringLiteral("default")).toString();
    if (savedMode == QLatin1String("liquid-glass")) {
        m_themeMode = ThemeMode::LiquidGlass;
    } else if (savedMode != QLatin1String("default")) {
        qWarning() << "Unknown saved theme mode" << savedMode << "- restoring default";
        QSettings settings;
        settings.setValue(kThemeSetting, QStringLiteral("default"));
        settings.sync();
        if (settings.status() != QSettings::NoError)
            qWarning() << "Could not persist the default theme mode:" << settings.status();
    }
}

void ThemeManager::setTheme(ThemeMode mode)
{
    if (mode != ThemeMode::Default && mode != ThemeMode::LiquidGlass) {
        qWarning() << "Ignoring unknown theme mode:" << static_cast<int>(mode);
        return;
    }
    if (m_themeMode == mode)
        return;

    QSettings settings;
    settings.setValue(kThemeSetting, mode == ThemeMode::LiquidGlass
                                        ? QStringLiteral("liquid-glass")
                                        : QStringLiteral("default"));
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        qWarning() << "Could not save theme mode:" << settings.status();
        return;
    }

    m_themeMode = mode;
    emit themeChanged(m_themeMode);
    emit liquidGlassChanged();
}

void ThemeManager::toggleTheme()
{
    setTheme(isLiquidGlass() ? ThemeMode::Default : ThemeMode::LiquidGlass);
}
