# 待办

> 记录"想起来但暂时不做"的事。做完就划掉，别删——留个来路。

## 1. ~~更新检查加 api 镜像降级~~（2026-11-30 已做，随引导页一起）

**问题**：`UpdateChecker.check()` 直连 `api.github.com`。国内网络下这个域名时通时不通，
不通的时候鹿谷那批用户收不到"有新版本"，会一直停在旧版踩已经修掉的 bug。
（作者自己也遇到过，概率不大，但真实存在。）

**关键结论（2026-11-30 实测）**：

| 地址 | api 转发 | 备注 |
|---|---|---|
| `api.github.com` 直连 | 200 | 通的时候没问题 |
| `https://gh-proxy.com/` + 原 url | 200 | **只有这个能转发 api**，返回的 tag 列表与直连逐条一致 |
| `https://ghfast.top/` | 403 `Invalid input.` | 只放行 release/raw |
| `https://ghproxy.net/` | 403 同上 | 同上 |
| `api.kkgithub.com` | 连不上 | 已死 |
| moeyy / gitmirror / llkk / ghproxy.cc / 99988866 / xxooo.cf | 全部连不上 | — |

**所以**：不能复用 `update_downloader.dart` 里的 `kMirrorPrefixes`（三个里两个对 api 是 403，
套上去只会白等三倍超时）。api 需要单独一组候选。

**改法**：
1. `check()` 里依次尝试 `直连 → gh-proxy.com 前缀`，任一成功即采用；全失败才 `failed = true`
2. 直连超时 6s → 4s，镜像 6s（避免冷启动干等）
3. 记住本次成功的源（纯内存变量，不写盘），同一次运行内重试优先用它
4. 设置页检查失败的文字改成可点重试

**不做的备选**：版本信息写进仓库 `version.json`，用 jsDelivr 读（`cdn.jsdelivr.net`
和 `fastly.jsdelivr.net` 实测 200，README banner 图本来就走它）。不依赖公益站，但每次发版
都要记得改那个文件，忘一次全员收不到更新，反而更脆。

**时机**：不单独发版，攒到下次功能改动（MV / Hi-Res）一起带上。

**落地情况**：`update_checker.dart` 里加了 `kApiPrefixes` 和 `_fetchReleases()`，
按「上次成功的源 → 直连 → gh-proxy」顺序试，全失败才算失败。和首启引导一起发。

---

## 2. MV + 弹幕（大）

B 站视频流 + 弹幕轨道。工作量比歌词大得多。

## 3. Hi-Res 音质（小）

## 4. 歌词（搁置）

2026-11 探测：4 个 BV 未登录恒返回 0 条字幕（字幕接口要登录态）。用户决定先不做。

---

## 已撤回

- ~~APK 签名自检 / 非官方签名提示~~：鹿谷是自己传的，没有第三方重打包迹象，不需要防。
