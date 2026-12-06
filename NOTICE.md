# NOTICE

成峰截图（chengfeng-screenshot）是 Rockshot 的修改版本。

- Rockshot：https://github.com/joeseesun/rockshot ，Copyright (c) 2026, 乔木，BSD-3-Clause。
- Snapzy（Rockshot 的上游）：https://github.com/duongductrong/Snapzy ，Copyright (c) 2026, Trong Duong Duc，BSD-3-Clause。
- 本仓库在 2026-12-06 从 Rockshot 的 master 分支（v2.4.3 之后的 3801ce5c）带完整历史分出，之后的修改 Copyright (c) 2026, 成峰，同样以 BSD-3-Clause 发布。

主要修改：

1. 换了应用名（成峰截图）、Bundle ID（com.chengfeng.screenshot）、命令行名（cfshot）和 URL scheme（cfshot://）。
2. 关掉 Sparkle 自动更新，去掉更新源和更新公钥。
3. 加了路径截图（存文件、剪贴板只放路径）和不出声截主屏的入口。
4. 全局快捷键默认全部留空，只预置路径截图的 ⌃⌥⇧A。
5. 去掉了原作者的二维码、赞赏、官网与社交账号推广；关于页保留两位原作者的版权声明。
6. 换成只编译不发布的 GitHub Actions 流程，本机重签安装。

按 BSD-3-Clause 第 3 条：本版本没有经过乔木或 Trong Duong Duc 的认可或背书，不得用他们的名字为本版本或其衍生品做推广。
