#!/usr/bin/env python3
"""
[INPUT]: 依赖 lucide-static 包解压后的 icons/ 目录（npm pack lucide-static）。
[OUTPUT]: 生成 Rockshot/Resources/Assets.xcassets/Glyphs/lucide.<name>.imageset，模板渲染、保留矢量。
[POS]: Rockshot 界面图标的唯一导入入口。图标名单只在本文件维护，代码里用 "lucide.<name>" 引用，
       由 Shared/Styles/Glyph.swift 解析。Lucide 为 ISC 许可，版权声明见 THIRD_PARTY_NOTICES.md。
[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

用法:
  cd /tmp && npm pack lucide-static && tar xzf lucide-static-*.tgz
  python3 scripts/import-lucide-glyphs.py /tmp/package/icons
"""

import json
import re
import shutil
import sys
from pathlib import Path

# ---------------------------------------------------------------------------
# 名单：界面用到的 Lucide 图标。增删图标只改这里。
# ---------------------------------------------------------------------------
LUCIDE_NAMES = [
    # 工具栏左组
    "crop", "image-plus", "image", "wallpaper", "scissors-line-dashed", "rotate-cw",
    # 标注工具
    "mouse-pointer-2", "square", "circle", "slash", "move-up-right", "type",
    "eye-off", "focus", "pencil-line", "highlighter", "smile-plus", "stamp",
    "ruler", "zoom-in", "wand-sparkles", "hourglass", "box",
    # 动作
    "undo-2", "redo-2", "ellipsis", "copy", "share", "pin", "trash-2",
    "cloud-upload", "cloud-check", "copy-plus", "pin-off", "sliders-horizontal",
]

# Lucide 没有的形状，按 Lucide 网格（24、描边 2、圆角端点）自绘。
CUSTOM_GLYPHS = {
    # 实心矩形：square 的填充版。
    "square-filled": '<rect width="18" height="18" x="3" y="3" rx="2" fill="#000000"/>',
    # 计数器：圆圈里一个 1。比「有序列表」更像 CleanShot 的步骤编号。
    "circle-one": '<circle cx="12" cy="12" r="10"/><path d="M10 9.5 12.5 7.5v9"/>',
    # 美化：外框是背景，里面一张带山形的图。一看就是「给图加画框和背景」。
    "image-framed": '<rect width="20" height="20" x="2" y="2" rx="5"/>'
                    '<rect width="12" height="12" x="6" y="6" rx="1.5"/>'
                    '<path d="m6 16.5 4-4 5.5 5.5"/>',
    # 马赛克：方框里交错的实心格，像素化的通用符号。
    "mosaic": '<rect width="18" height="18" x="3" y="3" rx="2"/>'
              '<path d="M9 3h6v6H9zM3 9h6v6H3zM15 9h6v6h-6zM9 15h6v6H9z" fill="#000000" stroke="none"/>',
}

SVG_HEADER = (
    '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24" '
    'fill="none" stroke="#000000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
)

CONTENTS = {
    "images": [{"filename": None, "idiom": "universal"}],
    "info": {"author": "xcode", "version": 1},
    "properties": {
        "preserves-vector-representation": True,
        "template-rendering-intent": "template",
    },
}


def normalized(svg: str) -> str:
    """取出图形主体，套上统一的 16pt 外框。模板渲染只看透明度，颜色写死黑色。"""
    body = re.sub(r"^.*?<svg[^>]*>", "", svg, flags=re.S)
    body = re.sub(r"</svg>\s*$", "", body.strip(), flags=re.S)
    body = re.sub(r"<!--.*?-->", "", body, flags=re.S)
    return SVG_HEADER + body.replace("currentColor", "#000000") + "</svg>\n"


def write_imageset(catalog: Path, name: str, svg: str) -> None:
    folder = catalog / f"lucide.{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / f"{name}.svg").write_text(svg)
    contents = json.loads(json.dumps(CONTENTS))
    contents["images"][0]["filename"] = f"{name}.svg"
    (folder / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    icons = Path(sys.argv[1])
    root = Path(__file__).resolve().parent.parent
    catalog = root / "Rockshot/Resources/Assets.xcassets/Glyphs"
    if catalog.exists():
        shutil.rmtree(catalog)
    catalog.mkdir(parents=True)
    (catalog / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")

    for name in LUCIDE_NAMES:
        source = icons / f"{name}.svg"
        if not source.exists():
            sys.exit(f"missing lucide icon: {name}")
        write_imageset(catalog, name, normalized(source.read_text()))
    for name, body in CUSTOM_GLYPHS.items():
        write_imageset(catalog, name, SVG_HEADER + body + "</svg>\n")
    print(f"wrote {len(LUCIDE_NAMES) + len(CUSTOM_GLYPHS)} glyphs to {catalog.relative_to(root)}")


if __name__ == "__main__":
    main()
