#ifndef NATIVEFILEDIALOG_H
#define NATIVEFILEDIALOG_H

#include <QFileDialog>
#include <QTimer>

// Shows a file dialog; the choice arrives through the dialog's signals.
//
// QFileDialog::open() runs the Windows dialog on a worker thread of Qt's, which
// calls the IFileDialog created on this thread. Where Windows refuses that call
// (RPC_E_WRONG_THREAD, seen on Windows 11 build 26300) no dialog appears and
// nothing is reported. exec() keeps the dialog on the thread that created it.
// It starts from the event loop, so a page calling in gets its answer first.
inline void showFileDialog(QFileDialog* dialog)
{
#ifdef Q_OS_WIN
  QTimer::singleShot(0, dialog, [dialog] { dialog->exec(); });
#else
  dialog->open();
#endif
}

#endif // NATIVEFILEDIALOG_H
