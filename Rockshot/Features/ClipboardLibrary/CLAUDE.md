# ClipboardLibrary/（界面层）
> L2 | 父级: /CLAUDE.md

剪贴板面板：全局快捷键 ⌘⇧V 唤出的非激活浮动面板。
面板不抢焦点，前台应用保持前台，回车即可粘贴回原位置。
界面只依赖 Services/ClipboardLibrary 与 HistoryWindowController，不直接读写数据库。

成员清单
ClipboardPanelController.swift: 单例与 ClipboardPanel(NSPanel, borderless, nonactivating)；窗口层级设为 .popUpMenu - 2（置顶 -1），高于 AnnotateWindow（.floating + 1）、钉图窗（.floating + 2）及 .statusBar 浮窗，唤出时发出 clipboardPanelWillShow 让选区行内标注退让，同时低于右键菜单（.popUpMenu）；不用 titled（macOS 26 透明标题栏会盖住顶栏）；默认 880×600、最小 600×400；拖边缩放、拖顶栏移动后记住窗口（clipboardLibrary.panelFrame）；唤出时重置为“全部”并清空筛选与多选；失去 key 时先检查 isVisible，防止隐藏后误重现；全局快捷键支持 Maccy 式按住/连按/方向键循环选中、松开修饰键复制并关闭；⌘ 组合键在 performKeyEquivalent 里先过路由并吞掉长按重复按键
ClipboardPanelViewModel.swift: 合并 Clip 与截图为按天分组的 feed；数据变化时为每条建索引（分类集合 + 折叠全文 + 来源键），按键只做集合查找与子串匹配；分类、标签、来源、搜索四路筛选；标签与来源的计数（ClipFacet）；焦点移动（上下键按 gridColumns 跳行，⇧ 扩选，stepFocusLinear 供快捷键循环，isHotkeyCycling 驱动底部循环提示）；多选（⌘ 切换、⇧ 连选、⌘A 全选，筛选变化时剔除看不见的条目）；删除一条直接删、多条经 pendingDeletion 确认；灯箱在当前结果的图片间切换；copy 返回复制成功与否，lastCopiedID 驱动卡片上 1.2 秒的「已复制」
ClipboardPanelView.swift: 顶栏 = 搜索框（占位只写「搜索」，标签筛选以胶囊显示在框内）+ 来源 App 菜单 + 工具按钮，空白处是 ClipboardPanelDragArea 拖动区；侧栏分组：资料库（全部、收藏、截图）/ 内容 / 媒体（图片、视频、音频）/ 文件（全部文件 + 为 0 隐藏的 PDF、文档、表格、演示、网页、压缩包）/ 标签；置顶日期标题的网格/列表；多选时底部浮出操作栏（全选、收藏、删除、取消），快捷键循环态显示操作提示胶囊；预览、灯箱、标签编辑浮层与批量删除确认框；按内容区宽度写 gridColumns；ClipItemInteractions 统一单击、⌘/⇧ 多选、双击粘贴、拖出与右键菜单。卡片点击必须用普通 onTapGesture：simultaneousGesture 会让卡片里的删除等按钮同时触发「选中并复制」；也不用 onTapGesture(count: 2)，否则按钮要等双击间隔，单双击按 NSApp.currentEvent.clickCount 区分
ClipboardPanelResizeHandles.swift: 无边框窗口的缩放层。四边 6pt、四角 16pt 的近透明抓手（alpha 0 会点穿），自算新尺寸、钉住对边，松手写回记住的窗口
ClipboardPanelGeometry.swift: 纯几何规则：默认/最小尺寸、唤出位置（恢复或夹到屏内）、卡片最小宽 210 切列，1–6 列
ClipCardView.swift: 卡片与行视图、ClipPressStyle（面板所有按钮的按压态：缩放 + 压暗）、⌘1…⌘9 键帽（ClipShortcutHint）、就地复制反馈（ClipCopiedBadge）、标签胶囊、来源应用图标、缩略图缓存、拖出提供者。卡片头部为来源 App + 类型名 + 时间，悬停时时间换成复制、收藏、删除（ClipCardActions），图片右下角出现放大按钮，按钮常驻只换透明度。多选时卡片左上角打勾（ClipSelectionCheck），列表行首角标换成勾。文件卡片按 ClipFileFamily 命名与配色。图片由 ClipImageThumbnail 画：同图缩到 20px 再放大作模糊底（ClipThumbnailCache.backdrop，不用实时 .blur，否则滚动卡顿），原图等比整张显示；长图改为宽度铺满、从顶部显示；底部显示尺寸 · 大小。ClipVisualStyle 是类型名、色相、尺寸文案的唯一来源，侧栏与预览也读它
ClipPreviewView.swift: 非图片条目的空格预览（文本、颜色值、文件、识别文字）与标签编辑器
ClipLightboxView.swift: 图片灯箱，盖住整个面板。空格或卡片右下角放大按钮打开；← → 在当前结果的图片间切换；双击或按钮在适合窗口与实际大小（按屏幕缩放折算）间切换；原图在后台线程解码，先显示缩略图

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
