# Counter — Hermes Console 鸿蒙版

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
- 产品名：**Counter**；鸿蒙包名 `com.fourleven.hermes_ohos`
- 许可：**GPL-3.0-only**（我们自己的改动也是）。分发时请保留 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md` 和 `LICENSES/`
- 不是 Hermes / hermes-console 官方产品，与上游作者没有隶属关系

## 功能

- 连你自己的 Hermes 实例（局域网、内网、Tailscale 等）：Hermes Dashboard 的 REST + WebSocket，另有 SSH 通道
- 会话与聊天、审批（批准 / 拒绝 / 回答提问）
- 附件：图片、文件；系统语音识别；剪贴板
- Hermes 自带页面：看板、定时任务、技能、记忆、模型等
- 鸿蒙原生：通知、分享、扫码、保存到手机、安全存储
- 桌面服务卡片：2×2 / 2×4 的「状态」「状态 · 创建」「创建」

## 预览

![桌面服务卡片](docs/images/cards.png)

桌面服务卡片按 App 的配色和字号渲染（渲染图，不是真机截图）：2×2「状态」（待你处理 / 暂无动态）、
2×4「状态 · 创建」（右上角「＋ 新对话」）、2×2「创建」。

## 来源与致谢

- **上游**：[`xP3ta/hermes-console`](https://github.com/xP3ta/hermes-console) **v1.5.0**（GPL-3.0-only）—— 应用本体，一个 Hermes Agent 的社区客户端；Hermes Agent 本身是 [`NousResearch/hermes-agent`](https://github.com/NousResearch/hermes-agent)。
- 更早的来源（上游从 `rusty4444/hermes-android` 等继承的部分）、第三方库与素材的许可，见 `NOTICE`、`THIRD_PARTY_NOTICES.md`、`LICENSES/`、`ASSET_PROVENANCE.md`。
- 与 Hermes / hermes-console 官方没有隶属关系，也不是官方产品。

## 我们在上游之上做了哪些东西

- **鸿蒙平台层**（`overlay-v2/platform/ohos/`）：原生插件（通知、分享、扫码、相册/相机、保存到手机、安全存储、语音识别与 TTS、录音、音频播放、后台保活、Home Widget 数据桥、文档预览、日志等）、`EntryAbility`、权限、资源、自编的 `libsqlite3.so`。
- **补丁**（`overlay-v2/patches/0001–0014`）：平台 UI 分支、断线重试、审批兼容、主题、语音、品牌、许可证、国内默认搜索、诊断、后台保活/后台 socket/后台网络、附件兜底等。
- **之后做的**（还没并回本仓库快照，会随下一次更新进来）：
  - **内置 tsnet 节点**：把 Tailscale 节点编进 `libhermes_tsnet.so`，手机不用开系统 VPN 也能连；
  - **桌面服务卡片**：2×2 / 2×4 的「状态」「状态 · 创建」「创建」共五项；
  - **「应答环」应用图标**与 Counter 品牌；
  - 其它本批修复。
- **中文文案与术语**、「Counter」这个产品名、把应用内搜索默认改到 cn.bing.com 等本地化改动。
- 我们自己的改动同样按 **GPL-3.0-only** 授权。

## 仓库里有什么

```
overlay-v2/
  platform/ohos/     我们自己的原生插件、权限、资源、libsqlite3.so
  patches/           一个补丁管一件事（meta.yaml 里写了原因和 drop 条件）
  tools/             贴层 apply_overlay.py、生成壳 bootstrap_ohos.py、品牌 branding.py 等
  BASE               固定的上游 commit
docs/                验证、审计记录与预览图
```

`ohos/` 这个壳本身是 OHOS Flutter 工具链**生成**的，不入库；仓库只存我们自己的
`overlay-v2/platform/ohos/`。这样上游更新时，整棵树不会变成一堆冲突。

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

## 当前状态（2026-12-17）

- 仓库里的 `overlay-v2` 快照是 **2026-12-13** 的（patch 0001–0014）。
- 那之后在真机上做的改动（内置 tsnet 节点、桌面服务卡片等）**还没并回 overlay**，下一次更新会补上。
- 二进制只挂 GitHub Release，不提交进 git。

## 关于「在手机上本地运行 Hermes」

现在 Counter 是**客户端**：所有活都在你连上的那台 Hermes 机器上跑。
下一步会试试把 Hermes 直接搬到手机上跑（不依赖常驻电脑）。

已知（调研过，还没有代码）：

- HarmonyOS 的第三方应用**不能 fork/exec 子进程**，安卓那套 Termux + proot + Ubuntu 搬不过来，
  也没有 systemd；应用切后台会被系统冻结。
- 可能的路：把 CPython 作 `.so` 嵌进 ArkTS（NAPI）里跑 Hermes 核心；或在应用里起一个极小的
  Linux 虚拟机。两条都还没验证。
- 即使跑起来，它的上限是「自带运行时的聊天客户端」，替代不了常驻的机器。
- 真开始做会开分支并在 Release 里说明；在这之前不承诺时间。

## 安全

仓库里不放凭证、keystore 或签名密码。`local.properties`、构建产物、`.dart_tool/`、`*.hap`、
`*.p12`、`*.jks` 等都在 `.gitignore` 里。发现疑似密钥或安全问题，请开 issue。
