#pragma once

#include <QObject>

class ThemeManager final : public QObject
{
    Q_OBJECT
public:
    enum class ThemeMode {
        Default,
        LiquidGlass
    };
    Q_ENUM(ThemeMode)

    Q_PROPERTY(ThemeMode themeMode READ themeMode NOTIFY themeChanged)
    Q_PROPERTY(bool isLiquidGlass READ isLiquidGlass NOTIFY liquidGlassChanged)

    explicit ThemeManager(QObject *parent = nullptr);

    ThemeMode themeMode() const { return m_themeMode; }
    bool isLiquidGlass() const { return m_themeMode == ThemeMode::LiquidGlass; }

    Q_INVOKABLE void setTheme(ThemeMode mode);
    Q_INVOKABLE void toggleTheme();

signals:
    void themeChanged(ThemeMode mode);
    void liquidGlassChanged();

private:
    ThemeMode m_themeMode = ThemeMode::Default;
};
