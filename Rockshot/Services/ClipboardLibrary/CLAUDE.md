# ClipboardLibrary/（服务层）
> L2 | 父级: /CLAUDE.md

剪贴板历史的采集、分类、存储、检索与回写。无界面。
数据流: NSPasteboard → ClipboardMonitor → ClipboardSnapshotReader → ClipClassifier → ClipLibraryStore(GRDB) + ClipPayloadStore(磁盘)。
数据库只存索引字段；原始字节按条存在 Application Support/Rockshot/ClipboardLibrary/<uuid>/。
截图不入 clipRecord 表；ClipFeedItem 在读取侧把截图历史并入同一 feed。

成员清单
ClipRecord.swift: ClipKind 七类与 GRDB 记录 clipRecord；标签以 ",a,b," 存储，ClipTagNormalizer 统一小写连字符
ClipboardSnapshot.swift: 一次剪贴板内容的全部表示与 SHA256 contentHash；Reader 跳过 dyn. 与 promise 类型，单表示 32MB、单次 64MB 上限
ClipClassifier.swift: 分类顺序 文件/图片 → 链接 → 代码打分 → 颜色 → 富文本 → 纯文本；IDE/终端来源代码分 +3；含 ClipColorParser 与 ClipTitleBuilder
ClipPayloadStore.swift: 磁盘层，manifest.json + .bin + 480px thumb.jpg；write(id:to:) 原样回写全部表示并登记为自写
ClipLibraryStore.swift: MainActor 单例，ValueObservation 驱动 @Published records/captureTexts；按 hash 去重并刷新 createdAt；数量与保留期清理
ClipboardMonitor.swift: 0.5s 轮询 changeCount；仅在 readAccess == .allowed 时读内容；跳过自写、nspasteboard.org 隐私类型、排除名单应用；支持暂停与忽略下一次
ClipboardAccess.swift: macOS 15.4+ 剪贴板隐私的唯一出口；读 accessBehavior 不触发询问；首次点按读一次触发系统询问，其余打开「粘贴」隐私设置。引导、面板横幅、偏好设置共用
ClipboardLibraryPreferences.swift: 默认值注册与类型化读取；排除名单 JSON 存储，内置主流密码管理器
ClipFeedItem.swift: .clip 与 .capture 两种条目的统一视图；ClipFeedCategory 侧栏分类与四个分组，memberships(of:) 给出条目所属的全部分类；视频、音频文件归媒体，不计入「全部文件」
ClipFileFamily.swift: 文件细分（视频、音频、PDF、文档、表格、演示、网页、压缩包、其他）。先查扩展名表，再查 UTType；多文件全同族才取该族。读取侧计算，不入库，改规则无需迁移
ClipSearchQuery.swift: 解析 #tag type: from: is:fav 与普通词；大小写与变音不敏感，所有词须全部命中；matches 接受预折叠全文。界面不提示语法，筛选靠侧栏与来源菜单
ClipTextTransform.swift: 12 种文本变换（大小写、蛇形、驼峰、JSON、Base64、URL 编解码）
ClipPasteService.swift: 复制与粘贴；粘贴 = 写剪贴板 + CGEvent ⌘V，需辅助功能权限
ClipOCRIndexer.swift: 串行队列，只用本机 Vision，为图片 Clip 与截图建文字索引；失败写空串避免重试

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
