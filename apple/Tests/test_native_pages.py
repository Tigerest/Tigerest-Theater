import json
import os
from pathlib import Path
import plistlib
import re
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import generate_project
import package_ipa
import prepare_native_pages as pages
from sync_resources import ROOT, SCRIPTS, source_revision, sync


def fixture_framework(framework):
    for name in ("TigerestPages", "PrivacyInfo.xcprivacy", "Headers/TigerestPages.h", "Modules/module.modulemap"):
        path = framework / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()
    info = {"CFBundleIdentifier": "top.tigerest.theater.pages", "CFBundleExecutable": "TigerestPages"}
    (framework / "Info.plist").write_bytes(plistlib.dumps(info))
    (framework / pages.SOURCE_STAMP).write_text(pages.source_digest())


def inspect_fixture(arch, platform, undefined="                 (undefined) external _malloc (from libSystem)\n"):
    def inspect(tool, flag, binary):
        return {("lipo", "-archs"): arch, ("otool", "-l"): f"  platform {platform}\n",
                ("nm", "-um"): undefined, ("otool", "-D"): f"{binary}:\n{pages.INSTALL_NAME}\n"}[tool, flag]
    return patch.object(pages, "inspect_binary", side_effect=inspect)


class NativePagesTests(unittest.TestCase):
    def setUp(self):
        # A kit named in the shell, as INSTALL.md has it, must not start a real build from a test.
        shell = patch.dict(os.environ)
        shell.start()
        self.addCleanup(shell.stop)
        for name in ("QT_IOS_ROOT", "QT_HOST_PATH"):
            os.environ.pop(name, None)

    def test_exported_sources_never_use_parent_checkout(self):
        with tempfile.TemporaryDirectory() as directory, patch("sync_resources.subprocess.check_output") as git:
            root = Path(directory)
            with self.assertRaises(ValueError):
                source_revision(root)
            marker = root / "SOURCE_REVISION"
            marker.write_text("a" * 40 + "\n")
            self.assertEqual(source_revision(root), "a" * 40)
            marker.write_text("invalid")
            with self.assertRaises(ValueError):
                source_revision(root)
            git.assert_not_called()

    def test_bundle_order_and_qt_imports(self):
        with tempfile.TemporaryDirectory() as directory:
            web = Path(directory)
            sync(web)
            manifest = json.loads((web / "manifest.json").read_text())
            scripts = manifest["scripts"]
            self.assertNotIn("mobilePages.js", scripts)
            self.assertIn("mobilePages.js", manifest["files"])
            ordered = ["nativeshell", "animeIndex", "animeWall", "nativePages", "homeModel",
                       "wallModel", "workModel", "jellyfinPages", "embySettings", "embycompat"]
            names = [Path(name).stem for name in scripts]
            self.assertEqual([name for name in names if name in ordered], ordered)
            for name in ("Qt-NOTICE.txt", "Qt-Apple-third-party.txt", "Qt-third-party.txt", "GPLv3.txt", "LGPLv3.txt"):
                self.assertIn("licenses/" + name, manifest["files"])
                self.assertGreater((web / "licenses" / name).stat().st_size, 500)
            for name in scripts:
                self.assertIn(name, manifest["files"])
                self.assertEqual((web / name).read_bytes(), (ROOT / "native" / name).read_bytes())
        imports = lambda file: set(re.findall(r"(?m)^import (Qt[\w.]*)", file.read_text(encoding="utf-8")))
        scanned = imports(ROOT / "apple/NativePages/Imports.qml")
        for directory in [ROOT / "mobile", ROOT / "src/ui/native"]:
            for qml in directory.rglob("*.qml"):
                self.assertTrue(imports(qml) <= scanned, str(qml))

    def test_framework_embedding_and_explicit_web_only(self):
        for simulator, arch, platform in [(False, "arm64", "2"), (True, "x86_64", "7"),
                                           (True, "arm64", "IOSSIMULATOR"), (False, None, None)]:
            with self.subTest(simulator=simulator, arch=arch), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                sdk = "iphonesimulator" if simulator else "iphoneos"
                framework = f"Generated/NativePages/{sdk}/TigerestPages.framework"
                fixture_framework(root / framework)
                with patch.object(generate_project, "ROOT", root), patch.object(generate_project, "sync"), inspect_fixture(arch, platform):
                    self.assertEqual(generate_project.generate(simulator=simulator, web_only=arch is None), arch)
                objects = plistlib.loads((root / "TigerestTheater.xcodeproj/project.pbxproj").read_bytes())["objects"]
                targets = [obj for obj in objects.values() if obj["isa"] == "PBXNativeTarget"]
                self.assertEqual({obj["name"] for obj in targets}, {"TigerestTheater", "TigerestUITests"})
                for target in targets:
                    expected = arch is not None and target["name"] == "TigerestTheater"
                    for key in objects[target["buildConfigurationList"]]["buildConfigurations"]:
                        settings = objects[key]["buildSettings"]
                        flags = settings.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "")
                        self.assertEqual("NATIVE_PAGES" in flags.split(), expected)
                        if arch:
                            self.assertEqual(settings["ARCHS"], arch)
                            self.assertEqual(settings["ONLY_ACTIVE_ARCH"], "NO")
                            self.assertEqual(settings["SDKROOT"], sdk)
                            self.assertEqual(settings["SUPPORTED_PLATFORMS"], sdk)
                            self.assertEqual(settings["TARGETED_DEVICE_FAMILY"], "1,2")
                    phases = [objects[key] for key in target["buildPhases"]]
                    for name in ["PBXFrameworksBuildPhase", "PBXCopyFilesBuildPhase"]:
                        refs = [objects[key] for phase in phases if phase["isa"] == name for key in phase["files"]]
                        pages = [ref for ref in refs if objects.get(ref.get("fileRef"), {}).get("path") == framework]
                        self.assertEqual(len(pages), int(expected))
                        if pages and name == "PBXCopyFilesBuildPhase":
                            self.assertIn("CodeSignOnCopy", pages[0]["settings"]["ATTRIBUTES"])

    def test_no_silent_downgrade_or_stale_framework(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / "apple"
            source = root.parent / "mobile/MobileStage.qml"
            source.parent.mkdir()
            source.write_text("Item {}")
            framework = root / "Generated/NativePages/iphoneos/TigerestPages.framework"
            with patch.object(generate_project, "ROOT", root), patch.object(pages, "ROOT", root):
                with self.assertRaisesRegex(SystemExit, "QT_IOS_ROOT"):
                    generate_project.generate()
                fixture_framework(framework)
                with inspect_fixture("arm64", "7"), self.assertRaisesRegex(SystemExit, "wrong SDK"):
                    generate_project.generate()
                with inspect_fixture("x86_64", "2"), self.assertRaisesRegex(SystemExit, "architecture"):
                    generate_project.generate()
                source.write_text("Item { width: 12 }")
                with self.assertRaisesRegex(SystemExit, "sources changed"):
                    generate_project.generate()
                self.assertFalse((root / "TigerestTheater.xcodeproj").exists())

    def test_simulator_architecture_uses_simulator_slice(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(pages.platform, "machine", return_value="arm64"):
            kit = Path(directory)
            core = kit / "lib/QtCore.framework/QtCore"
            core.parent.mkdir(parents=True)
            core.touch()
            with inspect_fixture("arm64 x86_64", "2"):
                self.assertEqual(pages.simulator_architecture(kit), "x86_64")
            xc = kit / "lib/QtCore.xcframework/Info.plist"
            xc.parent.mkdir()
            xc.write_bytes(plistlib.dumps({"AvailableLibraries": [
                {"SupportedPlatform": "ios", "SupportedArchitectures": ["arm64"]},
                {"SupportedPlatform": "ios", "SupportedPlatformVariant": "simulator",
                 "SupportedArchitectures": ["arm64", "x86_64"]}]}))
            self.assertEqual(pages.simulator_architecture(kit), "arm64")

    def test_qt_and_xcode_build_the_same_slice(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            kit = root / "Qt iOS"
            (kit / "bin").mkdir(parents=True)
            (kit / "bin/qt-cmake").touch()
            with patch.object(pages, "ROOT", root):
                for sdk, arch in (("iphoneos", "arm64"), ("iphonesimulator", "arm64"),
                                  ("iphonesimulator", "x86_64")):
                    simulator = sdk == "iphonesimulator"
                    output = root / "Generated/NativePages" / sdk
                    fixture_framework(output / "TigerestPages.framework")
                    with self.subTest(sdk=sdk, arch=arch), inspect_fixture(arch, "7" if simulator else "2"), \
                            patch.object(pages.subprocess, "run") as run, patch("builtins.print"):
                        self.assertEqual(pages.prepare(kit, simulator, arch), arch)
                        configure, build = [call.args[0] for call in run.call_args_list]
                        self.assertIn(f"-DCMAKE_OSX_SYSROOT={sdk}", configure)
                        self.assertIn(f"-DCMAKE_OSX_ARCHITECTURES={arch}", configure)
                        self.assertIn(f"-DTIGEREST_PAGES_OUTPUT:PATH={output}", configure)
                        self.assertIn(f"-DTIGEREST_PAGES_SOURCES={pages.source_digest()}", configure)
                        self.assertEqual(build[build.index("-sdk") + 1], sdk)
                        self.assertIn(f"ARCHS={arch}", build)
                        self.assertIn("CODE_SIGNING_ALLOWED=NO", build)
                        self.assertFalse(any(arg.startswith("CONFIGURATION_BUILD_DIR=") for arg in build))

    def test_private_key_check_reads_past_the_headers_of_qt(self):
        kinds = (b"", b"RSA ", b"EC ")
        headers = [b"-----BEGIN " + kind + b"PRIVATE KEY-----" for kind in kinds]
        # Qt Network and its TLS plugin hold the headers as C constants.
        self.assertIsNone(package_ipa.PRIVATE_KEY.search(b"\0".join(headers) + b"\0"))
        for header in headers:
            for text in (b"\nMIIE", b"\r\nMIIE", b"\\nMIIE", b"\nProc-Type: 4,ENCRYPTED\n"):
                with self.subTest(header=header, text=text):
                    self.assertIsNotNone(package_ipa.PRIVATE_KEY.search(b"text\0" + header + text))

    def test_package_requires_linked_current_device_framework_and_script_order(self):
        with tempfile.TemporaryDirectory() as directory, inspect_fixture("arm64", "IOS"):
            app = Path(directory)
            relative = "Frameworks/TigerestPages.framework"
            fixture_framework(app / relative)
            for name in ["Headers/TigerestPages.h", "Modules/module.modulemap"]:
                (app / relative / name).unlink()
            scripts = [f"{name}.js" for name in SCRIPTS]
            notices = ["licenses/" + name for name in ("Qt-NOTICE.txt", "Qt-Apple-third-party.txt", "Qt-third-party.txt", "GPLv3.txt", "LGPLv3.txt")]
            web = {"scripts": list(scripts), "files": dict.fromkeys(scripts + ["mobilePages.js"] + notices)}
            args = (app, "App", [relative + "/TigerestPages"], web)
            with patch.object(package_ipa, "inspect_binary", return_value="App:\n"):
                with self.assertRaisesRegex(ValueError, "not linked"):
                    package_ipa.verify_native_pages(*args)
            load = f"App:\n\t{pages.INSTALL_NAME} (compatibility version 1.0.0)\n"
            with patch.object(package_ipa, "inspect_binary", return_value=load):
                package_ipa.verify_native_pages(*args)
                web["scripts"].append("mobilePages.js")
                with self.assertRaisesRegex(ValueError, "wrong order"):
                    package_ipa.verify_native_pages(*args)
                web["scripts"].pop()
                del web["files"]["licenses/GPLv3.txt"]
                with self.assertRaisesRegex(ValueError, "licence notices"):
                    package_ipa.verify_native_pages(*args)

    def test_nothing_is_left_for_the_app_to_export(self):
        # Archiving strips the app's exports: a symbol bound to it at launch ends every archived build.
        loose = "                 (undefined) external _main (dynamically looked up)\n"
        with tempfile.TemporaryDirectory() as directory, inspect_fixture("arm64", "IOS", loose):
            framework = Path(directory) / "TigerestPages.framework"
            fixture_framework(framework)
            with self.assertRaisesRegex(ValueError, "_main"):
                pages.validate_framework(framework, simulator=False)


if __name__ == "__main__":
    unittest.main()
