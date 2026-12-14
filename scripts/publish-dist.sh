#!/bin/sh
# ============================================================
#  把已构建的安装包发布到仓库内的 packages/<tag>/
#
#  目录结构（install.sh --gitee / --base 直接消费）：
#      packages/latest                 最新版本号，例如 v3.0.2
#      packages/<tag>/manifest         文件名清单（ipk= / apk= / key=）
#      packages/<tag>/<ipk> <apk> <key>
#
#  用法：
#      scripts/publish-dist.sh v3.0.2          # 需要 dist/ 下已有构建产物
#      PUSH=1 scripts/publish-dist.sh v3.0.2   # 提交后推送到 origin
#
#  CI 里由 build-packages.yml 在打 tag 时自动调用。
# ============================================================

set -u

TAG="${1:-${GITHUB_REF_NAME:-}}"
[ -n "$TAG" ] || { echo "用法：scripts/publish-dist.sh <tag>（如 v3.0.2）" >&2; exit 1; }
VER="${TAG#v}"

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT" || exit 1

DEST="packages/${TAG}"
IPK="$(ls dist/luci-app-picoclaw-ng_"${VER}"-*_all.ipk 2>/dev/null | head -n 1)"
APK="$(ls dist/luci-app-picoclaw-ng-"${VER}"-*.apk 2>/dev/null | head -n 1)"
KEY="keys/luci-app-picoclaw-ng.rsa.pub"

[ -n "$IPK" ] || { echo "✗ dist/ 下没有 ${VER} 的 IPK，先运行构建脚本" >&2; exit 1; }
[ -f "$KEY" ] || { echo "✗ 缺少公钥 $KEY" >&2; exit 1; }

mkdir -p "$DEST"
cp "$IPK" "$DEST/"
if [ -n "$APK" ]; then
    cp "$APK" "$DEST/"
else
    echo "⚠ 没有 ${VER} 的 APK，只发布 IPK" >&2
fi
cp "$KEY" "$DEST/"

{
    echo "ipk=$(basename "$IPK")"
    [ -n "$APK" ] && echo "apk=$(basename "$APK")"
    echo "key=$(basename "$KEY")"
    echo "tag=${TAG}"
} > "$DEST/manifest"

printf '%s\n' "$TAG" > packages/latest

git add -f packages  # -f：.gitignore 忽略了 *.ipk / *.apk，发布目录需要强制加入
if git diff --cached --quiet; then
    echo "packages/ 没有变化，跳过提交"
else
    git -c user.name="${GIT_AUTHOR_NAME:-picoclaw-bot}" \
        -c user.email="${GIT_AUTHOR_EMAIL:-bot@users.noreply.github.com}" \
        commit -m "chore(packages): publish ${TAG} [skip ci]"
    echo "✓ 已提交 packages/${TAG}"
fi

if [ "${PUSH:-0}" = 1 ]; then
    git push origin HEAD
    if git remote get-url gitee >/dev/null 2>&1; then
        git push gitee HEAD
    else
        echo "提示：没有名为 gitee 的远程；可先 git remote add gitee https://gitee.com/<owner>/<repo>.git"
    fi
fi
