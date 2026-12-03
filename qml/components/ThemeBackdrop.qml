import QtQuick
import MediaFlow 1.0

Item {
    id: backdrop

    Rectangle {
        anchors.fill: parent
        color: Theme.bg
    }

    Canvas {
        id: ambientCanvas
        anchors.fill: parent
        visible: Theme.isLiquidGlass

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.fillStyle = "#0B1020"
            ctx.fillRect(0, 0, width, height)

            function glow(x, y, radius, stops) {
                const gradient = ctx.createRadialGradient(x, y, 0, x, y, radius)
                for (let i = 0; i < stops.length; ++i)
                    gradient.addColorStop(stops[i][0], stops[i][1])
                ctx.fillStyle = gradient
                ctx.fillRect(0, 0, width, height)
            }

            const extent = Math.max(width, height)
            glow(width * 0.13, height * 0.78, extent * 0.72,
                 [[0, "rgba(77, 39, 23, 0.40)"], [0.48, "rgba(59, 37, 31, 0.20)"], [1, "rgba(16, 16, 32, 0)"]])
            glow(width * 0.43, height * 0.25, extent * 0.67,
                 [[0, "rgba(14, 116, 144, 0.30)"], [0.5, "rgba(17, 92, 114, 0.16)"], [1, "rgba(16, 16, 32, 0)"]])
            glow(width * 0.88, height * 0.18, extent * 0.62,
                 [[0, "rgba(65, 66, 160, 0.24)"], [0.5, "rgba(35, 49, 112, 0.13)"], [1, "rgba(16, 16, 32, 0)"]])
        }

        Connections {
            target: ThemeManager
            function onThemeChanged() { ambientCanvas.requestPaint() }
        }
    }

    onWidthChanged: ambientCanvas.requestPaint()
    onHeightChanged: ambientCanvas.requestPaint()
}
