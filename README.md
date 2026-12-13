# Spotify 桌面歌词 · Mac

配合 **Spotify 的 macOS 桌面客户端**使用。这个独立的 Swift / AppKit 应用通过 Spotify 的本地 Apple Events 接口读取曲目和播放进度，在其他窗口上方显示逐行同步歌词。无需 Spotify API 密钥，也不需要额外登录。网页版和手机独立播放不在支持范围内。

![鼠标悬停在歌词上时可控制 Spotify 播放](docs/preview.png)

## 安装

1. 准备 macOS 13 或更新版本，安装 [Spotify 桌面客户端](https://www.spotify.com/download/mac/)。
2. 下载 [SpotifyLyrics-Mac.zip](https://github.com/cai17931/spotify-desktop-lyrics-mac/releases/latest/download/SpotifyLyrics-Mac.zip)，解压后将 **Spotify Lyrics.app** 拖到「应用程序」文件夹。安装包同时包含 Apple Silicon 和 Intel 版本。
3. 打开应用并允许它控制 Spotify。应用使用本地临时签名，未经 Apple 公证。也可以按下方说明从源码构建。

## 使用

1. 在 Spotify 放一首歌，屏幕底部会出现歌词。应用驻留在 Mac 菜单栏，图标是音符和三条横线。
2. 单击菜单栏图标，或再次双击应用，可以隐藏或恢复歌词。Spotify 关闭时浮窗会自动收起，重新打开 Spotify 时会恢复。
3. 鼠标移到歌词上方可切歌、播放、暂停、锁定、设置和隐藏。直接拖动歌词可以移动窗口，拖动左右边缘可以调宽度。
4. 右键单击歌词或菜单栏图标可调整外观、第二行、翻译、歌词来源、启动选项及中英文界面。锁定后鼠标可穿透，移到浮窗上方点击小锁，或在菜单栏右键解锁。
5. 在「歌词时间」中按单曲或全部歌曲微调。正数表示提前显示。默认全局提前 0.4 秒，单曲偏移会再叠加。

![开启翻译后，第二行可显示译文](docs/translation.png)

## 歌词来源与隐私

- 默认自动搜索 LRCLIB、网易云音乐和 QQ 音乐。仅使用 Spotify 播放。查找歌词时，应用会向歌词服务发送歌名、歌手名，再根据匹配结果获取歌词。搜索时不发送 Spotify 账号、登录凭据或播放进度。可在「歌词来源」中指定一个服务。
- 第二行默认显示下一句。打开「优先显示翻译」后，匹配到翻译时改为显示译文。翻译取决于歌词源，并非实时机器翻译。
- 某些歌曲只有纯文本、没有时间戳或只有其他版本。服务也可能受地区和接口变化影响。本机测试中，QQ 音乐搜索未返回可用结果。推荐使用自动匹配。
- 找不到或匹配不准时，试试「重新搜索歌词」，或「为本曲导入 LRC…」。导入支持 UTF-8 和 UTF-16 的带时间戳文件。导入的版本对当前歌曲优先使用，菜单可移除本地副本，不改动原始文件。
- 在线歌词缓存在 ~/Library/Caches/SpotifyLyricsMac/，导入的歌词保存在 ~/Library/Application Support/SpotifyLyricsMac/。偏好设置存于 local.spotifylyrics.desktop.mac。默认关闭登录时启动。
- 若曾拒绝授权，前往「系统设置 → 隐私与安全性 → 自动化」，在 Spotify Lyrics 下允许控制 Spotify。若看不到歌词，单击菜单栏音符图标，或从右键菜单选择「外观与位置 → 移回屏幕底部」。

## 构建与验证

需要 macOS 和带 Swift 的 Xcode 命令行工具。在项目目录执行以下命令。

~~~sh
bash build.sh
swiftc Sources/Lyrics.swift Sources/Providers.swift Tests/Check.swift -o .build/check
.build/check
swiftc Sources/{App,Lyrics,Menu,Overlay,Providers,Spotify}.swift Tests/OverlayCheck.swift -o .build/overlay-check
.build/overlay-check
.build/check --live
~~~

build.sh 输出 dist/Spotify Lyrics.app 和 dist/SpotifyLyrics-Mac.zip。目标为 macOS 13 或更新版本，同时包含 arm64 和 x86_64。仅在本机 Apple Silicon 实机运行过。使用本地临时签名，无 Apple 开发者公证。跨设备下载时可能出现 macOS 安全提示。可自行从源码构建。

普通检查离线运行。带 --live 的测试查询《Yellow》和《晴天》，只输出匹配信息和行数。应用启动参数 --diagnose 可在缓存目录的 connection.txt 记录连接、显示状态和行数，不写入歌词正文、歌曲名或账户信息。

## 致谢

基于 Wenjun Cheng 的 [spotify-desktop-lyrics](https://github.com/wenjun-cheng/spotify-desktop-lyrics) 的交互、歌词解析及匹配逻辑进行 macOS 移植。原项目版权和 MIT 许可见 [LICENSE](LICENSE)。本应用与 Spotify 无官方关联。
