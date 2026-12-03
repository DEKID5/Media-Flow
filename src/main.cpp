#include <QApplication>
#include <QCameraDevice>
#include <QCoreApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSurfaceFormat>

#include "BroadcastController.h"
#include "MediaLibraryModel.h"
#include "MeetingScheduleModel.h"
#include "TimerController.h"
#include "ThemeManager.h"
#include "ThemeSettings.h"
#ifdef Q_OS_WIN
#include <windows.h>
#include <shlobj.h>
#include <timeapi.h>
#endif

#include <QDateTime>
#include <QDir>
#include <QEvent>
#include <QFile>
#include <QStandardPaths>
#include <QTextStream>
#include <functional>

namespace {

class ShutdownOnCloseFilter final : public QObject
{
public:
    explicit ShutdownOnCloseFilter(std::function<void()> shutdown)
        : m_shutdown(shutdown)
    {
    }

protected:
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if (event->type() == QEvent::Close) {
            m_shutdown();
            QCoreApplication::quit();
        }
        return QObject::eventFilter(watched, event);
    }

private:
    std::function<void()> m_shutdown;
};

} // namespace

void myMessageHandler(QtMsgType type, const QMessageLogContext &context, const QString &msg)
{
    static QString logPath;
    if (logPath.isEmpty()) {
        const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        if (!appData.isEmpty()) {
            QDir().mkpath(appData);
            logPath = QDir(appData).filePath(QStringLiteral("app_log.txt"));
        } else {
            logPath = QStringLiteral("app_log.txt");
        }
    }

    QFile logFile(logPath);
    if (logFile.open(QIODevice::WriteOnly | QIODevice::Append | QIODevice::Text)) {
        QTextStream stream(&logFile);
        stream << QDateTime::currentDateTime().toString("yyyy-MM-dd hh:mm:ss.zzz ") << msg << Qt::endl;
    }
}

int main(int argc, char *argv[])
{
    qInstallMessageHandler(myMessageHandler);

#ifdef Q_OS_WIN
    // Windows' default system timer resolution (~15.6ms) is coarse enough
    // that losing foreground focus -- which can let Windows deprioritize
    // this process's scheduling -- is enough to starve the audio pipeline
    // and cause audible buffer-underrun stutter, even with no Zoom
    // broadcasting or other heavy work going on (confirmed: reported
    // stutter persisted while multitasking with a lightweight app). This is
    // a long-documented class of issue for Windows media apps; requesting a
    // 1ms resolution for the process's whole lifetime is the standard fix.
    // Paired with timeEndPeriod(1) just before returning, below.
    timeBeginPeriod(1);

    // Still wasn't enough on its own: stutter was reported specifically
    // while *scrolling* in another app -- the kind of burst of foreground
    // compositor/input activity that Windows' Process Power Throttling
    // (EcoQoS) is designed to react to by throttling CPU scheduling/
    // frequency for processes it judges unimportant, i.e. anything that
    // isn't currently foregrounded. MediaFlow still needs to keep decoding
    // and feeding audio smoothly in exactly that situation, so explicitly
    // opt this process out of execution-speed throttling regardless of
    // focus state -- the documented mechanism for "don't throttle me just
    // because I'm in the background" (the same one browsers/media apps use
    // to avoid audio glitches while backgrounded).
    {
        PROCESS_POWER_THROTTLING_STATE throttlingState = {};
        throttlingState.Version = PROCESS_POWER_THROTTLING_CURRENT_VERSION;
        throttlingState.ControlMask = PROCESS_POWER_THROTTLING_EXECUTION_SPEED;
        throttlingState.StateMask = 0; // 0 = not throttled, for every bit covered by ControlMask
        SetProcessInformation(GetCurrentProcess(), ProcessPowerThrottling, &throttlingState, sizeof(throttlingState));
    }
#endif

    // Must run before QApplication is constructed -- Qt locks in the RHI
    // backend (Direct3D11 by default on Windows) as part of QGuiApplication
    // construction, so calling this after `QApplication app(...)` is a
    // silent no-op that leaves the app on D3D11. VirtualCameraManager's
    // capture path uses QOpenGLContext/glReadPixels directly, which only
    // exists under the OpenGL RHI backend -- without this running early,
    // QOpenGLContext::currentContext() is always null during
    // afterRendering, so onAfterRendering() returns immediately and no
    // frame is ever captured or sent to the OBS Virtual Camera queue.
    //
    // This forces the whole app (every window, not just the Zoom capture
    // one -- Qt has no per-window RHI backend) onto OpenGL instead of
    // Windows' D3D11 default, which is the likely cause of Extended Feed
    // stutter/blank-frame flashes on focus loss (confirmed architecturally;
    // desktop OpenGL's swap-chain behavior on Windows is weaker across
    // focus changes than D3D11). Tried routing through ANGLE
    // (QT_OPENGL=angle) to get D3D11-backed behavior while keeping the
    // same OpenGL API surface glReadPixels needs -- Qt6 rejects that env
    // var outright ("no longer supported"), so that mitigation isn't
    // available here. A real fix needs either a backend-agnostic rewrite
    // of the capture path (QRhi texture readback instead of glReadPixels)
    // or moving Zoom capture into a separate process -- both larger,
    // riskier changes than this pass attempted.
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);

    // Desktop OpenGL's SwapBuffers goes through the same present/flip queue
    // DWM arbitrates for the whole desktop -- with the default swap
    // interval (vsync-on), a burst of composition activity from an
    // unrelated window (confirmed repro: just moving the mouse or
    // scrolling in another app, no focus or interaction with MediaFlow
    // itself) can stall our own present call waiting for a composition
    // slot. MediaFlow's own windows also animate continuously while a
    // broadcast is live (the pulsing LIVE badge, etc. -- see
    // OperatorDashboard.qml/MonitorView.qml/AudienceWindow.qml), so this
    // isn't a rare edge case; it's presenting frames the whole time a
    // meeting is live. A stalled present on the Quick render thread
    // backs up that window's GUI-thread sync point, and from there can
    // delay whatever else the GUI thread needed to get to -- plausibly
    // including audio buffer delivery, matching the reported stutter.
    // Disabling vsync (swap interval 0) stops present calls from blocking
    // on compositor timing at all. Trade-off: possible visible tearing on
    // these windows, and higher GPU usage since frames render as fast as
    // possible instead of pacing to the display refresh -- judged an
    // acceptable trade for a broadcast tool where audio glitches are far
    // more disruptive than occasional tearing on an operator monitor.
    // Must be set before QApplication is constructed, same as
    // setGraphicsApi above.
    {
        QSurfaceFormat format = QSurfaceFormat::defaultFormat();
        format.setSwapInterval(0);
        QSurfaceFormat::setDefaultFormat(format);
    }

    QApplication app(argc, argv);

#ifdef Q_OS_WIN
    // Windows blocks drag-and-drop from a normal (non-elevated) Explorer into
    // an elevated process, so an admin-launched MediaFlow silently ignores
    // every file drop. Log it so that cause is diagnosable from app_log.txt.
    if (IsUserAnAdmin())
        qWarning() << "MediaFlow is running elevated (Administrator): drag-and-drop from Explorer will not work. Launch it normally.";
#endif

    qRegisterMetaType<QCameraDevice>("QCameraDevice");
    QApplication::setOrganizationName(QStringLiteral("MediaFlow"));
    QApplication::setApplicationName(QStringLiteral("MediaFlow"));

    QQuickStyle::setStyle(QStringLiteral("Basic"));

    ThemeManager themeManager;

    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));

    qmlRegisterUncreatableType<MediaLibraryModel>("MediaFlow", 1, 0, "MediaLibraryModel",
                                                  QStringLiteral("Use MediaFlow.mediaLibrary"));

    BroadcastController controller(&engine);
    TimerController timerController;
    ThemeSettings themeSettings;

    bool outputsShutdown = false;
    const auto shutdownOutputs = [&controller, &timerController, &outputsShutdown]() {
        if (outputsShutdown)
            return;
        outputsShutdown = true;
        controller.shutdownAllOutputs();
        timerController.setFullScreenTimer(false);
        timerController.reset();
    };

    // Register the controller as a singleton instance
    qmlRegisterSingletonInstance("MediaFlow", 1, 0, "MediaFlowBackend", &controller);
    qmlRegisterSingletonInstance("MediaFlow", 1, 0, "TimerBackend", &timerController);

    // Also keep context property as fallback
    engine.rootContext()->setContextProperty(QStringLiteral("MediaFlowBackend"), &controller);
    engine.rootContext()->setContextProperty(QStringLiteral("TimerBackend"), &timerController);
    engine.rootContext()->setContextProperty(QStringLiteral("BgmStore"), controller.bgmStore());
    engine.rootContext()->setContextProperty(QStringLiteral("ThemeManager"), &themeManager);
    engine.rootContext()->setContextProperty(QStringLiteral("AppearanceSettings"), &themeSettings);

    QObject::connect(&engine, &QQmlApplicationEngine::quit, &app, [&app]() {
        qCritical() << "engine.quit signal fired — QML called Qt.quit() or engine.exit(). Shutting down.";
        app.quit();
    });

    // The full-screen timer is its own dedicated window (opened/closed by
    // BroadcastController, positioned per its timerScreenIndex setting) so
    // it can target a different monitor than Extended Feed -- TimerController
    // doesn't own a QML engine/window itself, so this wiring lives here
    // rather than inside either class.
    QObject::connect(&timerController, &TimerController::fullScreenTimerChanged, &controller, [&controller, &timerController]() {
        controller.setTimerFullScreenActive(timerController.fullScreenTimer());
    });

    QObject::connect(&app, &QCoreApplication::aboutToQuit, &controller, shutdownOutputs);

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                     &app, [](const QUrl &url) {
        qCritical() << "QML objectCreationFailed for:" << url;
    }, Qt::QueuedConnection);

    engine.load(QUrl(QStringLiteral("qrc:/MediaFlow/qml/Main.qml")));
    if (engine.rootObjects().isEmpty()) {
        qCritical() << "engine.rootObjects() is empty after loading Main.qml — QML load failed.";
        return -1;
    }

    auto *mainWindow = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    if (!mainWindow) {
        qCritical() << "Main QML root is not a QQuickWindow; cannot monitor close events.";
        return -1;
    }
    ShutdownOnCloseFilter shutdownOnClose(shutdownOutputs);
    mainWindow->installEventFilter(&shutdownOnClose);

    qInfo() << "app.exec() starting — event loop running.";
    const int result = app.exec();
    qInfo() << "app.exec() returned with code:" << result;

#ifdef Q_OS_WIN
    timeEndPeriod(1); // matches timeBeginPeriod(1) above
#endif

    return result;
}
