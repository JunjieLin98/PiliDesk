# PiliDesk

PiliDesk is an independent, unofficial Windows-first desktop client based on
[PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) at commit
`531510cc81f678e9b9344e2b81d0346d12b6a8fa`. It has no affiliation with Bilibili.
Credit goes to the PiliPlus authors and contributors. The original authorship,
copyright notices and GPL-3.0 license are retained. The release source starts from a clean snapshot of the pinned upstream commit, without redistributing historical retired font objects. The upstream repository retains its original history and authorship; see UPSTREAM.md.

PiliDesk changes the Windows shell, navigation, playback controls, application
identity, profile storage and installer. Update checks remain disabled.
The Windows build applies local source changes to media_kit_video (ANGLE surface
lifetime) and flutter_inappwebview_windows (deferred graphics initialization and
shutdown). See the corresponding files in windows/cmake.

See LICENSE for the GNU General Public License, data/flutter_assets/NOTICES.Z
for Flutter notices, data/flutter_assets/assets/typography/ for Google Roboto
and Material Icons attribution and licenses, app-notices/ and native-notices/ for additional licensing
materials, and WINDOWS_DEPENDENCIES.md for the runtime inventory. Distribute
the complete corresponding application source and build scripts together with
the matching native source and relinking archive. Installation uses Inno Setup
by Jordan Russell and Martijn Laan (https://jrsoftware.org/).
