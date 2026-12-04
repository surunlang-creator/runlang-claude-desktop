# runlang-claude-desktop

**Claude桌面伴随插件 · maintained by runlang**

给 macOS Claude Desktop 添加原生开场、字幕与原片音轨、动态壁纸、流光输入框、桌宠、推理档位滑条和本地音乐播放器。它是非官方伴随程序，不替换或修改官方 Claude.app。

## 安装

### 下载应用

在本仓库 [Releases](https://github.com/surunlang-creator/runlang-claude-desktop/releases) 下载 `runlang-claude-desktop-2.3.2-macos-universal.zip`，解压后把 **Runlang Claude Desktop.app** 放入你自己的 `~/Applications`，再打开。

macOS 13+；Apple Silicon 与 Intel 通用构建。Apple Silicon 已实测，Intel 仅完成编译。流光接入需要 Node.js 22+，默认检测 `/usr/local/bin/node` 或 `/opt/homebrew/bin/node`。原生开场本身不依赖 Node。

本构建为本地签名、未做 Apple 公证。请核对发布来源和 SHA-256；若系统拦截，请使用系统提供的允许打开流程。本项目不提供自动移除隔离标记或关闭 Gatekeeper 的脚本。

### npm 安装器

```sh
npx runlang-claude-desktop@2.3.2 install
npx runlang-claude-desktop@2.3.2 open
```

已有目标应用时，先退出伴随程序，再显式替换：

```sh
npx runlang-claude-desktop@2.3.2 install --replace
```

npm 包只提供小体积安装器。只有运行 `install` 才会从本仓库对应 Release 下载应用并校验 SHA-256；`npm install` 本身没有安装脚本，也不会启动调试端口。替换前会备份原目标目录。安装器不会修改官方 Claude。

## 使用

1. 打开官方 Claude，再打开本伴随应用；开场完成后进入壁纸与流光界面。
2. 若需要自动加载流光，一定请在 Claude 官方菜单开启 Developer Mode，并在 macOS 的设备控制/辅助功能设置中授权本伴随应用。也可手动开启官方 `Main Process Debugger (localhost:6665)` 后，从伴随菜单加载。
3. 接入期间会短暂开放回环调试接口，同机程序可能访问它；只使用可信版本。完成后插件关闭该接口。恢复页面外观不等于撤销系统授权。
4. 开场右上角有 **跳过动画**。点击影片空白处不会进入输入框；只有跳过或自然结束才退出开场。
5. 页面 **Claude桌面设置** 管理背景、原片声音、字幕和输入框不透明度；**素材库** 管理本地图片、视频、音乐；**流光 / 桌宠** 管理视觉效果与角色。
6. localhost:6665我电脑是这样的，根据自己电脑配置哈！！！！！！

快捷键：`Ctrl+Alt+B` 打开桌面设置，`Ctrl+Alt+G` 打开流光/桌宠设置。

推理滑条调用 Claude 当前模型实际支持的档位。当前实测五档为 Low / Medium / High / Extra / Max；中文显示“轻度 / 中 / 高 / 极高 / Ultra”，其中 Ultra 对应原生 Max，不是新增的模型 API 参数。

## 2.3.2 的开场交互修复

- 跳过按钮嵌入同一个动画窗口，避免被画面遮住。
- 开场拦截鼠标点击，防止点击穿透到输入框。
- 使用固定层级，取消反复抬起窗口导致的闪烁。
- 结束后恢复鼠标穿透，正常输入、点击和滚动不受影响。

同时保留字幕/原片音轨、开场交接、壁纸、音乐、桌宠与透明度设置。媒体文件保持原样。

## 配置与兼容性

为兼容已有版本，原生配置仍使用 `~/Library/Application Support/ClaudeBootAnimation`；页面外观使用本地存储，媒体库使用 IndexedDB。不会上传你的本地素材。

安装前请退出旧版伴随程序，避免不同旧版本同时覆盖窗口。新版内部使用单实例锁。退出伴随程序不会自动删除已经挂载到 Claude 内存中的页面层；可通过菜单移除，或完全退出 Claude。

实测宿主：Claude Desktop **18.19841.1**。宿主的菜单、DOM 与组件接口可能更新；匹配失败时保留原生模型菜单，不能保证所有未来版本均兼容。原生开场直接播放原片，页面视频桥目前为 1280px / 30fps。没有宣称对未知 Codex v1.3.8 源码的逐像素复刻。

## 源码与构建

源代码由 runlang 维护，完整源码归档随 Release 提供。`runtime/src` 为注入与媒体桥，`runtime/native/hybrid` 为原生伴随程序，`runtime/native/Media.swift` 为原生解码器，`runtime/vendor` 为附许可证的第三方视觉组件。

```sh
npm ci --prefix runtime --ignore-scripts
node scripts/build-release.mjs
```

需要 macOS 与 Xcode Command Line Tools。源码包中的 `scripts/restore-assets.mjs` 可从已下载的同版本完整应用 ZIP 恢复媒体资源，供离线构建；不会从账号数据目录读取私人素材。

## 作者与授权

维护、适配与发布：**runlang** · [surunlang-creator](https://github.com/surunlang-creator)

代码使用 GPL-3.0，保留 MIT 等上游声明。原生动画基础来自 wynneceles / ai-boot-animations，白璃运行层来自 chenyi380 / baili-codex，流光组件来自 yicun0316。详细说明见 [NOTICE.md](NOTICE.md)。

**媒体单独授权，不等于代码许可证。** 部分动画按 CC BY-NC-ND 4.0 声明提供，仅允许署名、原样、非商业分享；不可改片后再发布或商用。角色、音乐等权利属于各自权利人。请保留 `licenses` 和 `runtime/vendor` 中的原始声明。runlang 不声称拥有这些上游素材的独占权利。

本项目与 Anthropic、OpenAI 没有官方隶属关系，不分发官方客户端、账号或凭据。
