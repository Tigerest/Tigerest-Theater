#include "NativeKit.h"
#include "WallCard.h"
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QProcess>
#include <atomic>
#include <barrier>
#include <cstdio>
#include <memory>
#include <thread>
#include <vector>
#include <private/qguiapplication_p.h>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

// The first posters of a wall: several threads draw the first text of the whole program in the same moment. Qt makes
// the tables for the smooth edges of text at that time, without a lock: the second thread took away the one the first
// was drawing with. On Android the client crashed; other compilers leave the old bytes in place, and nothing is seen.
// So the threads ask for the tables themselves, all at once, and have to be given the same ones. That moment comes
// only once in a program: this one starts itself again and again, and each of them has to end well.

static int paint()
{
    LabelStyle style;
    style.families = NativeKit::instance()->families();
    style.width = 320;
    style.dpr = 2;
    style.captionHeight = 180;
    style.layer = QSize(320, LabelStyle::layerHeight(90) * 2);
    WallCard card;
    card.title = QStringLiteral("葬送的芙莉莲 第二季 Frieren");
    card.meta = QStringLiteral("2026 · 28 话");
    card.tags = QStringLiteral("奇幻 · 冒险 · 剧情");
    card.score = QStringLiteral("9.1");
    card.top = true;
    card.unwatched = 12;
    // Seen through, a text costs its thread the time for the fonts, but not yet the table. After it they are in step.
    LabelStyle unseen = style;
    for (QColor *color : {&unseen.accent, &unseen.text, &unseen.dim, &unseen.mute, &unseen.meta}) color->setAlpha(0);
    constexpr int painters = 4;
    std::barrier together(painters);
    std::vector<std::thread> threads;
    std::atomic<int> drawn = 0;
    const QColorTrcLut *grey[painters] = {}, *coloured[painters] = {};
    for (int one = 0; one < painters; ++one)
        threads.emplace_back([&, one] {
            paintLabel(card, unseen);
            together.arrive_and_wait();
            grey[one] = QGuiApplicationPrivate::instance()->colorProfileForA8Text();
            coloured[one] = QGuiApplicationPrivate::instance()->colorProfileForA32Text();
            const PaintedLabel label = paintLabel(card, style);
            for (int y = LabelStyle::above() * 2; y < label.image.height(); ++y)
                for (int x = 0; x < label.image.width(); ++x)
                    if (qAlpha(label.image.pixel(x, y)) > 200) { ++drawn; return; }
        });
    for (std::thread &one : threads) one.join();
    for (int one = 1; one < painters; ++one)
        if (grey[one] != grey[0] || coloured[one] != coloured[0]) return 4;
    return drawn == painters ? 0 : 3;
}

int main(int argc, char **argv)
{
#ifdef Q_OS_WIN
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX);      // the programs it starts take this over: no window about a crash
#endif
    QGuiApplication app(argc, argv);
    if (app.arguments().contains(QStringLiteral("--paint"))) return paint();

    const int asked = qEnvironmentVariableIntValue("LABEL_TRIES"), tries = asked > 0 ? asked : 12;
    int bad = 0;
    QElapsedTimer clock;
    clock.start();
    for (int done = 0; done < tries;) {
        std::vector<std::unique_ptr<QProcess>> now;
        for (int one = 0; one < 4 && done < tries; ++one, ++done) {
            now.push_back(std::make_unique<QProcess>());
            now.back()->setProcessChannelMode(QProcess::ForwardedChannels);
            now.back()->start(QCoreApplication::applicationFilePath(), {QStringLiteral("--paint")});
        }
        for (auto &one : now) {
            const bool ended = one->waitForFinished(20000);
            if (ended && one->exitStatus() == QProcess::NormalExit && one->exitCode() == 0) continue;
            ++bad;
            std::printf("a program that draws its first labels ended with %x%s; 3: no text, 4: a table was made twice\n", unsigned(one->exitCode()), ended ? "" : " (not at all)");
            if (!ended) { one->kill(); one->waitForFinished(5000); }
        }
    }
    std::printf("%d of %d programs drew their first labels and ended well, %lld ms\n", tries - bad, tries, clock.elapsed());
    return bad ? 1 : 0;
}
