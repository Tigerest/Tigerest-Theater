#include "WindowBuffers.h"

#include <QDebug>
#include <qt_windows.h>
#include <dxgi1_2.h>
#include <atomic>
#include <mutex>
#include <set>

namespace
{
// Places in the tables of the interfaces, fixed by COM.
constexpr int CREATE_FOR_HWND = 15;      // IDXGIFactory2::CreateSwapChainForHwnd
constexpr int RESIZE_BUFFERS = 13;       // IDXGISwapChain::ResizeBuffers
constexpr UINT QT_BUFFERS = 2, OUR_BUFFERS = 3;

using CreateForHwnd = HRESULT (STDMETHODCALLTYPE *)(IDXGIFactory2*, IUnknown*, HWND, const DXGI_SWAP_CHAIN_DESC1*,
                                                    const DXGI_SWAP_CHAIN_FULLSCREEN_DESC*, IDXGIOutput*, IDXGISwapChain1**);
using ResizeBuffers = HRESULT (STDMETHODCALLTYPE *)(IDXGISwapChain*, UINT, UINT, UINT, DXGI_FORMAT, UINT);

CreateForHwnd g_create = nullptr;
ResizeBuffers g_resize = nullptr;
void** g_resizeEntry = nullptr;
std::atomic<int> g_changed{0};
std::mutex g_lock;
std::set<void*> g_ours;                  // addresses only; one that is used again is judged anew when it is made

void** entryOf(void* object, int place)
{
  return *reinterpret_cast<void***>(object) + place;
}

// Once for each entry: a second time could find another program's function there that leads back to ours.
template <typename Function>
bool replaceEntry(void** entry, Function ours, Function* before)
{
  DWORD protection = 0;
  if (!VirtualProtect(entry, sizeof(void*), PAGE_READWRITE, &protection))
    return false;
  *before = reinterpret_cast<Function>(*entry);      // first: other threads may call it at once
  InterlockedExchangePointer(entry, reinterpret_cast<void*>(ours));
  VirtualProtect(entry, sizeof(void*), protection, &protection);
  return true;
}

HRESULT STDMETHODCALLTYPE resizeBuffers(IDXGISwapChain* chain, UINT count, UINT width, UINT height, DXGI_FORMAT format, UINT flags)
{
  if (count == QT_BUFFERS)
  {
    std::lock_guard<std::mutex> guard(g_lock);
    if (g_ours.count(chain))
      count = OUR_BUFFERS;
  }
  return g_resize(chain, count, width, height, format, flags);
}

HRESULT STDMETHODCALLTYPE createForHwnd(IDXGIFactory2* factory, IUnknown* device, HWND window, const DXGI_SWAP_CHAIN_DESC1* desc,
                                        const DXGI_SWAP_CHAIN_FULLSCREEN_DESC* fullscreen, IDXGIOutput* output, IDXGISwapChain1** chain)
{
  const bool flip = desc && (desc->SwapEffect == DXGI_SWAP_EFFECT_FLIP_DISCARD || desc->SwapEffect == DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL);
  const bool ours = flip && desc->BufferCount == QT_BUFFERS && chain && GetAncestor(window, GA_ROOT) == window;
  if (ours)
  {
    DXGI_SWAP_CHAIN_DESC1 more = *desc;
    more.BufferCount = OUR_BUFFERS;
    const HRESULT made = g_create(factory, device, window, &more, fullscreen, output, chain);
    if (SUCCEEDED(made))
    {
      std::lock_guard<std::mutex> guard(g_lock);
      void** entry = entryOf(*chain, RESIZE_BUFFERS);
      if (!g_resizeEntry && replaceEntry(entry, &resizeBuffers, &g_resize))
        g_resizeEntry = entry;
      if (entry == g_resizeEntry)
      {
        g_ours.insert(*chain);
        ++g_changed;
        return made;
      }
      // It could be made but never resized: rather Qt's own.
      (*chain)->Release();
      *chain = nullptr;
    }
  }
  const HRESULT made = g_create(factory, device, window, desc, fullscreen, output, chain);
  if (SUCCEEDED(made) && chain)
  {
    std::lock_guard<std::mutex> guard(g_lock);
    g_ours.erase(*chain);
  }
  return made;
}
}

void WindowBuffers::install()
{
  static bool done = false;
  if (done || qEnvironmentVariableIntValue("TIGEREST_WINDOW_BUFFERS") == int(QT_BUFFERS))
    return;
  done = true;
  // Every factory of the process has the same table.
  using CreateFactory = HRESULT (WINAPI *)(REFIID, void**);
  const HMODULE dxgi = LoadLibraryExW(L"dxgi.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  const auto create = dxgi ? reinterpret_cast<CreateFactory>(GetProcAddress(dxgi, "CreateDXGIFactory1")) : nullptr;
  IDXGIFactory2* factory = nullptr;
  if (!create || FAILED(create(__uuidof(IDXGIFactory2), reinterpret_cast<void**>(&factory))) || !factory)
  {
    qWarning() << "The windows keep two buffers: no DXGI factory";
    return;
  }
  if (!replaceEntry(entryOf(factory, CREATE_FOR_HWND), &createForHwnd, &g_create))
    qWarning() << "The windows keep two buffers: DXGI's table cannot be written";
  else if (!qEnvironmentVariableIsSet("QT_D3D_MAX_FRAME_LATENCY"))
    qputenv("QT_D3D_MAX_FRAME_LATENCY", QByteArray::number(OUR_BUFFERS));
  factory->Release();
}

int WindowBuffers::changedCount()
{
  return g_changed;
}
