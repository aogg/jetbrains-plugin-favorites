#!/usr/bin/env bash
# lib/evidence.sh —— 证据目录、快照、日志增量、XML 备份/恢复
# 目录布局（PLAN 4.2）：
#   evidence/<run-id>/<CASE-ID>/
#     steps.log            每步操作留痕
#     see-before.json      动作前 AX 快照
#     see-after.json       动作后 AX 快照
#     before/ after/       四份 XML 快照
#     idea-log-slice.txt   从用例起点 offset 起的日志增量
#     detail.txt           可读元素表
#     result.txt           PASS / FAIL / SKIP + 原因

# ////////////////  运行级  start  //////////////////

# 运行开始：创建本次 run 的证据根目录，并备份三份全局 XML（可恢复）
run_begin() {
    ensure_dir "$EVIDENCE_DIR"
    ensure_dir "$EVIDENCE_DIR/00-env"
    if [ ! -f "$RESULTS_TSV" ]; then
        printf 'TYPE\tCASE\tRESULT\tNAME\tDETAIL\n' >"$RESULTS_TSV"
    fi
    # 全局 XML 备份：测试机配置也要可恢复（run_all.sh --restore-global 可一键还原）
    global_backup
    pk_log "evidence 根目录: $EVIDENCE_DIR"
}

# 运行结束：打印汇总（report.md 由 run_all.sh 生成）
run_end() {
    pk_log "results.tsv: $RESULTS_TSV"
    if [ -f "$RESULTS_TSV" ]; then
        awk -F'\t' '$1=="case" {c[$3]++} END {for (k in c) printf "  %s=%d\n", k, c[k]}' "$RESULTS_TSV" >&2 || true
    fi
}

# ////////////////  运行级  end  //////////////////


# ////////////////  用例级  start  //////////////////

# 全局 XML 备份目录（跨用例共享；测试机配置仍需可恢复）
GLOBAL_BACKUP_DIR=""

# 备份三份全局 XML（favorites.global/shared/shared.refs），供用例结束后恢复
global_backup() {
    GLOBAL_BACKUP_DIR="$EVIDENCE_DIR/_global-backup"
    ensure_dir "$GLOBAL_BACKUP_DIR"
    local f
    for f in "$GLOBAL_XML" "$SHARED_XML" "$SHARED_REFS_XML"; do
        [ -f "$f" ] && cp "$f" "$GLOBAL_BACKUP_DIR/$(basename "$f")" 2>/dev/null || true
    done
    : >"$GLOBAL_BACKUP_DIR/.backed"
}

# 恢复全局 XML（备份存在才恢复；不存在说明原本没有该文件，删除测试产生的文件）
global_restore() {
    [ -n "$GLOBAL_BACKUP_DIR" ] && [ -f "$GLOBAL_BACKUP_DIR/.backed" ] || return 0
    local f name bak
    for f in "$GLOBAL_XML" "$SHARED_XML" "$SHARED_REFS_XML"; do
        name="$(basename "$f")"
        bak="$GLOBAL_BACKUP_DIR/$name"
        if [ -f "$bak" ]; then
            cp "$bak" "$f" 2>/dev/null || pk_warn "恢复失败: $f"
        else
            rm -f "$f" 2>/dev/null || true
        fi
    done
}

# 用例开始：建目录、记日志 offset、落 before 快照
# 用法：case_begin <CASE-ID>
case_begin() {
    local id="$1"
    CASE_DIR="$EVIDENCE_DIR/$id"
    ensure_dir "$CASE_DIR"
    ensure_dir "$CASE_DIR/before"
    ensure_dir "$CASE_DIR/after"
    assert_reset_case "$id"
    : >"$CASE_DIR/steps.log"
    evidence_note "case_begin $id"
    evidence_log_offset
    evidence_save_xml before
    pk_log "=== 用例开始: $id ==="
}

# 用例结束：落 after 快照、日志增量、result.txt
# 传入 $1 可覆盖结论（PASS/FAIL/SKIP），默认按断言计数判定
case_end() {
    local forced="${1:-}"
    local rc=0
    evidence_save_xml after
    evidence_log_slice
    local result
    if [ -n "$forced" ]; then
        result="$forced"
        assert_record case "$result" "case-summary" "forced"
        printf '%s [%s]\n' "$result" "$CURRENT_CASE"
        [ "$result" = "FAIL" ] && rc=1
    else
        assert_case_result || rc=1
        # 结论按断言计数重算，避免「全部 SKIP」被误判为 PASS
        if [ "$CASE_FAIL" -gt 0 ]; then
            result="FAIL"
        elif [ "$CASE_PASS" -eq 0 ]; then
            result="SKIP"
        else
            result="PASS"
        fi
    fi
    evidence_result "$result" "${CASE_FAIL_DETAIL:-}"
    pk_log "=== 用例结束: $CURRENT_CASE -> $result ==="
    return $rc
}

# ////////////////  用例级  end  //////////////////


# ////////////////  证据写入  start  //////////////////

# 在 steps.log 追加一行（带时间戳）
evidence_note() {
    [ -n "${CASE_DIR:-}" ] && [ -d "${CASE_DIR:-}" ] || return 0
    printf '[%s] %s\n' "$(date -u +%H:%M:%SZ)" "$*" >>"$CASE_DIR/steps.log"
}

# 记录可复现的命令（写 steps.log 并执行，输出追加到 steps.log）
# 用法：evidence_cmd <说明> <命令...>
evidence_cmd() {
    local label="$1"
    shift
    [ -n "${CASE_DIR:-}" ] && [ -d "${CASE_DIR:-}" ] || {
        "$@"
        return $?
    }
    {
        printf '[%s] $ %s\n' "$(date -u +%H:%M:%SZ)" "$*"
        printf '# %s\n' "$label"
    } >>"$CASE_DIR/steps.log"
    "$@" >>"$CASE_DIR/steps.log" 2>&1
    return $?
}

# 记录 idea.log 当前字节数（用例只断言此后的增量）
evidence_log_offset() {
    LOG_OFFSET=0
    if [ -f "$IDE_LOG" ]; then
        LOG_OFFSET="$(wc -c <"$IDE_LOG" 2>/dev/null | tr -d ' ')"
    fi
    LOG_OFFSET="${LOG_OFFSET:-0}"
    evidence_note "idea.log offset=$LOG_OFFSET path=$IDE_LOG"
}

# 把 offset 之后的日志增量写入 idea-log-slice.txt
evidence_log_slice() {
    [ -d "${CASE_DIR:-}" ] || return 0
    if [ ! -f "$IDE_LOG" ]; then
        printf 'idea.log 不存在: %s\n' "$IDE_LOG" >"$CASE_DIR/idea-log-slice.txt"
        return 0
    fi
    tail -c +"$((LOG_OFFSET + 1))" "$IDE_LOG" >"$CASE_DIR/idea-log-slice.txt" 2>/dev/null || true
}

# 保存四份 XML 快照
# 用法：evidence_save_xml before|after
evidence_save_xml() {
    local phase="$1"
    [ -d "${CASE_DIR:-}" ] || return 0
    ensure_dir "$CASE_DIR/$phase"
    local f
    for f in "$PROJ_XML" "$PROJ_RULES_XML" "$GLOBAL_XML" "$SHARED_XML" "$SHARED_REFS_XML"; do
        [ -f "$f" ] && cp "$f" "$CASE_DIR/$phase/$(basename "$f")" 2>/dev/null || true
    done
    # 结构化摘要（便于报告定位）
    if [ -f "$PROJ_XML" ]; then
        xml_info "$PROJ_XML" >"$CASE_DIR/$phase/project-info.json" 2>/dev/null || true
    fi
}

# 抓一次 AX 快照并落证据（供 before/after 使用）
# 用法：evidence_snapshot <名称> [window-index]
evidence_snapshot() {
    local name="$1"
    local win_idx="${2:-}"
    [ -d "${CASE_DIR:-}" ] || return 0
    local out="$CASE_DIR/$name.json"
    if [ -n "$win_idx" ]; then
        pk_see "$out" --window-index "$win_idx" 2>/dev/null || {
            pk_warn "抓取 AX 快照失败: $name (window=$win_idx)"
            return 1
        }
    else
        pk_see "$out" 2>/dev/null || {
            pk_warn "抓取 AX 快照失败: $name"
            return 1
        }
    fi
    ax_elements_json "$out" "$CASE_DIR/$name.elements.json" 2>/dev/null || true
    ax_dump "$out" "$CASE_DIR/$name.detail.txt" 2>/dev/null || true
    return 0
}

# 截图证据：
#   - PK_SR=1（GUI 会话）→ 用 peekaboo 抓「IDE 窗口」截图（精确、可读，能看到 gutter/弹窗）；
#   - PK_SR=0（SSH 会话）→ 退回 screencapture 整屏（通常是壁纸，仅留档，不作判定依据）。
# 用法：evidence_screenshot <名称> [窗口范围: ide|screen]
evidence_screenshot() {
    local name="$1"
    local scope="${2:-ide}"
    [ -d "${CASE_DIR:-}" ] || return 0
    if [ "${PK_SR:-0}" = "1" ]; then
        if [ "$scope" = "screen" ]; then
            screencapture -x "$CASE_DIR/$name.png" >/dev/null 2>&1 && return 0
        elif pk_shot "$CASE_DIR/$name.png" >/dev/null 2>&1; then
            return 0
        fi
        pk_warn "peekaboo 截图失败，退回 screencapture: $name"
    fi
    screencapture -x "$CASE_DIR/$name.png" >/dev/null 2>&1 || pk_warn "screencapture 失败（不影响判定）"
}

# 写 result.txt
# 用法：evidence_result <PASS|FAIL|SKIP> <原因>
evidence_result() {
    local result="$1"
    local reason="${2:-}"
    [ -d "${CASE_DIR:-}" ] || return 0
    {
        printf 'case=%s\n' "$CURRENT_CASE"
        printf 'result=%s\n' "$result"
        printf 'reason=%s\n' "$reason"
        printf 'time=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        printf 'evidence=%s\n' "$CASE_DIR"
    } >"$CASE_DIR/result.txt"
}

# 记录一次失败的探测输出（用于 SKIP/BLOCKED 时留下探测证据）
# 用法：evidence_probe <名称> <命令...>
evidence_probe() {
    local name="$1"
    shift
    [ -d "${CASE_DIR:-}" ] || return 0
    {
        printf '# probe: %s\n# cmd: %s\n' "$name" "$*"
        "$@" 2>&1 || true
    } >>"$CASE_DIR/steps.log"
}

# ////////////////  证据写入  end  //////////////////
