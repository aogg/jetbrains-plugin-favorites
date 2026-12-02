#!/usr/bin/env bash
# env_check.sh —— 环境自检（PLAN 2.7 / ENV-01 ~ ENV-04）
# 产出 evidence/<run-id>/00-env/ 下 6 个文件：
#   env.txt / peekaboo.txt / phpstorm.json / paths.txt / zip.txt / gui.txt
# 退出码：0=全部满足；1=有阻塞项（缺 peekaboo / 缺可装 zip / 版本不兼容 / 无 GUI 会话）；
#         2=有降级项（如 Screen Recording 未授予，主流程可继续但视觉类用例跳过）。
# 只读：本脚本不安装插件、不启动/关闭 IDE、不点击任何界面。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/env.sh
. "$SCRIPT_DIR/lib/env.sh"
. "$SCRIPT_DIR/lib/os.sh"
. "$SCRIPT_DIR/lib/pk.sh"
. "$SCRIPT_DIR/lib/ax.sh"
. "$SCRIPT_DIR/lib/xml.sh"
. "$SCRIPT_DIR/lib/assert.sh"
. "$SCRIPT_DIR/lib/evidence.sh"

BLOCKERS=0
DEGRADES=0

# 记录阻塞项（同时打印与写 env.txt）
blocker() {
    printf '[BLOCK] %s\n' "$*"
    printf '[BLOCK] %s\n' "$*" >>"$ENV_DIR/env.txt"
    BLOCKERS=$((BLOCKERS + 1))
}

# 记录降级项（可继续，但相关用例将跳过）
degrade() {
    printf '[DEGRADE] %s\n' "$*"
    printf '[DEGRADE] %s\n' "$*" >>"$ENV_DIR/env.txt"
    DEGRADES=$((DEGRADES + 1))
}

run_begin
ENV_DIR="$EVIDENCE_DIR/00-env"
ensure_dir "$ENV_DIR"

pk_log "===== 环境自检开始 (run-id=$RUN_ID) ====="

# ////////////////  env.txt  start  //////////////////
{
    echo "# 环境基线（ENV-01）"
    echo "run_id=$RUN_ID"
    echo "collected_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "sw_vers=$(sw_vers -productVersion 2>/dev/null)"
    echo "sw_build=$(sw_vers -buildVersion 2>/dev/null)"
    echo "arch=$(uname -m 2>/dev/null)"
    echo "hostname=$(hostname 2>/dev/null)"
    echo "whoami=$(whoami 2>/dev/null)"
    echo "console_user=$(stat -f%Su /dev/console 2>/dev/null)"
    echo "node=$(command -v node 2>/dev/null):$(node -v 2>/dev/null)"
    echo "npm=$(npm -v 2>/dev/null)"
    echo "python3=$(command -v python3 2>/dev/null):$(python3 -V 2>&1 | head -n 1)"
    echo "bash=$BASH_VERSION"
    echo "peekaboo_bin=$PEEKABOO_BIN"
    echo "peekaboo_version=$(pk_version || echo MISSING)"
    echo "launchctl_managername=$(launchctl managername 2>/dev/null || echo unknown)"
    echo ""
    echo "# 电源/息屏（ENV-04）"
    pmset -g 2>/dev/null | grep -E "displaysleep|disksleep|sleep" | head -n 6
    echo ""
    echo "# 需要人工确认的降级项会以 [DEGRADE] 前缀记录在下方"
} >"$ENV_DIR/env.txt" 2>&1 || true
# ////////////////  env.txt  end  //////////////////


# ////////////////  peekaboo.txt  start  //////////////////
{
    echo "# peekaboo 可执行性与权限（ENV-03）"
    echo "PATH=$PATH"
    echo "command_v_peekaboo=$(command -v peekaboo 2>/dev/null || echo MISSING)"
    echo "PEEKABOO_BIN=$PEEKABOO_BIN"
    echo "executable=$([ -x "$PEEKABOO_BIN" ] && echo yes || echo no)"
    echo ""
    echo "## peekaboo --version"
    with_timeout 20 "$PEEKABOO_BIN" --version 2>&1 | head -n 3 || true
    echo ""
    echo "## peekaboo bridge status"
    with_timeout 30 "$PEEKABOO_BIN" bridge status 2>&1 | head -n 20 || true
    echo ""
    echo "## peekaboo permissions status --json"
    with_timeout 30 "$PEEKABOO_BIN" permissions status --json 2>&1 || true
} >"$ENV_DIR/peekaboo.txt" 2>&1 || true

pk_permissions_json "$ENV_DIR/00-permissions.json" >/dev/null 2>&1 || true
PERM_SUMMARY="$(pk_permissions_summary "$ENV_DIR/00-permissions.json" 2>/dev/null || echo "AX_GRANTED=unknown SR_GRANTED=unknown")"
echo "permissions_summary=$PERM_SUMMARY" >>"$ENV_DIR/peekaboo.txt"
# ////////////////  peekaboo.txt  end  //////////////////


# ////////////////  phpstorm.json  start  //////////////////
ENV_DIR="$ENV_DIR" IDE_APP="$IDE_APP" python3 - >"$ENV_DIR/phpstorm.json" <<'PY' 2>&1 || true
import json
import os

app = os.environ.get('IDE_APP', '/Applications/PhpStorm.app')
info = {}
info_path = ''
for cand in [os.path.join(app, 'Contents/Resources/product-info.json'),
             os.path.join(app, 'Contents/product-info.json')]:
    if os.path.isfile(cand):
        try:
            with open(cand, encoding='utf-8') as fh:
                info = json.load(fh)
        except Exception as exc:  # 解析失败也要留下原因
            info = {'parse_error': str(exc)}
        info_path = cand
        break
# 只保留判定需要的字段（product-info.json 本体较大，不整份落盘）
print(json.dumps({
    'app_path': app,
    'app_exists': os.path.isdir(app),
    'product_info_path': info_path,
    'name': info.get('name'),
    'version': info.get('version'),
    'buildNumber': info.get('buildNumber'),
    'dataDirectoryName': info.get('dataDirectoryName'),
    'productCode': info.get('productCode'),
    'buildDate': info.get('buildDate'),
    'parse_error': info.get('parse_error'),
}, ensure_ascii=False, indent=1))
PY
# ////////////////  phpstorm.json  end  //////////////////


# ////////////////  paths.txt  start  //////////////////
{
    echo "# IDE 目录与文件（ENV-01 / ENV-04）"
    echo "IDE_APP=$IDE_APP exists=$([ -d "$IDE_APP" ] && echo yes || echo no)"
    echo "IDE_CFG=$IDE_CFG exists=$([ -d "$IDE_CFG" ] && echo yes || echo no)"
    echo "IDE_PLUGINS_DIR=$IDE_PLUGINS_DIR exists=$([ -d "$IDE_PLUGINS_DIR" ] && echo yes || echo no)"
    echo "IDE_LOG=$IDE_LOG exists=$([ -f "$IDE_LOG" ] && echo yes || echo no)"
    if [ -f "$IDE_LOG" ]; then
        echo "IDE_LOG_SIZE=$(wc -c <"$IDE_LOG" | tr -d ' ')"
        echo "IDE_LOG_MTIME=$(stat -f '%Sm' -t '%Y-%m-%dT%H:%M:%S' "$IDE_LOG" 2>/dev/null)"
    fi
    echo "PROJ=$PROJ exists=$([ -d "$PROJ" ] && echo yes || echo no) writable=$([ -w "$PROJ" ] && echo yes || echo no)"
    echo "PROJ_XML=$PROJ_XML exists=$([ -f "$PROJ_XML" ] && echo yes || echo no)"
    echo "SRC_PROJ=$SRC_PROJ exists=$([ -d "$SRC_PROJ" ] && echo yes || echo no)"
    echo "GLOBAL_XML=$GLOBAL_XML exists=$([ -f "$GLOBAL_XML" ] && echo yes || echo no)"
    echo "SHARED_XML=$SHARED_XML exists=$([ -f "$SHARED_XML" ] && echo yes || echo no)"
    echo "SHARED_REFS_XML=$SHARED_REFS_XML exists=$([ -f "$SHARED_REFS_XML" ] && echo yes || echo no)"
    echo ""
    echo "## plugins 目录内容"
    if [ -d "$IDE_PLUGINS_DIR" ]; then
        ls -la "$IDE_PLUGINS_DIR" 2>/dev/null | head -n 30
    else
        echo "(不存在)"
    fi
    echo ""
    echo "## 环境变量"
    env | grep -E "^(JAVA_HOME|LANG|LC_ALL|PYTHONIOENCODING)=" || true
} >"$ENV_DIR/paths.txt" 2>&1 || true
# ////////////////  paths.txt  end  //////////////////


# ////////////////  zip.txt  start  //////////////////
ZIP_READY=0
ZIP_VERSION_SEEN=""
{
    echo "# 待安装插件 zip（ENV-02）"
    if env_resolve_zip; then
        echo "resolved_zip=$PLUGIN_ZIP"
        env_zip_report "$PLUGIN_ZIP" 2>&1 || true
        ZIP_READY=1
    else
        echo "resolved_zip="
        echo "[BLOCK] 未找到任何 jetbrains-plugin-favorites-*.zip（检查 artifacts/ 或 ~/Downloads）"
    fi
} >"$ENV_DIR/zip.txt" 2>&1 || true
ZIP_VERSION_SEEN="$(sed -n 's/^version=//p' "$ENV_DIR/zip.txt" | head -n 1)"
ZIP_SINCE="$(sed -n 's/^since_build=//p' "$ENV_DIR/zip.txt" | head -n 1)"
ZIP_UNTIL="$(sed -n 's/^until_build=//p' "$ENV_DIR/zip.txt" | head -n 1)"
ZIP_SHA="$(sed -n 's/^zip_sha256=//p' "$ENV_DIR/zip.txt" | head -n 1)"
# ////////////////  zip.txt  end  //////////////////


# ////////////////  gui.txt  start  //////////////////
{
    echo "# GUI 会话（ENV-03 / ENV-04）"
    echo "console_user=$(stat -f%Su /dev/console 2>/dev/null)"
    echo "finder_running=$(pgrep -x Finder >/dev/null 2>&1 && echo yes || echo no)"
    echo "dock_running=$(pgrep -x Dock >/dev/null 2>&1 && echo yes || echo no)"
    echo "screensaver_active=$(python3 -c "import subprocess;print(subprocess.run(['ioreg','-n','IODisplayWrangler'],capture_output=True,text=True).returncode)" 2>/dev/null || echo unknown)"
    echo ""
    echo "## peekaboo app list（前 20 个）"
    if pk_app_list_json "$ENV_DIR/00-apps.json" >/dev/null 2>&1; then
        python3 - "$ENV_DIR/00-apps.json" <<'PY' 2>&1 | head -n 25 || true
import json, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
apps = (d.get('data') or {}).get('apps') or []
print('count=%d' % len(apps))
for a in apps[:20]:
    print('  %s pid=%s active=%s' % (a.get('name'), a.get('pid'), a.get('is_active')))
PY
    else
        echo "(app list 失败)"
    fi
    echo ""
    echo "## IDE 窗口（ENV-04；IDE 未运行时为空属正常）"
    if pk_windows_json "$ENV_DIR/00-windows.json" >/dev/null 2>&1; then
        python3 - "$ENV_DIR/00-windows.json" <<'PY' 2>&1 || true
import json, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
wins = (d.get('data') or {}).get('windows') or []
print('window_count=%d' % len(wins))
for w in wins:
    print('  id=%s index=%s title=%s frontmost=%s' % (
        w.get('window_id'), w.get('window_index'), w.get('window_title'), w.get('is_frontmost')))
PY
    else
        echo "(window list 失败，可能 IDE 未运行)"
    fi
    echo ""
    echo "## 截屏能力探测（仅记录，不作为任何用例判定依据）"
    PROBE_PNG="/tmp/favorites-pk-probe-$$.png"
    if screencapture -x "$PROBE_PNG" >/dev/null 2>&1; then
        echo "screencapture_exit=0"
        echo "screencapture_size=$(wc -c <"$PROBE_PNG" 2>/dev/null | tr -d ' ')"
    else
        echo "screencapture_exit=$?"
        echo "screencapture_size=0"
    fi
    rm -f "$PROBE_PNG"
} >"$ENV_DIR/gui.txt" 2>&1 || true
# ////////////////  gui.txt  end  //////////////////


# ////////////////  ENV-01  start  //////////////////
assert_reset_case "ENV-01"
SW_VERS="$(sw_vers -productVersion 2>/dev/null || echo '')"
ARCH="$(uname -m 2>/dev/null || echo '')"
HOSTNAME_S="$(hostname 2>/dev/null || echo '')"
PK_VER="$(pk_version || echo '')"

assert_ne "macOS 版本可读" "" "$SW_VERS"
if [ "$ARCH" = "arm64" ]; then
    assert_pass "架构为 arm64" "uname -m=$ARCH"
else
    assert_fail "架构为 arm64" "实际=${ARCH}（预期 arm64）"
fi
assert_ne "主机名可读" "" "$HOSTNAME_S"
assert_ne "peekaboo 可执行" "" "$PK_VER"
assert_contains "peekaboo 版本为 4.x" "$PK_VER" "Peekaboo 4."
if python3 -V 2>&1 | grep -q "Python 3"; then
    assert_pass "python3 可用" "$(python3 -V 2>&1)"
else
    assert_fail "python3 可用" "python3 不可用"
fi
[ -d "$IDE_APP" ] && assert_pass "IDE 应用存在" "$IDE_APP" || assert_fail "IDE 应用存在" "缺少 $IDE_APP"
ENV01_RC=0
case_end || ENV01_RC=1
# ////////////////  ENV-01  end  //////////////////


# ////////////////  ENV-02  start  //////////////////
assert_reset_case "ENV-02"
if [ "$ZIP_READY" -eq 1 ]; then
    assert_pass "找到待装 zip" "$PLUGIN_ZIP"
    assert_ne "zip sha256 可计算" "" "$ZIP_SHA"
    assert_eq "zip 内 plugin.xml 版本" "$PLUGIN_VERSION" "$ZIP_VERSION_SEEN"
    assert_eq "since-build" "233" "$ZIP_SINCE"
    case "$ZIP_UNTIL" in
        263.*) assert_pass "until-build 覆盖 263" "until-build=$ZIP_UNTIL" ;;
        *) assert_fail "until-build 覆盖 263" "实际 until-build=[$ZIP_UNTIL]" ;;
    esac
else
    assert_fail "找到待装 zip" "artifacts/ 与 ~/Downloads 均无 $PLUGIN_ZIP_GLOB"
fi
ENV02_RC=0
case_end || ENV02_RC=1
# ////////////////  ENV-02  end  //////////////////


# ////////////////  ENV-03  start  //////////////////
assert_reset_case "ENV-03"
case "$PERM_SUMMARY" in
    *"AX_GRANTED=Y"*) assert_pass "Accessibility 已授予" "$PERM_SUMMARY" ;;
    *) assert_fail "Accessibility 已授予" "实际=$PERM_SUMMARY" ;;
esac
case "$PERM_SUMMARY" in
    *"SR_GRANTED=N"*)
        degrade "Screen Recording 未授予：像素截图与元素级点击不可用，全部断言走 AX/XML/日志（本套件已按此设计）"
        assert_skip "Screen Recording 已授予" "未授予，视觉类用例降级（属预期）"
        ;;
    *"SR_GRANTED=Y"*) assert_pass "Screen Recording 已授予" "可选用像素证据" ;;
    *) assert_skip "Screen Recording 状态" "未知: $PERM_SUMMARY" ;;
esac
# AX 冒烟：对 Finder 抓一次树（不碰 PhpStorm，避免影响待测 IDE）
FINDER_SEE="$ENV_DIR/00-finder-see.json"
if pk_see "$FINDER_SEE" --app Finder >/dev/null 2>&1 || [ -f "$FINDER_SEE" ]; then
    FINDER_ELS="$(ax_count "$FINDER_SEE" 2>/dev/null || echo 0)"
    if [ "${FINDER_ELS:-0}" -gt 0 ]; then
        assert_pass "AX 树可用（Finder 冒烟）" "element_count=$FINDER_ELS"
    else
        assert_fail "AX 树可用（Finder 冒烟）" "element_count=0"
    fi
else
    assert_skip "AX 树可用（Finder 冒烟）" "Finder 未运行或 see 失败，见 00-finder-see.json"
fi
ENV03_RC=0
case_end || ENV03_RC=1
# ////////////////  ENV-03  end  //////////////////


# ////////////////  ENV-04  start  //////////////////
assert_reset_case "ENV-04"
CONSOLE_USER="$(stat -f%Su /dev/console 2>/dev/null || echo '')"
assert_eq "控制台用户为 ao" "ao" "$CONSOLE_USER"
if pgrep -x Finder >/dev/null 2>&1; then
    assert_pass "Finder 在运行" "GUI 会话已登录"
else
    assert_fail "Finder 在运行" "Finder 未运行，无 Aqua 会话"
fi
if ide_running; then
    assert_pass "IDE 进程存在" "$(ide_pids | tr '\n' ' ')"
    if pk_windows_json "$ENV_DIR/00-windows.json" >/dev/null 2>&1; then
        WIN_CNT="$(python3 -c '
import json,sys
with open(sys.argv[1], encoding="utf-8") as fh:
    d=json.load(fh)
print(len((d.get("data") or {}).get("windows") or []))' "$ENV_DIR/00-windows.json" 2>/dev/null || echo 0)"
        if [ "${WIN_CNT:-0}" -gt 0 ]; then
            assert_pass "IDE 窗口可见" "window_count=$WIN_CNT"
        else
            assert_fail "IDE 窗口可见" "window_count=0（IDE 可能仍在启动）"
        fi
    else
        assert_skip "IDE 窗口可见" "window list 失败"
    fi
else
    assert_skip "IDE 窗口可见" "IDE 未运行（由 INSTALL-01 启动后覆盖检查）"
fi
ENV04_RC=0
case_end || ENV04_RC=1
# ////////////////  ENV-04  end  //////////////////


# ////////////////  阻塞/降级判定  start  //////////////////
# 阻塞项：zip 不可用 / 版本不覆盖 263 / 无 GUI 会话 / AX 不可用 / peekaboo 缺失
if [ "$ZIP_READY" -ne 1 ]; then
    blocker "缺少待装插件 zip（artifacts/ 或 ~/Downloads 放 jetbrains-plugin-favorites-$PLUGIN_VERSION.zip）"
elif [ "$ZIP_VERSION_SEEN" != "$PLUGIN_VERSION" ]; then
    blocker "zip 内版本 [${ZIP_VERSION_SEEN:-无}] 与期望 [$PLUGIN_VERSION] 不一致"
elif [ -z "$ZIP_UNTIL" ]; then
    blocker "zip 内 plugin.xml 缺 until-build"
else
    case "$ZIP_UNTIL" in
        263.*) : ;;
        *) blocker "until-build=[$ZIP_UNTIL] 不覆盖目标 IDE 263" ;;
    esac
fi
case "$PERM_SUMMARY" in
    *"AX_GRANTED=N"*) blocker "Accessibility 未授予，所有 AX 操作不可用" ;;
esac
[ "$CONSOLE_USER" = "ao" ] || blocker "控制台用户为 [$CONSOLE_USER]，预期 ao（GUI 会话异常）"
if [ ! -x "$PEEKABOO_BIN" ]; then
    blocker "peekaboo 不可执行: $PEEKABOO_BIN"
fi
# ////////////////  阻塞/降级判定  end  //////////////////


# ////////////////  结果输出  start  //////////////////
{
    echo ""
    echo "## 自检结论"
    echo "blockers=$BLOCKERS"
    echo "degradations=$DEGRADES"
} >>"$ENV_DIR/env.txt"

printf '\n===== 环境自检结束 =====\n'
printf '证据目录: %s\n' "$ENV_DIR"
ls -la "$ENV_DIR" 2>/dev/null || true
printf '阻塞项: %s  降级项: %s\n' "$BLOCKERS" "$DEGRADES"

if [ "$BLOCKERS" -gt 0 ]; then
    printf '结论: 存在阻塞项，后续阶段不可执行（exit 1）\n'
    exit 1
fi
if [ "$DEGRADES" -gt 0 ]; then
    printf '结论: 有降级项，可继续执行（exit 2）\n'
    exit 2
fi
printf '结论: 全部满足（exit 0）\n'
exit 0
# ////////////////  结果输出  end  //////////////////
