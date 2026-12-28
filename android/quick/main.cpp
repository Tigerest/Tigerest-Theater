#include "FramePacer.h"
#include "MobilePages.h"
#include <QGuiApplication>
#include <QScreen>

int main(int argc, char **argv)
{
    // The view is told its size in pixels, and MobileStage makes points of them. Qt has a scale of its own as well, which
    // it looks at again only when a display is added: a fold or a projector then made everything larger once more.
    qputenv("QT_ENABLE_HIGHDPI_SCALING", "0");
    // No pause before the next picture is asked for: FramePacer says when it is drawn.
    qputenv("QT_QPA_UPDATE_IDLE_TIME", "0");
    QGuiApplication app(argc, argv);
    // Qt's animations take one step of the refresh rate for each picture, and always that of the start. A phone that saves
    // power may begin at 60 Hz and go on at 120: then they take the time that has passed.
    if (const auto *screen = app.primaryScreen(); !screen || screen->refreshRate() < 75)
        qputenv("QSG_USE_SIMPLE_ANIMATION_DRIVER", "1");
    FramePacer::install(&app);
    MobilePages::install(nullptr);
    return app.exec();
}
