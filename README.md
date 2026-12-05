# runlang-claude-desktop

**Claude桌面伴随插件 · maintained by runlang**

给 macOS Claude Desktop 添加开场动画、字幕与语音、动态壁纸、流光输入框、桌宠、推理档位滑条、素材库和本地音乐。它是非官方伴随程序，不替换或修改官方 `Claude.app`。

## 效果预览

![Claude Desktop 外观、流光输入框与桌宠](claude-desktop-demo.gif)

![macOS 动态壁纸效果](macos-wallpaper-demo.gif)

## 安装

从 [v2.3.24 Release](https://github.com/surunlang-creator/runlang-claude-desktop/releases/tag/v2.3.24) 下载 `Claude_Desktop-2.3.24.zip`，解压后将 `ClaudeBootAnimation.app` 放入 `/Applications`。

```sh
npx runlang-claude-desktop@2.3.24 install
npx runlang-claude-desktop@2.3.24 open
```

替换旧版：

```sh
npx runlang-claude-desktop@2.3.24 install --replace
```

安装到系统应用程序目录：

```sh
npx runlang-claude-desktop@2.3.24 install --dir /Applications --replace
```

macOS 13+；Apple Silicon 与 Intel 通用构建。本构建使用本地签名，尚未进行 Apple Developer ID 公证。每次签名发生变化时，macOS 可能要求重新授予辅助功能权限。

## 2.3.24 UI Hotfix

- 基于 UI Hotfix 3 构建，修复界面显示问题。
- 保留 Claude 与 Code 页的动态壁纸、流光输入框、桌宠、推理档位滑条和透明度设置。
- Intel 与 Apple Silicon 通用构建。

## 校验

```text
SHA-256 d9d4c347a6bbb1f2f9bd6b83f5ecf49d497a3dc4039b8d18d3cbc3f063d3add6
```

## 作者与授权

维护与适配：**runlang** · [surunlang-creator](https://github.com/surunlang-creator)

代码使用 GPL-3.0；第三方组件及媒体适用各自许可证，详见 `NOTICE.md` 和应用内许可证目录。部分媒体为 CC BY-NC-ND 4.0，仅允许署名、原样、非商业分享。本项目与 Anthropic、OpenAI 没有官方隶属关系，不分发官方客户端、账号或凭据。
