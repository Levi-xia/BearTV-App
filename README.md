# 熊熊TV

熊熊TV 是一个 Flutter 多端影视客户端，包含 Android TV 端和手机/平板端。
两端共享 TMDB、CMS 资源解析、播放记录和账号同步能力，分别针对遥控器与触屏
设计交互。

## BearTV 生态

| 项目 | 定位 |
| --- | --- |
| [BearTv-App](https://github.com/Levi-xia/BearTV-App) | 当前仓库。Android TV、Android 手机/平板和 iOS/iPadOS 客户端，共享 CMS、播放器与账号能力 |
| [BearTv-Web](https://github.com/Levi-xia/BearTv-Web) | 浏览器端影视应用，提供多源搜索、播放、弹幕、本地与云端播放记录和一起看 |
| [BearTv-Server](https://github.com/Levi-xia/BearTV-Server) | 统一后端，提供 7 天登录会话、云端播放记录和一起看房间 |

App 与 Web 是相互独立的客户端，都可以连接同一套 BearTv-Server。三端通过统一的
CMS `sourceId` 和播放记录数据结构协作；云端的账号、历史记录和房间状态由 Server
保存，客户端本地播放记录与服务端记录相互隔离。

> 本项目不内置、不存储、不分发影视内容或播放源。目录数据来自 TMDB，播放地址
> 由用户在应用内配置的第三方 CMS 接口运行时解析。请遵守当地法律法规并尊重
> 版权。

## 客户端

| 客户端 | 平台 | 主要特点 |
| --- | --- | --- |
| 熊熊TV TV | Android TV | 横屏布局、遥控器焦点、大屏海报、fvp 播放器 |
| 熊熊TV Mobile | Android、iPhone、iPad | 触屏手势、底部导航、响应式布局、原生播放器 |

TV 当前仅面向 Android TV，不在手机或普通 Android 桌面上作为主要使用场景。
Mobile 包含 Android 手机、iPhone、iPad 和 Web UI 预览工程；正式发布目前提供
Android APK，iOS 正式分发需要另行配置 Apple 签名和 TestFlight/App Store。

## 界面截图

**Mobile**

<table>
  <tr>
    <td width="33%"><img src="apps/mobile/img/home.jpg" alt="Mobile 首页"><br><sub>首页 · 推荐与分类</sub></td>
    <td width="33%"><img src="apps/mobile/img/search.jpg" alt="Mobile 搜索"><br><sub>搜索 · TMDB 与资源直搜</sub></td>
    <td width="33%"><img src="apps/mobile/img/profile.jpg" alt="Mobile 我的"><br><sub>我的 · 登录、最近播放与设置</sub></td>
  </tr>
</table>

**Android TV**

<table>
  <tr>
    <td width="50%"><img src="apps/tv/img/home.png" alt="TV 首页"><br><sub>首页 · 推荐与今日精选</sub></td>
    <td width="50%"><img src="apps/tv/img/search.png" alt="TV 搜索"><br><sub>搜索 · 历史与 TMDB 匹配</sub></td>
  </tr>
</table>

## 功能亮点

### 内容发现

- 推荐、电影、电视剧、美剧、动漫、综艺和纪录片目录。
- 中文标题、简介、评分、海报和背景图。
- 分类筛选、自动分页、片库缓存。
- 按片名并发搜索多个 CMS 资源，精确命中优先，单源失败不影响其他来源。
- TV 使用 Hero 大图、横向 Rail 和瀑布流片库；Mobile 使用 Banner、可滑动分类和响应式多列网格。

### 搜索

- TMDB 多类型搜索。
- CMS 资源直搜，可直接打开某个来源命中的播放资源。
- 保留本地搜索历史。
- TV 支持遥控器、离线拼音输入法和系统输入法；Mobile 支持触屏键盘和主动提交搜索。

### 播放

- 多线路、选集、跨源切换资源。
- 换资源时保留当前集；已播放超过 5 秒时同时保留进度。
- 完整缓存优先，其次使用下载中的 HLS 前缀，最后回退在线播放。
- 支持倍速、片头片尾跳过、自动下一集和断点续播。
- Mobile 播放器支持屏幕锁定：锁定时屏蔽误触，并只保留锁按钮和只读进度提示。
- Mobile iOS 支持后台音频和锁屏媒体控制；Mobile Android 支持后台音频、
  系统画中画、锁屏媒体控制和前台播放通知。
- 播放器准备完成并定位到续播点后才保存进度，加载中退出不会覆盖原记录。
- TV 使用 fvp/libmdk，并针对电视盒子优化缓冲、HTTP 重连、demux 缓存和 seek 合并。
- Mobile 默认使用 ExoPlayer/AVPlayer，兼容 Android 本地缓存和 iOS `.movpkg`，同时提供 fvp 编译开关用于兼容性对照。

### 下载与离线播放

- 支持选集下载、暂停、重试、删除和并发数量调整。
- 支持完整缓存播放、缓存失败后在线回退，以及 Android 边下边播。
- TV 和 Mobile Android 提供下载管理、缓存状态和下载进度。
- Mobile iOS 使用系统后台下载；MP4 使用 `URLSession`，HLS 使用
  `AVAssetDownloadURLSession`。iOS HLS 需整集下载完成后才能离线播放。
- iOS 16.2 及以上机型在下载期间显示锁屏和灵动岛实时进度；Android
  使用持续通知展示下载进度和任务状态。

### 弹幕

- 兼容 dandanplay 协议，可配置多个弹幕源和默认源。
- 支持自动匹配、手动搜索、手动选择和来源切换。
- 可调开关、字号、透明度和显示区域。
- 使用单 Ticker、`CustomPainter`、文字预栅格化和活跃数量限制，降低播放器帧率竞争。
- TV 额外提供滚动速度、时间偏移和完整的遥控器设置面板。

### 账号与播放记录

- 登录会话有效期 7 天。
- 游客记录与登录后的云端记录相互隔离。
- 本机记录需要用户主动导入，不会自动上传。
- 播放中定时同步，暂停、跳转和切集时立即同步。
- 登录期间定时拉取其他设备的进度，应用回到前台时再次同步。
- 使用 `sourceId::vodId` 标识资源，在 TV、Mobile 与 Web 之间保持记录兼容。
- Mobile 使用 Android Keystore/iOS Keychain 保存会话；TV 使用设备本地存储。

### 一起看

- Mobile 可从当前播放内容创建房间，也可以粘贴 Web 邀请链接，或使用房间
  ID 与邀请令牌加入。
- Web 与 Mobile 使用同一套 BearTV Server 房间协议，可以互相创建和加入房间。
- 支持播放、暂停、进度、倍速和选集同步，以及手动同步和断线重连。
- 支持房内实时聊天、系统消息、成员列表、房主转让、移除成员和关闭房间。
- 配置 `PUBLIC_WEB_URL` 后可生成可直接分享的 Web 邀请链接；未配置时仍可
  使用房间 ID 和邀请令牌加入。

### 设置

- TMDB Key 和 TMDB 反向代理。
- CMS 资源站、弹幕源和 BearTV 后端。
- 从远程地址导入配置。
- TV 额外支持 IPTV 直播源、系统/离线拼音输入法、软件解码诊断和应用内更新。
- Mobile 额外支持手机/平板响应式布局、触屏手势和原生后台下载。
- Mobile Android 支持版本检测、APK 下载和系统安装器升级；iOS 支持版本检测并打开最新版本发布页。

## 使用方式

### 安装

Android TV 从 Releases 下载：

```text
bear-tv-android-tv-arm64-v8a-release.apk
```

Android 手机或平板下载：

```text
bear-tv-mobile-arm64-v8a-release.apk
```

`armeabi-v7a` 用于较老的 32 位设备，`x86_64` 用于模拟器或 x86 设备。

安装后至少需要配置：

1. TMDB v3 API Key。
2. 一个可用的 CMS 资源接口。

账号后端、弹幕、TMDB 代理和 IPTV 按需配置。应用不需要账号也能浏览和播放。

### 操作

- **TV**：方向键移动焦点，OK 激活；全屏播放时左右键快进退，下键选集，上键打开播放设置。
- **Mobile**：单击显示控制栏，双击播放/暂停；左右拖动调整进度，左侧上下拖动调亮度，右侧上下拖动调音量。

## 配置

支持三种配置方式：

### 1. 应用内设置

适合个人设备手动配置：

- TMDB API Key 与反向代理。
- CMS 资源站。
- 弹幕源。
- BearTV 后端地址。
- TV 的 IPTV 直播源。

配置保存在设备本地，不需要重新编译应用。

### 2. 编译期 `secrets.json`

适合构建时预置默认配置：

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

`secrets.json` 不会被 Git 跟踪。支持的字段：

| 字段 | 说明 | 留空时 |
| --- | --- | --- |
| `TMDB_API_KEY` | TMDB v3 API Key | 应用内填写 |
| `TMDB_PROXY_BASE` | TMDB 反向代理地址，拼 `<origin>/3`、`<origin>/t/p` | 直连 TMDB |
| `CMS_SITES_JSON` | CMS 资源数组字符串 | 保留应用内配置 |
| `DEFAULT_SELECTED_JSON` | 默认启用的资源站 ID 数组字符串 | 启用全部资源 |
| `DANMAKU_BASE_URL` | dandanplay 兼容弹幕服务地址 | 保留应用内配置 |
| `DANMAKU_TOKEN` | 弹幕服务 Token | 保留应用内配置 |
| `DANMAKU_NAME` | 编译期弹幕源显示名称 | `默认弹幕源` |
| `IPTV_PLAYLIST_URL` | TV 的 IPTV M3U/M3U8 地址 | 保留应用内配置 |
| `IPTV_PLAYLIST_NAME` | TV 的编译期直播源名称 | `默认直播源` |
| `BEARTV_API_URL` | BearTV 后端 origin | 保留应用内配置 |
| `PUBLIC_WEB_URL` | Web 邀请页公共 origin | 使用房间 ID 和令牌分享 |

`DANMAKU_BASE_URL` 和 `DANMAKU_TOKEN` 必须同时提供。`BEARTV_API_URL` 与
`PUBLIC_WEB_URL` 必须只包含协议和域名，不能带路径、查询参数、Fragment 或
用户名密码。

`CMS_SITES_JSON` 在编译期文件中需要写成数组字符串：

```json
{
  "CMS_SITES_JSON": "[{\"id\":\"demo\",\"name\":\"示例资源\",\"api\":\"https://example.com/api.php/provide/vod\"}]",
  "DEFAULT_SELECTED_JSON": "[\"demo\"]",
  "BEARTV_API_URL": "https://api.example.com",
  "PUBLIC_WEB_URL": "https://watch.example.com"
}
```

资源数组本身格式：

```json
[
  {
    "id": "demo",
    "name": "示例资源",
    "api": "https://example.com/api.php/provide/vod",
    "detail": "https://example.com/voddetail/",
    "headers": {
      "Referer": "https://example.com/"
    }
  }
]
```

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `id` | 是 | 1 至 64 位小写字母、数字、下划线或短横线，必须以字母或数字开头 |
| `name` | 是 | 设置页显示名称 |
| `api` | 是 | MacCMS apiv3 资源接口 |
| `detail` | 否 | 特殊资源详情页前缀，用于从 HTML 抓取播放地址 |
| `headers` | 否 | 请求播放源时额外使用的 HTTP Header |

编译期配置会写入安装包，可以被提取，不能用于隐藏真正敏感的第三方密钥。
TV 与 Mobile 的编译期配置都只在某项从未保存时作为初始默认值。用户修改、清空
或删除后会一直保留，重启和升级安装不会覆盖。弹幕外观、搜索历史和下载并发数
均由各端独立保存在本地。

### 3. 远程配置导入

适用于统一分发配置，不需要重新编译客户端。

在「设置 → 配置导入」填写 HTTP/HTTPS 地址。该地址应返回一个只包含一个字符串
的 JSON 数组：

```json
[
  "eyJUTURCX0FQSV9LRVkiOiJleGFtcGxlIn0="
]
```

外层数组中的字符串是 UTF-8 JSON 对象的 Base64。上例解码后得到：

```json
{"TMDB_API_KEY":"example"}
```

完整配置对象示例：

```json
{
  "TMDB_API_KEY": "<tmdb key>",
  "TMDB_PROXY_BASE": "https://tmdb-proxy.example.com",
  "CMS_SITES_JSON": [
    {
      "id": "demo",
      "name": "示例资源",
      "api": "https://example.com/api.php/provide/vod"
    }
  ],
  "DEFAULT_SELECTED_JSON": ["demo"],
  "DANMAKU_BASE_URL": "https://danmaku.example.com",
  "DANMAKU_TOKEN": "<danmaku token>",
  "DANMAKU_NAME": "默认弹幕源",
  "IPTV_PLAYLIST_URL": "https://example.com/live.m3u",
  "IPTV_PLAYLIST_NAME": "默认直播源",
  "BEARTV_API_URL": "https://api.example.com",
  "PUBLIC_WEB_URL": "https://watch.example.com"
}
```

导入格式规则：

1. 请求地址必须是 `http://` 或 `https://`。
2. 服务器返回的 JSON 最外层必须是恰好包含一个字符串的数组。
3. 数组第一个字符串需要是上述 JSON 对象的 Base64。
4. 解压并解析后必须是 JSON 对象。
5. 只处理实际包含且非空的字段，未包含的配置保持不变。
6. `CMS_SITES_JSON` 和 `DEFAULT_SELECTED_JSON` 在导入对象中既可以是真正的
   JSON 数组，也可以是数组字符串。
7. 校验失败时不会写入导入内容。

可用以下方式生成导入内容：

```bash
base64 < config.json | tr -d '\n' > config.base64
python3 - <<'PY'
import json
from pathlib import Path
encoded = Path("config.base64").read_text().strip()
Path("remote-config.json").write_text(json.dumps([encoded]))
PY
```

其中 `config.json` 是上面的解码后配置对象，`remote-config.json` 是可以由 URL
返回的最终文件。

配置导入只处理应用配置，不导入本地播放偏好、下载任务、观看记录或登录密码。
TV 的 IPTV 字段只对 TV 生效。

## 技术架构

```text
apps/
├── tv/                  Android TV 界面、焦点系统与 fvp 播放器
├── mobile/              Android/iOS 界面、手势、播放器与下载
└── packages/
    └── bear_tv_core/    TMDB、CMS、账号协议与共享模型
```

共享层提供：

- TMDB 目录和搜索。
- MacCMS apiv3 解析与多源并发匹配。
- 资源、线路、剧集、播放记录和账号协议模型。
- Web、TV、Mobile 共用的资源标识与同步数据格式。

客户端层分别维护页面、焦点/手势、播放器、下载 UI 和平台适配，避免大屏与触屏
交互互相牵制。

主要技术：

- Flutter、Dart
- video_player
- fvp/libmdk
- Hive、shared_preferences
- Android 前台下载服务
- iOS background URLSession、AVAssetDownloadURLSession

## 已知限制

- 第三方 CMS 可能失效、限速或改变线路。
- 未配置 CMS 时只能浏览 TMDB 目录，不能播放。
- 同一资源在不同设备和播放器上可能受解码器、Header 或 CDN 策略影响。
- iOS HLS 离线缓存依赖系统 `.movpkg`，不能边下边播。
- Mobile iOS 暂提供后台音频和锁屏媒体控制；自动画中画需要接入原生
  `AVPlayer`，当前默认播放器插件不开放该实例，因此 iOS 小窗播放暂未启用。
- Web 工程仅用于 UI 预览，不作为正式播放或下载平台。
- 当前 Releases 只包含 Android APK。

## 许可证

本项目采用 [GNU Affero General Public License v3.0](LICENSE)，SPDX 标识为
`AGPL-3.0-only`。

- 可以自由使用、修改和分发本项目及其衍生作品。
- 分发修改版本时，必须继续使用 AGPL-3.0，并按许可证要求提供对应源码。
- 如果修改后的程序通过网络向用户提供服务，必须按 AGPL-3.0 第 13 条向这些用户
  提供对应源码。
- AGPL-3.0 是 OSI 认可的开源许可证。

## 声明

本项目仅提供影音浏览、播放器、弹幕、下载和账号同步等客户端能力，不提供影视
内容、采集源或直播源，也不提供破解或绕过版权保护的功能。

第三方接口、配置和播放内容由使用者自行选择，并自行承担相应责任。
