"""Compile the embedded view and stage Qt for the existing Android application.

androiddeployqt is used for ABI resolution and for the QML resource bundle.
There is still just one Android application, one Gradle invocation, one Activity
and one libc++_shared per ABI (the one in the pinned mpv distribution).
"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import zipfile

from bootstrap import CACHE, elf_alignment

# Keep the ASCII junction used by build.ps1 in CMake/Ninja paths on Windows.
ROOT = Path(__file__).absolute().parents[1]

BUILD = ROOT / "build" / "quick"
PACKAGE = BUILD / "android-build"
STAGE = ROOT / "build" / "quick-runtime"
ABIS = ("arm64-v8a", "x86_64")
QT = Path(os.environ.get("TIGEREST_QT", CACHE.parent / "deps/qt/6.9.3"))
HOST = Path(os.environ.get("QT_HOST_PATH", QT / "msvc2022_64"))
SDK = Path(os.environ.get("ANDROID_HOME", CACHE / "sdk"))
NDK = Path(os.environ.get("ANDROID_NDK_ROOT", SDK / "ndk/28.1.13356709"))
OPENSSL = "b71f1470962019bd89534a2919f5925f93bc5779"


def build():
    env = dict(os.environ, ANDROID_NDK_ROOT=str(NDK), ANDROID_SDK_ROOT=str(SDK))
    env.setdefault("CMAKE_BUILD_PARALLEL_LEVEL", "4")
    env["PATH"] = str(HOST / "bin") + os.pathsep + env["PATH"]
    for path in [HOST, NDK, *(QT / ("android_" + abi.replace("-", "_")) for abi in ABIS)]:
        if not path.is_dir():
            raise FileNotFoundError(f"{path} is required for Qt Quick. See android/README.md.")
    def run(program, *args):
        # On Windows subprocess searches the parent's PATH, not env["PATH"].
        command = shutil.which(program, path=env["PATH"])
        if not command:
            raise FileNotFoundError(f"Cannot find {program}. See android/README.md.")
        subprocess.run([command, *args], env=env, check=True)
    run("cmake", "-S", ROOT / "quick", "-B", BUILD, "-G", "Ninja",
        f"-DCMAKE_TOOLCHAIN_FILE={QT.as_posix()}/android_arm64_v8a/lib/cmake/Qt6/qt.toolchain.cmake",
        f"-DQT_HOST_PATH={HOST.as_posix()}", f"-DANDROID_SDK_ROOT={SDK.as_posix()}",
        f"-DANDROID_NDK_ROOT={NDK.as_posix()}", "-DANDROID_ABI=arm64-v8a",
        "-DQT_ANDROID_ABIS=" + ";".join(ABIS), "-DANDROID_PLATFORM=android-35",
        "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_POLICY_VERSION_MINIMUM=3.5")
    run("cmake", "--build", BUILD, "--target", "tigerestquick_prepare_apk_dir")
    run("androiddeployqt", "--aux-mode", "--build-aar", "--release",
        "--input", BUILD / "android-tigerestquick-deployment-settings.json", "--output", PACKAGE)


def stage():
    # Qt's plugin dynamically opens libssl_3 and libcrypto_3. Without them
    # every HTTPS server would have an empty poster wall.
    expected = json.loads((ROOT / "quick-runtime.lock.json").read_text(encoding="utf-8"))
    archive = ROOT / "build" / "kdab.zip"
    if not archive.exists():
        import urllib.request
        url = "https://codeload.github.com/KDAB/android_openssl/zip/" + OPENSSL
        tmp = archive.with_suffix(".partial")
        with urllib.request.urlopen(url, timeout=120) as response, tmp.open("wb") as output:
            shutil.copyfileobj(response, output)
        tmp.replace(archive)

    def save(path, data):
        dest = STAGE / path
        dest.parent.mkdir(parents=True, exist_ok=True)
        if not dest.exists() or dest.read_bytes() != data:
            dest.write_bytes(data)

    compiled = {}
    with zipfile.ZipFile(archive) as tls:
        for path, digest in expected.items():
            if path.endswith("_3.so"):
                data = tls.read(f"android_openssl-{OPENSSL}/ssl_3/" + path.removeprefix("libs/"))
            else:
                data = (PACKAGE / path).read_bytes()
            if hashlib.sha256(data).hexdigest() != digest:
                raise ValueError(f"Unexpected Qt/SSL dependency: {path}")
            if path.endswith(".so"):
                elf_alignment(data)
            save(path, data)
    for abi in ABIS:
        path = f"libs/{abi}/libtigerestquick_{abi}.so"
        data = (PACKAGE / path).read_bytes()
        elf_alignment(data)
        save(path, data)
        compiled[path] = hashlib.sha256(data).hexdigest()
    for path in ["res/values/libs.xml", "assets/android_rcc_bundle.rcc"]:
        save(path, (PACKAGE / path).read_bytes())
    save("compiled.json", json.dumps(compiled, indent=2).encode())


if __name__ == "__main__":
    build()
    stage()
