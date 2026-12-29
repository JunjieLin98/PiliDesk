# PiliDesk · Windows x64

PiliDesk 是基于 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 的独立非官方客户端，与哔哩哔哩没有官方关联。感谢上游作者和贡献者。沿用 [GPL-3.0](LICENSE)，保留上游版权及归属。发行源码采用标明上游提交的干净快照，不重新散发已退役的历史字体对象；上游完整历史仍可通过原项目地址查阅。详见 [NOTICE.md](NOTICE.md) 和 [原生依赖与许可](WINDOWS_DEPENDENCIES.md)。

## 使用

- Windows x64 安装包与便携版都需要系统 D3DCompiler_47 及 [Microsoft 官方 Visual C++ x64 Redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/)（具体最低版本见包内 `WINDOWS_RUNTIME.json`）。已安装合适版本无需额外操作；未安装时请先从官方渠道安装。无需 Visual Studio IDE。安装器不会自动下载或安装系统运行库。旧内部测试包如曾自带 DLL，应先卸载或使用干净目录；不要直接覆盖旧便携版。详见 [原生依赖及先决条件](WINDOWS_DEPENDENCIES.md)。

- 通过顶栏浏览推荐、搜索、动态与资料库。登录后可在推荐页继续观看或打开稍后再看。关闭续播栏可腾出更多封面空间。视频时长列在封面下方。
- 用 `Ctrl+K` 搜索，`F5` 刷新当前支持刷新的页面。播放时，空格切换播放，`F` 切换全屏，`Ctrl+B` 开关侧栏。编辑文本或使用输入法时，输入控件优先处理按键。
- 安装版和便携版均使用当前用户的独立目录 `%LOCALAPPDATA%\PiliDesk\Profile`。便携版免安装，配置和账号仍保存在本机。请勿将配置目录随程序一同分享。
- 内嵌网页需要 Microsoft Edge WebView2 Runtime。首次打开内嵌网页时才加载浏览器。卸载前如需清除网页会话，请先退出登录。程序不会接管上游客户端的默认链接或自动下载其更新。
- 如果屏幕点亮后窗口持续空白，右键单击原生标题栏并选择“画面空白？显示帮助”。“重试”只请求一次重绘。若仍未恢复，先保存未发送内容，再手动重开程序。此操作不能保证恢复显示。

## 构建

准备与发行提交对应的完整 PiliDesk Git 仓库（不需要导入上游历史对象）、PowerShell 7、Python 3.11 或更新版本、Visual Studio 2022 的“使用 C++ 的桌面开发”组件、Windows SDK、CMake 和 Inno Setup 6（`ISCC.exe`）。Flutter 插件需要 Windows 符号链接权限。项目脚本使用本地 Flutter 3.50.4、锁定的 Dart 依赖及经过校验的 NuGet CLI。无需修改系统 PATH。

从可信来源取得 `PiliDesk-R5-input.zip` 并核对完整的 SHA-256。输入文件经过 `tool/windows_r5.py` 再次校验，不从未审核的播放器包回退。

```text
d0b5f5d4730d22910b4be6f006ecdda1609bd3b67e33f1f9c3f49113fc63dfff
```

在仓库根目录运行以下命令。首次构建前将 `$VerifiedR5Zip` 设为本地绝对路径。预先在进程 PATH 提供 `ISCC.exe`，或使用 Inno Setup 6 的默认安装目录。

```powershell
$env:PILIDESK_R5_ARCHIVE = $VerifiedR5Zip
pwsh -NoProfile -File tool/windows.ps1 NuGet
pwsh -NoProfile -File tool/windows.ps1 Setup
pwsh -NoProfile -File tool/windows.ps1 Check
pwsh -NoProfile -File tool/windows.ps1 Test
pwsh -NoProfile -File tool/windows.ps1 Package
```

发布构建从完整克隆（`git clone --no-single-branch`）检出已审查标签。若本地是浅克隆，先运行 `git fetch --unshallow --tags`。标签必须指向当前提交、与 `windows/version.txt` 一致且工作树干净。最后一步改用以下命令。

```powershell
$tag = 'v' + (Get-Content windows/version.txt -Raw).Trim()
pwsh -NoProfile -File tool/windows.ps1 Package -Tag $tag
```

版本号、完整提交数、提交哈希及时间写入 `PILIDESK_BUILD.json`。未提交的本地构建标有 `pili.dirty`，哈希只指向基线。Windows 工作流默认获取同一仓库内已核验的独立 R5 输入资产，仅生成待检查的产物。

`dist/` 下的同版本产物包含安装程序、完整便携 ZIP、原生对应源码及重链接材料 ZIP、SHA-256 清单。请验证摘要，解压便携包后保留所有文件。仅复制 EXE 无法运行。分发时还须提供与该版本一致的完整应用源码、构建脚本与许可。Flutter 构建中间目录可能含未核准的播放器依赖，请始终使用项目打包入口。

## CI 输入与源码

维护者在独立的原生依赖验收环境运行 `python -B tool/windows_r5.py --export <新文件路径>`，导出已核验的 R5 输入。再在全新目录运行 `python -B tool/windows_r5.py --archive <输入文件路径>` 核验固定 SHA-256 和成员清单。将该独立输入作为同一仓库 `r5-build-input` 非草稿资产提供，名称必须是 `PiliDesk-R5-input.zip`；它是构建依赖，不是应用发行包。CI 默认使用仅有 `contents: read` 的内置令牌下载；如使用 `PILIDESK_R5_URL`，也只接受指向同一仓库、符合固定名称的 HTTPS Release 资产地址。没有资产时可在本地使用 `PILIDESK_R5_ARCHIVE`。

手动选择 `PiliDesk Windows x64` 工作流。GitHub 托管的 `windows-2022` 运行器使用预装 VS 2022 Enterprise，检查新 CMake 目录、实际生成器、编译器与 SDK、未修改微软签名运行库的来源及摘要，并固定 Inno Setup 6.7.4。技术来源证据不代替工具许可或再分发资格审查。工作流不自动创建标签或发布版本。

公开仓库的 Actions 工件也可被外部登录用户下载，因此资格构建默认只上传 SHA-256 清单与工具链来源 JSON，不上传明文程序。维护者如需安装包进行私下验收，可在 `qualification_recipient` 输入中提供 Base64 编码的公有 PEM 证书；工作流使用 Git for Windows 自带的 OpenSSL，以 AES-256-GCM 和 RSA-OAEP SHA-256 将安装程序、便携 ZIP 与清单封装为 `PiliDesk-qualification.cms`。私钥须保存在维护者控制的本机，不得提交或上传。用该公有证书和私钥在本机执行 `openssl cms -decrypt -binary -inform DER -recip recipient-cert.pem -inkey recipient-key.pem -in PiliDesk-qualification.cms -out qualification.zip`，仅在命令成功后解包并验证摘要。`native-source.zip` 仍在构建中生成并计算摘要，从封存 R5 输入恢复相同文件即可，避免重复占用工件存储。完整应用源码和许可材料与实际构建提交及标签一并提供。

仅在对应源码、第三方许可、再分发资格和实际安装验收均已确认后再提供公开应用下载。
