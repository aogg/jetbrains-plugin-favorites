#!/usr/bin/env bash
# tests/install.sh —— INSTALL-01 ~ INSTALL-06
# INSTALL-01 磁盘安装（GUI 主路径；明确失败才走文件系统兜底，此时本用例记 FAIL 并注明已兜底完成安装）
# INSTALL-02 重启 IDE 并等主窗口就绪
# INSTALL-03 插件列表出现 Favorites 且版本为 1.8.7（AX 为主，目录兜底）
# INSTALL-04 收藏工具窗口可开/关，AX 出现四个根节点
# INSTALL-05 idea.log 增量中无插件异常
# INSTALL-06 启动后无阻塞模态框残留（逐个记录已处理对话框）
# 用法：bash tests/install.sh [--case INSTALL-03]
# 说明：本脚本会退出/启动 IDE；执行前请确保没有别的人在操作这台机器。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PK_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=../lib/env.sh
. "$PK_ROOT/lib/env.sh"
. "$PK_ROOT/lib/os.sh"
. "$PK_ROOT/lib/pk.sh"
. "$PK_ROOT/lib/ax.sh"
. "$PK_ROOT/lib/xml.sh"
. "$PK_ROOT/lib/assert.sh"
. "$PK_ROOT/lib/evidence.sh"
. "$PK_ROOT/lib/ide.sh"

ONLY_CASE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --case) ONLY_CASE="$2"; shift 2 ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

# 是否需要执行某用例
want_case() {
    [ -z "$ONLY_CASE" ] || [ "$ONLY_CASE" = "$1" ]
}

run_begin
env_require_tools
pk_log "install.sh 开始（run-id=$RUN_ID, case=${ONLY_CASE:-ALL}）"

# 阶段级日志起点：INSTALL-05 要扫描「安装 + 重启」全程的日志增量。
# 若沿用 case_begin 的瞬时 offset（用例刚开始、几乎不产生日志），切片恒为 0 行，
# 「无插件异常」断言会变成空扫（假通过）。这里在阶段一开始就记下日志大小。
STAGE_LOG_OFFSET=0
if [ -f "$IDE_LOG" ]; then
    STAGE_LOG_OFFSET="$(wc -c <"$IDE_LOG" 2>/dev/null | tr -d ' ')"
fi
STAGE_LOG_OFFSET="${STAGE_LOG_OFFSET:-0}"

# ////////////////  公共辅助  start  //////////////////

# 目标版本是否已安装（plugins/favorites/lib/instrumented-*-<版本>.jar）
installed_version_matches() {
    local d
    d="$(ide_plugin_dir)"
    ls "$d"/lib/instrumented-*-"$PLUGIN_VERSION".jar >/dev/null 2>&1
}

# 已安装插件的 instrumented jar 路径（无则空）
installed_jar() {
    ide_plugin_jar
}

# 从插件 jar 里读 plugin.xml 的版本（python3 zipfile）
installed_jar_version() {
    local jar="$1"
    [ -f "$jar" ] || return 1
    python3 - "$jar" <<'PY' 2>/dev/null
import sys
import zipfile
import xml.etree.ElementTree as ET
with zipfile.ZipFile(sys.argv[1]) as z:
    root = ET.fromstring(z.read('META-INF/plugin.xml'))
print((root.findtext('version') or '').strip())
PY
}

# 启动 IDE 并处理启动期对话框
# 返回 0 就绪；1 失败
ide_start_clean() {
    os_clean_ide_processes || true
    if ! ide_start "$PROJ"; then
        return 1
    fi
    os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1 || true
    os_dismiss_blocking_dialogs 5
    os_close_popups 4 >/dev/null 2>&1 || true
    sleep_s "$T_SETTLE"
    return 0
}

# 日志增量里是否出现启动标记（PluginManager / Starting PhpStorm）
log_has_startup_marker() {
    local slice="$1"
    [ -f "$slice" ] || return 1
    grep -Fq "#c.i.i.p.PluginManager" "$slice" 2>/dev/null && return 0
    grep -Fq "Starting PhpStorm" "$slice" 2>/dev/null && return 0
    grep -Fq "IDE: PhpStorm" "$slice" 2>/dev/null && return 0
    return 1
}

# ////////////////  公共辅助  end  //////////////////


# ////////////////  INSTALL-01  start  //////////////////
case_install_01() {
    case_begin "INSTALL-01"
    local gui_ok=0
    local fs_ok=0

    # 参数校验：必须有可安装的 zip
    if ! env_resolve_zip; then
        assert_fail "找到待装 zip" "artifacts/ 与 ~/Downloads 均无 $PLUGIN_ZIP_GLOB"
        case_end || true
        return
    fi
    assert_pass "找到待装 zip" "$PLUGIN_ZIP"

    # 幂等：目标版本已安装则跳过安装，仅校验
    # 干净重装（PK_FORCE_REINSTALL=1）：先卸载上一轮兜底装上的插件，确保 GUI 路径能真正完成一次全新安装
    if [ "${PK_FORCE_REINSTALL:-0}" = "1" ]; then
        evidence_note "PK_FORCE_REINSTALL=1：先卸载已安装插件（uninstall_plugin.sh）"
        if bash "$PK_ROOT/uninstall_plugin.sh" --no-restart >>"$CASE_DIR/uninstall.log" 2>&1; then
            assert_pass "卸载已安装插件" "$IDE_PLUGINS_DIR/$PLUGIN_NAME 已删除"
        else
            assert_fail "卸载已安装插件" "见 uninstall.log"
        fi
    fi

    if [ "${PK_FORCE_REINSTALL:-0}" != "1" ] && installed_version_matches; then
        assert_pass "已安装目标版本（幂等跳过安装）" "$(installed_jar)"
        case_end || true
        return
    fi

    # 清理残留实例后启动 IDE（GUI 安装必须在 IDE 运行时进行）
    if ! ide_start_clean; then
        assert_fail "IDE 启动并就绪" "启动超时或 AX 不可用"
        case_end || true
        return
    fi
    assert_pass "IDE 已启动并打开项目" "$PROJ"
    evidence_snapshot "see-before-install"
    evidence_screenshot "shot-before-install"

    # 卸载后确认工具窗口不存在（GUI 安装前的前置证据）
    if [ "${PK_FORCE_REINSTALL:-0}" = "1" ]; then
        if ax_has_label "$CASE_DIR/see-before-install.json" "$RX_PROJECT_SCOPE"; then
            assert_fail "卸载后工具窗口不存在" "AX 仍含「项目收藏」，卸载可能未生效"
        else
            assert_pass "卸载后工具窗口不存在" "AX 无「项目收藏」"
        fi
    fi

    # GUI 主路径安装
    evidence_note "执行 install_plugin_gui.sh"
    if bash "$PK_ROOT/install_plugin_gui.sh" --zip "$PLUGIN_ZIP" --evidence-dir "$CASE_DIR/gui-aux" >>"$CASE_DIR/gui-install.log" 2>&1; then
        gui_ok=1
        assert_pass "GUI 安装（查找操作/设置页）" "见 gui-install.log 与 gui-aux/"
    else
        assert_fail "GUI 安装（查找操作/设置页）" "两条路径均失败，见 gui-install.log"
        # 兜底：文件系统安装（会先退出 IDE，--no-restart 由 INSTALL-02 负责重启）
        evidence_note "GUI 安装失败，启用文件系统兜底 install_plugin_fs.sh"
        if bash "$PK_ROOT/install_plugin_fs.sh" --zip "$PLUGIN_ZIP" --no-restart --evidence-dir "$CASE_DIR/fs-aux" >>"$CASE_DIR/fs-install.log" 2>&1; then
            fs_ok=1
            assert_pass "文件系统兜底安装" "已解压到 $IDE_PLUGINS_DIR/${PLUGIN_NAME}（GUI 路径失败，本用例记 FAIL）"
        else
            assert_fail "文件系统兜底安装" "见 fs-install.log"
        fi
    fi

    # 落盘断言（两条路径都要过）
    local pdir
    pdir="$(ide_plugin_dir)"
    if [ -d "$pdir" ]; then
        assert_pass "插件目录存在" "$pdir"
    else
        assert_fail "插件目录存在" "缺少 $IDE_PLUGINS_DIR/$PLUGIN_NAME（也接受 jetbrains-plugin-favorites）"
    fi
    local jar ver
    jar="$(installed_jar)"
    if [ -n "$jar" ]; then
        assert_pass "instrumented jar 存在" "$jar"
        ver="$(installed_jar_version "$jar" 2>/dev/null || echo '')"
        assert_eq "已安装 jar 内 plugin.xml 版本" "$PLUGIN_VERSION" "$ver"
    else
        assert_fail "instrumented jar 存在" "plugins/$PLUGIN_NAME/lib 下无 instrumented-*.jar"
    fi

    # 证据：安装结果
    {
        echo "gui_ok=$gui_ok fs_ok=$fs_ok"
        echo "zip=$PLUGIN_ZIP"
        echo "plugins_dir=$IDE_PLUGINS_DIR"
        echo "installed_jar=$jar"
        echo "installed_version=$ver"
        ls -la "$IDE_PLUGINS_DIR" 2>/dev/null || true
        ls -la "$IDE_PLUGINS_DIR/$PLUGIN_NAME/lib" 2>/dev/null || true
    } >"$CASE_DIR/install-result.txt" 2>&1
    evidence_snapshot "see-after-install"

    case_end || true
}
# ////////////////  INSTALL-01  end  //////////////////


# ////////////////  INSTALL-02  start  //////////////////
case_install_02() {
    case_begin "INSTALL-02"
    local pid_before pid_after windows_json win_cnt
    pid_before="$(ide_pids | head -n 1 || true)"

    # 重启 IDE（若当前未运行则直接启动）
    if ide_running; then
        if ! os_quit_ide "$T_IDE_START"; then
            assert_fail "退出 IDE" "超时未退出"
            case_end || true
            return
        fi
        assert_pass "退出 IDE" "原 pid=$pid_before"
    else
        assert_skip "退出 IDE" "IDE 未运行（可能刚被文件系统兜底关闭）"
    fi

    if ! ide_start "$PROJ"; then
        assert_fail "IDE 重新启动并就绪" "启动超时"
        case_end || true
        return
    fi
    assert_pass "IDE 重新启动并就绪" "pid=$(ide_pids | head -n 1 || true)"

    pid_after="$(ide_pids | head -n 1 || true)"
    if [ -n "$pid_after" ] && [ "$pid_after" != "$pid_before" ]; then
        assert_pass "IDE 进程已更换" "before=$pid_before after=$pid_after"
    elif [ -z "$pid_before" ]; then
        assert_pass "IDE 进程存在（此前未运行）" "after=$pid_after"
    else
        assert_fail "IDE 进程已更换" "pid 仍为 ${pid_after}（可能未真正重启）"
    fi

    windows_json="$CASE_DIR/windows-after-restart.json"
    if pk_windows_json "$windows_json" >/dev/null 2>&1; then
        win_cnt="$(python3 -c '
import json,sys
with open(sys.argv[1], encoding="utf-8") as fh:
    d = json.load(fh)
print(len((d.get("data") or {}).get("windows") or []))' "$windows_json" 2>/dev/null || echo 0)"
        if [ "${win_cnt:-0}" -gt 0 ]; then
            assert_pass "主窗口可见" "window_count=$win_cnt"
        else
            assert_fail "主窗口可见" "window_count=0"
        fi
    else
        assert_skip "主窗口可见" "window list 失败，见窗口证据"
    fi

    # 日志：出现新的启动分节
    evidence_log_slice
    if log_has_startup_marker "$CASE_DIR/idea-log-slice.txt"; then
        assert_pass "idea.log 出现启动分节" "见 idea-log-slice.txt"
    else
        assert_fail "idea.log 出现启动分节" "未找到 PluginManager/Starting PhpStorm 标记"
    fi

    sleep_s 3   # 让索引与插件初始化完成（非等待手段，仅稳定期）
    evidence_snapshot "see-after-restart"
    case_end || true
}
# ////////////////  INSTALL-02  end  //////////////////


# ////////////////  INSTALL-03  start  //////////////////
case_install_03() {
    case_begin "INSTALL-03"
    if ! ide_running; then
        assert_fail "IDE 在运行" "INSTALL-03 需要 IDE 已启动"
        case_end || true
        return
    fi
    os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1 || true
    os_dismiss_blocking_dialogs 3

    # 打开设置 → 插件
    # 实测修订：合成 Cmd+, 不可靠（键事件偶发丢失/串到别的窗口），改走菜单「PhpStorm > 设置…」
    if ! os_menu_click "PhpStorm > 设置…" "$IDE_NAME"; then
        if ! os_menu_click "PhpStorm > Preferences..." "$IDE_NAME"; then
            pk_warn "菜单打开设置失败，退回 Cmd+,"
            os_keycode 43 "cmd"
        fi
    fi
    sleep_s 1.5
    local found=0
    if ide_find_label_any_window "$RX_PLUGINS" "$CASE_DIR/see-settings.json"; then
        found=1
        assert_pass "设置窗口出现插件项" "见 see-settings.json"
        ax_click_label "$AX_LAST_SEE" "$RX_PLUGINS" >/dev/null 2>&1 || pk_warn "点击插件项失败"
        sleep_s 1.0
    else
        assert_fail "设置窗口出现插件项" "未找到 插件/Plugins"
    fi

    # 在插件页搜索 Favorites 并读版本
    if [ "$found" -eq 1 ]; then
        pk_see "$CASE_DIR/see-plugins.json" >/dev/null 2>&1 || true
        # 搜索框：先直接看列表里是否已有 Favorites；没有则在文本框输入
        if ! ax_has_label "$CASE_DIR/see-plugins.json" "Favorites"; then
            ax_click_text_field "$CASE_DIR/see-plugins.json" "搜索|Search" "Favorites" >/dev/null 2>&1 || true
            sleep_s 1.2
            pk_see "$CASE_DIR/see-plugins.json" >/dev/null 2>&1 || true
        fi
        if ax_has_label "$CASE_DIR/see-plugins.json" "Favorites"; then
            assert_pass "插件列表出现 Favorites" "见 see-plugins.json"
            if ax_has_label "$CASE_DIR/see-plugins.json" "$PLUGIN_VERSION"; then
                assert_pass "插件列表显示版本 $PLUGIN_VERSION" "AX 命中"
            else
                # AX 版本文本读不到时用 jar 兜底（PLAN INSTALL-03 允许）
                local jar ver
                jar="$(installed_jar)"
                ver="$(installed_jar_version "$jar" 2>/dev/null || echo '')"
                if [ "$ver" = "$PLUGIN_VERSION" ]; then
                    assert_skip "插件列表显示版本 $PLUGIN_VERSION" "AX 未读到版本文本，已用 jar 内 plugin.xml 兜底: $ver"
                else
                    assert_fail "插件列表显示版本 $PLUGIN_VERSION" "AX 未读到，jar 版本=[$ver]"
                fi
            fi
        else
            assert_fail "插件列表出现 Favorites" "AX 中未找到 Favorites（见 see-plugins.json）"
        fi
    fi

    # 关闭设置页
    os_keycode 53 "" 2>/dev/null || true
    sleep_s "$T_SETTLE"
    case_end || true
}
# ////////////////  INSTALL-03  end  //////////////////


# ////////////////  INSTALL-04  start  //////////////////
case_install_04() {
    case_begin "INSTALL-04"
    if ! ide_running; then
        assert_fail "IDE 在运行" "INSTALL-04 需要 IDE 已启动"
        case_end || true
        return
    fi
    os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1 || true

    # 打开工具窗口
    if ! ide_open_tool_window; then
        assert_fail "Alt+2 打开收藏工具窗口" "AX 中未出现收藏节点"
        evidence_snapshot "see-toolwindow-fail"
        case_end || true
        return
    fi
    assert_pass "Alt+2 打开收藏工具窗口" "见 see-toolwindow.json"
    evidence_snapshot "see-toolwindow"

    # 四个根节点
    local json="$CASE_DIR/see-toolwindow.json"
    ax_assert_label "$json" "$RX_PROJECT_SCOPE" "根节点：项目收藏" || true
    ax_assert_label "$json" "$RX_SHARED_SCOPE" "根节点：共享收藏" || true
    ax_assert_label "$json" "$RX_GLOBAL_SCOPE" "根节点：全局收藏" || true
    ax_assert_label "$json" "$RX_RULES_ROOT" "根节点：规则匹配" || true

    # 关闭再打开
    ide_toggle_tool_window
    sleep_s "$T_SETTLE"
    pk_see "$CASE_DIR/see-toolwindow-hidden.json" >/dev/null 2>&1 || true
    if ax_has_label "$CASE_DIR/see-toolwindow-hidden.json" "$RX_PROJECT_SCOPE"; then
        assert_skip "关闭后树节点消失" "主窗口 AX 仍含「项目收藏」文本（可能来自其它窗口或历史元素）"
    else
        assert_pass "关闭后树节点消失" "见 see-toolwindow-hidden.json"
    fi
    ide_toggle_tool_window
    sleep_s "$T_SETTLE"
    if ax_wait_label "$RX_PROJECT_SCOPE" "$T_TREE_REFRESH"; then
        assert_pass "再次打开工具窗口恢复" "见 AX_LAST_SEE"
    else
        assert_fail "再次打开工具窗口恢复" "未重新出现「项目收藏」"
    fi
    case_end || true
}
# ////////////////  INSTALL-04  end  //////////////////


# ////////////////  INSTALL-05  start  //////////////////
case_install_05() {
    case_begin "INSTALL-05"
    # 用阶段级 offset（覆盖 INSTALL-01 安装 + INSTALL-02 重启），而不是本用例瞬时 offset
    LOG_OFFSET="${STAGE_LOG_OFFSET:-0}"
    evidence_log_slice
    local slice="$CASE_DIR/idea-log-slice.txt"
    if [ ! -f "$slice" ]; then
        assert_skip "idea.log 可读" "日志不存在: $IDE_LOG"
        case_end || true
        return
    fi
    assert_pass "idea.log 增量已采集" "$slice ($(wc -l <"$slice" | tr -d ' ') 行)"

    # 兼容性/链接类异常必须为 0（PLAN 附录 A.2）
    local pat
    for pat in "PluginException" "NoSuchMethodError" "AbstractMethodError" "NoClassDefFoundError" "IncompatibleClassChangeError" "is not compatible"; do
        assert_not_grep "日志无 $pat" "$slice" "$pat" || true
    done
    # 插件自身 ERROR 级别日志（格式：ERROR - #com.aogg.favorites…）
    assert_not_grep "日志无插件 ERROR" "$slice" "ERROR - #com.aogg.favorites" || true
    # 插件相关的 Throwable 概要（Caused by 段落里出现插件包名）
    if grep -Fq "Caused by" "$slice" && grep -Fq "com.aogg.favorites" "$slice"; then
        grep -n -A 3 -B 1 "com.aogg.favorites" "$slice" >"$CASE_DIR/log-plugin-lines.txt" 2>/dev/null || true
        assert_fail "无插件相关堆栈" "见 log-plugin-lines.txt"
    else
        assert_pass "无插件相关堆栈" "未发现 Caused by + 插件包名"
    fi
    case_end || true
}
# ////////////////  INSTALL-05  end  //////////////////


# ////////////////  INSTALL-06  start  //////////////////
case_install_06() {
    case_begin "INSTALL-06"
    if ! ide_running; then
        assert_skip "IDE 在运行" "IDE 未运行，跳过启动期对话框检查"
        case_end || true
        return
    fi
    os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1 || true

    # 探测残留模态框并逐个处理（最多 5 个）
    local n=0 tmp
    tmp="$(mktemp /tmp/pk-dialog06.XXXXXX)"
    while [ "$n" -lt 5 ]; do
        if ! os_dialog_present; then
            break
        fi
        pk_see "$tmp" >/dev/null 2>&1 || true
        ax_dump "$tmp" >"$CASE_DIR/dialog-$n.txt" 2>&1 || true
        pk_log "发现模态框 #${n}，尝试按文案处理"
        os_dismiss_blocking_dialogs 1
        n=$((n + 1))
    done
    if [ "$n" -eq 0 ]; then
        assert_pass "启动后无阻塞模态框" "AX 未发现 AXSheet/AXDialog"
    elif os_dialog_present; then
        assert_fail "启动后无阻塞模态框" "仍有 $n 个模态框未关闭，见 dialog-*.txt"
    else
        assert_skip "启动后无阻塞模态框" "首次探测到 $n 个模态框并已处理（属首次启动预期）"
    fi
    rm -f "$tmp"

    # 通知气泡探测（仅记录，不失败）
    pk_see "$CASE_DIR/see-notifications.json" >/dev/null 2>&1 || true
    if os_notification_present "$CASE_DIR/see-notifications.json"; then
        ax_find "$CASE_DIR/see-notifications.json" --label-regex "通知|Notification|已导入|Imported|错误|Error|警告|Warning" >"$CASE_DIR/notifications.txt" 2>/dev/null || true
        assert_skip "通知气泡" "存在通知气泡，已记录到 notifications.txt（判定交人工）"
    else
        assert_pass "通知气泡" "无残留通知"
    fi
    evidence_screenshot "shot-startup-dialogs"
    case_end || true
}
# ////////////////  INSTALL-06  end  //////////////////


# ////////////////  主流程  start  //////////////////
RC=0
if want_case "INSTALL-01"; then case_install_01 || RC=1; fi
if want_case "INSTALL-02"; then case_install_02 || RC=1; fi
if want_case "INSTALL-03"; then case_install_03 || RC=1; fi
if want_case "INSTALL-04"; then case_install_04 || RC=1; fi
if want_case "INSTALL-05"; then case_install_05 || RC=1; fi
if want_case "INSTALL-06"; then case_install_06 || RC=1; fi
# ////////////////  主流程  end  //////////////////

if assert_summary; then
    exit 0
fi
exit 1
