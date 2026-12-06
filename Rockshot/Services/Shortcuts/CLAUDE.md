# Services/Shortcuts/
> L2 | 父级: /CLAUDE.md

全局快捷键的注册、校验，以及与 macOS 自带截图快捷键（⌘⇧3/4/5）的冲突处理。
Rockshot 默认就用 ⌘⇧3/4/5；系统快捷键开着时会先被系统截走，所以必须接管。

成员清单
KeyboardShortcutManager.swift: 全局快捷键的唯一存储与 Carbon 注册入口，ShortcutConfig 及其默认值
ShortcutValidationService.swift: 录入新快捷键时的校验。内部撞键拒绝，与系统截图快捷键撞键只警告
SystemScreenshotShortcutManager.swift: 冲突检测（按真实键位比对全部 5 个系统截图快捷键，不按 ID 归类）、按类开关、一键接管（只关撞键的，记在 systemShortcutsTakenOverIDs）、一键还原、打开系统设置。引导第 3 步演示窗与偏好设置 ▸ 快捷键共用
  ID 对照（macOS 27 实测）：28/29 = ⌘⇧3 / ⌃⌘⇧3 整屏，30/31 = ⌘⇧4 / ⌃⌘⇧4 选区，184 = ⌘⇧5 选项
SystemSymbolicHotKeys.swift: 系统快捷键开关的底层桥。dlsym 取 CGSSetSymbolicHotKeyEnabled 即时生效，再写回 com.apple.symbolichotkeys 并调 activateSettings -u 让系统设置同步；符号缺失时 isAvailable 为 false，界面回落到打开系统设置

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
