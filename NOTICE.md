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

## PiliDesk compatibility package

The application and its dependencies use the checked-in, locally licensed
`packages/pilidesk_compat` package (import name `piliplus_share`). It is an
independent replacement, not a redistribution of the similarly named upstream
repository. Original implementation files use GPL-3.0. The following exception
is the historical MIT-licensed refresh mixin from extended_nested_scroll_view
commit `d9136d5d85f41cd92f80771b84ef7c9d4c97e95c`, retained with the following license:

MIT License

Copyright (c) 2018 zmtzawqlp

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
