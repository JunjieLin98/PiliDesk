# PiliDesk Windows x64 原生依赖清单

本表说明 Windows 包所用的原生依赖、许可及重建材料。应用自身采用 [GPL-3.0](LICENSE)，上游归属见 [NOTICE.md](NOTICE.md)。Flutter 收集的许可在 `data/flutter_assets/NOTICES.Z`。

## R5 运行库

以包内 `WINDOWS_NATIVE.json` 及 `PILIDESK_BUILD.json` 为准。使用 mpv 0.42.0、FFmpeg 8.1.4（含 alimiter）和 ANGLE d9fc4a37。19 个媒体 DLL 已在独立目录按输入锁重建并逐字节比对。生成的 Flutter 插件中间件仍会引入旧版库。项目入口移出旧 Vulkan 和 SwiftShader，替换媒体 DLL 并核验 35 个应用 PE 文件清单和 4 个外部系统运行库、19 个摘要、Flutter 和 WebView2 运行时摘要及 Microsoft 可再发行组件。跳过该步骤或使用未合格旧库的目录不能打包。

`native-notices/` 保存 61 项原生材料，`app-notices/` 含 11 项应用组件许可和索引。另附同名版本的 `_native-source.zip`，包含源码缓存、输入和输出锁、八份 recipe3 脚本、replay3.py、676 项重链接输入和说明。重建时按 README.txt 补齐锁内未打入缓存的工具等 12 项输入，再依次验证和构建。应用完整源码须与最终标签一同提供。

## 已核对的插件

| 组件 | 本次锁定的版本与源码 | 从该包 LICENSE 核对的许可 |
| --- | --- | --- |
| media_kit_libs_windows_video | [1.0.10 · 73771ec](https://github.com/My-Responsitories/media-kit/tree/73771ec38176be2d984a3049c28177bce23b54a0/libs/windows/media_kit_libs_windows_video) | MIT，Hitesh Kumar Saini。另行下载的原生库逐项核验。 |
| media_kit_video | [1.2.5 · 42ad16c](https://github.com/bggRGjQaUbCoE/media-kit/tree/42ad16c34cd16ddc65f99cf2135aa6b5698dfb20/media_kit_video) | MIT，Hitesh Kumar Saini |
| flutter_inappwebview_windows | [0.6.0 · 0bfa46d](https://github.com/bggRGjQaUbCoE/flutter_inappwebview/tree/0bfa46dfff87f0d9e9d5e13cbd5c4a7c7310f8c9/flutter_inappwebview_windows) | Apache-2.0 |
| nativeapi 和 cnativeapi | [nativeapi 0.6.3](https://pub.dev/packages/nativeapi/versions/0.6.3)、[cnativeapi 0.6.3](https://pub.dev/packages/cnativeapi/versions/0.6.3)，[源码项目](https://github.com/libnativeapi/nativeapi) | 两份包内 LICENSE 均为 MIT，LiJianying |

## WebView2 和 NuGet

Before CMake configuration, the Windows Build/Package command stages five
SHA-256-pinned legacy media and NuGet archives using
[tool/windows_build_inputs.json](tool/windows_build_inputs.json). NuGet uses a
project-local verified feed and isolated cache; the generated native build
verifies the exact 151 extracted files before the four consuming targets can
compile/link. Missing, changed or unexpected inputs stop the build. This is
separate from the final R5 runtime substitution and final PE-import gate.


[插件 CMake](https://github.com/bggRGjQaUbCoE/flutter_inappwebview/blob/0bfa46dfff87f0d9e9d5e13cbd5c4a7c7310f8c9/flutter_inappwebview_windows/windows/CMakeLists.txt) 指定下列三个包。三个固定版本的 nuspec 均无传递依赖，许可见 `app-notices/`。

| 包 | 版本与许可 | 来源 |
| --- | --- | --- |
| Microsoft.Windows.ImplementationLibrary | [1.0.231216.1 的 MIT 许可](https://www.nuget.org/packages/Microsoft.Windows.ImplementationLibrary/1.0.231216.1/License) | [Microsoft WIL](https://github.com/microsoft/wil) |
| Microsoft.Web.WebView2 | [1.0.2792.45 SDK 包内的 Microsoft 三条款 BSD 许可](https://www.nuget.org/packages/Microsoft.Web.WebView2/1.0.2792.45/License) | [固定 SDK 包](https://www.nuget.org/packages/Microsoft.Web.WebView2/1.0.2792.45)。许可针对该 SDK 和加载器。浏览器运行时未打包。 |
| nlohmann.json | [3.11.2 的 MIT 许可](https://www.nuget.org/packages/nlohmann.json/3.11.2) | [源码标签 v3.11.2](https://github.com/nlohmann/json/tree/v3.11.2) |

[NuGet CLI 8.0.1](https://www.nuget.org/downloads) 文件版本为 `8.0.1.101`，仅作构建工具。项目入口校验 SHA-256、微软 Authenticode 签名和进程 PATH，不把 CLI 加入应用包。

## Windows 图形与媒体组件

Windows 使用两个限定在插件目标内的源码补丁，由 CMake 校验输入和输出摘要，保持依赖缓存原样。

- `pilidesk_angle.cmake` 修正 media_kit_video 共享纹理更改尺寸时的 EGL 表面绑定。
- `pilidesk_webview.cmake` 将 flutter_inappwebview_windows 的图形设备和合成器初始化延至首次嵌入页面，并在 Flutter 引擎关闭时释放。Release 版本保留 WIL 的错误检查与行号，省去本地源文件路径。浏览器运行时由系统提供。

`tool/windows_runtime.ps1` 检查 PE 导入表，拒绝调试 CRT，移除无引用的旧 zlib。Windows x64 包不包含 Microsoft 的 `d3dcompiler_47.dll`、`msvcp140.dll`、`vcruntime140.dll`、`vcruntime140_1.dll`；构建时核验 SDK 和 VC 工具链文件来源、签名、版本与 SHA-256，仅作为构建来源证据，不是再分发许可。历史 ANGLE 输入中的固定校验 D3D 编译器及构建中出现的已知运行库文件移至构建隔离目录，不进入安装包或便携包。最终 PE 清单为 35 个应用本地文件，四个系统运行库另列明，拒绝其他未知导入、调试运行库及任何夹带的外部运行库。

### Windows 运行先决条件

- 需要支持的 Windows 10/11 x64 系统及其自带的 D3DCompiler_47。若缺失，请通过 Windows Update 或系统修复恢复组件，勿从非官方 DLL 下载网站获取文件。
- 需要 [Microsoft 官方 Visual C++ x64 Redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/)；所需最低版本记录于发行包内的 `WINDOWS_RUNTIME.json`，不低于实际构建工具链与此前验证的 14.44.35211.0。运行库已安装且版本足够时无需重复安装。安装程序会检查三个系统运行库的版本，缺失或过旧时提示用户先通过 Microsoft 官方渠道自行安装，不自动下载或修改系统目录。便携版同样依赖上述先决条件。
- 不要把便携版覆盖到旧版曾自带运行库的目录内；请先卸载此前内部测试版或解压至干净目录，独立的用户配置仍保留。安装器遇到旧包遗留的四个同名文件时会拒绝覆盖，不擅自删除用户文件。

使用系统运行库减少应用自身的专有二进制再分发范围，但不会自动解决构建工具许可或其他原生组件许可。[Microsoft 工具链版本要求](https://learn.microsoft.com/en-us/cpp/windows/determining-which-dlls-to-redistribute)与[GitHub 托管运行器](https://docs.github.com/en/actions/concepts/runners/github-hosted-runners)为技术依据；仍须验证实际构建和所有对应源代码及许可。`approved_to_ship` 为 `false` 时仅允许未标记的内部资格验收，不允许正式标签打包。

Flutter 中间输出可能含旧版 mpv `43b14a4`、旧版 `ANGLE.7z` 提供的图形库或 Vulkan 组件。这些文件不属于核准的 R5 组合。打包脚本用固定摘要的 R5 文件替换相关产物，拒绝多余的 PE 文件和不匹配的许可材料。

## 对应源码和重链接

`_native-source.zip` 内的 `README.txt` 说明工具版本、源码验证、重编译和重链接步骤。源码归档 SHA-256 为 `c5e52a82395ae79b92d3caccb5021c645282e9c64ab2a33b3faadb3faa185f18`。在独立工作目录中使用输入锁列出的工具，先验证 70 项输入和 8 份构建脚本，再重建 19 个 DLL。重链接材料以 `relink/inputs.json` 为准。不得使用关闭断言的 Python 模式。应用及插件的准确版本另见同一发行版本的完整应用源码、`pubspec.lock`、`windows/cmake/` 和构建脚本。

## 字体与图标

徽章数字使用 Flutter 3.50.4 随附的 Roboto Bold 2.137（Google，Apache-2.0）。三处徽章共用固定数字样式。操作图标取自同一 SDK 的 Material Icons，发行构建按需要保留字形。原文件归属、摘要、许可正文及项目使用说明见 [assets/typography/NOTICE.txt](assets/typography/NOTICE.txt)。安装包和便携包将这三份文本保存在 data/flutter_assets/assets/typography/ 中。请保留字体及图标的单独许可。

## 应用层兼容依赖

`piliplus_share` 导入由仓库内 `packages/pilidesk_compat` 本地源码提供。构建锁文件及覆盖均禁止从原 Git 仓库取得该依赖。独立实现遵循 GPL-3.0；刷新物理混入来自确切历史 MIT 许可版本，完整来源和授权见 `packages/pilidesk_compat/NOTICE.md` 与 `NOTICE.md`。
