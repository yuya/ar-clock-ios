#!/usr/bin/env bash
# 手元の Mac で、最新のアプリ＋最新の Web にそろえて Xcode プロジェクトを作り直す。
#   scripts/update.sh            … ar-clock-ios を pull → Web（ar-clock の main）を取り込む → xcodegen generate
#   scripts/update.sh <ref>      … 取り込む Web の版（ブランチ・タグ・コミット）を指定
#   scripts/update.sh --open     … 最後に Xcode で開く（<ref> と一緒にも使える）
set -euo pipefail
cd "$(dirname "$0")/.."

OPEN=0; REF=main
for a in "$@"; do
  case "$a" in
    --open) OPEN=1 ;;
    *) REF="$a" ;;
  esac
done

echo "▶ ar-clock-ios を最新にする"
git pull --ff-only

echo "▶ Web を取り込む（ar-clock@${REF}）"
scripts/sync-web.sh "$REF"

echo "▶ Xcode プロジェクトを作る"
command -v xcodegen >/dev/null || { echo "xcodegen がありません：brew install xcodegen"; exit 1; }
xcodegen generate

echo "✔ 完了（Web: $(cat Web/VERSION)）"
[ "$OPEN" = 1 ] && open ARClock.xcodeproj || true
