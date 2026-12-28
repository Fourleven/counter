# Counter

Counter 是一个面向 **HarmonyOS** 的 Hermes Agent 客户端：连你自己的 Hermes 网关，在自己的手机上看会话、发消息、审批工具调用、收通知、管理房间和定时任务。

- 三种连接方式：直连 Dashboard、SSH、应用内 Tailscale 节点（不接管整机 VPN）。
- 会话、文件、审批、定时任务、通知、Bots、Rooms、Canvas 等 Hermes Dashboard 能力。
- 多个 Hermes 实例的房间可以在同一个列表里看到：当前版本已做跨实例房间缓存和 BOT 名称显示；实时聚合和一次点开远端房间仍在上线过程中。
- 当前版本仍以 Hermes 为中心。通用多 Agent、跨 Agent 工作区、权限/租约等只是后续设想，不在当前功能里。

English: [README.en.md](README.en.md)

## 安装

从 [Releases](https://github.com/Fourleven/counter/releases) 下载未签名 HAP，自己签名后安装（DevEco Studio 自动签名，或 `hap-sign-tool` + `hdc install`）。

- 包名：`com.fourleven.counter`
- 当前版本：`1.5.0 / 14074`
- 仓库只放构建所需源码、配置和文档；不放调研报告、草稿和内部工作记录。

## 构建

需要 Flutter OHOS 工具链和 HarmonyOS SDK：

```sh
flutter pub get
flutter analyze --no-pub
flutter build hap --release --no-codesign
```

产物在 `build/ohos/hap/entry-default-unsigned.hap`。

## 许可与来源

Counter 基于 [Hermes Console](https://github.com/xP3ta/hermes-console) v1.5.0 修改，Copyright (c) 2026 XPeta Lab，按 **GPL-3.0-only** 发布。继续保留 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md`、`MODIFICATIONS.md` 与上游版权声明；Counter 是独立衍生版本，与 Nous Research、Hermes Agent 维护者无关联、无背书。
