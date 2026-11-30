#ifndef TIGEREST_REPORT_DIAGNOSTICS_H
#define TIGEREST_REPORT_DIAGNOSTICS_H

#include <QDateTime>
#include <QString>
#include <QVariantMap>

namespace ReportDiagnostics
{
  constexpr qint64 MaxBytes = 1048576;
  constexpr qint64 MaxReadBytes = 2 * MaxBytes;
  // What the client's own report log keeps when it reaches MaxReadBytes: more
  // than a report takes, so a report is unchanged, and far enough below the
  // cap that the file is rewritten once per ~0.75 MB of log, not per record.
  constexpr qint64 TrimKeepBytes = MaxBytes + MaxBytes / 4;
  constexpr qsizetype MaxRecordChars = 65536;
  QString sanitize(const QString& record);
  QVariantMap collectFile(const QString& path, qint64 accountBoundary,
                          const QDateTime& now = QDateTime::currentDateTimeUtc());
}

#endif
