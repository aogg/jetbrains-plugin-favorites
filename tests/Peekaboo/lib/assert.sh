#!/usr/bin/env bash
# lib/assert.sh —— 断言与用例结果累计
# 约定：
#   - 断言失败不中断（继续收集同用例的其它断言），由用例结束时的汇总判定 PASS/FAIL；
#   - 每条断言写一行到 results.tsv，供 run_all.sh 生成 report.md；
#   - 每个用例开始 assert_reset_case，结束 assert_case_result 输出 PASS/FAIL/SKIP。

# ////////////////  状态变量  start  //////////////////
CURRENT_CASE="${CURRENT_CASE:-BOOT}"
CASE_PASS=0
CASE_FAIL=0
CASE_SKIP=0
CASE_FAIL_DETAIL=""
TOTAL_PASS=0
TOTAL_FAIL=0
TOTAL_SKIP=0
# ////////////////  状态变量  end  //////////////////


# 把任意文本清洗成单行（去 tab/换行），用于写 TSV
assert_clean() {
    printf '%s' "$1" | tr '\t\n' '  ' | sed -e 's/  */ /g'
}

# 写一行结果到 results.tsv
# 用法：assert_record <TYPE> <RESULT> <NAME> <DETAIL>
assert_record() {
    local type="$1"
    local result="$2"
    local name="$3"
    local detail="$4"
    ensure_dir "$EVIDENCE_DIR"
    printf '%s\t%s\t%s\t%s\t%s\n' "$type" "$CURRENT_CASE" "$result" "$(assert_clean "$name")" "$(assert_clean "$detail")" >>"$RESULTS_TSV"
}

# 判断断言结果（PASS 时打印绿色语义文本）
assert_pass() {
    local name="$1"
    local detail="${2:-}"
    CASE_PASS=$((CASE_PASS + 1))
    TOTAL_PASS=$((TOTAL_PASS + 1))
    printf '  PASS  [%s] %s%s\n' "$CURRENT_CASE" "$name" "${detail:+ | $detail}"
    assert_record assert PASS "$name" "$detail"
}

# 失败断言：累计并打印
assert_fail() {
    local name="$1"
    local detail="${2:-}"
    CASE_FAIL=$((CASE_FAIL + 1))
    TOTAL_FAIL=$((TOTAL_FAIL + 1))
    CASE_FAIL_DETAIL="${CASE_FAIL_DETAIL}${CASE_FAIL_DETAIL:+; }${name}${detail:+($detail)}"
    printf '  FAIL  [%s] %s%s\n' "$CURRENT_CASE" "$name" "${detail:+ | $detail}"
    assert_record assert FAIL "$name" "$detail"
    # 失败时把当前 AX 快照落证据（若存在）
    if [ -n "${AX_LAST_SEE:-}" ] && [ -f "${AX_LAST_SEE:-}" ] && [ -n "${CASE_DIR:-}" ]; then
        cp "$AX_LAST_SEE" "$CASE_DIR/see-on-fail.json" 2>/dev/null || true
    fi
}

# 跳过断言/步骤：不算失败，但必须在报告中说明原因
assert_skip() {
    local name="$1"
    local detail="${2:-}"
    CASE_SKIP=$((CASE_SKIP + 1))
    TOTAL_SKIP=$((TOTAL_SKIP + 1))
    printf '  SKIP  [%s] %s%s\n' "$CURRENT_CASE" "$name" "${detail:+ | $detail}"
    assert_record assert SKIP "$name" "$detail"
}

# ////////////////  通用断言  start  //////////////////

# 断言两个字符串相等
assert_eq() {
    local name="$1"
    local expected="$2"
    local actual="$3"
    if [ "$expected" = "$actual" ]; then
        assert_pass "$name" "=$actual"
        return 0
    fi
    assert_fail "$name" "期望[$expected] 实际[$actual]"
    return 1
}

# 断言字符串不等
assert_ne() {
    local name="$1"
    local unexpected="$2"
    local actual="$3"
    if [ "$unexpected" != "$actual" ]; then
        assert_pass "$name" "值[$actual] != [$unexpected]"
        return 0
    fi
    assert_fail "$name" "不应等于[$unexpected]"
    return 1
}

# 断言包含子串（固定字符串，不做正则）
assert_contains() {
    local name="$1"
    local haystack="$2"
    local needle="$3"
    case "$haystack" in
        *"$needle"*) assert_pass "$name" "包含[$needle]"; return 0 ;;
        *) assert_fail "$name" "未包含[$needle]，实际[$haystack]"; return 1 ;;
    esac
}

# 断言不包含子串
assert_not_contains() {
    local name="$1"
    local haystack="$2"
    local needle="$3"
    case "$haystack" in
        *"$needle"*) assert_fail "$name" "不应包含[$needle]"; return 1 ;;
        *) assert_pass "$name" "不含[$needle]"; return 0 ;;
    esac
}

# 断言文件存在
assert_file() {
    local name="$1"
    local path="$2"
    if [ -f "$path" ]; then
        assert_pass "$name" "存在: $path"
        return 0
    fi
    assert_fail "$name" "不存在: $path"
    return 1
}

# 断言路径不存在
assert_no_file() {
    local name="$1"
    local path="$2"
    if [ ! -e "$path" ]; then
        assert_pass "$name" "不存在: $path"
        return 0
    fi
    assert_fail "$name" "不应存在: $path"
    return 1
}

# 断言文件在指定区间没有匹配（固定字符串）
# 用法：assert_not_grep <name> <file> <固定字符串>
assert_not_grep() {
    local name="$1"
    local file="$2"
    local pattern="$3"
    local cnt
    if [ ! -f "$file" ]; then
        assert_skip "$name" "文件不存在，无法检查(可能 IDE 未启动过): $file"
        return 0
    fi
    cnt="$(grep -F -c -- "$pattern" "$file" 2>/dev/null || true)"
    cnt="${cnt:-0}"
    if [ "$cnt" -eq 0 ]; then
        assert_pass "$name" "0 次命中 [$pattern]"
        return 0
    fi
    assert_fail "$name" "$cnt 次命中 [$pattern]（${file}）"
    return 1
}

# 断言文件命中至少一次（固定字符串）
assert_grep() {
    local name="$1"
    local file="$2"
    local pattern="$3"
    if [ ! -f "$file" ]; then
        assert_fail "$name" "文件不存在: $file"
        return 1
    fi
    if grep -F -q -- "$pattern" "$file" 2>/dev/null; then
        assert_pass "$name" "命中 [$pattern]"
        return 0
    fi
    assert_fail "$name" "未命中 [$pattern]（${file}）"
    return 1
}

# 断言命令成功（命令本身负责输出细节）
assert_ok() {
    local name="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        assert_pass "$name" "命令成功: $*"
        return 0
    fi
    assert_fail "$name" "命令失败: $*"
    return 1
}

# 断言数值相等（整数）
assert_int_eq() {
    local name="$1"
    local expected="$2"
    local actual="$3"
    if [ "${expected:-x}" = "${actual:-y}" ]; then
        assert_pass "$name" "=$actual"
        return 0
    fi
    assert_fail "$name" "期望[$expected] 实际[$actual]"
    return 1
}

# ////////////////  通用断言  end  //////////////////


# ////////////////  用例生命周期  start  //////////////////

# 用例开始：重置计数
assert_reset_case() {
    CURRENT_CASE="$1"
    CASE_PASS=0
    CASE_FAIL=0
    CASE_SKIP=0
    CASE_FAIL_DETAIL=""
    ensure_dir "$EVIDENCE_DIR"
    [ -f "$RESULTS_TSV" ] || printf 'TYPE\tCASE\tRESULT\tNAME\tDETAIL\n' >"$RESULTS_TSV"
}

# 用例结束：输出结果并返回 0(PASS/SKIP)/1(FAIL)
assert_case_result() {
    local result
    if [ "$CASE_FAIL" -gt 0 ]; then
        result="FAIL"
    elif [ "$CASE_PASS" -eq 0 ] && [ "$CASE_SKIP" -gt 0 ]; then
        result="SKIP"
    elif [ "$CASE_PASS" -eq 0 ]; then
        result="SKIP"
    else
        result="PASS"
    fi
    assert_record case "$result" "case-summary" "pass=${CASE_PASS} fail=${CASE_FAIL} skip=${CASE_SKIP}"
    printf '%s [%s] pass=%s fail=%s skip=%s%s\n' "$result" "$CURRENT_CASE" "$CASE_PASS" "$CASE_FAIL" "$CASE_SKIP" \
        "${CASE_FAIL_DETAIL:+ | $CASE_FAIL_DETAIL}"
    [ "$result" = "FAIL" ] && return 1
    return 0
}

# 全局汇总：返回非 0 表示本轮有失败
assert_summary() {
    printf '\n===== 断言汇总 =====\nPASS=%s FAIL=%s SKIP=%s\n' "$TOTAL_PASS" "$TOTAL_FAIL" "$TOTAL_SKIP"
    [ "$TOTAL_FAIL" -eq 0 ]
}

# ////////////////  用例生命周期  end  //////////////////
