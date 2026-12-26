#include "MobilePages.h"
#include <QGuiApplication>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    MobilePages::install(nullptr);
    return app.exec();
}
