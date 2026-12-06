# Features/Updates/
> L2 | 父级: /CLAUDE.md

版本更新说明与开源演进说明窗口：解析 Sparkle appcast 与内置版本日志，承接自动升级后的非打扰提示、菜单栏入口与偏好设置关于页入口。

成员清单
ReleaseNotesCatalog.swift: 版本日志与开源演进数据源；合并 appcast.xml 在线条目与离线内置条目，按 lastSeenAppVersion 判定跨版本升级提示
ReleaseNotesWindowController.swift: 自定义 SwiftUI 独立窗口与分段视图（版本更新说明 / 与 Snapzy 的关系与新增能力），直连 UpdaterManager 检查更新

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
