#include "Pictures.h"
#include <QDir>
#include <QFontDatabase>
#include <QPainter>
#include <QPainterPath>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QUrl>
#include <QThread>
#include <QUrl>
#include <cmath>

// A landscape out of the name: the same name is always the same picture.
static QImage makeUp(const QString &name, QSize size, bool titled)
{
    quint32 seed = 7;
    for (const QChar one : name) seed = seed * 31 + one.unicode();      // the same picture every time
    QRandomGenerator dice(seed);
    QImage image(size.boundedTo({3840, 2160}), QImage::Format_RGB32);
    const qreal w = image.width(), h = image.height();
    QPainter p(&image);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(Qt::NoPen);
    const int hue = dice.bounded(360), other = (hue + 150 + dice.bounded(80)) % 360;
    const bool night = dice.bounded(3) == 0;
    QLinearGradient sky(0, 0, w * 0.2, h);
    sky.setColorAt(0, QColor::fromHsv(hue, night ? 170 : 120, night ? 70 : 235));
    sky.setColorAt(0.55, QColor::fromHsv((hue + 25) % 360, night ? 140 : 70, night ? 130 : 250));
    sky.setColorAt(1, QColor::fromHsv(other, 130, night ? 60 : 170));
    p.fillRect(image.rect(), sky);
    const QPointF sun(w * (0.2 + dice.generateDouble() * 0.6), h * (0.16 + dice.generateDouble() * 0.2));
    const qreal r = std::min(w, h) * (0.07 + dice.generateDouble() * 0.1);
    QRadialGradient glow(sun, r * 5);
    glow.setColorAt(0, QColor(255, 250, 230, 150)); glow.setColorAt(1, QColor(255, 250, 230, 0));
    p.setBrush(glow); p.drawEllipse(sun, r * 5, r * 5);
    p.setBrush(QColor(255, 252, 240, 235)); p.drawEllipse(sun, r, r);
    for (int layer = 0; layer < 4; ++layer) {
        QPainterPath hills;
        const qreal base = h * (0.52 + layer * 0.12), high = h * (0.16 - layer * 0.025), pace = 1.4 + dice.generateDouble() * 2.4, shift = dice.generateDouble() * 7;
        hills.moveTo(0, h);
        for (int at = 0; at <= 60; ++at) { const qreal x = w * at / 60; hills.lineTo(x, base - high * (0.5 + 0.5 * std::sin(shift + at / 60.0 * pace * 3.1) * std::cos(shift * 2 + at / 60.0 * pace * 7.3))); }
        hills.lineTo(w, h);
        p.setBrush(QColor::fromHsv((other + layer * 8) % 360, 90 + layer * 32, (night ? 105 : 190) - layer * (night ? 22 : 40)));
        p.drawPath(hills);
    }
    // Somebody stands there, or a picture would have no middle to look at.
    const qreal x = w * (0.35 + dice.generateDouble() * 0.3), foot = h * 0.93, tall = h * (titled ? 0.5 : 0.6), wide = tall * 0.17;
    p.setBrush(QColor::fromHsv(hue, 150, night ? 40 : 60));
    QPainterPath body;
    body.moveTo(x - wide * 1.25, foot);
    body.cubicTo(x - wide * 0.9, foot - tall * 0.45, x - wide, foot - tall * 0.66, x - wide * 0.35, foot - tall * 0.7);
    body.lineTo(x + wide * 0.35, foot - tall * 0.7);
    body.cubicTo(x + wide, foot - tall * 0.66, x + wide * 0.9, foot - tall * 0.45, x + wide * 1.25, foot);
    p.drawPath(body);
    p.setBrush(QColor(250, 224, 205)); p.drawEllipse(QPointF(x, foot - tall * 0.81), wide * 0.62, wide * 0.72);
    p.setBrush(QColor::fromHsv((hue + 180) % 360, 170, 150));
    QPainterPath hair; hair.addEllipse(QPointF(x, foot - tall * 0.86), wide * 0.78, wide * 0.7); p.drawPath(hair);
    if (titled) {
        const QString title = QUrl::fromPercentEncoding(name.section(u'/', 1, 1).toUtf8());
        static const QStringList families = [] { QStringList all{"Microsoft YaHei UI", "PingFang SC", "Noto Sans CJK SC"}; all.removeIf([](const QString &one) { return !QFontDatabase::hasFamily(one); }); return all; }();      // one that is missing makes the Mac warn
        QFont font; if (!families.isEmpty()) font.setFamilies(families); font.setPixelSize(int(w / 8.5)); font.setWeight(QFont::Black);
        p.setFont(font);
        const QRectF box(w * 0.07, h * 0.05, w * 0.86, h * 0.3);
        p.setPen(QColor(0, 0, 0, 90)); p.drawText(box.translated(0, w / 160), Qt::AlignHCenter | Qt::TextWordWrap, title);
        p.setPen(Qt::white); p.drawText(box, Qt::AlignHCenter | Qt::TextWordWrap, title);
    }
    return image;
}

// A title drawn as a picture, as servers keep them: white on nothing.
QImage lettering(const QString &text, QSize size)
{
    QImage image(std::max(320, size.width()), std::max(320, size.width()) * 2 / 5, QImage::Format_RGBA8888_Premultiplied);
    image.fill(Qt::transparent);
    QPainter p(&image);
    p.setRenderHint(QPainter::Antialiasing);
    QFont font; font.setPixelSize(image.height() / 3); font.setWeight(QFont::Black); font.setItalic(true); p.setFont(font);
    p.setPen(Qt::white);
    p.drawText(image.rect(), Qt::AlignCenter | Qt::TextWordWrap, text);
    return image;
}

QHash<QString, std::function<QImage(const QString &, QSize)>> previewPictures(const QString &folder)
{
    const auto made = [](const QString &source, QSize size) {
        QString name = source.section(u':', 1);
        if (name.startsWith(u"slow/")) { QThread::msleep(1000); name = name.mid(5); }
        if (name.startsWith(u"missing")) return QImage();
        name.replace(QRegularExpression("^Primary/"), "poster/").replace(QRegularExpression("^Backdrop/"), "backdrop/").replace(QRegularExpression("^Thumb/"), "still/").replace(QRegularExpression("^Logo/"), "logo/");
        if (name.startsWith(u"logo")) return lettering(QUrl::fromPercentEncoding(name.section(u'/', 1, 1).toUtf8()), size);
        const qreal shape = name.startsWith(u"poster") ? 2 / 3.0 : name.startsWith(u"avatar") ? 1 : name.startsWith(u"still") || name.startsWith(u"backdrop") ? 16 / 9.0 : size.isEmpty() ? 16 / 9.0 : qreal(size.width()) / size.height();
        const int wide = size.isEmpty() ? 320 : std::max(size.width(), int(std::ceil(size.height() * shape)));
        return makeUp(name, {wide, int(std::round(wide / shape))}, name.startsWith(u"poster"));
    };
    return {{"sample", made}, {"http", made}, {"https", made},
        {"folder", [folder](const QString &source, QSize) { return QImage(QDir(folder).filePath(source.section(u':', 1))); }}};
}
