# Counter 发布清单

## 代码侧（可进 HAP）
- [ ] `scripts/release-gate.sh` 通过
- [ ] `flutter analyze --no-pub lib` 仅剩既有 `implementation_imports` info
- [ ] 关键测试通过：引导、启动动画、连接状态、配对链接
- [ ] `versionName/versionCode`、`com.fourleven.counter`、`Fourleven Studio` 核对
- [ ] 应用图标、启动页、关于页、通知图标均为 Counter 自有资源
- [ ] LICENSE / NOTICE / THIRD_PARTY_NOTICES / MODIFICATIONS 保留

## 账号与商店（不在 HAP 内）
- [ ] 华为开发者账号实名认证、AGC 应用创建（包名 `com.fourleven.counter`）
- [ ] 正式签名证书与 Profile；签名指纹登记
- [ ] 隐私政策 URL、服务协议 URL
- [ ] 应用市场截图、简介、权限说明
- [ ] 更新通道/下载页（仓库公开或独立站点）
- [ ] GPL-3.0-only 对应源码提供方式确认

## 权限说明
- 网络权限：连接自建 Hermes
- 通知权限：后台消息与任务提醒
- 相机/相册/文件：发送附件（用户主动触发）
- 生物识别/安全存储：App 锁与凭据保存
