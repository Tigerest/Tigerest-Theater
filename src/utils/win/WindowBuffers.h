#pragma once

// Three buffers instead of two for the windows Qt draws with Direct3D 11, and up to three frames on their way.
//
// Qt gives every swap chain two buffers and has no setting for it (QD3D11SwapChain::BUFFER_COUNT). In a window, unlike
// in fullscreen, Windows composes the desktop from them and keeps the one it shows; the only other one has to be drawn,
// handed over and taken within a single refresh, and each time that fails a frame is missed. Measured at 240 Hz with a
// program that only clears its window: 177-229 frames a second with two buffers, 230-240 with three.
//
// The render thread also waits at the start of a frame until fewer than two are on their way, although Qt already starts
// each frame with a refresh of the display: when Windows takes one a little late, the wait costs the next refresh too.
// With room for three the wait hardly ever happens (4-14 ms of it before), and as frames start with the display they do
// not queue up. The poster wall of the client in a window: 180-220 frames a second before, 238-239 with both.
//
// The count is changed on its way from Qt to DXGI, for top-level windows with two flip-model buffers only: mpv's window
// is a child and keeps its own swapchain-depth. Qt itself always draws into buffer 0 and never asks how many there are.
// TIGEREST_WINDOW_BUFFERS=2 leaves Qt's numbers (for comparisons), QT_D3D_MAX_FRAME_LATENCY is Qt's own for the frames.
namespace WindowBuffers
{
void install();
int changedCount();   // swap chains made with three so far, for the tests
}
