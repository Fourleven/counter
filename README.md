# Counter — Hermes Agent 鸿蒙客户端

[English](README.en.md) | **中文**

[![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue.svg)](LICENSE)
[![Base: hermes-console v1.5.0](https://img.shields.io/badge/base-hermes--console%20v1.5.0-lightgrey.svg)](https://github.com/xP3ta/hermes-console)
[![Platform: HarmonyOS](https://img.shields.io/badge/platform-HarmonyOS%20(ArkTS%20%2B%20Flutter)-3ddc84.svg)](#)

![Counter](docs/images/hero.png)

Counter 是 **Hermes Agent** 的鸿蒙手机客户端，基于社区客户端
[`xP3ta/hermes-console`](https://github.com/xP3ta/hermes-console) **v1.5.0** 的
**HarmonyOS 覆盖层（overlay）**：上游是 Android / iOS / 桌面的 Hermes 客户端，
我们在它上面补了鸿蒙的原生插件、权限、资源和构建脚本，不另开一份代码。

- 基底：上游 `hermes-console` **v1.5.0**，提交 `4fb32bca7a792bc6d7ec5e6192bca7d9b291ea78`（见 `overlay-v2/BASE`）
- 产品名：**Counter**；鸿蒙包名 `com.fourleven.counter`
- 许可：**GPL-3.0-only**（我们自己的改动也是）。分发时请保留 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md` 和 `LICENSES/`；**Counter 名称与「应答环」图标不在 GPL 授权内**，见 [`TRADEMARK.md`](TRADEMARK.md)
- 不是 Hermes / hermes-console 官方产品，与上游作者没有隶属关系

## 给个 Star · 一起找真机测试

如果 Counter 对你有用，给个 **Star**（页面右上角 ⭐）吧——想让更多用 Hermes + 鸿蒙的人看到它，Star 是最直接的支持。

后面可能会放出**测试包**（比如还在做的「接入其他异构 Agent 实例」、Hermes 在手机上本地运行），到时候会找更多**鸿蒙真机**一起验。交流群 / 联系方式以后可能补在这里；有真机、愿意帮忙试新版的，可以先 **Watch** 这个仓库，或者开 issue 报一下机型和系统版本。

## 功能

- 连你自己的 Hermes 实例：Dashboard 的 REST + WebSocket，另有 SSH 通道；应用内还可以起一个 tsnet 节点直接进你的 Tailscale 网络
- 会话与聊天、审批（批准 / 拒绝 / 回答提问）
- 附件：图片、文件；系统语音识别；剪贴板
- Hermes 自带页面：看板、定时任务、技能、记忆、模型等
- 鸿蒙原生：通知、分享、扫码、保存到手机、安全存储
- 桌面服务卡片：2×2 / 2×4 的「状态」「状态 · 创建」「创建」

## 预览

![Counter 界面](docs/images/screens.png)

真机截图（演示 profile；状态栏已处理）：首页、对话、正在工作中的对话、设置。

![桌面服务卡片](docs/images/cards.png)

桌面服务卡片按 App 的配色和字号渲染（渲染图，不是真机截图）：2×2「状态」（待你处理 / 暂无动态）、
2×4「状态 · 创建」（横向 4 列 2 行，右上角「＋ 新对话」）、2×2「创建」。

## 安装与使用

华为应用市场还没上架，得自己装：

1. 从 [Releases](../../releases) 拿未签名的 HAP；Releases 里没有包时，按下面的「从干净的上游源码构建」自己出一个。
2. 用自己的证书签名后装到手机（DevEco Studio 的自动签名，或 SDK 里的签名工具 + `hdc install`）。
3. 打开 Counter，填 Hermes 实例的 Dashboard 地址（默认 `http://<主机>:9119`），登录。也可以到「设置 → 连接」用内置节点（Tailscale 登录）连进你的网络。

## 要求

- HarmonyOS **5.0.5 (API 17)** 及以上，arm64 真机
- 一个能连上的 Hermes Agent（Dashboard 可访问，或 SSH / Tailscale 能到）
- 装 HAP 需要自己的签名证书（仓库不带签名包）

## 从干净的上游源码构建

需要移植用的 OHOS Flutter 工具链 **3.47.9**（Dart 3.13.7）和 HarmonyOS command-line SDK。
下面的路径只是示例，按你的机器改；工具默认路径可用环境变量
`COUNTER_FLUTTER`、`COUNTER_SDK` 覆盖。

```bash
git clone https://github.com/xP3ta/hermes-console.git console-1.5
git -C console-1.5 checkout v1.5.0
git clone https://github.com/Fourleven/counter.git counter

python3 counter/overlay-v2/tools/apply_overlay.py console-1.5 --build
```

`ohos/` 壳已经存在时用 `--skip-shell`。脚本会跑 `pub get`、`gen-l10n`，带 `--build`
再跑 `flutter build hap --release --no-codesign`。产出的 unsigned HAP 是构建物，不进 git。

## 仓库里有什么

```
overlay-v2/
  platform/ohos/     我们自己的原生插件、权限、资源、libsqlite3.so、libhermes_tsnet.so
  native/tsnet/      tsnet 节点的 Go 源码与构建脚本
  patches/           一个补丁管一件事（meta.yaml 里写了原因和 drop 条件）
  tools/             贴层 apply_overlay.py、生成壳 bootstrap_ohos.py、品牌 branding.py 等
  BASE               固定的上游 commit
docs/                验证、审计记录、预览图
```

`ohos/` 这个壳本身是 OHOS Flutter 工具链**生成**的，不入库；仓库只存我们自己的
`overlay-v2/platform/ohos/`。这样上游更新时，整棵树不会变成一堆冲突。

## 来源与致谢

- **上游**：[`xP3ta/hermes-console`](https://github.com/xP3ta/hermes-console) **v1.5.0**（GPL-3.0-only）—— 应用本体，一个 Hermes Agent 的社区客户端；Hermes Agent 本身是 [`NousResearch/hermes-agent`](https://github.com/NousResearch/hermes-agent)。
- 更早的来源（上游从 `rusty4444/hermes-android` 等继承的部分）、第三方库与素材的许可，见 `NOTICE`、`THIRD_PARTY_NOTICES.md`、`LICENSES/`、`ASSET_PROVENANCE.md`。
- 与 Hermes / hermes-console 官方没有隶属关系，也不是官方产品。

## 我们在上游之上做了哪些东西

- **鸿蒙平台层**（`overlay-v2/platform/ohos/`）：原生插件（通知、分享、扫码、相册/相机、保存到手机、安全存储、语音识别与 TTS、录音、音频播放、后台保活、Home Widget 数据桥、桌面服务卡片、文档预览、日志等）、`EntryAbility`、权限、资源、自编的 `libsqlite3.so`。
- **应用内 tsnet 节点**（`overlay-v2/native/tsnet/` + `libhermes_tsnet.so`）：在手机里起一个 Tailscale 用户态节点和一个本地代理，不用开系统 VPN 就能连到你的实例。
- **补丁**（`overlay-v2/patches/0001–0022`，跟到 2026-12-18 为止的改动）：平台 UI 分支、断线重试、审批兼容、主题、语音、品牌、许可证、国内默认搜索、诊断、后台保活/后台 socket/后台网络、附件兜底，12-13 之后的汇总（连接真相、预加载、隐私页、卡片数据等），12-18 的「关不掉的提示/错误卡」修复（`notification.clear` 认 `scope`、全局 notice 句柄、`assistant_error` 移除），以及当天的附件缓存时间戳、release 错误面、钩子块折叠/长提示折叠、数值偏好读取修复。
- **品牌**：Counter 这个名字、「应答环」图标（两个对话弧加一个点）和相应文案；应用图标／启动图／关于页都换成了自己的。
- **中文文案与术语**、把应用内搜索默认改到 cn.bing.com 等本地化改动。
- 我们自己的改动同样按 **GPL-3.0-only** 授权。

## 路线

先把手上的用稳：修 bug，跟着上游的版本走。以后可能试试让 Hermes 直接在手机上本地跑（还在调研，没开始）。

## 反馈与贡献

这是一个**个人开发者**的业余项目，能力有限，**不保证没有 bug**。遇到问题、有想法，欢迎开 issue；也欢迎 PR。

## 许可

代码：**GPL-3.0-only**（`LICENSE`）。名称与图标见 [`TRADEMARK.md`](TRADEMARK.md)。

## 安全

仓库里不放凭证、keystore 或签名密码。`local.properties`、构建产物、`.dart_tool/`、`*.hap`、
`*.p12`、`*.jks` 等都在 `.gitignore` 里。发现疑似密钥或安全问题，请开 issue。
