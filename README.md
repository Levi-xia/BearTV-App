# BearTV Clients

这是 BearTV Flutter 客户端的单仓库，TV 与手机端共享非 UI 能力，各自维护
独立的产品界面与平台实现。

```text
apps/
  tv/                 Android TV
  mobile/             Android / iOS / Web 手机端
packages/
  bear_tv_core/       纯 Dart 模型与 API
```

根目录的 `pubspec.yaml` 只是兼容已发布 TV 客户端的版本检查，不是 Flutter
应用入口；不要从仓库根目录运行 Flutter。

TV 的开发、构建和配置说明见 `apps/tv/README.md`，手机端见
`apps/mobile/README.md`。

常用命令：

```bash
cd apps/tv && flutter analyze
cd apps/mobile && flutter analyze
cd packages/bear_tv_core && dart analyze
```

共享层只放可被多个客户端复用的模型、协议和纯逻辑。页面、动效、电视焦点、
播放器适配、下载、更新和本地持久化留在各自应用内。
