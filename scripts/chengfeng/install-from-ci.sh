#!/bin/bash
# 从 GitHub Actions 下载成峰截图的编译产物，用本机证书由内向外重签，装进 /Applications。
#
# 用法：
#   SIGN_IDENTITY="证书名" scripts/chengfeng/install-from-ci.sh [--open]
# 可选环境变量：
#   SIGN_KEYCHAIN  证书所在的钥匙串文件（不在默认钥匙串时）
#   RUN_ID         指定某一次 Actions 运行；不写就用 main 上最近一次成功的
#   REPO           默认 Agentchengfeng/chengfeng-screenshot
#   ZIP            已经下载好的 ChengfengShot.app.zip（跳过下载；entitlements.plist 要在同一目录）
# 需要：gh（已登录）、codesign、ditto。旧版会挪到临时目录，不留在 /Applications。
set -euo pipefail

REPO="${REPO:-Agentchengfeng/chengfeng-screenshot}"
APP_NAME="成峰截图.app"
BUNDLE_ID="com.chengfeng.screenshot"
OPEN_AFTER=0
[ "${1:-}" = "--open" ] && OPEN_AFTER=1
: "${SIGN_IDENTITY:?请设 SIGN_IDENTITY（codesign 用的证书名）}"

KC_ARGS=()
[ -n "${SIGN_KEYCHAIN:-}" ] && KC_ARGS=(--keychain "$SIGN_KEYCHAIN")

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cfshot-install.XXXXXX")"
echo "工作目录：$WORK"

if [ -z "${ZIP:-}" ]; then
  if [ -z "${RUN_ID:-}" ]; then
    RUN_ID="$(gh run list -R "$REPO" -w build.yml -b main -s success -L 1 --json databaseId -q '.[0].databaseId')"
  fi
  [ -n "$RUN_ID" ] || { echo "没找到成功的编译"; exit 1; }
  echo "下载 Actions 运行 $RUN_ID"
  gh run download "$RUN_ID" -R "$REPO" -D "$WORK/dl" -p 'app-*'
  ZIP="$(find "$WORK/dl" -name ChengfengShot.app.zip | head -1)"
fi
[ -f "$ZIP" ] || { echo "找不到 ChengfengShot.app.zip"; exit 1; }
ENT="$(dirname "$ZIP")/entitlements.plist"
[ -f "$ENT" ] || { echo "找不到 entitlements.plist"; exit 1; }
cat "$(dirname "$ZIP")/commit.txt" 2>/dev/null | sed 's/^/提交：/' || true

ditto -x -k "$ZIP" "$WORK/x"
APP="$WORK/x/$APP_NAME"
[ -d "$APP" ] || { echo "压缩包里没有 $APP_NAME"; exit 1; }
xattr -cr "$APP"

sign() { codesign --force --sign "$SIGN_IDENTITY" "${KC_ARGS[@]}" --timestamp=none "$@"; }

# 由内向外，不用 --deep：Sparkle 里的组件 → Sparkle.framework → 其它框架 → 命令行 → app
FW="$APP/Contents/Frameworks"
SP="$FW/Sparkle.framework"
if [ -d "$SP" ]; then
  for v in "$SP"/Versions/*/; do
    [ -L "${v%/}" ] && continue
    for x in "$v"XPCServices/*.xpc; do [ -e "$x" ] && sign "$x"; done
    [ -e "${v}Autoupdate" ] && sign "${v}Autoupdate"
    [ -e "${v}Updater.app" ] && sign "${v}Updater.app"
  done
  sign "$SP"
fi
if [ -d "$FW" ]; then
  for f in "$FW"/*; do
    [ "$f" = "$SP" ] && continue
    sign "$f"
  done
fi
sign "$APP/Contents/Helpers/cfshot"
sign --entitlements "$ENT" "$APP"
codesign --verify --strict --verbose=2 "$APP"

# 装：先让正在跑的退出，旧版挪进工作目录
if pgrep -f "/Applications/$APP_NAME/Contents/MacOS/" >/dev/null 2>&1; then
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -f "/Applications/$APP_NAME/Contents/MacOS/" >/dev/null 2>&1 || break
    sleep 1
  done
fi
if [ -d "/Applications/$APP_NAME" ]; then
  mv "/Applications/$APP_NAME" "$WORK/旧版-$APP_NAME"
  echo "旧版挪到：$WORK/旧版-$APP_NAME"
fi
ditto "$APP" "/Applications/$APP_NAME"
codesign --verify --strict "/Applications/$APP_NAME"
codesign -dr - "/Applications/$APP_NAME" 2>&1 | sed -n 's/^designated => /签名要求：/p'
echo "已装好：/Applications/$APP_NAME"

if [ "$OPEN_AFTER" = 1 ]; then
  open "/Applications/$APP_NAME"
fi
