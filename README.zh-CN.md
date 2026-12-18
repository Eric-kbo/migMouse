<p align="center">
  <img src="docs/banner.svg" alt="MigMouse — 让 Magic Mouse 拥有触控板般的轻触体验" width="100%">
</p>

<p align="center">
  <a href="https://github.com/Eric-kbo/migMouse/actions/workflows/build.yml"><img src="https://github.com/Eric-kbo/migMouse/actions/workflows/build.yml/badge.svg" alt="构建状态"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0--only-6e56cf.svg" alt="GNU AGPL v3.0 only"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111827?logo=apple" alt="macOS 14+">
</p>

<p align="center">
  让 Apple Magic Mouse 的轻触体验像触控板一样自然。
  <br>
  <a href="README.md">English</a>
</p>

## 为什么做 MigMouse？

Magic Mouse 有一整块出色的多点触控表面，但 macOS 没有给它提供触控板上的「轻点来点按」选项。MigMouse 补上了这个缺口，同时保留系统原生的指针移动、滚动和手势体验。

## 功能

- 单指轻触执行左键单击
- 双指轻触或右侧区域轻触执行右键单击
- 双指捏合缩放，发送 macOS 原生缩放手势
- 正确的连续点击计数，双击体验自然
- 与滚动、物理按压互斥，减少误触
- 可调整点击时长、移动距离、触摸压力和右键区域
- 实时触点诊断与模拟点击测试
- 登录时自动启动，并在 Mac 唤醒后进行安全的进程级恢复
- 原生菜单栏应用，无联网、无统计、无账号
- 跟随系统语言，支持简繁中文、英语、日语、韩语、法语、德语、西班牙语、巴西葡萄牙语、意大利语、俄语和阿拉伯语

## 系统要求

- macOS 14 Sonoma 或更高版本
- 支持多点触控的 Apple Magic Mouse
- 辅助功能与输入监控权限
- 从源码构建需要 Xcode 16 或更高版本

## 下载与安装

从 [GitHub Releases](https://github.com/Eric-kbo/migMouse/releases) 下载 ZIP，解压后把 `MigMouse.app` 移入“应用程序”。请查看对应版本的发布说明确认签名状态：

- `MigMouse-v<VERSION>-adhoc.zip` 是无需开发者账号构建的临时签名版，没有 Apple 公证。首次打开被系统阻止时，前往“系统设置 → 隐私与安全性”，找到 MigMouse 并点击“仍要打开”。详见包内 `INSTALL.txt` 或[安装说明](docs/INSTALL-ADHOC.txt)。
- 只有使用有效 Developer ID 签名并通过 Apple 公证的包，才支持正常双击打开。证书被吊销的旧包需要替换，不能继续按已公证包安装。

首次启动时，macOS 仍会要求授予“辅助功能”和“输入监控”权限。这是 MigMouse 读取 Magic Mouse 触摸并产生点击所必需的系统隐私权限；授权完成后退出并重新打开 MigMouse 即可。更换签名或更新临时签名版后，可能需要删除权限列表里的旧条目，再添加新应用。

维护者没有开发者账号时，可以运行 `./scripts/release_adhoc.sh` 生成临时签名包；它不能替代 Apple 官方证书和公证。

## 构建与运行

1. 克隆仓库，用 Xcode 打开 `MigMouse.xcodeproj`。
2. 如果 Xcode 要求签名，请选择你的开发者团队。
3. 运行 `MigMouse` Scheme。
4. 按提示授予辅助功能和输入监控权限，然后重新启动 MigMouse。

命令行验证：

```sh
xcodebuild \
  -project MigMouse.xcodeproj \
  -scheme MigMouse \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  test
```

## 技术原理

MigMouse 运行时加载 Apple 私有的 `MultitouchSupport.framework` 读取触点帧，经手势识别和滚动/物理点击仲裁后，通过 Core Graphics 发送标准鼠标事件。因此 App Sandbox 必须保持关闭；由于依赖私有 API，本项目适合源码分发，不适合上架 Mac App Store。

## 隐私

所有触点处理都在本机完成。MigMouse 不包含网络客户端、遥测、行为统计或账号系统。

## 当前进度

第一阶段已经完成并可用。个性化校准和更多手势会在后续阶段实现，详见 [CHANGELOG.md](CHANGELOG.md)。

项目依赖未公开的 Apple 框架，未来 macOS 更新可能需要适配。如果你提交问题，请附上 macOS 版本和 Magic Mouse 型号。

## 参与贡献

欢迎提交 Issue 和 Pull Request。开始之前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。

维护者可在 [docs/RELEASING.md](docs/RELEASING.md) 查看签名、公证和发布流程。

## 开源许可

Copyright (c) 2026 Eric-kbo and contributors.

MigMouse 是自由及开源软件，你可以根据 [GNU Affero 通用公共许可证第 3 版（仅此版本）](LICENSE)重新分发和修改它（`SPDX-License-Identifier: AGPL-3.0-only`）。本软件不提供任何担保，具体条款以许可证原文为准。

允许商用和付费再分发。分发修改版时，受许可证覆盖的作品必须继续使用 AGPL-3.0-only、保留必要声明并附上许可证；分发二进制程序时，还必须按许可证要求提供对应源码的获取方式。

如果你修改程序，且修改版支持用户通过计算机网络与之远程交互，必须按第 13 条要求，显著地向这些用户提供免费获取该修改版对应源码的方式。

新许可从本次修订起适用。此前已按 MIT 发布的版本仍保留其原有许可及商用权利，本次变更不会撤回这些既有授权。
