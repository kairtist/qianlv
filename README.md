<p align="center">
  <img src="https://cdn.jsdelivr.net/gh/kairtist/qianlv@master/docs/banner.png" alt="千律 — Bilibili 本地音乐播放器" width="100%">
</p>

<p align="center">
  <a href="https://github.com/kairtist/qianlv/releases/latest"><img alt="release" src="https://img.shields.io/github/v/release/kairtist/qianlv?style=flat-square&color=fb7299&label=release&logo=github&logoColor=white"></a>
  <img alt="platform" src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white">
  <img alt="flutter" src="https://img.shields.io/badge/Flutter-3.50-02569B?style=flat-square&logo=flutter&logoColor=white">
  <img alt="downloads" src="https://img.shields.io/github/downloads/kairtist/qianlv/total?style=flat-square&color=fb7299&label=downloads">
</p>

<p align="center">
  <sub>把 B 站（bilibili）视频里的声音存进手机，当成一个纯本地音乐播放器来听。<br>
  开源免费的 Android 应用，用 Flutter 写的。</sub>
</p>

<br>

## 是什么

千律是一个 Android 上的 **B 站音频下载器 + 本地音乐播放器**：把 bilibili 视频里的
音轨拿出来存到手机，之后放的全是本地文件，不再联网。

它只做这一件事，但做得比较彻底。

网络只在下载那一刻出现过一次。收藏、歌单、续播位置全指向本地路径，所以不存在
「链接两小时过期，收藏夹里的歌全变成灰色」这种事。断网、飞行模式，一样听。

<br>

## 有什么

- **解析一次，永久离线** — 贴 BV 号、链接或分享文案都认，合集和多 P 会列出来让你挑
- **整页手势** — 上滑下一首、下滑上一首、左滑翻评论、右滑退出
- **三档音质，随切随听** — 192k / 132k / 64k，单曲可单独换，换档不打断播放
- **音频库就是歌单** — 一首歌能同时属于多个歌单，按住手柄拖拽排序
- **后台不断** — 通知栏、锁屏、耳机线控都能控制，自动连播
- **多文件导出** — 缓存的歌一次全部导出，原样复制 M4A，或转成 MP3（内置 LAME 编码器）
- **更新不跳浏览器** — 自动在直连和三个镜像里挑最快的，下完直接调起安装

<br>

## 长什么样

<table width="100%">
  <tr>
    <td align="center" width="33%">
      <img src="https://cdn.jsdelivr.net/gh/kairtist/qianlv@master/docs/shots/player.webp" width="100%"><br>
      <sub>整页就是封面。上下滑切歌，右滑推走，左滑翻评论</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://cdn.jsdelivr.net/gh/kairtist/qianlv@master/docs/shots/comment.webp" width="100%"><br>
      <sub>不做抽屉，整页翻开，跟歌词页一个手感</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://cdn.jsdelivr.net/gh/kairtist/qianlv@master/docs/shots/search_result.webp" width="100%"><br>
      <sub>关键词、BV 号、整条链接，扔进去都认</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33%">
      <img src="https://cdn.jsdelivr.net/gh/kairtist/qianlv@master/docs/shots/search.webp" width="100%"><br>
      <sub>打开就知道该干什么，不用猜</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://cdn.jsdelivr.net/gh/kairtist/qianlv@master/docs/shots/library.webp" width="100%"><br>
      <sub>全在本地，飞行模式里也照样翻</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://cdn.jsdelivr.net/gh/kairtist/qianlv@master/docs/shots/about.webp" width="100%"><br>
      <sub>版本、免责、署名，都收在这一页</sub>
    </td>
  </tr>
</table>

<br>

## 装

Android 7.0 及以上，点下面这行：

<p align="center">
  <a href="../../releases/latest"><b>下载最新版 →</b></a>
</p>

签名从头到尾是同一把钥匙，新版本直接覆盖安装，不用先卸载。仓库只放源码，
安装包挂在 Release 附件上，**keystore 不进版本库**。

<br>

## 用

1. 进「搜索」，输关键词会列视频；贴链接或 BV 号则直接进解析页
2. 多 P 视频勾选要的那几段，加进音频库，同时开始缓存
3. 缓存完就能断网听

点播放页顶栏那行小字（`AAC · 192kbps`）可以换这一首的音质，点歌名看详情。

<details>
<summary><b>更多</b> — 自己编译、目录结构、已知限制、版本号规则</summary>

<br>

### 自己编译

```bash
flutter pub get
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

环境：Flutter 3.50.1 / JDK 17 / Android SDK 36 / NDK 28.2.13676358。
MP3 导出走 NDK + CMake，LAME 3.100 源码在 `android/app/src/main/cpp/lame/`，
已打过补丁（`STDC_HEADERS` 等宏、`vector/` 目录）。

也可以用 GitHub Actions：`.github/workflows/build-apk.yml` 会在推上去之后
自动跑 `flutter analyze` → `flutter build apk --release`，产物在 Actions 页面的 Artifacts 里。

仓库里没有 `android/key.properties` 和 `.jks`，Gradle 会退回 **debug 签名**。
这样编出来的包能装，但**不能覆盖安装**用另一把钥匙签的同名应用，升级前要先卸载。

### 目录

```
lib/
├─ api/        WBI 签名、解析视频、取音轨、拉评论
├─ audio/      播放引擎（只读本地文件）+ 通知栏实现
├─ data/       Hive 音频库、下载队列、设置
├─ pages/      主界面 / 播放页 / 评论页 / 关于
└─ widgets/    封面、列表项、音质面板
```

关键设计：网络只出现在 `download_manager` 里一次。下载完成后 `player_engine`
只认本地路径，所以「URL 过期导致收藏失效」这个问题根本不会发生。

### 已知限制

- Hi-Res FLAC 和杜比音轨没接（在 `dash.flac` / `dash.dolby`，要大会员登录态）
- 歌词没做。方案是 `/x/player/wbi/v2` 取 `subtitle.subtitles[]`，下 `subtitle_url` 转 `.lrc`（URL 只有 7 分钟寿命）
- 未登录时评论只给 3 条热门预览，登录后才有完整分页
- 风控、下架、音轨失效都会让缓存失败，界面上会显示失败状态

### 版本号

逐位叠，不跳大版本。三位数字十进制进位，末位满 10 往前进：

| | 顺序 |
|---|---|
| versionName | 1.3.8 → 1.3.9 → **1.4.0** → 1.4.1 |
| versionCode | 138 → 139 → **140** → 141 |

两处必须一起改，否则设置页显示的版本和安装包对不上：`pubspec.yaml` 的 `version:`
和 `lib/app_info.dart` 的 `version`。后者是版本号、仓库地址、署名的唯一出处。

### 下载慢

直连 release 附件经常只有几十 KB/s。把镜像前缀拼在原链接前面就能加速，
三个站任选，失效就换下一个：

```
https://ghfast.top/https://github.com/kairtist/qianlv/releases/latest/download/qianlv-v1.4.1.apk
https://gh-proxy.com/https://github.com/kairtist/qianlv/releases/latest/download/qianlv-v1.4.1.apk
https://ghproxy.net/https://github.com/kairtist/qianlv/releases/latest/download/qianlv-v1.4.1.apk
```

应用内的「检查更新」已经内置这三个前缀，不用手动拼。

> 这类代理站只适合下载公开文件。**不要在上面登录 GitHub 账号，也不要把 token 拼进代理地址**——代理能看到完整 URL。

</details>

<br>

---

<sub>
仅供个人学习与技术研究使用，本项目 **不提供任何内容分发**。音频版权归原视频作者与哔哩哔哩所有，请勿传播、转载或用于商业用途。权利人如认为本项目侵犯其合法权益，可通过 [Issues](../../issues) 联系处理。
</sub>

<p align="center">
  <br>
  <sub style="letter-spacing:4px;font-size:13px">一 律 千 篇　一 曲 万 年</sub>
  <br><br>
  <sub>凯尔希の透明饭盒 · 今天也要快乐的听歌 (♡>ω<)/♥</sub>
</p>
