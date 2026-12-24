// The windows Qt draws get three buffers, others keep what they ask for (src/utils/win/WindowBuffers.h).
#include <QtTest/QtTest>
#include <QQuickWindow>
#include <QWindow>
#include <qt_windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <wrl/client.h>
#include "utils/win/WindowBuffers.h"

using Microsoft::WRL::ComPtr;

class TestWindowBuffers : public QObject
{
  Q_OBJECT
private slots:
  void initTestCase();
  void onlyTopLevelWindowsWithTwo_data();
  void onlyTopLevelWindowsWithTwo();
  void quickWindowDrawsAndResizes();
};

void TestWindowBuffers::initTestCase()
{
  qunsetenv("QT_D3D_MAX_FRAME_LATENCY");
  WindowBuffers::install();
  WindowBuffers::install();                          // a second call changes nothing
  QCOMPARE(qgetenv("QT_D3D_MAX_FRAME_LATENCY"), QByteArray("3"));
}

void TestWindowBuffers::onlyTopLevelWindowsWithTwo_data()
{
  QTest::addColumn<bool>("child");
  QTest::addColumn<int>("asked");
  QTest::addColumn<int>("given");
  QTest::newRow("Qt's window") << false << 2 << 3;
  QTest::newRow("the video's window") << true << 2 << 2;
  QTest::newRow("another number") << false << 4 << 4;
}

void TestWindowBuffers::onlyTopLevelWindowsWithTwo()
{
  QFETCH(bool, child);
  QFETCH(int, asked);
  QFETCH(int, given);
  QWindow window;
  window.setSurfaceType(QSurface::Direct3DSurface);
  window.resize(320, 200);
  window.create();
  QWindow inner(&window);
  inner.setSurfaceType(QSurface::Direct3DSurface);
  inner.resize(100, 80);
  inner.create();

  ComPtr<ID3D11Device> device;
  QVERIFY(SUCCEEDED(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, 0, nullptr, 0, D3D11_SDK_VERSION, &device, nullptr, nullptr)));
  ComPtr<IDXGIDevice> dxgi;
  ComPtr<IDXGIAdapter> adapter;
  ComPtr<IDXGIFactory2> factory;
  QVERIFY(SUCCEEDED(device.As(&dxgi)));
  QVERIFY(SUCCEEDED(dxgi->GetAdapter(&adapter)));
  QVERIFY(SUCCEEDED(adapter->GetParent(IID_PPV_ARGS(&factory))));
  DXGI_SWAP_CHAIN_DESC1 desc{};
  desc.Width = 100;
  desc.Height = 80;
  desc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
  desc.SampleDesc.Count = 1;
  desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
  desc.BufferCount = UINT(asked);
  desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
  const int before = WindowBuffers::changedCount();
  ComPtr<IDXGISwapChain1> chain;
  const HWND handle = reinterpret_cast<HWND>(child ? inner.winId() : window.winId());
  QVERIFY(SUCCEEDED(factory->CreateSwapChainForHwnd(device.Get(), handle, &desc, nullptr, nullptr, &chain)));
  const auto buffers = [&] {
    DXGI_SWAP_CHAIN_DESC1 now{};
    return SUCCEEDED(chain->GetDesc1(&now)) ? int(now.BufferCount) : -1;
  };
  QCOMPARE(buffers(), given);
  QCOMPARE(WindowBuffers::changedCount() - before, asked == given ? 0 : 1);
  // As Qt does at every new size: with its own number again.
  QVERIFY(SUCCEEDED(chain->ResizeBuffers(UINT(asked), 140, 90, DXGI_FORMAT_R8G8B8A8_UNORM, 0)));
  QCOMPARE(buffers(), given);
}

void TestWindowBuffers::quickWindowDrawsAndResizes()
{
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Requires a Windows window");
  QQuickWindow::setGraphicsApi(QSGRendererInterface::Direct3D11);
  const int before = WindowBuffers::changedCount();
  QQuickWindow window;
  window.setColor(QColor(20, 120, 220));
  window.resize(300, 200);
  window.show();
  QVERIFY(QTest::qWaitForWindowExposed(&window));
  QTRY_COMPARE(WindowBuffers::changedCount(), before + 1);
  for (const QSize size : {QSize(420, 260), QSize(240, 180), QSize(500, 300)})
  {
    window.resize(size);
    QTRY_COMPARE(window.size(), size);
    QImage picture;
    QTRY_COMPARE((picture = window.grabWindow()).size(), size * window.devicePixelRatio());
    QCOMPARE(picture.pixelColor(picture.width() - 5, picture.height() - 5), QColor(20, 120, 220));
  }
  QCOMPARE(WindowBuffers::changedCount(), before + 1);
}

QTEST_MAIN(TestWindowBuffers)
#include "test_window_buffers.moc"
