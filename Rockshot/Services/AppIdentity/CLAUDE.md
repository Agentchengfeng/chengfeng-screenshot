# Services/AppIdentity/
> L2 | 父级: /CLAUDE.md

app 自身身份与安装位置的健康检查。权限授予与 Sparkle 更新都依赖稳定的身份和路径。

成员清单
AppIdentityManager.swift: 身份体检（Bundle ID、签名严格校验、隔离标记 + 不在「应用程序」），结果给偏好设置 ▸ 权限页与旧版引导显示
AppInstallLocationService.swift: 启动第一道关（applicationDidFinishLaunching 最先调用）。从安装盘或「下载」打开时弹窗一键移到 /Applications：找回应用转移前的原路径，关掉旧实例，ditto 复制（不可写时走系统管理员密码框），原件进废纸篓或推出安装盘，等本进程退出后打开新副本。Debug 与 XCTest 不触发；勾“不再询问”写 installLocation.moveToApplicationsSuppressed

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
