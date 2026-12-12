# Counter / Hermes Console — 鸿蒙版

[English](README.en.md) | **中文**

这个仓库放的是我们对
[`xP3ta/hermes-console`](https://github.com/xP3ta/hermes-console) 的**鸿蒙覆盖层**，
不是把整个应用另开一份。

- 基底：上游 `hermes-console` **v1.5.0**，提交
  `4fb32bca7a792bc6d7ec5e6192bca7d9b291ea78`（见 `overlay-v2/BASE`）
- 产品名：**Counter**；鸿蒙包名 `com.fourleven.hermes_ohos`
- 上游许可证：**GPL-3.0-only**。分发时要保留 `LICENSE`、`NOTICE`、
  `THIRD_PARTY_NOTICES.md` 和 `LICENSES/`

## 仓库里有什么

```
overlay-v2/
  platform/ohos/     我们自己的原生插件、权限、资源、libsqlite3.so
  patches/           一个补丁管一件事，说明在 meta.yaml
  tools/             贴层、初始化壳、品牌、pubspec 辅助脚本
  BASE               固定的上游提交
docs/                移植过程中的验证和审计记录
```

`ohos/` 这个壳本身是 OHOS Flutter 工具链**生成的**；仓库只存我们自己拥有的
`overlay-v2/platform/ohos/`。这样上游更新时，不会让整棵树变成一堆冲突。

## 从干净的上游源码构建

需要这套移植使用的 OHOS Flutter 工具链：**3.47.9**（Dart 3.13.7），
以及 HarmonyOS command-line SDK。下面的路径只是示例，按你的机器改。

```bash
git clone https://github.com/xP3ta/hermes-console.git console-1.5
git -C console-1.5 checkout v1.5.0

python3 overlay-v2/tools/apply_overlay.py ../console-1.5 --build
```

如果 `ohos/` 壳已经存在：

```bash
python3 overlay-v2/tools/apply_overlay.py ../console-1.5 --skip-shell --build
```

脚本会跑 `pub get`、`gen-l10n`，需要时再跑
`flutter build hap --release --no-codesign`。产出的 unsigned HAP 是构建物，
不放进 git。

## 当前状态

目前验证过的最新源码覆盖层包含**保存到手机**的 URI 修复：
`DocumentViewPicker.save()` 返回的是 `file://docs/...` URI，目标必须继续用这个
URI；转成 `/storage/...` 裸路径会丢掉 picker 授予的写权限。详见
`docs/验证-20261212-1.5-savefix.md`。

对应的 unsigned HAP 在
[Release](https://github.com/Fourleven/counter/releases/tag/v1.5.0-ohos-savefix)，
不提交进仓库。

未签名的 HAP、诊断日志、签名材料和本机 SDK 路径都**不进 git**。以后如果要
发布二进制，就挂到 GitHub Release，并让对应的源码覆盖层/标签可取得。

## 安全

仓库里不放凭证、keystore 或签名密码。`local.properties`、构建产物、
`.dart_tool/`、`*.hap`、`*.p12`、`*.jks` 这类文件都已忽略。仓库转公开前
要再跑一次密钥扫描。
