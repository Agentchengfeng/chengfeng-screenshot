# CleanShot X 5.0.4 拆解笔记

> 对象：/Applications/CleanShot X.app（pl.maketheweb.cleanshotx）。
> 方法：读安装包资源（Assets.car、二进制字符串）和本机偏好设置。computer use 不开放截图类应用，未做界面操作。
> 原则：学设计思路，不拷贝素材。CleanShot 的背景图、图标都受版权保护，Rockshot 一律自研。

## 1. 背景为什么好看

- 20 张内置背景（bg1～bg20）是位图，不是程序渐变。尺寸 2000px 左右，bg16 为 3000px。
- 每张都是重度高斯模糊的照片：丝绸褶皱、流体曲面、斜向色带。
- 三个视觉要素：
  1. 大尺度结构。色块是弯曲的带状，不是圆形光斑。
  2. 明暗反差大。近黑区紧挨高光区，例如 bg10、bg15。
  3. 饱和度高，色相跨度 60°～120°，不脏。
- Rockshot 现状：径向光斑叠加，结构均匀，区域间反差小。部分预设偏灰。

**结论**：差距在形状，不在颜色。要补「流体褶皱」层：
低分辨率的域扭曲噪声（domain-warped fbm）生成色场，再放大加模糊。
仍由 AnnotateBackdropRenderer 绘制，保持预览与导出同源。

## 2. 背景预设的数据模型

本机偏好 `annotateBackgroundPresets` 是一段 JSON：

| 字段 | 示例 | 要点 |
|---|---|---|
| padding | 20 | 绝对点数 |
| inset | 12 | 绝对点数 |
| autoBalance | false | 布尔 |
| shadowIntensity | 20.2 | 0～100 |
| cornerRadius | 0.028 | **相对值**：截图短边的比例，换尺寸不变形 |
| alignment | 4 | 9 宫格索引，4 为居中 |
| ratio | null | null 表示原比例 |
| background | {type: image, id: bg7, fileReference} | 用户自定图存为 tiff 副本 |

可借鉴：
- 圆角存相对值。大图小图视觉一致。Rockshot 现存绝对点数。
- 预设按 id 引用，`screenshotBackgroundPresetID` 指定「自动套用到每张截图」的预设。
- `annotateBackgroundLastOpened`：记住背景面板上次是否打开。

## 3. 相关设置项（来自二进制文案）

- Apply Background Tool preset to all screenshots：每张截图自动套用背景预设。
- Automatically expand canvas：标注超出时自动扩画布。
- Draw shadow on objects：标注对象加阴影。
- Remember if background tool was opened：记住背景面板开关。
- Snap in crop（snapInAnnotateCrop）：裁剪吸附。
- Capture window shadow；按住修饰键截窗口时带壁纸。
- Desktop wallpaper / Custom wallpaper：窗口截图背后的壁纸，也用于隐藏桌面图标。
- 提示文案：「如果不想要任何留白，阴影也要关掉」。说明阴影会撑出留白。

## 4. 工具样式清单

| 工具 | CleanShot | Rockshot |
|---|---|---|
| 箭头 | 标准、弯曲、双头、花式 | 直线、左弯、右弯 + 端点（无/箭头/圆点） |
| 模糊 | 像素化、模糊、**安全模糊**、**涂黑** | 8 种（像素、高斯、六边形、晶格、点彩、半调、胶带、和纸） |
| 文字 | 标准、描边、方框、圆体、圆角框、等宽、等宽框 | 纯文字、标签、气泡 |
| 计数器 | 有独立设置面板 | 有，支持指向箭头 |
| 其他 | 表情、Raycast 集成、锁定对象 | 测量、放大镜、印章、剪切条 |

## 5. 安全与隐私细节

- 「安全模糊」：不可逆的模糊，防止被还原。
- 存为工程文件时警告：「涂抹仍可编辑，拿到文件的人能移除涂抹，看到原文」。
- 「拍平」前提示：所有标注将不可再编辑。

## 6. Rockshot 学习清单（按收益排序）

1. 【已做】背景加「流体褶皱」层，重做 aurora 与 pastel 家族及「自动」配色。
2. 【部分】首次套用背景时圆角按截图短边取值（8～20）；预设存相对值尚未做。
3. 文字样式补「描边」「等宽」「等宽框」。截代码、终端时常用。
4. 模糊补「涂黑」和「安全模糊」，导出工程文件时加可还原警告。
5. 背景面板记住开关状态；「每张截图自动套用预设」在偏好设置里显式露出。
6. 「标注对象加阴影」做成全局开关。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
