#pragma once

class QQuickWindow;

// Diagnostic only: TIGEREST_THREAD_SAMPLES=<file> samples the GUI thread and
// the in-process Chromium/Qt frame threads every millisecond and writes one
// line per sample (wall-clock ms, thread name, module+offset frames).
// TIGEREST_FRAME_TIMES=<file> writes the wall-clock ms of every frame the
// window swapped, without the logging path that verbose frame logs take.
// TIGEREST_FRAME_PARTS=<file>, together with it, writes where the time of each frame went: its
// start, then the ms until the end of the wait for the swap chain, the end of
// the sync, the start and end of the drawing and the return of Present.
namespace ThreadSampler
{
void startFromEnvironment();
void recordFramesFromEnvironment(QQuickWindow *window);
}
