# runlang-claude-desktop

**Claude 桌面伴随插件 · maintained by runlang**

为官方 Claude Desktop 增加原生开场动画、动态壁纸、流光输入框、桌宠、推理档位滑条、素材库和本地音乐。现已支持 **macOS** 与 **Windows x64**。

这是非官方伴随程序，不替换或分发官方 Claude 客户端，不包含账号或凭据，与 Anthropic 没有官方隶属关系。

## 效果预览
![macOS 动态壁纸效果](scripts/Claude素材.GIF)
![Claude Desktop 外观、流光输入框与桌宠](claude-desktop-demo.gif)

## Windows 版 2.4.0

Windows 版采用独立启动器配合官方 Claude Desktop，包含：

- 带声音和字幕的开场动画，可跳过、替换并记住选择
- 图片、MP4、MOV 动态壁纸，独立磨砂和透明度调节
- 流光彩色输入框、桌宠、推理档位滑条和本地音乐
- 精致分组式「Claude 桌面设置」和相册式素材库
- 图片与视频封面、预览、应用、使用中标记和右键删除
- 设置与导入素材持久保存，异常关机后仍可恢复
- 托盘常驻、Claude 标题栏快捷入口和自动重连

系统要求：Windows 10/11 x64、官方 Claude Desktop、Node.js 22+（仅使用 npm 安装时需要）。

### Windows 安装

直接从 [v2.4.0 Release](https://github.com/surunlang-creator/runlang-claude-desktop/releases/tag/v2.4.0) 下载 `Claude_Baili_Windows-2.4.0-x64.zip`，解压后双击 `Claude 启动器.exe`。

也可以通过 npm 安装和启动：

```powershell
npx runlang-claude-desktop@2.4.6 install
npx runlang-claude-desktop@2.4.6 open
```

更新已有安装：

```powershell
npx runlang-claude-desktop@2.4.6 install --replace
```

打开独立设置：

```powershell
npx runlang-claude-desktop@2.4.6 settings
```

默认安装目录为 `%LOCALAPPDATA%\Programs\runlang-claude-desktop`。可用 `--dir` 指定其他目录。

npm 包内置经过校验的 Windows ZIP，安装时不依赖 GitHub 大文件连接。GitHub Release 仍提供独立的直接下载。

### Windows 外观连接说明

开场动画、壁纸与启动器设置无需修改官方客户端。要把流光输入框、桌宠等外观加载到 Claude 页面中，需要在官方 Claude 内手动启用：

1. `Help → Troubleshooting → Enable Developer Mode…`
2. `Developer → Enable Main Process Debugger (localhost:6665)`

启动器会在接口可用后自动连接并在 Claude 更新或重启后持续重连，但不会替用户绕过官方安全确认。调试连接仅允许本机回环地址，并会校验监听进程属于官方 Claude。

## macOS 版 2.3.24

从 [v2.3.24 Release](https://github.com/surunlang-creator/runlang-claude-desktop/releases/tag/v2.3.24) 下载 `Claude_Desktop-2.3.24.zip`，解压后将 `ClaudeBootAnimation.app` 放入 `/Applications`。

```sh
npx runlang-claude-desktop@2.4.4 install
npx runlang-claude-desktop@2.4.4 open
```

npm 2.4.0 在 macOS 上继续安装经过校验的 2.3.24 通用构建。支持 macOS 13+、Apple Silicon 与 Intel。本构建使用本地签名，尚未进行 Apple Developer ID 公证。

## 诊断与卸载

查看安装状态：

```sh
npx runlang-claude-desktop@2.4.4 doctor
```

卸载时先退出托盘中的启动器，再删除安装目录。用户设置保存在系统应用数据目录中，删除程序不会自动删除个人配置或导入素材。

## 文件校验

```text
Windows x64 2.4.0
SHA-256 b1464ad3bea1e45c6558c7d1f9fb65ef3fc0a4ca374e9df9c116b087ed50e114

macOS 2.3.24
SHA-256 d9d4c347a6bbb1f2f9bd6b83f5ecf49d497a3dc4039b8d18d3cbc3f063d3add6
```

## 作者与授权

维护与适配：**runlang** · [surunlang-creator](https://github.com/surunlang-creator)

代码使用 GPL-3.0-only。第三方组件及媒体适用各自许可证，详见 `NOTICE.md` 和发行包内许可证文件。部分媒体为 CC BY-NC-ND 4.0，仅允许署名、原样、非商业分享。

