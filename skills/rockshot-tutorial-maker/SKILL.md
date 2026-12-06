---
name: rockshot-tutorial-maker
description: |
  打开或操作 macOS 上的指定应用，用 `rockshot` 无遮挡截取窗口、自动套用丝绸流体背景与 macOS/Arc 窗口顶栏，并通过本机 Vision OCR 识别按钮文字自动打上 `① ② ③` 步骤角标、高亮框、箭头与气泡说明，输出图文混排的 Markdown / HTML 软件操作教程。
  当用户说「帮我打开某软件截屏做成图文混排操作教程」「用 rockshot 生成操作文档」「给这个软件做带步骤标注的使用指南」「截图美化并加步骤说明」时使用。
---

# Rockshot 图文混排软件操作教程生成器

利用 Rockshot 内置的 `rockshot` 无头 CLI，将任意 macOS 软件的操作路径转化为**出版级丝绸背景美化 + 精准步骤标注 + 图文混排 Markdown / HTML 教程文档**，全程不污染系统剪贴板、不弹出截图选区遮罩。

## 前置检查（每次任务只跑一次）

1. 定位二进制：优先使用 `~/.local/bin/rockshot`（已在 PATH 则直接 `rockshot`），兜底 `/Applications/Rockshot.app/Contents/Helpers/rockshot`。
2. 执行 `rockshot status`（无需授权）：
   - 确认 `"screenRecordingPermission": "granted"` 且 `"onboardingCompleted": true`。
   - 若 `"authorization": "undetermined"`，先提醒用户：**「即将触发一次 Rockshot 命令行授权弹窗，请在 25 秒内点击『始终允许』或『仅允许一次』」**，再执行下一步命令。

## 标准五步工作流

### 第 1 步：规划操作步骤与输出目录
- 创建教程目录，例如：
  ```bash
  mkdir -p ./tutorial/assets
  ```
- 将目标任务拆解为 **3–7 个清晰的读者操作动作**（每张图只讲 1–3 个动作，避免满屏红框）。

### 第 2 步：打开目标软件并切到对应界面
- 启动或激活目标软件：
  ```bash
  open -a "Safari" # 或任意目标应用名称 / Bundle ID
  ```
- 查看当前可截取窗口与精确标题 / 尺寸：
  ```bash
  rockshot list windows --app "Safari" --json
  ```
- 如需切换界面状态（打开设置页、切 Tab、填示例输入），使用 URL Scheme、快捷键或 AppleScript / System Events（仅做无害界面导航，绝不提交用户真实表单或修改敏感设置），等待 `0.4s` 让动画稳定。

### 第 3 步：无遮挡截取纯净窗口原图
- 先保存未加背景的窗口原图（便于 OCR 坐标与原图尺寸完全对齐）：
  ```bash
  rockshot capture window --app "Safari" --no-shadow -o ./tutorial/assets/raw-step-01.png --force
  ```
- 读取 `./tutorial/assets/raw-step-01.png` 核对画面内容，确认需要引导读者点击的**界面可见文字**（如 `"设置"`、`"检查更新"`、`"Sign in"`）或控件坐标（`rockshot measure image ./tutorial/assets/raw-step-01.png --at x,y` 可辅助量取无文字图标位置）。

### 第 4 步：无头丝绸美化 + OCR 步骤标注（`rockshot annotate`）
- 调用 `rockshot annotate` 一次性完成**丝绸流体背景美化** + **步骤序号徽章（`--step`）** + **圆角高亮框（`--box`）** + **气泡说明（`--callout`）**：
  ```bash
  rockshot annotate ./tutorial/assets/raw-step-01.png \
    --beautify auto \
    --step "1@偏好设置" \
    --step "2@检查更新" \
    --box "检查更新" \
    --callout "点击这里检测最新版本@检查更新" \
    --max-dimension 1800 \
    -o ./tutorial/assets/step-01.png \
    --force
  ```
- **Target 定位语法**：
  - **界面文字定位（首选）**：直接写截图中可见的按钮/菜单文字（支持中英文，大小写不敏感，由本机 Apple Vision OCR 自动算出精确边界），例如 `--step "1@立即更新"`、`--box "API Key"`、`--callout "填入密钥@API Key"`。
  - **无文字图标坐标定位**：使用左上角原点的图片点坐标 `x,y` 或矩形 `x,y,w,h`（注意 Retina 图点尺寸 = 像素尺寸 ÷ `scale`），例如 `--step "1@420,56"`、`--box "396,38,48,36"`、`--arrow "280,120->410,56"`。
  - **隐私打码**：若窗口中含有真实邮箱、Token 或昵称，追加 `--blur "user@example.com"` 或 `--blur "x,y,w,h"` 自动打码后再输出！
- **画布风格统一原则**：同一篇教程的所有配图保持相同的 `--beautify` 策略（推荐全程 `--beautify auto` 或固定同一渐变预设，无标题栏截图可加 `--chrome macos` / `--chrome arc`）。
- 生成后用读图工具检查 `./tutorial/assets/step-01.png`，确认序号与气泡无遮挡关键文字；最后清理中间 `raw-*.png` 原图。

### 第 5 步：组装图文混排教程文档（Markdown + 可选单文件 HTML）
- 按「**一句话目标 → 前置条件 → 分步图文操作 → 常见问题**」输出结构清晰的 `tutorial/README.md`：
  ```markdown
  # XXX 快速配置指南

  > 预计耗时：2 分钟 ｜ 适用环境：macOS 13+

  ## 第一步：打开偏好设置并检查更新

  1. 点击左上角菜单栏进入 **偏好设置 ①**。
  2. 在关于页点击 **检查更新 ②**，确认当前已是最新版本。

  ![步骤一：打开偏好设置并检查更新](./assets/step-01.png)
  ```
- 若用户希望直接分享网页或导出 PDF，同步生成一份内嵌柔和卡片排版、霞鹜文楷 / 思源黑体字体栈与自适应图片的 `tutorial/index.html`。

## 注意事项与安全边界
- **最小截取原则**：永远优先用 `rockshot capture window --app ...` 截取目标软件单窗口，不要无故截取整块桌面，避免把用户聊天窗口或私人通知截入教程。
- **敏感信息必打码**：出图前检查是否有个人账号、手机号、密钥，发现即用 `--blur` 遮盖。
- **尊重授权门禁**：严禁修改 Rockshot 的 `cliApprovedCallers` 偏好项绕过用户授权。
