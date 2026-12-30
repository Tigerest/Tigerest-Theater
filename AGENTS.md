# Windows builds and tests

Before running CTest or a native test executable, read `dev/windows/TESTING.md`
and dot-source `dev/windows/Enter-TestEnvironment.ps1` in the **same PowerShell
invocation** as the test command. The runtime environment is not retained between
tool calls. Never launch `build/tests/*.exe` directly without this setup.

The setup must find `libmpv-2.dll`, the RIFE bridge, Qt DLLs and both Windows and
offscreen platform plugins. A missing dependency is a terminal preflight error;
fix it before launching tests. Do not ask the user to dismiss repeated DLL or Qt
plugin error dialogs, or suggest reinstalling their player to fix a test harness.

Use isolated test profiles for playback/UI checks; preserve the installed player
and its settings. Report actual test results and distinguish fixture verification
from production API and real playback validation.

# Release notes and CHANGELOG

Every version's `CHANGELOG.md` entry and its `docs/releases/<date>-v<version>.md`
(the GitHub release body) open with a download table of every platform: platform,
package link, system requirements. Platforms this version ships link to it; the
others link to their newest earlier release (a Windows/Mac fix still lists the
Android, iPhone / iPad and Apple TV packages they stay on). Put it right under the
`## v<version>` heading in the CHANGELOG and right under the `#` title in the release
notes. Generate it instead of typing it:

    python tools/release_download_table.py 2.9.5.3 --platforms windows,mac
    python tools/release_download_table.py 2.9.5.3 --platforms windows,mac --style ref

The CHANGELOG uses the default inline links. The release notes use `--style ref`:
the in-app update window of clients up to 3.5.0 shows the body as plain text (from
3.5.1 on it lays the Markdown out), so the link definitions go at the end, before the
`tigerest-mirrors` marker. `--platforms` names what this version
ships; the tool looks up the other platforms' packages on GitHub. When another
platform's package joins the same release page later, regenerate both tables so its
row points at this version.
