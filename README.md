# Counter — Hermes Agent 鸿蒙客户端

[English](README.en.md) | **中文**

[![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue.svg)](LICENSE)
[![Base: hermes-console v1.5.0](https://img.shields.io/badge/base-hermes--console%20v1.5.0-lightgrey.svg)](https://github.com/xP3ta/hermes-console)
[![Platform: HarmonyOS](https://img.shields.io/badge/platform-HarmonyOS%20(ArkTS%20%2B%20Flutter)-3ddc84.svg)](#)

![Counter](docs/images/hero.png)

Counter 是一个面向 **HarmonyOS** 的 Hermes Agent 手机客户端：连上你自己的 Hermes 网关，把会话、审批、通知、房间、定时任务和文件装进口袋。数据留在你的手机和你自己的服务器之间，不经过第三方托管。

> 当前版本仍以 Hermes 为中心。通用多 Agent、跨 Agent 工作区和权限租约是后续设想，不在当前功能里。

## 功能

- **三种连接**：直连 Hermes Dashboard、SSH，或使用应用内 Tailscale 节点（不接管整机 VPN）
- **干净对话界面**：正文只保留你的提示词和 Agent 回复；人设、技能、记忆、插件等附加上下文折叠成可展开小标签；长提示词按 10 行折叠
- **清楚的运行状态**：工具调用六态、错误/中断提示、发送被拒状态行、拒绝/取消工具用中性样式；steer 和跨 Agent 消息不再混进正文
- **Hermes 能力**：会话、附件、审批与回答、看板、定时任务、技能、记忆、模型、Bot 配置
- **房间**：同一个房间可以跨多个 Hermes 实例；打开列表时读取其它已连接实例的房间，点远端房间会切到宿主并打开；宿主离线时保留缓存
- **鸿蒙原生**：通知、分享、扫码、保存到手机、安全存储、桌面服务卡片
- **自动检查更新**：打开 App 可检查 GitHub Releases 并跳到新版本

## 预览

![Counter 界面](docs/images/screens.png)

首页、对话、工作中的对话、设置（真机截图，演示 profile）。

![桌面服务卡片](docs/images/cards.png)

桌面服务卡片：2×2「状态」、2×4「状态 · 创建」、2×2「创建」。

## 安装

1. 到 [Releases](https://github.com/Fourleven/counter/releases) 下载未签名 HAP；
2. 用自己的证书签名：DevEco Studio 自动签名，或 `hap-sign-tool` + `hdc install`；
3. 打开 Counter，填 Hermes Dashboard 地址登录，或选 SSH / 应用内 Tailscale 节点连接。

- 包名：`com.fourleven.counter`
- 当前版本：`1.0.0 / build 1`
- 需要 HarmonyOS 5.0.5 (API 17) 及以上、arm64 真机，以及一个能连上的 Hermes Agent。

## 从源码构建

需要 Flutter OHOS 工具链（3.47.9 / Dart 3.13.7）和 HarmonyOS command-line SDK：

```sh
flutter pub get
flutter analyze --no-pub
flutter build hap --release --no-codesign
```

产物在 `build/ohos/hap/entry-default-unsigned.hap`。

## 许可与来源

Counter 基于 [Hermes Console](https://github.com/xP3ta/hermes-console) v1.5.0 修改，Copyright (c) 2026 XPeta Lab，按 **GPL-3.0-only** 发布。Counter 是独立衍生版本，与 Nous Research、Hermes Agent 维护者无关联、无背书。

保留 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md`、`MODIFICATIONS.md`；Counter 名称和「应答环」标识不在 GPL 授权内，见 [`TRADEMARK.md`](TRADEMARK.md)。隐私说明见 [`docs/PRIVACY.md`](docs/PRIVACY.md)。
