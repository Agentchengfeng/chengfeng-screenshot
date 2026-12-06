# Services/CommandLine/
> L2 | 父级: /CLAUDE.md

rockshot 命令行工具的 app 端：Unix 套接字服务、调用方授权、请求路由与 PATH 链接。
数据流: rockshot（RockshotCLI，内嵌在 Contents/Helpers/rockshot）→ CLISocketListener → CLIConnection → CLIRequestRouter → Handlers/。
套接字服务跟随 cliEnabled（默认开）；PATH 链接由 CLIToolInstaller 管，首次启动由 Services/Configuration/RockshotDefaultOnFeatures 默认装一次。

成员清单
CLIServer.swift: 套接字的拥有者，AppCoordinator 启动后开、退出时关；KVO 跟随 cliEnabled；除 status 外的命令都要调用方已获授权
CLISocketListener.swift: Unix 域套接字，目录 0700、套接字 0600，每个连接再用 getpeereid 校验同一用户
CLIConnection.swift: 一个 CLI 客户端连接；先 hello 握手，串行处理请求，状态限定在连接自己的串行队列
CLIRequestRouter.swift: 方法名到 Handler 的映射；解码参数、调用、统一编码响应，失败一律转 CLIError（CLI 据此给退出码）
CLIClientIdentityResolver.swift: 沿父进程找到最外层非 Rockshot 的 .app（终端、Claude、Cursor 等），按其签名身份授权；同用户的知情同意，不是沙盒
CLIAuthorizationCoordinator.swift: 决定调用方能否执行：已存决定，或首次弹窗；弹窗一次一个，同一 app 的并发请求共用一个弹窗
CLIAuthorizationStore.swift: 已允许/拒绝的 app 名单；本机专属，只在 UserDefaults，不导出到 config.toml
CLIActivityIndicator.swift: CLI 截图进行时给菜单栏图标着色；图标隐藏时改弹 toast，同一 app 30 秒内最多一次
CLICoordinateSpace.swift: CLI 用主屏左上原点的全局点（CoreGraphics / AX），AppKit 用左下原点；x 相同，y 绕主屏高度翻转
CLIToolInstaller.swift: 把内嵌 rockshot 链到 ~/.local/bin/rockshot（Debug 为 rockshot-debug），不要管理员密码；旧版 /usr/local/bin 链接仍算已安装、卸载一并移除；Homebrew cask 安装时链接归 Homebrew；只建删符号链接，不覆盖文件与别的工具
Handlers/: 每类方法一个文件。CLICaptureHandlers（capture.*，含 --beautify/--chrome 无头画布美化）、CLIAnnotateHandler（image.annotate，无头丝绸背景、macOS/Arc 窗口外框及基于 OCR 文本或坐标的步骤序号/高亮框/气泡/箭头标注）、CLIRecordHandlers（record.*）、CLIListHandlers（list.*）、CLIStatusHandler（system.status，从不弹权限）、CLIAutomationHandlers（automation.list/run，门禁全在 AutomationLauncher）、CLIAgentHandlers（rockshot mcp 的 agent.tools/call，按 AgentBridge 会话令牌授权）

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
