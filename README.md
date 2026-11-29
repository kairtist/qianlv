# 千律

把 B 站视频里的**声音**存到手机里，当成一个普通音乐播放器来听。

界面是 Flutter 自绘的，没有任何网络请求出现在播放链路上——解析只做一次，之后放的全是本地的文件。

> 仅供个人学习与技术研究使用，本项目**不提供任何内容分发**。
> 音频版权归原视频作者与哔哩哔哩所有，请勿传播、转载或用于商业用途。
>
> 权利人如认为本项目侵犯其合法权益，可通过 [Issues](../../issues) 联系处理。

## 有什么

- 粘贴 BV 号、视频链接或分享文案就能解析，合集和多 P 视频会列出来让你挑
- 解析只做一次，音频落到本地后完全离线播放，不受「链接两小时过期」影响
- 通知栏、锁屏、耳机线控都能控制，后台自动连播
- 播放页全屏手势：**上滑下一首、下滑上一首、左滑看评论、右滑退出**
- 音质三档可调（192k / 132k / 64k），单曲可单独换，换档不打断播放
- 倍速 0.5×～2.0×、睡眠定时、上次播放位置续播
- 音频库本身就是歌单：一首歌可以同时属于多个歌单，按住手柄拖拽排序
- 已缓存的歌可以导出：原样复制 M4A，或转成 MP3（内置 LAME 编码器）
- 六套强调色、明暗双主题、深色下可开 OLED 纯黑、详情页虚化背景
- 首次启动有免责说明，点过「知道了」才进主界面
- 设置里能检查更新，有新版本直接在应用内下载并调起安装，不跳浏览器
- 下载会自动在直连和三个镜像里挑一个快的，卡住就换下家

## 装

Android 7.0 及以上。

到 [Releases](../../releases/latest) 下载最新的 `千律-vX.Y.Z.apk`，直接装。

签名从头到尾是同一个，新版本可以直接覆盖升级，不用先卸载。仓库里只放源码，安装包挂在 Release 附件上，**签名文件不进版本库**。

## 自己编译

### 用 GitHub Actions

1. Fork 或推送到自己的仓库
2. `.github/workflows/build-apk.yml` 会自动跑：`flutter analyze` → `flutter build apk --release`
3. 进 **Actions** → 最新一次运行 → 拉到底部 **Artifacts** 下载 zip，解压即得 `app-release.apk`

### 本地编译

```bash
flutter pub get
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

环境：Flutter 3.50.1 / JDK 17 / Android SDK 36 / NDK 28.2.13676358。

MP3 导出走 NDK + CMake，LAME 3.100 的源码在 `android/app/src/main/cpp/lame/`，已经打过补丁（补了 `STDC_HEADERS` 等宏和 `vector/` 目录）。

## 国内下载慢

直连 GitHub 的 release 附件经常只有几十 KB/s，甚至中途断流。把镜像前缀
拼在原链接前面就能加速，三个站任选（公益服务，失效就换下一个）：

```
https://ghfast.top/https://github.com/kairtist/qianlv/releases/download/v1.3.9/qianlv-v1.3.9.apk
https://gh-proxy.com/https://github.com/kairtist/qianlv/releases/download/v1.3.9/qianlv-v1.3.9.apk
https://ghproxy.net/https://github.com/kairtist/qianlv/releases/download/v1.3.9/qianlv-v1.3.9.apk
```

应用内的「检查更新」已经内置了这三个前缀，不需要手动拼。

> 这类代理站只适合下载公开文件。**不要在上面登录 GitHub 账号，
> 也不要把 token 拼进代理地址**——代理能看到完整 URL。

### 关于签名

仓库里没有 `android/key.properties` 和 `.jks`，这两个文件在 `.gitignore` 里被明确排除。

没有它们时 Gradle 会退回 **debug 签名**，编出来的包能装，但**不能覆盖安装用另一把钥匙签的同名应用**，升级前需要先卸载。

## 怎么用

主界面三页，左右滑动或点顶栏圆钮切换：

```
[ 搜索 ]  [ 音频库 ]  [ 设置 ]
```

1. 进「搜索」，输入关键词会列出视频；粘贴链接 / BV 号则直接进解析页
2. 多 P 视频会列出所有分 P，勾选要的，加入音频库
3. 点任意一首开始播放，同时自动缓存到本地
4. 缓存完成后，切飞行模式也能播

**音频库就是歌单**：点左上角标题弹出列表，里面是「全部」+ 你建的所有歌单，新建、重命名、删除都在这层。

**长按某一首**进入多选，可以批量收藏到歌单 / 删缓存 / 移出音频库。

**播放页**：点顶栏那行小字（`AAC · 192kbps`）可以换这一首的音质；点歌名看详情，能复制 BV 号。

## 目录结构

```
lib/
├─ main.dart                入口：初始化播放服务、Hive、依赖
├─ app.dart                 AppScope（全局依赖）+ MaterialApp
├─ theme.dart               配色、渐变、文本样式
├─ models/
│  ├─ track.dart            曲目模型（含缓存状态、音轨 id）
│  └─ audio_quality.dart    音质档位
├─ api/
│  ├─ wbi.dart              WBI 签名（B 站接口的「盖章」）
│  └─ bili_api.dart         解析视频、取音轨、拉评论
├─ data/
│  ├─ library_store.dart    Hive 音频库
│  ├─ download_manager.dart 下载队列 + 本地缓存
│  └─ app_settings.dart     全部设置项
├─ audio/
│  ├─ player_engine.dart    播放器（只读本地文件）
│  └─ audio_handler.dart    通知栏 / 锁屏的 audio_service 实现
├─ pages/
│  ├─ home_page.dart        主界面：三页横滑
│  ├─ player_page.dart      全屏播放页（手势都在这里）
│  ├─ comment_page.dart     评论页（左滑翻过去）
│  └─ about_page.dart       关于
└─ widgets/                 封面、列表项、音质面板等
```

**关键设计**：网络只出现在 `download_manager` 里一次。下载完成后 `player_engine` 只认本地文件路径，所以不存在「URL 过期导致收藏失效」的问题。

## 已知限制

- Hi-Res FLAC 和杜比音轨没接。它们在 `dash.flac` / `dash.dolby` 两个独立字段里，需要大会员登录态
- 歌词没做。方案是 `/x/player/wbi/v2` 取 `subtitle.subtitles[]`，下载 `subtitle_url` 后转 `.lrc`（URL 只有 7 分钟寿命，拿到就得下）
- 评论未登录时 B 站只返回 3 条热门预览，登录后才给完整分页
- 风控、视频下架、音轨地址失效都会导致缓存失败，界面上会显示失败状态

## 版本号规则

改版一律**逐位叠**，不因为「功能多」就跳大版本。三位数字按十进制进位，末位满 10 往上一位进：

| | 顺序 | 说明 |
|---|---|---|
| versionName | 1.3.1 → 1.3.2 → … → 1.3.9 → **1.4.0** → 1.4.1 | 末位 0–9 循环，到 10 进位 |
| versionCode | 131 → 132 → … → 139 → **140** → 141 | 十进制整数，等于三位数字拼起来 |

要改的地方有两处，必须一起改，否则设置页显示的版本和安装包对不上：

- `pubspec.yaml` 的 `version:`
- `lib/app_info.dart` 的 `version`

`app_info.dart` 是版本号、仓库地址、署名唯一的出处，关于页、更新检查、
设置页都从那里读，不要在各页面里另写一份。

## 作者

凯尔希の透明饭盒

今天也要快乐的听歌 (♡>ω<)/♥
