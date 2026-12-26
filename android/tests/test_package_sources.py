"""The native source companion is refused when it does not belong to the native files of this version."""
import io
import pathlib
import sys
import unittest
import zipfile

ANDROID = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ANDROID / "tools"))
from package_sources import check_runtimes

LOCKS = ("native-runtime.lock.json", "quick-runtime.lock.json")


def companion(files):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as archive:
        for name, text in files.items():
            archive.writestr(name, text)
    return zipfile.ZipFile(data)


class PackageSources(unittest.TestCase):
    def setUp(self):
        self.files = {name: (ANDROID / name).read_text(encoding="utf-8") for name in LOCKS}

    def test_same_runtimes(self):
        check_runtimes(companion(self.files), ANDROID)

    def test_missing_or_other_runtime(self):
        for name in LOCKS:
            with self.subTest(name=name, state="missing"), self.assertRaisesRegex(SystemExit, name):
                check_runtimes(companion({k: v for k, v in self.files.items() if k != name}), ANDROID)
            with self.subTest(name=name, state="other"), self.assertRaisesRegex(SystemExit, name):
                check_runtimes(companion({**self.files, name: "{}"}), ANDROID)


if __name__ == "__main__":
    unittest.main()
