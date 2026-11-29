# Windows x64 试玩包

## 本地试玩

从 [GitHub Release v0.2.3](https://github.com/yuexihuanchen/jianghu-agent-town/releases/tag/v0.2.3) 下载 Windows x64 试玩包。将 ZIP 完整解压到可写目录，双击 `Play.exe`。默认使用离线 NPC Agent。存档在解压目录的 `.local/play/save/`，迁移时配套保留 `guest.token` 和 `world.sqlite3`。

想使用自己的模型，在 PowerShell 打开解压后的目录并运行 `.Play.exe --model`。终端会隐藏密钥输入。此模式下，相关自由对话会发送给配置的模型服务。

v0.2.3 在 Windows 游戏客户端使用 Godot 4.5.1 随附的 CA 证书包。详见 [证书来源](../client/certificates/README.md)。

## 维护者构建

1. 按 [README](../README.md#本地运行) 准备 MSYS2 UCRT64、Windows x64 Python、Godot 4.5.1 并完成原生构建。
2. 使用 [Godot 4.5.1](https://godotengine.org/download/archive/4.5.1-stable/) 的标准导出模板。准备同版本的 Godot 许可与版权声明、Noto Sans SC 字体及 OFL 文本，以及构建所用 UCRT64 前缀的 `share/licenses`。
3. 在安装了 `agent/requirements-portable.txt` 的 Windows Python 环境中运行打包命令。模板参数接受整个 TPZ 或从中提取的 `windows_release_x86_64.exe`。

```powershell
python scripts/package-windows.py --godot $godot --templates $template `
  --compiler $gpp --server build/play --licenses $msysLicenses `
  --godot-license $godotLicense --godot-copyright $godotCopyright `
  --font $font --font-license $fontLicense --output build/windows-bundle/Jianghu-Windows-x64.zip
```

输出是包含全部配套文件的 ZIP 和 SHA-256 校验文件。客户端使用单独的 PCK 便于后续签名，C++ 服务和 Python 运行库随包提供。

## 独立 Windows 机器验收

在一台未安装 Python、Godot、MSYS2 或 C++ 工具链的 Windows x64 机器上，解压到带空格的目录，运行 `.Play.exe --verify`。随后双击 `Play.exe`，确认窗口、中文显示、离线对话与存档可用。关闭后重新启动，确认能够恢复原档，退出时后台服务结束。签名及外部分发前另行核对授权和依赖许可。
