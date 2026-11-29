# Godot 的 Windows 根证书包

`godot-ca-certificates.crt` 原样取自 Godot 4.5.1-stable。它与该版本在 Windows 根证书库不可读取时使用的内置回退证书包相同。Windows 游戏客户端通过项目设置直接读取此文件。Python Agent 的模型 HTTPS 认证使用原有流程。

- 文件来源见 [Godot 4.5.1-stable 的证书包](https://github.com/godotengine/godot/blob/4.5.1-stable/thirdparty/certs/ca-certificates.crt)。
- Mozilla Contributors 版权所有。适用 [Mozilla Public License 2.0](MPL-2.0.txt)。
- 原始文件 SHA-256 为 `3e9c0769ce142a1954097c05c02cb9f7a3036c3341faa7ebac2b03f41bf4719e`。

升级 Godot 时，同步核对上游证书包并验证源码启动与 Windows 导出包。
