# Composer/
> L2 | 父级: /CLAUDE.md

智能语义长图切片（Smart Long-Image Slicer）与 Bento 拼图 / 前后对比工作室（Bento & Before/After Studio）。
ComposerState 是唯一状态源，重计算与位图合成全部在后台 Task.detached 完成，主线程只接收成品 CGImage。
完整算法与版式细节见 docs/COMPOSER.md。

入口与窗口生命周期
ComposerWindowController.swift: 单例窗口控制器（ComposerWindowController.shared），提供 openSlicer(imageURL:)、openBento(imageURLs:)、show(mode:)；由状态栏菜单（sliceLongImage / composeBento）、URL Scheme（rockshot://open/slicer 与 rockshot://open/bento）、QuickAccess 截图卡片右键菜单及 CombineImagesCoordinator 调用
ComposerState.swift: 工作室唯一 ObservableObject 状态源，持有模式切换、切片配置与结果页、拼图版式与预览位图及防抖后台重算任务
ComposerState+Export.swift: 导出与剪贴板动作（单页复制、全部页复制、按 01.png… 批量导出文件夹、Bento PNG 保存与复制）
L10n+Composer.swift: L10n.Composer 本地化入口，字符串存于 Resources/Localization/Features/Combine.xcstrings（键名前缀 combine.composer.）

长图切片子系统（Slicer/）
Slicer/SmartSliceModels.swift: SliceAspect（3:4 小红书、4:5、1:1、16:9）、SliceFraming、SliceConfiguration 与 SlicePlan 数据契约（nonisolated）
Slicer/SmartImageSlicerService.swift: 零断行语义切线引擎（nonisolated）。计算逐行水平边缘均值 + 亮度标准差能量，在理想切线 ±18% 搜索带内定位段落/卡片间安静空白谷并裁剪分页
Slicer/SlicePageRenderer.swift: 分页画框渲染器（nonisolated）。只读复用 AnnotateBackdropRenderer 绘制丝绸/渐变底图、同心圆角阴影卡片与 1 / N 磨砂页码角标

Bento 拼图与前后对比子系统（Bento/）
Bento/BentoModels.swift: BentoLayoutKind（beforeAfterSideBySide、beforeAfterSplit、bentoDuo、bentoHeroStack、bentoGrid、stepFlow）、BentoCanvasAspect、BentoLabels（BEFORE/AFTER 与 改版前/改版后）、BentoStyle 与 BentoLayout（nonisolated）
Bento/BentoComposerEngine.swift: 纯几何布局计算 layout(...) 与 CoreGraphics 位图合成 render(...)（nonisolated），含分割线把手、可开关序号圆章与步骤箭头

共享基础设施与界面（Shared/ + UI/）
Shared/ComposerDrawing.swift: 共用 CoreGraphics 卡片圆角阴影、磨砂胶囊与内置思源黑体（NotoSansSC-Bold）角标文字绘制（nonisolated）
Shared/ComposerImageIO.swift: CGImage 解码、像素尺寸探测、PNG 编码与零填充序号批量写盘（nonisolated）
UI/ComposerMainView.swift: 工作室根布局（顶部模式切换分段、左侧实时画布预览、右侧 320pt Liquid Glass 参数栏、全窗口拖拽放图）与空状态组件
UI/ComposerSlicerView.swift: 长图切片预览（切线叠加预览、分页缩略条）与右侧参数栏（比例、切线搜索带、背景框、页码角标、批量导出）
UI/ComposerBentoView.swift: Bento / 前后对比预览、图片顺序管理条与右侧参数栏（6 种版式、画布比例、间距、中英角标预设与自定义文案）
UI/ComposerControls.swift: 工作室专用 Liquid Glass 分组容器、滑杆、比例胶囊与拖放文件加载器

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
