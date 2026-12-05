# BearTV Clients

BearTV Flutter 客户端单仓库，包含 Android TV、Android/iOS 手机与 iPad 客户端，
以及 TV/Mobile 共用的数据模型、TMDB、CMS 和账号协议。两端共享核心能力，页面
和交互分别适配遥控器与触屏；正式版本使用同一 tag，并发布到同一个 GitHub
Release。

> **本项目不内置、不存储、不分发任何影视资源。** 仓库默认不包含采集源、
> API Key、代理地址或弹幕凭证，公开构建默认使用空配置。发布者可以通过
> GitHub Actions Secret 注入自己的编译期配置，但这些值会进入 APK 且不是加密
> 存储。播放地址由使用者配置的第三方接口在运行时解析。

## 界面截图

**Mobile**

<table>
  <tr>
    <td width="33%"><img src="apps/mobile/img/home.jpg" alt="Mobile 首页"><br><sub>首页 · 推荐与分类</sub></td>
    <td width="33%"><img src="apps/mobile/img/search.jpg" alt="Mobile 搜索"><br><sub>搜索 · TMDB 与资源直搜</sub></td>
    <td width="33%"><img src="apps/mobile/img/profile.jpg" alt="Mobile 我的"><br><sub>我的 · 登录、最近播放、下载与设置</sub></td>
  </tr>
</table>

**Android TV**

<table>
  <tr>
    <td width="50%"><img src="apps/tv/img/home.png" alt="TV 首页"><br><sub>首页 · 推荐与今日精选</sub></td>
    <td width="50%"><img src="apps/tv/img/search.png" alt="TV 搜索"><br><sub>搜索 · 历史与 TMDB 匹配</sub></td>
  </tr>
</table>

## 平台

| 客户端 | 当前工程 | 主要交互 |
| --- | --- | --- |
| Android TV | Android | 横屏、方向键、OK、返回键、菜单键 |
| Mobile | Android、iOS、iPadOS | 触屏、手势、底部导航，iPad 使用侧边导航 |
| Web | 本地开发和 UI 预览 | 不作为正式发布端，播放与下载能力受浏览器限制 |

TV 最低 Android 7.0（`minSdk 24`）。Mobile 最低 Android 7.0，iOS 工程通过
Flutter 统一构建；电视与手机使用不同的页面和播放控制层。

## 核心能力

### 内容发现

共同能力：

- TMDB v3 目录，包括推荐、电影、电视剧、美剧、动漫、综艺和纪录片。
- 中文标题、简介、评分、海报和背景图；分类与筛选结果分页加载。
- 播放地址由已启用的 CMS 采集源按片名并发搜索，精确标题优先。
- 单个采集源失败不会阻塞其他来源。

平台差异：

- **TV**：顶部横向分类、Hero 大图和横向 Rail、瀑布流片库、焦点跟随动态背景。
- **Mobile**：底部“首页 / 搜索 / 我的”；首页使用可滑动二级分类、Banner 和响应式多列片库，iPad 宽屏使用侧边导航。

### 搜索

共同能力：

- TMDB 多类型搜索。
- CMS 资源直搜，可直接打开某个资源站命中的播放资源。
- 搜索历史保存在本机。

平台差异：

- **TV**：支持遥控器操作、内置离线拼音输入法和系统输入法切换。
- **Mobile**：使用系统触屏键盘；填写关键词后由用户主动点击搜索，避免输入过程中产生大量无效请求。

### 播放与线路

共同能力：

- 支持多线路、选集和跨源“切换资源”。
- 换资源时保留当前集；播放超过 5 秒时同时保留当前进度。
- 完整缓存优先，其次使用仍下载中的 HLS 前缀，最后回退在线流。
- 支持倍速、片头片尾跳过、选集和播放下一集。
- 播放器完成初始化和续播定位后才写入播放记录，加载中退出不会把原进度覆盖成 `0:00`。
- 网络播放请求头统一包含移动端 User-Agent、`Accept`、语言和来源 Referer，并允许资源站 Header 覆盖。

平台差异：

- **TV**：当前线路失败时可自动寻找同集的其他线路；使用 fvp/libmdk，并启用更宽的缓冲、HTTP 重连、demux 缓存和 seek 合并。
- **Mobile**：默认使用 `video_player` 的 ExoPlayer/AVPlayer，保证 iOS 私有缓存格式兼容；可使用 `--dart-define=MOBILE_USE_FVP=true` 开启 fvp 对照测试。提供自动下一集开关；线路自动降级暂未接入，需要手动切换线路或资源。

### 下载与离线播放

共同能力：

- 支持选择剧集、并发下载、暂停、重试、删除和下载完成提示。
- 可同时下载 1、3、5 或 10 集。
- HLS 可在下载过程中生成可播放前缀，Android 支持边下边播。
- 下载完成后优先使用本地媒体；缓存损坏或删除后自动回退在线地址。
- 播放记录保存在线 URL，不保存本地临时路径，避免缓存删除后无法续播。

平台差异：

- **TV**：使用 Android 分片下载和前台服务；提供下载管理和缓存标识。
- **Mobile Android**：与 TV 使用相同下载链路，并提供独立的下载管理页和顶部提示。
- **Mobile iOS**：MP4 使用 background `URLSession`，HLS 使用
  `AVAssetDownloadURLSession` 生成系统 `.movpkg`。HLS 必须整集下载完成才能
  离线播放，不支持边下边播；fvp 也不能可靠播放 `.movpkg`。

### 弹幕

共同能力：

- 兼容 dandanplay 协议，可配置多个弹幕源和默认源。
- 支持自动匹配、手动搜索、手动选择匹配结果。
- 可调弹幕开关、字号、透明度和显示区域。
- 使用单 Ticker、单 `CustomPainter`、预栅格化文字图片和活跃数量限制，减少视频帧竞争。

平台差异：

- **TV**：额外提供滚动速度、时间偏移和更完整的遥控器设置面板。
- **Mobile**：弹幕默认占顶部 30%，滚动时长固定在 15 秒，设置面板适配全屏右侧浮层和触屏滚动。

### 账号与播放记录同步

共同能力：

- 账号登录有效期为 7 天，过期后需要重新登录。
- 游客记录和登录后的云端记录相互隔离；退出登录后恢复本机游客记录。
- 本机记录不会自动上传，需要用户主动点击“导入本机历史”。
- 播放中每 30 秒同步一次，暂停、跳转和切集时立即同步。
- 登录期间每 5 分钟拉取一次其他设备的更新，应用回到前台时再次同步。
- 云端和本机都使用 `sourceId::vodId` 标识资源，首页和弹幕继续按唯一资源 id 匹配。
- 云端记录包含封面、剧集、总时长、已看时长、线路、倍速和片头片尾配置。

平台差异：

- **TV**：账号和历史入口位于右上角头像及设置页，会话保存在设备本地存储。
- **Mobile**：Android 使用 Keystore，iOS 使用 Keychain 保存会话 token；“我的”页集中展示登录、最近播放、下载和设置。
- 两端当前都不接入一起看房间功能。

### 设置与配置

共同能力：

- TMDB API Key、TMDB 反向代理、CMS 资源、弹幕源和 BearTV 后端地址。
- 从配置地址导入设置；导入项覆盖对应配置，未包含项保持不变。
- 支持的配置键与 `secrets.json` 相同，敏感地址在 Mobile 登录浮层中隐藏。

平台差异：

- **TV**：支持 IPTV 直播源、系统/离线拼音输入法、软件解码诊断和 APK 内置更新。
- **Mobile**：支持 iPhone/iPad、触屏布局、Android/iOS 原生后台下载和系统安全存储；暂不接入 IPTV、内置拼音和 TV APK 更新器。

## 操作方式

**Android TV**

| 按键 | 行为 |
| --- | --- |
| 方向键 | 移动焦点并自动滚动到可见区域 |
| OK / 回车 / 空格 | 激活当前项；播放页聚焦播放器时进入全屏 |
| `F` | 播放页切换全屏 |
| 全屏 · OK | 播放 / 暂停 |
| 全屏 · ← / → | 快退 / 快进 10 秒，连按累加 |
| 全屏 · ↑ | 打开播放设置菜单 |
| 全屏 · ↓ | 打开选集浮层 |
| 返回 / Esc | 关闭当前浮层或返回上一级页面 |

**Mobile**

- 单击播放画面显示或隐藏控制栏，双击播放/暂停。
- 左右拖动调整进度，松手后跳到显示的目标位置。
- 左半边上下拖动调亮度，右半边上下拖动调音量。
- 小窗播放页提供简介、下载、线路、换源和选集；全屏入口位于播放器控件。
- 全屏右侧浮层提供弹幕、倍速和选集，左上角返回退出全屏。

## 工程结构

```text
apps/
├── tv/
│   └── lib/                 Android TV 页面、焦点系统和 fvp 播放器
├── mobile/
│   ├── lib/                 手机、iPad、播放器、下载和账号页面
│   ├── android/             Android 入口、前台下载和安全存储
│   └── ios/                 iOS/iPadOS 入口、后台下载和 Keychain
packages/
└── bear_tv_core/
    └── lib/src/             TMDB、CMS、账号协议和共享模型
docs/
└── mobile-development-plan.md
```

共享层负责媒体/CMS 模型、TMDB、采集源解析、资源候选与账号协议。TV 使用
`AppController`、焦点系统和大屏页面；Mobile 使用更轻量的页面控制器、触屏
手势和响应式导航。两端共享行为和数据约定，UI 不互相复用。

移动端需求和阶段计划见
[`docs/mobile-development-plan.md`](docs/mobile-development-plan.md)。

```text
TMDB 目录 / 搜索
        │
        ▼
按片名并发搜索已启用 CMS
        │
        ├─ 命中 → 解析线路与选集 → 缓存 / 边下边播 / 在线播放
        └─ 未命中 → 手动切换资源或检查配置
```

本地配置使用 `shared_preferences`，播放记录和下载任务使用 Hive；云端账号同步
使用 BearTV 后端的 JSON API。

## 本地开发

前置环境：

- Flutter 3.47.x
- JDK 17、Android SDK
- iOS/iPadOS 构建需要 macOS 与 Xcode

```bash
# Android TV
cd apps/tv
flutter pub get
flutter run -d <tv-device-id>

# Mobile
cd ../mobile
flutter pub get
flutter run -d <phone-device-id>
```

常用构建命令：

```bash
# Android TV release
cd apps/tv
flutter build apk --release --split-per-abi

# Mobile Android
cd apps/mobile
flutter build apk --release --split-per-abi

# Mobile iOS/iPadOS 模拟器
flutter build ios --simulator

# Mobile Web UI 预览
flutter run -d chrome
```

Flutter 本地输出文件名为 `app-<abi>-release.apk`。统一发布流水线会把 TV
重命名为 `bear-tv-android-tv-<abi>-release.apk`，把 Mobile 重命名为
`bear-tv-mobile-<abi>-release.apk`。

## 编译期配置

应用不配置密钥也能启动：TMDB Key、资源站、弹幕和账号后端都可以在应用内填写。
如需在本地构建时预置配置：

```bash
cd apps/tv
cp ../../secrets.example.json secrets.json
flutter build apk --release --split-per-abi \
  --dart-define-from-file=secrets.json
```

```bash
cd apps/mobile
cp ../../secrets.example.json secrets.json
flutter build apk --release --split-per-abi \
  --dart-define-from-file=secrets.json
```

`secrets.json` 已被 `.gitignore` 排除，禁止提交。支持的字段：

| 字段 | 说明 | 留空时 |
| --- | --- | --- |
| `TMDB_API_KEY` | TMDB v3 Key | 应用内提示填写 |
| `TMDB_PROXY_BASE` | TMDB 反向代理 origin，拼 `<origin>/3`、`<origin>/t/p` | 直连 TMDB |
| `CMS_SITES_JSON` | 采集源 JSON 数组字符串 | 保留应用内配置 |
| `DEFAULT_SELECTED_JSON` | 默认启用的源 id 数组 | 全选 |
| `DANMAKU_BASE_URL` | dandanplay 兼容服务地址 | 保留应用内配置 |
| `DANMAKU_TOKEN` | 弹幕服务 Token | 保留应用内配置 |
| `DANMAKU_NAME` | 编译期弹幕源名称 | `默认弹幕源` |
| `IPTV_PLAYLIST_URL` | IPTV M3U/M3U8 地址，仅 TV 使用 | 保留应用内配置 |
| `IPTV_PLAYLIST_NAME` | 编译期直播源名称，仅 TV 使用 | `默认直播源` |
| `BEARTV_API_URL` | BearTV 统一后端 origin | 保留应用内配置或空值 |

> 编译期注入会写入 AOT 常量，**不是加密**，可以从二进制中还原。
> 不要在公开产物中放置他人的 Key、Token 或账号密码。

### 采集源格式

`CMS_SITES_JSON` 是 JSON 数组：

```json
[
  {
    "id": "demo",
    "name": "示例资源",
    "api": "https://example.com/api.php/provide/vod"
  },
  {
    "id": "demo-detail",
    "name": "示例特殊源",
    "api": "https://example.com/api.php/provide/vod",
    "detail": "https://example.com/voddetail/"
  }
]
```

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `id` | 是 | 唯一标识，供默认启用和云端资源标识使用 |
| `name` | 是 | 设置页显示名称 |
| `api` | 是 | MacCMS apiv3 接口 |
| `detail` | 否 | 特殊源详情页前缀，用于 HTML 抓取 m3u8 兜底 |

写入 `secrets.json` 时，整个数组需要作为字符串：

```json
{
  "CMS_SITES_JSON": "[{\"id\":\"demo\",\"name\":\"示例资源\",\"api\":\"https://example.com/api.php/provide/vod\"}]",
  "DEFAULT_SELECTED_JSON": "[\"demo\"]"
}
```

### 配置导入

设置页可从远程地址导入配置。格式为只包含一个字符串的 JSON 数组：

```json
["<base64(UTF-8 的 secrets 同格式 JSON 对象)>"]
```

导入只覆盖地址中实际包含的配置项；解析或校验失败时不会写入。播放偏好、搜索
输入法和其他本地设置不在导入范围内。

相关文档：

- [TMDB API](https://developer.themoviedb.org/docs/getting-started)
- [TMDB Proxy](https://github.com/imaliang/tmdb-proxy)
- [danmu_api](https://github.com/huangxd-/danmu_api)

本项目不提供具体 CMS 或 IPTV 源。

### Android 发布签名

TV 与 Mobile 共用同一张 Android 发布证书，但 application ID 不同。GitHub
Release 必须配置：

- `BEAR_TV_KEYSTORE_B64`：release keystore 的 Base64
- `BEAR_TV_STORE_PASSWORD`
- `BEAR_TV_KEY_ALIAS`
- `BEAR_TV_KEY_PASSWORD`

本地开发没有 `android/key.properties` 时会回退 debug 签名。CI 会验证 APK
不是 debug 证书，并要求 TV 与 Mobile 的证书 SHA-256 完全一致。

如果设备上安装过 debug 签名的 Mobile 包，首次切换到 release 包前需要卸载；
Android 不允许不同证书直接覆盖安装。

## 构建、版本与发布

正式 Release 使用统一 tag。发版前以下三处版本必须完全一致：

```text
pubspec.yaml
apps/tv/pubspec.yaml
apps/mobile/pubspec.yaml
```

当前版本：

```text
0.2.3+26
```

对应标签：

```bash
git tag -a v0.2.3 -m "v0.2.3"
git push origin v0.2.3
```

`.github/workflows/release.yml` 会：

1. 校验三处版本和 tag。
2. 检查 Git 中没有 `secrets.json`、`key.properties` 或 keystore。
3. 对 TV、Mobile 执行 analyze、test 和 release APK 构建。
4. 验证签名并比较两端证书。
5. 在同一个 GitHub Release 中上传 TV 与 Mobile 的分架构 APK。

Release 产物：

- `bear-tv-android-tv-arm64-v8a-release.apk`
- `bear-tv-android-tv-armeabi-v7a-release.apk`
- `bear-tv-android-tv-x86_64-release.apk`
- `bear-tv-mobile-arm64-v8a-release.apk`
- `bear-tv-mobile-armeabi-v7a-release.apk`
- `bear-tv-mobile-x86_64-release.apk`

ABI：

- `arm64-v8a`：现代电视盒子、手机和平板首选。
- `armeabi-v7a`：较老的 32 位 Android 设备。
- `x86_64`：模拟器和 x86 设备。

TV 设置页会读取 `main` 分支的 `apps/tv/pubspec.yaml` 检查版本，并从对应 tag
下载 `bear-tv-android-tv-<abi>-release.apk`。TV 当前沿用历史 applicationId，
用于保持已安装应用身份；从使用旧 `app-<abi>-release.apk` 命名版本的设备迁移
到 0.2.3 时，需要手动安装一次 0.2.3。

日常 CI：

- `.github/workflows/tv.yml`：TV analyze、test 和 Android debug 构建。
- `.github/workflows/mobile.yml`：Mobile analyze、test、Web smoke test、Android debug 构建和 iOS 模拟器构建。

## 已知限制

- CMS 为第三方接口，可能失效、限速或改变线路；播放失败时请在播放页切换资源。
- 未配置采集源时只能浏览 TMDB 目录，不能播放。
- TV 默认使用 fvp；Mobile 默认使用系统播放器，同一资源在两端仍可能因解码器、Header 或 CDN 行为不同而表现不同。
- iOS HLS 的 `.movpkg` 只能由 AVPlayer 可靠播放，并且不支持边下边播。
- Web 工程用于 UI 预览，不作为正式播放或下载平台。
- 统一发布当前只包含 Android APK；iOS 正式分发仍需 Apple 签名、Provisioning Profile 和 TestFlight/App Store 配置。

## 免责声明

本项目不内置、不存储、不分发任何影视内容或播放源，也不提供破解或绕过版权保护的能力。目录数据来自 TMDB，播放地址由使用者自行配置的第三方接口在运行时解析。

请仅将本项目用于个人学习与技术研究，遵守当地法律法规并尊重版权。
