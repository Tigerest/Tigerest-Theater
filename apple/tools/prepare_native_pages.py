#!/usr/bin/env python3
"""Build one embeddable Qt Quick framework for the selected Xcode SDK."""
import argparse
import hashlib
import os
from pathlib import Path
import platform
import plistlib
import re
import subprocess


ROOT = Path(__file__).resolve().parents[1]
INSTALL_NAME = "@rpath/TigerestPages.framework/TigerestPages"
SOURCE_STAMP = "TigerestSources.sha256"


def source_digest():
    """Match the inputs of NativePages, mobile and tigerest_native, including qrc payloads."""
    repo = ROOT.parent
    digest = hashlib.sha256()
    for pattern in (
        "apple/NativePages/*.h", "apple/NativePages/*.mm", "apple/NativePages/*.qml",
        "apple/NativePages/CMakeLists.txt", "apple/NativePages/*.xcprivacy", "mobile/*.cpp", "mobile/*.h", "mobile/*.qml",
        "mobile/CMakeLists.txt", "src/ui/NativePages.cpp", "src/ui/NativePages.h",
        "src/ui/native/*.cpp", "src/ui/native/*.h", "src/ui/native/**/*.qml",
        "src/ui/native/**/*.js", "src/ui/native/kit/qmldir", "src/ui/native/CMakeLists.txt",
        "src/utils/AddressFamilyRace.h", "native/home-art/*.png", "resources/shaders/*.qsb",
    ):
        for path in sorted(repo.glob(pattern)):
            digest.update(path.relative_to(repo).as_posix().encode() + b"\0")
            digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def inspect_binary(tool, flag, binary):
    return subprocess.check_output(["xcrun", tool, flag, str(binary)], text=True)


def simulator_architecture(kit):
    # In a traditional fat Qt archive arm64 belongs to the device and only
    # x86_64 to the simulator. An XCFramework separates these by platform.
    plist = kit / "lib/QtCore.xcframework/Info.plist"
    if plist.is_file():
        libraries = plistlib.loads(plist.read_bytes())["AvailableLibraries"]
        arches = {arch for lib in libraries if lib.get("SupportedPlatform") == "ios"
                  and lib.get("SupportedPlatformVariant") == "simulator"
                  for arch in lib["SupportedArchitectures"]}
        for arch in (platform.machine(), "x86_64", "arm64"):
            if arch in arches:
                return arch
        raise ValueError("QtCore.xcframework has no iOS simulator slice")
    for name in ("QtCore.framework/QtCore", "libQt6Core.a"):
        binary = kit / "lib" / name
        if binary.is_file():
            arches = inspect_binary("lipo", "-archs", binary).split()
            if "x86_64" in arches:
                return "x86_64"
            break
    return platform.machine()


def validate_framework(framework, simulator, arch=None, embedded=False):
    binary = framework / "TigerestPages"
    required = ["TigerestPages", "Info.plist", "PrivacyInfo.xcprivacy", SOURCE_STAMP]
    if not embedded:
        required += ["Headers/TigerestPages.h", "Modules/module.modulemap"]
    for entry in required:
        if not (framework / entry).is_file():
            raise ValueError(f"Missing {framework / entry}")
    if (framework / SOURCE_STAMP).read_text().strip() != source_digest():
        raise ValueError("TigerestPages sources changed. Rebuild the Qt Quick framework.")
    info = plistlib.loads((framework / "Info.plist").read_bytes())
    if (info.get("CFBundleIdentifier") != "top.tigerest.theater.pages"
            or info.get("CFBundleExecutable") != binary.name):
        raise ValueError("Invalid TigerestPages framework identity")
    actual = inspect_binary("lipo", "-archs", binary).strip()
    if actual not in (("arm64", "x86_64") if simulator else ("arm64",)) or (arch and arch != actual):
        raise ValueError(f"Unexpected TigerestPages architecture: {actual}")
    # arm64 alone cannot distinguish an iOS device from a simulator.
    commands = inspect_binary("otool", "-l", binary)
    platforms = re.findall(r"^\s*PLATFORM\s+(\S+)", commands.upper(), re.MULTILINE)
    if len(platforms) != 1 or platforms[0] not in ({"7", "IOSSIMULATOR"} if simulator else {"2", "IOS"}):
        raise ValueError(f"TigerestPages built for the wrong SDK: {platforms}")
    # Bound at launch to whatever the app exports; an archived app exports nothing.
    loose = [line.strip() for line in inspect_binary("nm", "-um", binary).splitlines() if "dynamically looked up" in line]
    if loose:
        raise ValueError(f"TigerestPages leaves symbols to the app: {loose[:3]}")
    if INSTALL_NAME not in inspect_binary("otool", "-D", binary).splitlines():
        raise ValueError("Qt framework has no relocatable install name")
    return actual


def prepare(qt_ios, simulator=False, simulator_arch=None):
    kit = Path(qt_ios).expanduser().resolve()
    qt_cmake = kit / "bin/qt-cmake"
    if not qt_cmake.is_file():
        raise SystemExit(f"Qt for iOS kit not found at {kit}")
    sdk = "iphonesimulator" if simulator else "iphoneos"
    arch = (simulator_arch or simulator_architecture(kit)) if simulator else "arm64"
    output = ROOT / "Generated/NativePages"
    build = output / f"build-{sdk}-{arch}"
    sources = source_digest()
    # The kit needs the macOS tools of the same version. Qt's own installer
    # writes their place into the toolchain file, an unpacked archive does not.
    host = Path(os.environ.get("QT_HOST_PATH") or kit.parent / "macos").expanduser()
    host_option = [f"-DQT_HOST_PATH:PATH={host}"] if host.is_dir() else []
    subprocess.run([
        str(qt_cmake), *host_option, "-G", "Xcode", "-S", str(ROOT / "NativePages"), "-B", str(build),
        "-DCMAKE_OSX_DEPLOYMENT_TARGET=26.0", f"-DCMAKE_OSX_SYSROOT={sdk}",
        f"-DCMAKE_OSX_ARCHITECTURES={arch}", "-DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO",
        f"-DTIGEREST_PAGES_OUTPUT:PATH={output / sdk}",
        f"-DTIGEREST_PAGES_SOURCES={sources}",
    ], check=True)
    subprocess.run([
        "xcodebuild", "-project", str(build / "TigerestPages.xcodeproj"),
        "-target", "TigerestPages", "-configuration", "Release", "-sdk", sdk,
        f"ARCHS={arch}", "ONLY_ACTIVE_ARCH=NO", "CODE_SIGNING_ALLOWED=NO",
        "build",
    ], check=True)
    framework = output / sdk / "TigerestPages.framework"
    validate_framework(framework, simulator, arch)
    print(f"Built {framework} ({arch})")
    return arch


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--qt-ios", default=os.environ.get("QT_IOS_ROOT"))
    parser.add_argument("--simulator", action="store_true")
    parser.add_argument("--simulator-arch", choices=["arm64", "x86_64"])
    args = parser.parse_args()
    if not args.qt_ios:
        parser.error("Set QT_IOS_ROOT or pass --qt-ios /path/to/Qt/6.9.3/ios")
    try:
        prepare(args.qt_ios, args.simulator, args.simulator_arch)
    except ValueError as error:
        parser.exit(1, f"{error}\n")
