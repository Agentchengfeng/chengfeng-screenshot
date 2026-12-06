# 成峰截图（chengfeng-screenshot）

macOS 菜单栏截图工具：截图、滚动长截图、录屏、标注打码、剪贴板历史，外加一个**给 AI Agent 用的“路径截图”**——截完存成文件，剪贴板里只放文件路径，直接贴进终端。

它由 [Rockshot](https://github.com/joeseesun/rockshot)（乔木）修改而来，Rockshot 又来自 [Snapzy](https://github.com/duongductrong/Snapzy)（Trong Duong Duc）。协议沿用 BSD-3-Clause，两位原作者的版权声明照留，原作者不为本版本背书。这是自用的改版，不是 Rockshot 官方版本。

## 跟原版 Rockshot 的区别

| 改了什么 | 为什么 |
| --- | --- |
| 加了**路径截图**：快捷键 `⌃⌥⇧A` 框选，存到 `~/Pictures/截图/年-月-日_时-分-秒.png`，剪贴板只放路径 | 把截图交给终端里的 Agent，贴路径比贴图片省事 |
| 加了**不出声截主屏**：`open "cfshot://path/full"` | 给 Agent 和脚本用：没有选区、没有快门声、不弹预览 |
| 名字、Bundle ID、命令行都换了：`成峰截图.app`、`com.chengfeng.screenshot`、`cfshot`、`cfshot://` | 能跟原版分开装，权限、设置互不干扰 |
| **自动更新关掉了**（不启动 Sparkle，去掉了更新源和公钥） | 否则会被自动升级成原版，盖掉这里的改动 |
| **默认不占任何全局快捷键**，只预置路径截图那一个 | 原版默认占 `⌘⇧1–7`、`⌘⇧V`，会抢别的应用的快捷键；要用哪个自己在设置里绑 |
| 去掉了关于页、引导页里原作者的二维码、赞赏、官网和社交账号推广 | 这是别人改的版本，不该替原作者引流，也不该借原作者的名义 |

其余功能和原版一样，说明见 [docs/](docs/)（上游文档，里面的 `rockshot` 命令在这里叫 `cfshot`）。

## 路径截图怎么用

| 想做什么 | 怎么做 |
| --- | --- |
| 框选一块，拿到路径 | 按 `⌃⌥⇧A`，或菜单栏图标 ▸ 自动化 ▸ 路径截图，或 `open "cfshot://path/area"` |
| 不出声截整个主屏，拿到路径 | `open "cfshot://path/full"`，路径在剪贴板（`pbpaste` 读） |
| 在终端里截图并直接拿到路径 | `cfshot capture screen --display main -o ~/Pictures/截图/$(date +%Y-%m-%d_%H-%M-%S).png` |
| 改快捷键、改目录 | 设置 ▸ 自动化 ▸ 路径截图（就是一个普通的自动化：框选 → 存到文件夹 → 复制文本 `{saved.path}` → 通知） |

- 文件名同一秒重名时加 `_2`、`_3`。
- 第一次用 `cfshot` 命令，应用会弹窗问“允许这个终端用命令行吗”，点允许一次就行。
- `cfshot://path/full` 要先走完首次引导、给过屏幕录制权限，否则不截，并弹一句原因。

## 自己编译和安装

本仓库的 GitHub Actions（`.github/workflows/build.yml`）每次推到 `main` 都会在 macOS 机器上编一份**不签名**的 `.app`，传成产物 `app-<提交号>`，里面有 `ChengfengShot.app.zip` 和 `entitlements.plist`。

在自己的 Mac 上用本机的代码签名证书重签再装（不需要 Xcode，有 `gh` 就行）：

```bash
SIGN_IDENTITY="你的证书名" scripts/chengfeng/install-from-ci.sh            # 下载最近一次成功的编译，重签，装进 /Applications
SIGN_IDENTITY="你的证书名" SIGN_KEYCHAIN=~/Library/Keychains/xxx.keychain-db scripts/chengfeng/install-from-ci.sh --open
```

- 用**同一张证书**每次重签，macOS 的屏幕录制权限就不会因为重新编译而掉。没有证书可以用钥匙串助理建一张自签的“代码签名”证书。
- 签名顺序照上游 `docs/BUILD.md`：由内向外，先 Sparkle 里的组件，再 `Contents/Helpers/cfshot`，最后整个 app，不用 `--deep`。
- 有 Xcode 的话也可以照 `docs/BUILD.md` 本地编，命令里的产物名换成 `成峰截图.app`。

## 跟上游同步

```bash
git remote add upstream https://github.com/joeseesun/rockshot.git   # 一次就行
git fetch upstream
git merge upstream/master
```

容易冲突的是这里改过的文件：`Rockshot.xcodeproj/project.pbxproj`、`Rockshot/Resources/Info.plist`、关于页、引导页、`KeyboardShortcutManager.swift`、`AutomationPreset.swift`、`RockshotDeepLinkHandler.swift`、命令行包里的命令名。合并后照上面的表核一遍：自动更新还关着、Bundle ID 和命令行名还是这里的。

## 协议与致谢

- BSD-3-Clause，见 [LICENSE](LICENSE)。
- Rockshot © 2026 乔木；Snapzy © 2026 Trong Duong Duc。第三方组件的许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 改动说明见 [NOTICE.md](NOTICE.md)。
