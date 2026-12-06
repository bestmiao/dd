#!/bin/sh
# 一键 DD 重装系统：Alpine / Debian / Ubuntu
#
# 基于上游 bin456789/reinstall（GPL-3.0）：
#   https://github.com/bin456789/reinstall
# 本脚本不复制上游代码。运行时从上游下载 reinstall.sh（GitHub，失败则用国内镜像），
# 校验后调用它完成重装。重装逻辑、镜像下载、网络配置全部由上游脚本处理。
# 本脚本只做：选系统 → 确认 → 下载上游脚本 → 调用。
#
# 支持的目标系统：Alpine、Debian、Ubuntu（仅此三个）
# 许可证：本脚本（wrapper 部分）GPL-3.0，与上游保持一致。
#
# 警告：DD 会清除整块硬盘的全部数据（包括所有分区），执行前请备份！
# 本脚本用 POSIX sh 编写（不用 bash 专有语法），Alpine/Debian/Ubuntu 下都能直接跑。

VERSION="1.0.0"

UPSTREAM_GH="https://raw.githubusercontent.com/bin456789/reinstall/main/reinstall.sh"
UPSTREAM_CN="https://cnb.cool/bin456789/reinstall/-/git/raw/main/reinstall.sh"

WORKDIR="/root/.dd"

ALPINE_VERSIONS="3.22 3.23 3.24 3.25"
DEBIAN_VERSIONS="9 10 11 12 13"
UBUNTU_VERSIONS="18.04 20.04 22.04 24.04 26.04 26.10"

ALPINE_DEFAULT="3.25"
DEBIAN_DEFAULT="13"
UBUNTU_DEFAULT="24.04"

# 仅供测试：DD_FAKE_EUID 设为非 0 时模拟非 root；DD_UPSTREAM_URL 覆盖上游下载地址。
# 正常使用不要设置这两个变量。

die() {
    echo "错误：$*" >&2
    exit 1
}

info() {
    echo "== $*" >&2
}

warn() {
    echo "警告：$*" >&2
}

# ask <提示> <默认值>：打印提示，从 stdin 读一行，空输入返回默认值
# 读到 EOF（输入结束）时返回 1，调用方应据此取消
ask() {
    _prompt="$1"
    _def="$2"
    printf "%s" "$_prompt" >&2
    _ans=""
    if ! read -r _ans; then
        return 1
    fi
    [ -z "$_ans" ] && _ans="$_def"
    printf '%s' "$_ans"
    return 0
}

check_root() {
    _euid="${DD_FAKE_EUID:-$(id -u)}"
    [ "$_euid" = "0" ] || die "请用 root 运行本脚本。"
}

check_container() {
    if [ -f /.dockerenv ] || [ -d /proc/vz ]; then
        die "容器（Docker / LXC / OpenVZ）里不支持 DD 重装，请用实体机或 KVM/Xen 等虚拟机。"
    fi
    if [ -r /proc/1/cgroup ] && grep -qE 'docker|lxc|kubepods' /proc/1/cgroup 2>/dev/null; then
        die "容器（Docker / LXC）里不支持 DD 重装，请用实体机或 KVM/Xen 等虚拟机。"
    fi
}

# 确保 curl 或 wget 可用；没有就用系统包管理器装（脚本自身装依赖，一键命令本身不装依赖）
ensure_downloader() {
    command -v curl >/dev/null 2>&1 && return 0
    command -v wget >/dev/null 2>&1 && return 0
    info "正在安装 curl（脚本自身依赖）…"
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update -qq >/dev/null 2>&1 || true
        apt-get install -y -qq curl >/dev/null 2>&1
    elif command -v apk >/dev/null 2>&1; then
        apk add --no-cache curl >/dev/null 2>&1
    elif command -v yum >/dev/null 2>&1; then
        yum install -y -q curl >/dev/null 2>&1
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y -q curl >/dev/null 2>&1
    else
        die "找不到 curl/wget，也无法自动安装（无 apt/apk/yum/dnf），请先手动安装 curl。"
    fi
    command -v curl >/dev/null 2>&1 || die "curl 安装失败，请先手动安装 curl。"
}

# download <url> <file>：下载文件，成功返回 0
download() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --max-time 180 -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$2" "$1"
    else
        return 1
    fi
}

# http_ok <url>：HEAD 请求返回 200 则为真
http_ok() {
    if command -v curl >/dev/null 2>&1; then
        _code=$(curl -s -o /dev/null -w "%{http_code}" -I -L --max-time 20 "$1" 2>/dev/null)
        [ "$_code" = "200" ]
    elif command -v wget >/dev/null 2>&1; then
        wget -q --spider "$1" 2>/dev/null
    else
        return 1
    fi
}

is_supported_version() {
    _os="$1"
    _ver="$2"
    case "$_os" in
        alpine) _list="$ALPINE_VERSIONS" ;;
        debian) _list="$DEBIAN_VERSIONS" ;;
        ubuntu) _list="$UBUNTU_VERSIONS" ;;
        *) return 1 ;;
    esac
    case " $_list " in
        *" $_ver "*) return 0 ;;
        *) return 1 ;;
    esac
}

default_version() {
    case "$1" in
        alpine) printf '%s' "$ALPINE_DEFAULT" ;;
        debian) printf '%s' "$DEBIAN_DEFAULT" ;;
        ubuntu) printf '%s' "$UBUNTU_DEFAULT" ;;
    esac
}

arch() {
    uname -m 2>/dev/null || printf 'x86_64'
}

# image_url <os> <ver>：返回该系统/版本的上游安装镜像（或 netboot 内核）地址，仅用于 --dry-run 检查
image_url() {
    _os="$1"
    _ver="$2"
    case "$(arch)" in
        x86_64) _debarch="amd64"; _alp_arch="x86_64" ;;
        aarch64) _debarch="arm64"; _alp_arch="aarch64" ;;
        *) _debarch="amd64"; _alp_arch="x86_64" ;;
    esac
    case "$_os" in
        alpine)
            printf 'http://dl-cdn.alpinelinux.org/alpine/v%s/releases/%s/netboot/vmlinuz-virt' "$_ver" "$_alp_arch"
            ;;
        debian)
            case "$_ver" in
                9) _codename="stretch" ;;
                10) _codename="buster" ;;
                11) _codename="bullseye" ;;
                12) _codename="bookworm" ;;
                13) _codename="trixie" ;;
                *) return 1 ;;
            esac
            printf 'https://deb.debian.org/debian/dists/%s/main/installer-%s/current/images/netboot/debian-installer/%s/linux' "$_codename" "$_debarch" "$_debarch"
            ;;
        ubuntu)
            case "$_ver" in
                18.04) _codename="bionic" ;;
                20.04) _codename="focal" ;;
                22.04) _codename="jammy" ;;
                24.04) _codename="noble" ;;
                26.04) _codename="resolute" ;;
                26.10) _codename="stonking" ;;
                *) return 1 ;;
            esac
            printf 'https://cloud-images.ubuntu.com/releases/%s/release/ubuntu-%s-server-cloudimg-%s.img' "$_codename" "$_ver" "$_debarch"
            ;;
        *) return 1 ;;
    esac
}

menu_os() {
    echo "== 一键 DD 重装系统 =="
    echo "目标系统（只支持以下三个）："
    echo "  1) Alpine"
    echo "  2) Debian"
    echo "  3) Ubuntu"
    while :; do
        if ! _ans=$(ask "请选择 [1-3]: " ""); then
            die "输入结束，已取消。"
        fi
        case "$_ans" in
            1|alpine|Alpine) OS="alpine"; return 0 ;;
            2|debian|Debian) OS="debian"; return 0 ;;
            3|ubuntu|Ubuntu) OS="ubuntu"; return 0 ;;
            *) echo "输入无效，请输入 1、2 或 3。" >&2 ;;
        esac
    done
}

menu_version() {
    case "$1" in
        alpine) _def="$ALPINE_DEFAULT"; _opts="3.22 / 3.23 / 3.24 / 3.25" ;;
        debian) _def="$DEBIAN_DEFAULT"; _opts="12 / 13" ;;
        ubuntu) _def="$UBUNTU_DEFAULT"; _opts="22.04 / 24.04" ;;
    esac
    if ! _ans=$(ask "版本 [$_opts，直接回车用默认 $_def]: " "$_def"); then
        die "输入结束，已取消。"
    fi
    if is_supported_version "$1" "$_ans"; then
        VER="$_ans"
    else
        die "不支持的版本：$1 $_ans（支持：alpine $ALPINE_VERSIONS；debian $DEBIAN_VERSIONS；ubuntu $UBUNTU_VERSIONS）"
    fi
}

confirm() {
    echo ""
    echo "========== 确认重装 =========="
    echo "目标系统：$OS $VER"
    echo "架构：$(arch)"
    echo "主机名：$(hostname 2>/dev/null || echo 未知)"
    echo ""
    echo "警告：重装会清除整块硬盘的全部数据（包括所有分区）！"
    echo "root 密码：安装时由上游脚本提示输入，留空则随机生成（重装脚本会显示）。"
    echo "取消重装：重启前运行 bash $WORKDIR/reinstall.sh reset"
    echo ""
    if [ "$YES" = "1" ]; then
        echo "已用 --yes 跳过确认。"
        return 0
    fi
    if ! _ans=$(ask "确认重装请输入 YES（其他输入取消）: " ""); then
        die "已取消。"
    fi
    [ "$_ans" = "YES" ] || die "已取消。"
}

download_upstream() {
    mkdir -p "$WORKDIR" || die "无法创建目录 $WORKDIR"
    _target="$WORKDIR/reinstall.sh"
    if [ -n "${DD_UPSTREAM_URL:-}" ]; then
        _urls="$DD_UPSTREAM_URL"
    else
        _urls="$UPSTREAM_GH $UPSTREAM_CN"
    fi
    for _url in $_urls; do
        info "正在下载上游脚本：$_url"
        if download "$_url" "$_target.tmp"; then
            if [ -s "$_target.tmp" ] && grep -q "SCRIPT_VERSION=" "$_target.tmp" && grep -q "verify_os_name" "$_target.tmp"; then
                mv "$_target.tmp" "$_target"
                chmod +x "$_target"
                REINSTALL_SH="$_target"
                return 0
            fi
            warn "下载的文件校验失败，换下一个源。"
            rm -f "$_target.tmp"
        else
            warn "下载失败，换下一个源。"
        fi
    done
    die "上游脚本下载失败，请检查网络后重试。"
}

dry_run() {
    info "检查模式（不会下载完整脚本，不会重装）"
    echo "目标系统：$OS $VER"
    echo "架构：$(arch)"
    _u=$(image_url "$OS" "$VER") || die "无法解析镜像地址：$OS $VER"
    echo "镜像地址：$_u"
    if http_ok "$_u"; then
        echo "镜像地址可达：OK"
    else
        die "镜像地址不可达：$_u"
    fi
    if http_ok "$UPSTREAM_GH"; then
        echo "上游脚本（GitHub）可达：OK"
    elif http_ok "$UPSTREAM_CN"; then
        echo "上游脚本（GitHub）不可达，国内镜像可达：OK"
    else
        die "上游脚本两个源都不可达。"
    fi
    echo "检查通过：参数有效，镜像和上游脚本均可达。"
}

usage() {
    cat <<EOF
一键 DD 重装系统 v$VERSION
用法：
  一键 DD 重装系统（Alpine / Debian / Ubuntu）
  交互菜单：  bash install-dd.sh
  命令行：    bash install-dd.sh <系统> [版本] [选项]
              bash install-dd.sh --os debian --version 13

  系统：      alpine | debian | ubuntu（仅支持这三个）
  版本：      不填则用默认（最新稳定版）
              alpine 默认 $ALPINE_DEFAULT（可选 $ALPINE_VERSIONS）
              debian 默认 $DEBIAN_DEFAULT（可选 $DEBIAN_VERSIONS）
              ubuntu 默认 $UBUNTU_DEFAULT（可选 $UBUNTU_VERSIONS）

  选项：
    --os 系统            目标系统：alpine / debian / ubuntu
    --version 版本       目标版本（见上）
    --password 密码      设置 root 密码（不填则由上游脚本提示，留空随机生成）
    --ssh-key 公钥       设置 SSH 登录公钥（用公钥时密码为空）
    --ssh-port 端口      修改 SSH 端口（默认 22）
    --yes                跳过确认（非交互使用时必须加，否则会取消）
    --dry-run / --check  只检查参数和镜像地址是否可达，不下载、不重装
    --upstream-url 地址  高级：指定上游 reinstall.sh 的下载地址（默认 GitHub，失败用国内镜像）
    -h / --help          显示本帮助

  例子：
    bash install-dd.sh debian 13
    bash install-dd.sh ubuntu 24.04 --password 'MyPass123'
    bash install-dd.sh alpine --dry-run

  警告：DD 会清除整块硬盘的全部数据，执行前请备份！
  取消重装：重启前运行 bash $WORKDIR/reinstall.sh reset
  上游项目：https://github.com/bin456789/reinstall（GPL-3.0）
EOF
}

OS=""
VER=""
PASSWORD=""
SSH_KEY=""
SSH_PORT=""
DRY_RUN=0
YES=0
INTERACTIVE=0
REINSTALL_SH=""

while [ $# -gt 0 ]; do
    case "$1" in
        --os) OS="$2"; shift 2 ;;
        --os=*) OS="${1#--os=}"; shift ;;
        --version) VER="$2"; shift 2 ;;
        --version=*) VER="${1#--version=}"; shift ;;
        --password) PASSWORD="$2"; shift 2 ;;
        --password=*) PASSWORD="${1#--password=}"; shift ;;
        --ssh-key) SSH_KEY="$2"; shift 2 ;;
        --ssh-key=*) SSH_KEY="${1#--ssh-key=}"; shift ;;
        --ssh-port) SSH_PORT="$2"; shift 2 ;;
        --ssh-port=*) SSH_PORT="${1#--ssh-port=}"; shift ;;
        --upstream-url) DD_UPSTREAM_URL="$2"; shift 2 ;;
        --upstream-url=*) DD_UPSTREAM_URL="${1#--upstream-url=}"; shift ;;
        --dry-run|--check) DRY_RUN=1; shift ;;
        --yes) YES=1; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift ;;
        -*) die "未知参数：$1（用 --help 查看用法）" ;;
        *)
            if [ -z "$OS" ]; then
                OS="$1"
            elif [ -z "$VER" ]; then
                VER="$1"
            else
                die "多余参数：$1（用 --help 查看用法）"
            fi
            shift
            ;;
    esac
done

# 系统名统一小写
OS=$(printf '%s' "$OS" | tr 'A-Z' 'a-z')

# 检查模式不要求 root（只读检查）；真正重装必须 root
if [ "$DRY_RUN" = "0" ]; then
    check_root
    check_container
fi
ensure_downloader

if [ -z "$OS" ]; then
    INTERACTIVE=1
    menu_os
fi
case "$OS" in
    alpine|debian|ubuntu) ;;
    *) die "不支持的系统：$OS（只支持 alpine / debian / ubuntu）" ;;
esac

if [ -z "$VER" ]; then
    if [ "$INTERACTIVE" = "1" ]; then
        menu_version "$OS"
    else
        VER=$(default_version "$OS")
    fi
fi
is_supported_version "$OS" "$VER" || die "不支持的版本：$OS $VER（支持：alpine $ALPINE_VERSIONS；debian $DEBIAN_VERSIONS；ubuntu $UBUNTU_VERSIONS）"

if [ "$DRY_RUN" = "1" ]; then
    dry_run
    exit 0
fi

confirm
download_upstream

# 透传给上游的参数
set -- "$OS" "$VER"
[ -n "$PASSWORD" ] && set -- "$@" --password "$PASSWORD"
[ -n "$SSH_KEY" ] && set -- "$@" --ssh-key "$SSH_KEY"
[ -n "$SSH_PORT" ] && set -- "$@" --ssh-port "$SSH_PORT"

info "正在调用上游重装脚本：sh $REINSTALL_SH $*"
# 用 sh 调用，让上游自己处理没装 bash 的情况（Alpine 下它会自动 apk add bash 再重进）
sh "$REINSTALL_SH" "$@"
_rc=$?
if [ "$_rc" -ne 0 ]; then
    die "上游脚本退出（代码 $_rc），未设置重装。请检查上面的报错。"
fi

echo ""
echo "========== 已设置重装 =========="
echo "目标系统：$OS $VER"
echo "上游脚本已设置好下次启动项。接下来："
echo "  1) 重启机器：reboot"
echo "  2) 重启后自动开始安装，约几分钟到十几分钟。"
echo "  3) 安装完成后用 root 登录 SSH（密码是上面重装脚本显示的那个）。"
echo "取消重装（重启前有效）：bash $WORKDIR/reinstall.sh reset"
echo "安装进度：安装期间可用 SSH 连入查看日志，或用商家后台 VNC 查看。"
