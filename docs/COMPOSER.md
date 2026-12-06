# Composer：长图切片与拼图 / 前后对比工作室

> 模块位置：`Rockshot/Features/Composer/`（L2 索引见 `Rockshot/Features/Composer/CLAUDE.md`，已在 `project.pbxproj` 登记 `membershipExceptions`）。

## 入口 API

```swift
ComposerWindowController.shared.openSlicer(imageURL: URL)      // 长图切片（QuickAccess 右键菜单 / URL file=）
ComposerWindowController.shared.openBento(imageURLs: [URL])    // 拼图 / 前后对比，取前 5 张
ComposerWindowController.shared.show(mode: .slicer | .bento)   // 不带图片，显示空状态（菜单栏 / URL）

CombineImagesCoordinator.shared.presentPicker()         // 选 1 张 → 切片；选 2 张以上 → 去向菜单
CombineImagesCoordinator.shared.presentSlicerPicker()   // 选单张长图直达切片
CombineImagesCoordinator.shared.presentBentoPicker()    // 选 2–5 张直达拼图
```

URL Scheme：`rockshot://open/slicer`（可选 `?file=/path/to/long.png`）与 `rockshot://open/bento`（可选重复 `?file=...`）。

单窗口复用。已开则换内容并前置；关窗取消后台任务并释放 `ComposerState`。

## 成员

| 文件 | 职责 |
| --- | --- |
| `Slicer/SmartSliceModels.swift` | `SliceAspect`（3:4、4:5、1:1、16:9）、`SliceFraming`、`SliceConfiguration`、`SlicePlan` |
| `Slicer/SmartImageSlicerService.swift` | 行能量、页数选择、零断行切线、裁切。纯函数，nonisolated |
| `Slicer/SlicePageRenderer.swift` | 每页背景框：丝绸背景 → 同心圆角卡片 → `1 / N` 磨砂角标 |
| `Bento/BentoModels.swift` | 六种版式、画布比例、角标文字、样式、布局结果 |
| `Bento/BentoComposerEngine.swift` | `layout`（纯几何）与 `render`（位图出图） |
| `Shared/ComposerDrawing.swift` | 卡片、统一阴影、磨砂形状、思源黑体徽标文字 |
| `Shared/ComposerImageIO.swift` | 解码、PNG 编码、`01.png` 命名、批量写盘 |
| `ComposerState.swift` / `+Export.swift` | 唯一状态源；后台重算；导出与复制 |
| `ComposerWindowController.swift` | 窗口与公开入口 |
| `UI/*` | 根视图、切片视图、拼图视图、共用玻璃部件 |
| `L10n+Composer.swift` | `L10n.Composer.*`，字符串在 `Combine.xcstrings`（前缀 `combine.composer.`） |

## 零断行切线算法

1. **行能量**。把图转灰度（宽度最多 1024，高度不缩，行号与原图一一对应）。每行能量 = 水平边缘均值（去掉 6 级噪点）+ 0.35 × 行亮度标准差（去掉 6 级噪点）。纯色行为 0，文字、按钮边缘、照片行远大于 0。累加用整数，纯色行方差精确为 0。
2. **页数**。目标页高 = 页宽 / 比例 − 2 × 留白。页数取 `floor` 与 `ceil` 中与目标页高对数距离更小的一个。理想切线把长图等分。
3. **搜索带**。每条理想切线 ±`searchBand`（默认 18%，按目标页高算）。同时保证与上一条切线至少相隔 40% 页高。
4. **选线**。带内找「安静行」连续谷（能量 ≤ 0.75，至少 3 行）。每个谷得分 = 谷宽（封顶 7% 图宽）− 0.3 × 离理想线的归一距离。宽谷（段落、卡片间距）胜过窄谷（行距）。窄谷取中心；谷边留 inset，不贴文字；整片大空白取最贴近理想线处。
5. **兜底**。带内没有干净谷时，取平滑能量最低的行。

## 背景框

只读调用 `AnnotateBackdropRenderer.draw`。整页宽 = 图宽 + 2 × 留白。卡片圆角 = 图宽 × `cornerFraction`；外框圆角 = 内圆角 + 留白，二者同心，`roundsCanvas` 打开时外框裁成圆角。页高偏离目标时内容按比例收缩并居中，画布比例不变。

## 拼图版式

| 版式 | 张数 | 说明 |
| --- | --- | --- |
| `beforeAfterSideBySide` | 2 | 两张卡片并排，角标 BEFORE / AFTER 或 改版前 / 改版后，文字可改 |
| `beforeAfterSplit` | 2 | 一张卡片竖线对半，中间带把手；后图角标靠右上 |
| `bentoDuo` | 2 | 6:4 宽窄搭配 |
| `bentoHeroStack` | 3 | 左主图，右侧上下两张（56 / 44） |
| `bentoGrid` | 4 | 2×2 错位：上行 62 / 38，下行 38 / 62 |
| `stepFlow` | 2–5 | 横排，磨砂圆形序号，间隙内画箭头 |

布局坐标自顶向下；画布高度默认由首图宽高比或版式默认比例决定，也可选 16:10、16:9、1:1、3:4，并限制在宽度的 0.28–1.5 倍之间。

## 测试

```
xcodebuild test -project Rockshot.xcodeproj -scheme Rockshot -destination 'platform=macOS' \
  -derivedDataPath .build/test-derived-data \
  -only-testing:RockshotTests/SmartImageSlicerTests \
  -only-testing:RockshotTests/BentoComposerTests \
  -only-testing:RockshotTests/ComposerTests \
  CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=""
```

跑完删除 `.build/test-derived-data/Build/Products/Debug/Rockshot*.app`。

## 约束

- 不用 `Sparkles` / `WandSparkles` / `✨`。
- 不用系统 `title` tooltip 与 `NSAlert`；去向选择用 `NSMenu`。
- 双击手势不挂在按钮的祖先上。
- 徽标字体用内置思源黑体 Bold（`NotoSansSC-Bold`），缺失时退回系统粗体。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
