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

# Homepage update log

The official homepage has an update log (更新日志) with every version since 3.0.0. It is
filled from the release notes, so it is a fixed step of every release:

1. **In the release notes:** between the download table and the first `##`, write a list
   of 1 to 8 points. Each is one or two plain Chinese sentences, 80 characters at most,
   and opens with the feature or the platform in bold:

       - **弹幕搜索（Windows、Mac）：** 可以直接用拼音输入法打字。

   New features first, repairs together in the last point. The homepage shows a new
   version by itself, with these points, as soon as the update feed has the release.
   Without the list it can only show the `##` headings.
2. **After publishing,** when the update feed has the new version, store it for good (the
   feed keeps only the newest 30 releases). The homepage's source is not in this
   repository: it is the untracked folder `site/` in the main checkout on the Windows PC.
   There run `node tools/updates.mjs`, read what it added to `src/updates/log.md`, then
   `node src/assemble.mjs` and `python -X utf8 tools/publish.py`; `site/说明.md` has the
   details. From another machine, leave this step to the PC and say so in the hand-over.
   Run `tools/updates.mjs` again when another platform joins the same release later.
