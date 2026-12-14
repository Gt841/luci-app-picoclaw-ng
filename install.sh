#!/bin/sh
# ============================================================
#  luci-app-picoclaw-ng — one-line installer for OpenWrt / iStoreOS
#
#  用法（在路由器上以 root 执行）：
#      wget -qO- https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh
#      curl -fsSL https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh
#
#  可选参数：
#      --tag <vX.Y.Z>   安装指定版本（默认 latest）
#      --untrusted      APK 直接以 --allow-untrusted 安装（跳过签名尝试）
#      -n, --dry-run    只解析并打印下载地址，不安装
#      -h, --help       显示帮助
#
#  说明：
#    * 自动识别 opkg（OpenWrt <=24.10）/ apk（25.x）并选择 ipk / apk 包
#    * 包本身是 Architecture: all，无需匹配 CPU 架构
#    * PicoClaw 本体仍由插件在 LuCI 页面按架构安装（本脚本只装 LuCI 插件包）
#    * APK 若未签名，会提示并以 --allow-untrusted 继续安装
# ============================================================

set -u

REPO="Gt841/luci-app-picoclaw-ng"
RAW="https://raw.githubusercontent.com/${REPO}/main"
KEY_NAME="luci-app-picoclaw-ng.rsa.pub"

TAG="latest"
UNTRUSTED=0
DRY_RUN=0

usage() {
    cat <<'EOF'
luci-app-picoclaw-ng — one-line installer for OpenWrt / iStoreOS

用法（在路由器上以 root 执行）：
    wget -qO- https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh
    curl -fsSL https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh

可选参数：
    --tag <vX.Y.Z>   安装指定版本（默认 latest）
    --untrusted      APK 直接以 --allow-untrusted 安装（跳过签名尝试）
    -n, --dry-run    只解析并打印下载地址，不安装
    -h, --help       显示本帮助

说明：
    * 自动识别 opkg（OpenWrt <=24.10）/ apk（25.x）并选择 ipk / apk 包
    * 包本身是 Architecture: all，无需匹配 CPU 架构
    * PicoClaw 本体仍由插件在 LuCI 页面按架构安装（本脚本只装 LuCI 插件包）
    * APK 若未签名，会提示并以 --allow-untrusted 继续安装
EOF
    exit 0
}

die() {
    echo "✗ $*" >&2
    exit 1
}

warn() {
    echo "⚠️  $*" >&2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --tag)
            [ $# -ge 2 ] || die "--tag 需要一个版本号，例如 --tag v3.0.2"
            TAG="$2"
            shift 2
            ;;
        --untrusted)
            UNTRUSTED=1
            shift
            ;;
        -n|--dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            die "未知参数：$1（用 --help 查看用法）"
            ;;
    esac
done

# ---------- 包管理器与包格式 ----------
if command -v opkg >/dev/null 2>&1; then
    MGR="opkg"
    EXT="ipk"
elif command -v apk >/dev/null 2>&1; then
    MGR="apk"
    EXT="apk"
else
    die "未找到 opkg 或 apk，这看起来不是 OpenWrt 系统"
fi

[ "$DRY_RUN" = 1 ] || [ "$(id -u)" = 0 ] || die "请用 root 运行"

# ---------- 网络下载（curl → wget → uclient-fetch） ----------
# fetch <url> [输出文件]；不给输出文件时写 stdout
fetch() {
    url="$1"
    out="${2:-}"
    if command -v curl >/dev/null 2>&1; then
        if [ -n "$out" ]; then curl -fsSL -o "$out" "$url"; else curl -fsSL "$url"; fi
    elif command -v wget >/dev/null 2>&1; then
        if [ -n "$out" ]; then wget -q -O "$out" "$url"; else wget -q -O - "$url"; fi
    elif command -v uclient-fetch >/dev/null 2>&1; then
        if [ -n "$out" ]; then uclient-fetch -q -O "$out" "$url"; else uclient-fetch -q -O - "$url"; fi
    else
        die "没有可用的下载工具（curl / wget / uclient-fetch）"
    fi
}

# ---------- 解析 release 资产 ----------
if [ "$TAG" = "latest" ]; then
    API="https://api.github.com/repos/${REPO}/releases/latest"
else
    API="https://api.github.com/repos/${REPO}/releases/tags/${TAG}"
fi

echo "→ 查询 release：${TAG}"
if [ "$TAG" = "latest" ]; then
    JSON="$(fetch "$API")" || die "获取 release 信息失败（检查网络，或稍后重试；GitHub API 可能限流）"
else
    JSON="$(fetch "$API")" || die "获取 release ${TAG} 失败（该版本可能不存在，或网络/GitHub API 出现问题）"
fi

pick_asset() {
    # pick_asset <后缀>：从 release JSON 里取第一个匹配的下载地址
    printf '%s\n' "$JSON" \
        | tr ',' '\n' \
        | sed -n 's/.*"browser_download_url":[ ]*"\([^"]*\)".*/\1/p' \
        | grep -F ".$1" \
        | grep -F "luci-app-picoclaw-ng" \
        | head -n 1
}

PKG_URL="$(pick_asset "$EXT")"
[ -n "$PKG_URL" ] || die "release ${TAG} 中没有找到 .${EXT} 安装包"

REL_TAG="$(printf '%s\n' "$JSON" | sed -n 's/.*"tag_name":[ ]*"\([^"]*\)".*/\1/p' | head -n 1)"
[ -n "$REL_TAG" ] || REL_TAG="$TAG"

KEY_URL="$(printf '%s\n' "$JSON" | tr ',' '\n' \
    | sed -n "s/.*\"browser_download_url\":[ ]*\"\\([^\"]*${KEY_NAME}\\)\".*/\\1/p" | head -n 1)"
[ -n "$KEY_URL" ] || KEY_URL="${RAW}/keys/${KEY_NAME}"

echo "  包管理器：${MGR}（.${EXT}）"
echo "  版本：    ${REL_TAG}"
echo "  安装包：  ${PKG_URL}"

if [ "$DRY_RUN" = 1 ]; then
    echo "  公钥：    ${KEY_URL}"
    echo "（dry-run，未做任何修改）"
    exit 0
fi

# ---------- 下载 ----------
TMP_DIR="$(mktemp -d /tmp/picoclaw-install.XXXXXX)" || die "无法创建临时目录"
trap 'rm -rf "$TMP_DIR"' EXIT HUP INT TERM

FILE="${TMP_DIR}/${PKG_URL##*/}"
echo "→ 下载 ${FILE##*/}"
fetch "$PKG_URL" "$FILE" || die "下载失败"
[ -s "$FILE" ] || die "下载的文件为空"

# ---------- 安装 ----------
install_pkg() {
    if [ "$MGR" = "opkg" ]; then
        # 新装系统若缺 luci-compat，Lua 页面会打不开；有 feeds 时顺手补上
        if [ ! -f /usr/lib/lua/luci/cbi.lua ] && [ ! -f /usr/lib/lua/luci/dispatcher.lua ]; then
            echo "→ 未检测到 luci-compat，尝试安装"
            opkg update >/dev/null 2>&1
            opkg install luci-compat >/dev/null 2>&1 || warn "luci-compat 安装失败，如页面打不开请手动安装"
        fi
        opkg install "$FILE"
    else
        # 公钥写进本地密钥环后优先走签名校验；失败再回退到 --allow-untrusted
        if [ "$UNTRUSTED" = 0 ] && [ -d /etc/apk/keys ]; then
            fetch "$KEY_URL" "/etc/apk/keys/${KEY_NAME}" 2>/dev/null \
                && echo "→ 已导入 APK 公钥" \
                || warn "公钥下载失败，继续尝试安装"
        fi
        if [ "$UNTRUSTED" = 1 ]; then
            apk add --allow-untrusted "$FILE"
        elif apk add "$FILE"; then
            :
        else
            warn "APK 未签名或校验失败，改用 --allow-untrusted 安装"
            apk add --allow-untrusted "$FILE"
        fi
    fi
}

echo "→ 安装 ${FILE##*/}"
install_pkg || die "安装失败"

# ---------- 刷新 LuCI ----------
rm -rf /tmp/luci-indexcache* 2>/dev/null
/etc/init.d/rpcd reload >/dev/null 2>&1
/etc/init.d/uhttpd reload >/dev/null 2>&1

echo ""
echo "✅ luci-app-picoclaw-ng ${REL_TAG} 安装完成"
echo "   打开 LuCI → 服务 → PicoClaw 网关，在页面里安装 PicoClaw 本体即可。"
