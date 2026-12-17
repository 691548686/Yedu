# 叶读（Yedu）

<img src="docs/Yedu.png" width="96" alt="叶读图标">

叶读是一款用 Swift 和 AppKit 编写的 macOS 小说阅读器。打开本地电子书，或导入书源后在线追更。滚到章末可以接着往下读，退出时会记住阅读位置。

**源码公开，限非商业使用** · [许可原文](LICENSE) · [第三方组件](#第三方组件)

[下载最新版本](https://github.com/691548686/Yedu/releases/latest) · Apple Silicon · macOS 26+

![叶读书架](docs/library.png)

<img src="docs/reading.png" width="65%" alt="暖纸主题阅读窗口"> <img src="docs/settings.png" width="31%" alt="阅读外观设置">

## 快速开始

打开 DMG，将叶读拖入「应用程序」。应用使用本地签名，未经 Apple 公证。

按 ⌘L 打开书架，支持 TXT、EPUB 和无 DRM 的 MOBI。在线阅读可自行导入可信的 Reader 格式书源（`bs.json`）。

## 场景、桌面字幕与朗读

在「叶读 → 阅读场景」切换日常、办公透明和夜间模式。按 ⌘2 开启桌面字幕，按 ⌘R 朗读或暂停。有选中文字时，只朗读选区。

## 许可与致谢

叶读自有代码采用 [PolyForm Noncommercial 1.0.0](LICENSE)，允许在许可范围内使用、修改与分发。商业使用需另行取得授权。分发时请保留许可及适用声明。

感谢 [binbyu/Reader](https://github.com/binbyu/Reader) 提供的阅读体验与书源格式参考。叶读是独立开发的 macOS 应用，与原项目没有官方隶属关系。主要编码工作由 OpenAI Codex 协助完成。

## 第三方组件

[libmobi](https://github.com/bfabiszewski/libmobi/tree/906274205c11944b628da1c553b255acb1af7c55) 以动态库形式加载，遵循其自身的 [LGPL](vendor/libmobi/COPYING)。源码、作者名单及 GPL 文本见 [vendor/libmobi](vendor/libmobi)。叶读的非商业限制不适用于该库。允许按 LGPL 对库进行修改、替换、重新链接，以及为调试这些修改而进行逆向工程。可在替换对应源码后运行 `bash build.sh` 重新构建和本地签名。
