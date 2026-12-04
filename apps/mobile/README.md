# BearTV Mobile

BearTV 手机端 Flutter 应用。它与 `apps/tv` 处于同一个仓库，但不复用 TV
页面、焦点交互或 `AppController`。

共享能力位于 `packages/bear_tv_core`：

- 媒体与 CMS 数据模型；
- 登录、账号与播放记录同步 API；
- 播放记录云端载荷转换。

手机端自己负责页面、导航、播放器、持久化和平台能力。TV 的 Hive 存储、
下载、本地媒体服务、自动更新与遥控器组件不会进入手机端。

## 运行

```bash
cd apps/mobile
flutter pub get
flutter run -d chrome
```

Android 或 iOS 真机运行时，将 `chrome` 换成对应设备 ID。Web 仅用于快速
调试手机布局，不能据此判断 Android/iOS 播放器能力。

## 配置与密钥

公开仓库中不写入后端地址、账号、token、播放源凭证或其他密钥。后端地址
应由运行设置、配置导入或编译期配置提供；真实 `secrets.json` 必须保持
本地且不要提交。
