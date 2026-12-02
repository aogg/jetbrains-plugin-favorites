#!/usr/bin/env bash
# tests/persist.sh —— PERSIST-02：本轮 idea.log 扫描 + 持久化 XML 合法性
# 断言：无插件相关异常堆栈、无兼容性错误、每份 XML 都能被解析。
# 允许的 WARN 逐条记录到 log-summary.txt，由报告人工复核（不自动判失败）。
# 用法：bash tests/persist.sh [--case PERSIST-02]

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

ONLY_CASE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --case) ONLY_CASE="$2"; shift 2 ;;
        -h|--help) sed -n '2,7p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

want_case() {
    [ -z "$ONLY_CASE" ] || [ "$ONLY_CASE" = "$1" ]
}

run_begin
env_require_tools
pk_log "persist.sh 开始（run-id=${RUN_ID}）"

# ////////////////  PERSIST-02  start  //////////////////
case_persist_02() {
    case_begin "PERSIST-02"
    local full="$CASE_DIR/idea-log-full.txt"

    if [ ! -f "$IDE_LOG" ]; then
        assert_skip "idea.log 存在" "日志文件不存在: $IDE_LOG"
        case_end || true
        return
    fi
    # 全量尾部（近 5 万行足够覆盖一轮测试）
    tail -n 50000 "$IDE_LOG" >"$full" 2>/dev/null || true
    assert_pass "采集 idea.log 尾部" "${full}（$(wc -l <"$full" | tr -d ' ') 行）"

    # 异常关键字（PLAN 附录 A.2）：必须为 0
    local pat cnt
    for pat in "PluginException" "NoSuchMethodError" "AbstractMethodError" "NoClassDefFoundError" "IncompatibleClassChangeError" "is not compatible"; do
        cnt="$(grep -F -c -- "$pat" "$full" 2>/dev/null || true)"
        cnt="${cnt:-0}"
        if [ "$cnt" -eq 0 ]; then
            assert_pass "日志无 $pat" "0 次"
        else
            grep -n -F -- "$pat" "$full" | head -n 20 >"$CASE_DIR/hits-$(echo "$pat" | tr ' /' '__').txt" 2>/dev/null || true
            assert_fail "日志无 $pat" "$cnt 次命中（见 hits-*.txt）"
        fi
    done

    # 插件自身 ERROR
    cnt="$(grep -F -c -- "ERROR - #com.aogg.favorites" "$full" 2>/dev/null || true)"
    cnt="${cnt:-0}"
    if [ "$cnt" -eq 0 ]; then
        assert_pass "日志无插件 ERROR" "0 次"
    else
        grep -n -F -- "ERROR - #com.aogg.favorites" "$full" | head -n 50 >"$CASE_DIR/plugin-errors.txt" 2>/dev/null || true
        assert_fail "日志无插件 ERROR" "$cnt 次命中（见 plugin-errors.txt）"
    fi

    # 插件相关 WARN（允许，但必须记录）
    grep -n -F -- "WARN - #com.aogg.favorites" "$full" | head -n 200 >"$CASE_DIR/plugin-warns.txt" 2>/dev/null || true
    local warn_cnt
    warn_cnt="$(wc -l <"$CASE_DIR/plugin-warns.txt" 2>/dev/null | tr -d ' ' || echo 0)"
    if [ "${warn_cnt:-0}" -eq 0 ]; then
        assert_pass "插件 WARN 记录" "无 WARN"
    else
        assert_skip "插件 WARN 记录" "$warn_cnt 条 WARN 需人工复核（见 plugin-warns.txt）"
    fi

    # 插件相关堆栈（Caused by + 插件包名）
    if grep -Fq "com.aogg.favorites" "$full" && grep -Fq "Caused by" "$full"; then
        grep -n -A 5 -B 2 "com.aogg.favorites" "$full" | head -n 200 >"$CASE_DIR/plugin-stack.txt" 2>/dev/null || true
        assert_skip "插件相关堆栈" "存在 com.aogg.favorites + Caused by，需人工确认（见 plugin-stack.txt）"
    else
        assert_pass "插件相关堆栈" "未发现"
    fi

    # 持久化 XML 合法性
    local kind f
    for kind in project rules global shared refs; do
        f="$(xml_path "$kind" 2>/dev/null || echo '')"
        [ -n "$f" ] || continue
        if [ -f "$f" ]; then
            if xml_validate "$f"; then
                assert_pass "XML 可解析: $kind" "${f}（$(xml_count "$f" 2>/dev/null || echo 0) 条）"
            else
                assert_fail "XML 可解析: $kind" "$f 解析失败"
            fi
        else
            assert_skip "XML 存在: $kind" "$f 不存在（本轮可能未产生该作用域数据）"
        fi
    done

    # 摘要
    {
        echo "log=$full"
        echo "lines=$(wc -l <"$full" | tr -d ' ')"
        echo "plugin_errors=$cnt"
        echo "plugin_warns=$warn_cnt"
        echo "--- 异常关键字命中统计 ---"
        for pat in "PluginException" "NoSuchMethodError" "AbstractMethodError" "NoClassDefFoundError" "IncompatibleClassChangeError" "is not compatible"; do
            printf '%s=%s\n' "$pat" "$(grep -F -c -- "$pat" "$full" 2>/dev/null || echo 0)"
        done
    } >"$CASE_DIR/log-summary.txt" 2>&1

    case_end || true
}
# ////////////////  PERSIST-02  end  //////////////////

if want_case "PERSIST-02"; then case_persist_02 || true; fi

if assert_summary; then
    exit 0
fi
exit 1
