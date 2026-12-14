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
#      --gitee [owner/repo]
#                       从 Gitee 镜像的 packages/ 目录安装（国内直连，不走 GitHub）
#      --base <url>     任意静态 raw 根目录（Gitea / jsDelivr 等），目录结构同 packages/
#      --cn             国内网络：优先走 GitHub 加速站（gh-proxy.com 等）
#      --mirror <前缀>  指定加速站前缀，如 https://gh-proxy.com；设为 none 即直连
#      --no-mirror      只直连 GitHub，不使用任何加速站
#      --untrusted      APK 直接以 --allow-untrusted 安装（跳过签名尝试）
#      -n, --dry-run    只解析并打印下载地址，不安装
#      -h, --help       显示帮助
#
#  说明：
#    * 自动识别 opkg（OpenWrt <=24.10）/ apk（25.x）并选择 ipk / apk 包
#    * 默认走 GitHub Releases；直连失败会自动尝试内置加速站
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
CN=0
MIRROR=""
NO_MIRROR=0
MIRRORS_AUTO="https://gh-proxy.com https://ghproxy.net https://ghfast.top"
GITEE=0
GITEE_REPO="${GITEE_REPO:-youzhisheng/luci-app-picoclaw-ng}"
STATIC_BASE=""

usage() {
    cat <<'EOF'
luci-app-picoclaw-ng — one-line installer for OpenWrt / iStoreOS

用法（在路由器上以 root 执行）：
    wget -qO- https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh
    curl -fsSL https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh

可选参数：
    --tag <vX.Y.Z>   安装指定版本（默认 latest）
    --gitee [owner/repo]
                     从 Gitee 镜像的 packages/ 目录安装（国内直连，不走 GitHub）
    --base <url>     任意静态 raw 根目录（Gitea / jsDelivr 等），目录结构同 packages/
    --cn             国内网络：优先走 GitHub 加速站（gh-proxy.com 等）
    --mirror <前缀>  指定加速站前缀，如 https://gh-proxy.com；设为 none 即直连
    --no-mirror      只直连 GitHub，不使用任何加速站
    --untrusted      APK 直接以 --allow-untrusted 安装（跳过签名尝试）
    -n, --dry-run    只解析并打印下载地址，不安装
    -h, --help       显示本帮助

说明：
    * 自动识别 opkg（OpenWrt <=24.10）/ apk（25.x）并选择 ipk / apk 包
    * 默认走 GitHub Releases；直连失败会自动尝试内置加速站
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
        --gitee)
            GITEE=1
            shift
            if [ $# -ge 1 ] && [ "${1#-}" = "$1" ]; then
                GITEE_REPO="$1"
                shift
            fi
            ;;
        --base)
            [ $# -ge 2 ] || die "--base 需要一个静态仓库根地址，例如 --base https://gitee.com/you/luci-app-picoclaw-ng/raw/main"
            STATIC_BASE="${2%/}"
            GITEE=0
            shift 2
            ;;
        --cn)
            CN=1
            shift
            ;;
        --mirror)
            [ $# -ge 2 ] || die "--mirror 需要一个加速站前缀，例如 --mirror https://gh-proxy.com"
            MIRROR="$2"
            shift 2
            if [ "$MIRROR" = "none" ]; then MIRROR=""; NO_MIRROR=1; fi
            ;;
        --no-mirror)
            NO_MIRROR=1
            shift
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
# fetch_once <url> [输出文件]；不给输出文件时写 stdout
# 变量统一用 _ 前缀，避免覆盖调用方的 $url / $out（POSIX sh 函数内全是全局变量）
fetch_once() {
    _url="$1"
    _out="${2:-}"
    if command -v curl >/dev/null 2>&1; then
        if [ -n "$_out" ]; then curl -fsSL --connect-timeout 10 --max-time 120 -o "$_out" "$_url"; else curl -fsSL --connect-timeout 10 --max-time 120 "$_url"; fi
    elif command -v wget >/dev/null 2>&1; then
        if [ -n "$_out" ]; then wget -q -T 20 -O "$_out" "$_url"; else wget -q -T 20 -O - "$_url"; fi
    elif command -v uclient-fetch >/dev/null 2>&1; then
        if [ -n "$_out" ]; then uclient-fetch -q -O "$_out" "$_url"; else uclient-fetch -q -O - "$_url"; fi
    else
        die "没有可用的下载工具（curl / wget / uclient-fetch）"
    fi
}

# fetch <url> [输出文件]：GitHub 地址支持加速站
#   默认直连优先，失败后依次尝试内置加速站；--cn 反转为加速站优先
#   注意：所有提示信息都写 stderr，避免污染 stdout 上的 JSON 输出
fetch() {
    _src="$1"
    _dst="${2:-}"
    case "$_src" in
        https://github.com/*|https://api.github.com/*|https://raw.githubusercontent.com/*) ;;
        *) fetch_once "$_src" "$_dst"; return $? ;;
    esac

    if [ -n "$MIRROR" ]; then
        _base="${MIRROR%/}"
        echo "→ 尝试加速站 ${_base}" >&2
        fetch_once "${_base}/${_src}" "$_dst" && return 0
        warn "加速站 ${_base} 下载失败，改为直连"
        fetch_once "$_src" "$_dst"
        return $?
    fi

    if [ "$NO_MIRROR" = 1 ]; then
        fetch_once "$_src" "$_dst"
        return $?
    fi

    if [ "$CN" = 1 ]; then
        for _base in $MIRRORS_AUTO; do
            echo "→ 尝试加速站 ${_base}" >&2
            fetch_once "${_base}/${_src}" "$_dst" && return 0
        done
        warn "加速站均不可用，改为直连"
        fetch_once "$_src" "$_dst"
        return $?
    fi

    fetch_once "$_src" "$_dst" && return 0
    for _base in $MIRRORS_AUTO; do
        echo "→ 直连失败，改用加速站 ${_base}" >&2
        fetch_once "${_base}/${_src}" "$_dst" && return 0
    done
    return 1
}

# ---------- 解析下载地址 ----------
if [ "$GITEE" = 1 ] && [ -z "$STATIC_BASE" ]; then
    STATIC_BASE="https://gitee.com/${GITEE_REPO}/raw/main"
fi

if [ -n "$STATIC_BASE" ]; then
    # 静态仓库模式：packages/latest 记录版本号，packages/<tag>/manifest 记录文件名
    echo "→ 查询静态仓库：${STATIC_BASE}"
    REL_TAG="$TAG"
    if [ "$REL_TAG" = "latest" ]; then
        REL_TAG="$(fetch "${STATIC_BASE}/packages/latest" 2>/dev/null | tr -d ' \t\r\n')"
        # 从 GitHub 导入的 Gitee 仓库默认分支可能是 master
        if [ -z "$REL_TAG" ] && [ "$GITEE" = 1 ]; then
            case "$STATIC_BASE" in
                */main) STATIC_BASE="${STATIC_BASE%main}master" ;;
            esac
            REL_TAG="$(fetch "${STATIC_BASE}/packages/latest" 2>/dev/null | tr -d ' \t\r\n')"
        fi
        [ -n "$REL_TAG" ] || die "无法从 ${STATIC_BASE}/packages/latest 获取最新版本（检查仓库、分支或 GITEE_REPO）"
    fi

    MANIFEST="$(fetch "${STATIC_BASE}/packages/${REL_TAG}/manifest" 2>/dev/null)" \
        || die "无法获取 ${REL_TAG} 的 manifest（该版本未发布到静态仓库？）"
    mget() {
        printf '%s\n' "$MANIFEST" | sed -n "s/^$1=//p" | head -n 1
    }
    _pkg_name="$(mget "$EXT")"
    [ -n "$_pkg_name" ] || die "${REL_TAG} 的 manifest 中没有 ${EXT} 安装包"
    PKG_URL="${STATIC_BASE}/packages/${REL_TAG}/${_pkg_name}"

    _key_name="$(mget key)"
    if [ -n "$_key_name" ]; then
        KEY_URL="${STATIC_BASE}/packages/${REL_TAG}/${_key_name}"
    else
        KEY_URL="${STATIC_BASE}/keys/${KEY_NAME}"
    fi
    SOURCE_LABEL="静态仓库"
else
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
    SOURCE_LABEL="GitHub Releases"
fi

echo "  包管理器：${MGR}（.${EXT}）"
echo "  来源：    ${SOURCE_LABEL}"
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
