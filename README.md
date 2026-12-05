# SnapText

Mac 菜单栏里的截图取字和翻译。全局快捷键框选，松手即处理，不需要登录。识别和翻译在本机完成；不保存截图历史，不加入遥测。系统可能在首次使用翻译时询问是否下载语言包。

> [macOS CI](https://github.com/jopatk123/SnapText/actions/workflows/ci.yml) 提供自动构建和合成图自测。需要屏幕录制权限或实体显示器的交互场景单独验收，不包含在 CI 成绩里。

## 在 macOS 构建

需要 macOS 15 或更新版本，以及支持 Swift 6 和 macOS 15 SDK 的 Xcode 或 Command Line Tools。

```bash
git clone https://github.com/jopatk123/SnapText.git
cd SnapText
swift test
./scripts/build-app.sh
open dist/SnapText.app
```

脚本默认使用临时签名供本机开发，不是 Apple 公证的发行包。将应用移到固定位置再授权，避免不同路径上的副本混淆权限。首次截图按提示允许屏幕录制；如果系统要求，退出后重新打开应用。不需要辅助功能或输入监控权限。

## 使用

| 默认快捷键 | 操作 |
| --- | --- |
| ⌃⌥1 | 截图取字，默认复制，可在设置中改为预览编辑 |
| ⌃⌥2 | 截图翻译，默认译成简体中文 |
| ⌃⌥3 | 普通截图，复制 PNG |
| Esc | 取消或退出结果 |

也可从菜单栏启动，快捷键可自定义。翻译只在背景和版面允许时覆盖到原位，否则在选区附近显示可切换原文、译文的面板。同一次拖动限制在起始显示器，避免混合 Retina 比例造成裁切出错。

- [架构](docs/ARCHITECTURE.md)
- [路线和验收](docs/ROADMAP.md)
