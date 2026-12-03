pragma Singleton
import QtQuick

QtObject {
    id: theme

    readonly property var presets: [
        {
            id: "midnight",
            name: "Midnight Blue",
            description: "The current dark look with a crisp blue accent.",
            background: "#050505",
            panel: "#121214",
            panelDark: "#0A0A0A",
            border: "#1AFFFFFF",
            accent: "#3B82F6"
        },
        {
            id: "graphite",
            name: "Graphite Teal",
            description: "Cool charcoal surfaces with a calm teal accent.",
            background: "#080D0D",
            panel: "#111919",
            panelDark: "#0A1212",
            border: "#24343838",
            accent: "#14B8A6"
        },
        {
            id: "plum",
            name: "Plum",
            description: "Deep neutral surfaces with a soft violet accent.",
            background: "#0A080D",
            panel: "#15111A",
            panelDark: "#0D0A12",
            border: "#2BFFFFFF",
            accent: "#A78BFA"
        },
        {
            id: "amber",
            name: "Warm Amber",
            description: "Warm charcoal surfaces with a golden accent.",
            background: "#0B0906",
            panel: "#17130D",
            panelDark: "#100D08",
            border: "#2BFFFFFF",
            accent: "#F59E0B"
        }
    ]

    readonly property string currentPreset: AppearanceSettings.presetId

    function setPreset(presetId) {
        for (let i = 0; i < presets.length; ++i) {
            if (presets[i].id === presetId) {
                AppearanceSettings.setPresetId(presetId)
                return
            }
        }
        console.warn("Ignoring unknown appearance preset:", presetId)
    }

    readonly property bool isLiquidGlass: ThemeManager.isLiquidGlass

    readonly property var liquidGlassPalette: ({
        background: "#0B1020",
        panel: "#801E2430",
        panelDark: "#9E161B26",
        border: "#29FFFFFF",
        accent: "#60A5FA"
    })

    readonly property var activePalette: {
        if (isLiquidGlass)
            return liquidGlassPalette
        for (let i = 0; i < presets.length; ++i) {
            if (presets[i].id === currentPreset)
                return presets[i]
        }
        return presets[0]
    }

    readonly property color bg: activePalette.background
    readonly property color panelBg: activePalette.panel
    readonly property color panelBgDark: activePalette.panelDark
    readonly property color panelBorder: activePalette.border
    readonly property color panelBorderStrong: isLiquidGlass ? "#29FFFFFF" : "#33FFFFFF"
    readonly property color borderColor: activePalette.border
    readonly property color surfaceHover: isLiquidGlass ? "#26FFFFFF" : "#1AFFFFFF"
    readonly property color surfaceRaised: isLiquidGlass ? "#351E2430" : "#0DFFFFFF"
    readonly property color surfaceCard: activePalette.panel
    readonly property color surfaceInput: isLiquidGlass ? "#A6171D29" : Qt.lighter(activePalette.panelDark, 1.35)
    readonly property color accentSurface: Qt.rgba(accentBlue.r, accentBlue.g, accentBlue.b, 0.12)
    readonly property color accentBlue: activePalette.accent
    readonly property color accentEmerald: "#10B981"
    readonly property color accentRed: "#EF4444"
    readonly property color accentAmber: "#F59E0B"

    readonly property color textPrimary: "#FFFFFF"
    readonly property color textSecondary: "#A1A1AA"
    readonly property color textMuted: "#4DA1A1AA"
    readonly property color textDim: "#6b7280"
    readonly property color textFaint: "#4b5563"

    readonly property int radiusSm: 10
    readonly property int radius: 10
    readonly property int radiusLg: 12
    readonly property int radiusXl: 16
    readonly property int radiusPill: 999

    readonly property int space1: 4
    readonly property int space2: 8
    readonly property int space3: 12
    readonly property int space4: 16
    readonly property int space5: 20
    readonly property int space6: 24

    readonly property var fontSizes: [
        { id: "compact",     name: "Compact",     scale: 0.90, badge: "90%"  },
        { id: "default",     name: "Default",     scale: 1.00, badge: "100%" },
        { id: "large",       name: "Large",       scale: 1.15, badge: "115%" },
        { id: "extra-large", name: "Extra Large", scale: 1.30, badge: "130%" }
    ]

    readonly property string currentFontSize: AppearanceSettings.fontSizeId

    function setFontSize(fontSizeId) {
        for (let i = 0; i < fontSizes.length; ++i) {
            if (fontSizes[i].id === fontSizeId) {
                AppearanceSettings.setFontSizeId(fontSizeId)
                return
            }
        }
        console.warn("Ignoring unknown font size preset:", fontSizeId)
    }

    readonly property real fontScale: {
        for (let i = 0; i < fontSizes.length; ++i) {
            if (fontSizes[i].id === currentFontSize)
                return fontSizes[i].scale
        }
        return 1.0
    }

    readonly property int textXs: Math.round(10 * fontScale)
    readonly property int textSm: Math.round(11 * fontScale)
    readonly property int textMd: Math.round(13 * fontScale)
    readonly property int textLg: Math.round(15 * fontScale)
    readonly property int textXl: Math.round(20 * fontScale)
    readonly property int textNumeral: 40

    readonly property int durationFast: 120
    readonly property int durationBase: 200
    readonly property int durationSlow: 400

    readonly property string monoFont: "JetBrains Mono"
    readonly property string sansFont: "Inter"

    function meetingAccent(meetingType) {
        return meetingType === "weekend" ? accentAmber : accentBlue
    }
}
