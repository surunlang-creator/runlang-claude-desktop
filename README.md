# runlang-claude-desktop

**Claude桌面伴随插件 · maintained by runlang**

给 macOS Claude Desktop 添加开场动画、字幕与语音、动态壁纸、流光输入框、桌宠、推理档位滑条、素材库和本地音乐。它是非官方伴随程序，不替换或修改官方 `Claude.app`。

## 效果预览

### Claude Desktop 外观、流光输入框与桌宠

![Claude Desktop 外观、流光输入框与桌宠](claude-desktop-demo.gif)

### macOS 动态壁纸效果

![macOS 动态壁纸效果](macos-wallpaper-demo.gif)

## 安装

从 [v2.3.20 Release](https://github.com/surunlang-creator/runlang-claude-desktop/releases/tag/v2.3.20) 下载 `Claude_Desktop-2.3.20.zip`，解压后将 `ClaudeBootAnimation.app` 放入 `/Applications`。

也可以使用内置完整应用的 npm 包：

```sh
npx runlang-claude-desktop@2.3.20 install
npx runlang-claude-desktop@2.3.20 open
```

替换旧版：

```sh
npx runlang-claude-desktop@2.3.20 install --replace
```

npm 默认安装到 `~/Applications/ClaudeBootAnimation.app`。若希望固定使用系统应用目录：

```sh
npx runlang-claude-desktop@2.3.20 install --dir /Applications --replace
```

macOS 13+；Apple Silicon 与 Intel 通用构建。本构建使用本地签名，尚未进行 Apple Developer ID 公证。每次签名发生变化时，macOS 可能要求重新授予辅助功能权限。

## 使用

1. 打开官方 Claude Desktop 和本伴随应用。
2. 若需流光、桌宠和推理滑条，在 Claude 的 Help → Troubleshooting 中启用 Developer Mode，再从 Developer 菜单开启 Main Process Debugger。
3. 从伴随应用菜单点击「加载 / 修复流光外观」。
4. 页面右上角的「桌面外观」可进入 Claude桌面设置、素材库和流光／桌宠设置。

快捷键：

- `Ctrl + Alt + B`：Claude桌面设置
- `Ctrl + Alt + G`：流光／桌宠设置
- `Esc`：跳过开场动画

## 2.3.20

- 新增菜单栏「调试接口设置…」，可修改本机地址和端口。
- 支持 `127.0.0.1`、`localhost`、`::1`，端口范围为 `1024–65535`。
- 新增「接口可用时自动加载」，默认开启；不会替用户开启 Main Process Debugger。
- Swift 启动器与 Node 连接器使用同一份接口配置。
- 保留 Claude 与 Code 页的壁纸、流光、桌宠、推理滑条及透明度适配。
- 配置保存在 `~/Library/Application Support/ClaudeBootAnimation/streamlight.json`。

调试接口只允许本机回环地址。连接器会验证监听进程为官方 Claude，不能保证未来 Claude Desktop 版本的页面结构始终兼容。

## 校验

v2.3.20 应用 ZIP：

```text
SHA-256 bcd06074e64c7d6d9f32f87b45e9b556eea555823423d81c80abc60c620cfc98
```

## 作者与授权

维护与适配：**runlang** · [surunlang-creator](https://github.com/surunlang-creator)

代码使用 GPL-3.0；第三方组件及媒体适用各自许可证，详见 `NOTICE.md` 和应用内许可证目录。部分媒体为 CC BY-NC-ND 4.0，仅允许署名、原样、非商业分享。本项目与 Anthropic、OpenAI 没有官方隶属关系，不分发官方客户端、账号或凭据。
