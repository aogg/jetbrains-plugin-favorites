#!/usr/bin/env bash
# lib/env.sh —— 全局常量、路径、基础工具函数
# 用法：入口脚本先 `set -euo pipefail` 再 `source lib/env.sh`；本文件自身不开启 set，被 source 时只定义变量与函数。
# 兼容性：macOS 自带 bash 3.2（禁用关联数组 / mapfile / ${var,,} / GNU 专有参数）。

# ////////////////  常量  start  //////////////////

# 远程 SSH 非交互 PATH 只有 /usr/bin:/bin:/usr/sbin:/sbin，必须显式补齐（peekaboo 在 node 目录下）
export PATH="/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

# 中文断言、AX 文本、XML 解析都依赖 UTF-8 locale；SSH 非交互默认 C locale 会让 python3 open() 退化成 ASCII
export LANG="${LANG:-en_US.UTF-8}"
# LC_ALL 只在系统确实装了对应 UTF-8 locale 时才设置，避免「cannot change locale」噪声把日志淹掉
if [ -z "${LC_ALL:-}" ]; then
    if locale -a 2>/dev/null | grep -qix 'en_US\.UTF-8'; then
        export LC_ALL="en_US.UTF-8"
    elif locale -a 2>/dev/null | grep -qix 'C\.utf8'; then
        export LC_ALL="C.UTF-8"
    fi
fi
# python3 的 stdin/stdout 编码固定 UTF-8（避免 C locale 下打印中文报错）
export PYTHONIOENCODING="utf-8"

# 套件根目录（tests/Peekaboo）：本文件位于 <root>/lib/env.sh
PK_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PK_LIB="$PK_ROOT/lib"
PK_TESTS="$PK_ROOT/tests"
ARTIFACTS_DIR="$PK_ROOT/artifacts"
EVIDENCE_ROOT="$PK_ROOT/evidence"

# 目标机与 IDE 环境（可通过环境变量覆盖，便于在别的机器上复跑）
TARGET_HOST="${TARGET_HOST:-gs-mac}"
PEEKABOO_BIN="${PEEKABOO_BIN:-/usr/local/node-v22.21.1/bin/peekaboo}"
IDE_APP="${IDE_APP:-/Applications/PhpStorm.app}"
IDE_NAME="${IDE_NAME:-PhpStorm}"
IDE_PROC_NAME="${IDE_PROC_NAME:-phpstorm}"
IDE_BUNDLE_ID="${IDE_BUNDLE_ID:-com.jetbrains.PhpStorm}"
IDE_CFG="${IDE_CFG:-$HOME/Library/Application Support/JetBrains/PhpStorm2026.3}"
IDE_LOG="${IDE_LOG:-$HOME/Library/Logs/JetBrains/PhpStorm2026.3/idea.log}"
IDE_PLUGINS_DIR="$IDE_CFG/plugins"
# 插件安装目录名：文件系统兜底装成 plugins/favorites；GUI（从磁盘安装）装成 zip 顶层目录名
# （实测 2026.3 上是 plugins/jetbrains-plugin-favorites）。两个名字都要认，否则断言会误判「未安装」。
PLUGIN_DIR_NAMES="${PLUGIN_DIR_NAMES:-}"   # 留空则用 "${PLUGIN_NAME} jetbrains-plugin-favorites"

# 返回实际存在的插件目录（都不存在时返回默认路径，供断言报错用）
ide_plugin_dir() {
    local n names
    names="${PLUGIN_DIR_NAMES:-$PLUGIN_NAME jetbrains-plugin-favorites}"
    for n in $names; do
        if [ -d "$IDE_PLUGINS_DIR/$n" ]; then
            printf '%s' "$IDE_PLUGINS_DIR/$n"
            return 0
        fi
    done
    printf '%s' "$IDE_PLUGINS_DIR/$PLUGIN_NAME"
}

# 返回已安装插件里的 instrumented jar（找不到输出空）
ide_plugin_jar() {
    local d
    d="$(ide_plugin_dir)"
    ls "$d"/lib/instrumented-*.jar 2>/dev/null | head -n 1
}

# 插件身份与版本（版本号必须与 build.gradle.kts / plugin.xml 一致，env_check.sh 会交叉校验）
PLUGIN_ID="${PLUGIN_ID:-com.aogg.favorites}"
PLUGIN_NAME="${PLUGIN_NAME:-favorites}"
PLUGIN_VERSION="${PLUGIN_VERSION:-1.8.9}"
PLUGIN_ZIP="${PLUGIN_ZIP:-}"          # 显式指定待装 zip；留空则由 env_resolve_zip 自动探测
PLUGIN_ZIP_GLOB="${PLUGIN_ZIP_GLOB:-jetbrains-plugin-favorites-*.zip}"

# 测试项目与持久化文件位置（与 PLAN 2.4 / 附录 A.1 一致）
PROJ="${PROJ:-$HOME/PhpstormProjects/FavoritesE2E}"
SRC_PROJ="${SRC_PROJ:-$HOME/PhpstormProjects/SharedSrc}"
PROJ_IDEA_DIR="$PROJ/.idea"
PROJ_XML="$PROJ_IDEA_DIR/favorites.xml"
PROJ_RULES_XML="$PROJ_IDEA_DIR/favorites.rules.xml"
GLOBAL_XML="$IDE_CFG/options/favorites.global.xml"
SHARED_XML="$IDE_CFG/options/favorites.shared.xml"
SHARED_REFS_XML="$IDE_CFG/options/favorites.shared.refs.xml"

# ////////////////  GUI 会话执行（2026-12-02 实测新增）  start  //////////////////
# 背景：SSH 进程启动的 peekaboo 本地运行时拿不到 Screen Recording（TCC 只对 GUI 登录会话内的进程授权），
#       表现为「截图是壁纸 / 元素级点击失败 / 部分合成按键不生效」。把命令放进 GUI 会话的 Terminal 后
#       `peekaboo permissions status --no-remote` 三项权限全 Granted。
# 约定：run_in_terminal.sh 生成启动器时注入 PK_GUI_SESSION=1 / PK_LOCAL_RUNTIME=1 / PK_SR=1；
#       直接 SSH 跑（老方式）时三者默认 0，自动降级为「无截图 + 坐标点击」。
PK_GUI_SESSION="${PK_GUI_SESSION:-0}"                    # 1=由 GUI 会话的 Terminal 执行
PK_LOCAL_RUNTIME="${PK_LOCAL_RUNTIME:-$PK_GUI_SESSION}"  # 1=peekaboo 强制本地运行时（--no-remote）
PK_SR="${PK_SR:-$PK_GUI_SESSION}"                        # 1=Screen Recording 可用（截图/元素点击）
PK_SEE_SHOT="${PK_SEE_SHOT:-$PK_SR}"                     # 1=pk_see 顺带落窗口截图到用例证据目录
PK_SEE_SHOT_MAX="${PK_SEE_SHOT_MAX:-12}"                 # 每个用例最多自动落多少张 see 截图
PK_ACT_TIMEOUT="${PK_ACT_TIMEOUT:-20}"                   # 单个 AppleScript 动作（按键/菜单）超时
# ////////////////  GUI 会话执行  end  //////////////////

# 每次运行一个 run-id（UTC 时间戳）；可用 PK_RUN_ID / PK_EVIDENCE_DIR 覆盖以便复跑同一目录
RUN_ID="${PK_RUN_ID:-$(date -u +%Y%m%dT%H%M%SZ)}"
EVIDENCE_DIR="${PK_EVIDENCE_DIR:-$EVIDENCE_ROOT/$RUN_ID}"
RESULTS_TSV="$EVIDENCE_DIR/results.tsv"

# 超时与重试（单位：秒；PLAN 4.2 的默认值）
T_IDE_START="${T_IDE_START:-180}"
T_IDE_QUIT_GRACE="${T_IDE_QUIT_GRACE:-20}"   # 优雅退出只等这么久，超时立即 TERM（实测 quit 常常不返回）
T_IDE_READY="${T_IDE_READY:-120}"
T_TREE_REFRESH="${T_TREE_REFRESH:-15}"
T_XML="${T_XML:-10}"
T_UI="${T_UI:-15}"
T_DIALOG="${T_DIALOG:-3}"
T_POLL="${T_POLL:-0.5}"               # 轮询间隔（PLAN 4.2：只允许 0.2~1s 稳定间隔，禁止裸 sleep 当等待）
T_SETTLE="${T_SETTLE:-0.8}"           # 动作后稳定间隔（0.5~1s）
PK_TIMEOUT="${PK_TIMEOUT:-25}"        # 单次 peekaboo 调用超时（模态弹窗下 AX 会阻塞，超时不能太长）
RETRY_MAX="${RETRY_MAX:-2}"           # 单步骤重试上限（≤2，即最多尝试 3 次）

# 界面文案候选（中文优先，英文兜底；所有匹配都走正则集合，不硬编码单一语言）
RX_FAVORITES="${RX_FAVORITES:-收藏|Favorites|收藏夹}"
# 实测修订：作用域根节点文案是「项目收藏 (N)」「规则匹配 (N 规则/M 条)」。
# 早先 RX_PROJECT_SCOPE 含裸「项目」、RX_RULES_ROOT 含裸「规则」，会误命中主工具栏
# 「项目: FavoritesE2E，菜单」和工具窗口按钮「新建规则」，导致根节点断言假通过、
# 关闭工具窗口后的「节点消失」断言假失败。这里收紧为完整节点名。
RX_PROJECT_SCOPE="${RX_PROJECT_SCOPE:-项目收藏|Project Favorites|Project 收藏}"
RX_GLOBAL_SCOPE="${RX_GLOBAL_SCOPE:-全局收藏|Global Favorites|Global}"
RX_SHARED_SCOPE="${RX_SHARED_SCOPE:-共享收藏|Shared Favorites|Shared}"
RX_RULES_ROOT="${RX_RULES_ROOT:-规则匹配|Rules? Match|Rule Match}"
RX_PLUGINS="${RX_PLUGINS:-插件|Plugins}"
RX_SETTINGS="${RX_SETTINGS:-设置|Settings}"
RX_OK="${RX_OK:-确定|OK|是|Yes|确认}"
RX_CANCEL="${RX_CANCEL:-取消|Cancel}"
RX_TRUST="${RX_TRUST:-信任|Trust}"
RX_RESTART="${RX_RESTART:-重启|Restart}"
RX_INSTALL_DISK="${RX_INSTALL_DISK:-从磁盘安装|Install Plugin from Disk|Install from Disk}"
RX_HIDE_TOOLWIN="${RX_HIDE_TOOLWIN:-隐藏所有工具窗口|Hide All Tool Windows}"

# 日志异常关键字（PLAN 附录 A.2：命中必须为 0）
LOG_FATAL_PATTERNS="PluginException|NoSuchMethodError|AbstractMethodError|NoClassDefFoundError|IncompatibleClassChangeError|is not compatible"

# ////////////////  常量  end  //////////////////


# ////////////////  基础工具函数  start  //////////////////

# 打印信息日志（带时间戳，便于和 evidence 时间线对齐）
pk_log() {
    printf '[%s] [INFO ] %s\n' "$(date -u +%H:%M:%SZ)" "$*" >&2
}

# 打印警告日志
pk_warn() {
    printf '[%s] [WARN ] %s\n' "$(date -u +%H:%M:%SZ)" "$*" >&2
}

# 打印错误日志
pk_err() {
    printf '[%s] [ERROR] %s\n' "$(date -u +%H:%M:%SZ)" "$*" >&2
}

# 致命错误：打印后立即退出（仅用于环境级不可继续的错误）
fatal() {
    pk_err "FATAL: $*"
    exit 1
}

# 校验命令存在（缺失即致命，绝不静默跳过）
need_cmd() {
    command -v "$1" >/dev/null 2>&1 || fatal "缺少命令: $1"
}

# 判断命令是否存在（不退出）
have_cmd() {
    command -v "$1" >/dev/null 2>&1
}

# 确保目录存在
ensure_dir() {
    [ -d "$1" ] || mkdir -p "$1"
}

# 毫秒级睡眠（macOS sleep 支持小数秒）
sleep_s() {
    sleep "${1:-0.5}" 2>/dev/null || sleep 1
}

# 带超时执行命令：macOS 无 GNU timeout，用「后台 + 轮询 + 逐级 kill」实现
# 用法：with_timeout <秒> <命令...>
with_timeout() {
    local secs="$1"
    shift
    local pid rc i
    "$@" &
    pid=$!
    i=0
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$i" -ge "$secs" ]; then
            kill -TERM "$pid" 2>/dev/null || true
            sleep 1
            kill -KILL "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
            pk_warn "命令超时(${secs}s): $*"
            return 124
        fi
        sleep 1
        i=$((i + 1))
    done
    wait "$pid"
    rc=$?
    return $rc
}

# 重试执行命令：<尝试次数> <命令...>；每次失败间隔 1s
# 用法：retry_cmd 2 some_func arg1 arg2
retry_cmd() {
    local tries="$1"
    shift
    local n rc
    n=0
    while true; do
        n=$((n + 1))
        if "$@"; then
            return 0
        fi
        rc=$?
        if [ "$n" -ge "$tries" ]; then
            pk_warn "重试耗尽(${n} 次): $*"
            return $rc
        fi
        pk_warn "第 ${n} 次失败，1s 后重试: $*"
        sleep 1
    done
}

# 解析待安装的插件 zip：显式 > artifacts/ > 部署根 artifacts/ > 仓库 distributions/ > build/distributions/ > ~/Downloads
# 结果写入全局变量 PLUGIN_ZIP，找不到时返回 1
# 说明（实测修订）：gs-mac 上按 README/PLAN 的部署方式，zip 放在 ~/favorites-e2e/artifacts/
# （即 PK_ROOT/../../artifacts，PK_ROOT=~/favorites-e2e/tests/Peekaboo），不是套件内的 artifacts/，
# 因此两个位置都要找，否则 env_check 会在 ENV-02 误报「缺少待装 zip」。
env_resolve_zip() {
    local candidate
    if [ -n "${PLUGIN_ZIP:-}" ] && [ -f "$PLUGIN_ZIP" ]; then
        return 0
    fi
    # artifacts/ 与仓库 distributions/ 都按版本号优先，避免拿到旧版本 zip
    for candidate in \
        "$ARTIFACTS_DIR/jetbrains-plugin-favorites-$PLUGIN_VERSION.zip" \
        "$PK_ROOT/../../artifacts/jetbrains-plugin-favorites-$PLUGIN_VERSION.zip" \
        "$PK_ROOT/../../distributions/jetbrains-plugin-favorites-$PLUGIN_VERSION.zip" \
        "$PK_ROOT/../../build/distributions/jetbrains-plugin-favorites-$PLUGIN_VERSION.zip" \
        "$HOME/Downloads/jetbrains-plugin-favorites-$PLUGIN_VERSION.zip"
    do
        if [ -f "$candidate" ]; then
            PLUGIN_ZIP="$(cd "$(dirname "$candidate")" && pwd)/$(basename "$candidate")"
            return 0
        fi
    done
    # 再退回「目录里最新的任意版本 zip」（只在上面全部未命中时）
    for candidate in "$ARTIFACTS_DIR" "$PK_ROOT/../../artifacts" "$PK_ROOT/../../distributions" "$PK_ROOT/../../build/distributions" "$HOME/Downloads"; do
        [ -d "$candidate" ] || continue
        local newest
        newest="$(ls -t "$candidate"/$PLUGIN_ZIP_GLOB 2>/dev/null | head -n 1 || true)"
        if [ -n "$newest" ]; then
            PLUGIN_ZIP="$newest"
            pk_warn "未找到 $PLUGIN_VERSION 版本 zip，退回最新产物: $newest"
            return 0
        fi
    done
    PLUGIN_ZIP=""
    return 1
}

# IDE 主进程 pid 列表（换行分隔；未运行输出为空）
ide_pids() {
    pgrep -f "$IDE_APP/Contents/MacOS/$IDE_PROC_NAME" 2>/dev/null || true
}

# 输出插件 zip 的校验信息（大小 / sha256 / 外层 plugin.xml / 内层 lib/*.jar 里的 plugin.xml）
# 用法：env_zip_report <zip路径>
# 输出 key=value 行：zip_path / zip_size / zip_sha256 / inner_jar / version / since_build / until_build
env_zip_report() {
    local zip="$1"
    [ -f "$zip" ] || {
        pk_err "zip 不存在: $zip"
        return 1
    }
    printf 'zip_path=%s\n' "$zip"
    printf 'zip_size=%s\n' "$(wc -c <"$zip" | tr -d ' ')"
    printf 'zip_sha256=%s\n' "$(shasum -a 256 "$zip" 2>/dev/null | awk '{print $1}')"
    python3 - "$zip" <<'PY'
import io
import re
import sys
import zipfile
import xml.etree.ElementTree as ET

path = sys.argv[1]


def plugin_xml_from(data):
    """从 zip 字节里解析 META-INF/plugin.xml 的 version/idea-version"""
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        if 'META-INF/plugin.xml' not in z.namelist():
            return None
        root = ET.fromstring(z.read('META-INF/plugin.xml'))
    version = (root.findtext('version') or '').strip()
    iv = root.find('idea-version')
    since = iv.get('since-build', '') if iv is not None else ''
    until = iv.get('until-build', '') if iv is not None else ''
    return version, since, until


with zipfile.ZipFile(path) as z:
    names = z.namelist()
    inner = None
    # Gradle buildPlugin 产物带顶层目录（jetbrains-plugin-favorites/lib/…），也要兼容无前缀布局
    candidates = [n for n in names if re.search(r'(^|/)lib/[^/]*\.jar$', n)]
    # 优先 instrumented jar（buildPlugin 主产物）
    for n in candidates:
        if 'instrumented' in n:
            inner = n
            break
    if inner is None and candidates:
        inner = candidates[0]
    result = None
    if inner is not None:
        result = plugin_xml_from(z.read(inner))
    elif any(n.endswith('META-INF/plugin.xml') for n in names):
        outer = [n for n in names if n.endswith('META-INF/plugin.xml')][0]
        result = plugin_xml_from(z.read(outer))
    print('inner_jar=%s' % (inner or ''))
    if result is None:
        print('version=')
        print('since_build=')
        print('until_build=')
        print('zip_plugin_xml=missing')
        sys.exit(4)
    print('version=%s' % result[0])
    print('since_build=%s' % result[1])
    print('until_build=%s' % result[2])
    print('zip_plugin_xml=ok')
PY
}

# IDE 是否在运行（0=在跑，1=没跑）
ide_running() {
    [ -n "$(ide_pids)" ]
}

# 校验运行环境关键项（入口脚本调用；缺 peekaboo 直接致命）
env_require_tools() {
    need_cmd python3
    need_cmd osascript
    need_cmd pbcopy
    need_cmd pgrep
    if [ ! -x "$PEEKABOO_BIN" ]; then
        fatal "PEEKABOO_BIN 不可执行: ${PEEKABOO_BIN}（PATH=${PATH}）"
    fi
}

# ////////////////  基础工具函数  end  //////////////////
