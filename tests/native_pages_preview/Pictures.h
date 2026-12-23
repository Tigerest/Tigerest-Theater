#pragma once
#include <QHash>
#include <QImage>
#include <QString>
#include <functional>

// The pictures of the preview: `sample:<kind>/<anything>` is made up (kind: poster, still, backdrop,
// avatar, logo; missing: there is none; slow: comes after a second), `folder:<file>` lies in the
// samples. An address of a real server is never asked: it gets a made-up picture too.
QHash<QString, std::function<QImage(const QString &, QSize)>> previewPictures(const QString &folder);
