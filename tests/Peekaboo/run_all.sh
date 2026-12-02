#!/usr/bin/env bash
# run_all.sh —— 串行执行：env_check → install → smoke → drag → persist，并生成报告
# 用法：
#   bash run_all.sh                          # 全量
#   bash run_all.sh --only env|install|smoke|drag|persist
#   bash run_all.sh --case DRAG-01           # 只跑一条用例（自动定位到所属脚本）
#   bash run_all.sh --no-lock                # 不使用串行锁（默认用 mkdir 锁）
#   bash run_all.sh --restore-global         # 结束时把三份全局 XML 恢复成运行前备份
# 产物：evidence/<run-id>/report.md + 各用例目录 + results.tsv
# 退出码：0=无 FAIL；1=有 FAIL 或环境阻塞

set -uo pipefail   # 注意：这里不用 -e，单个阶段失败不能中断整轮报告生成

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PK_ROOT="$SCRIPT_DIR"

# shellcheck source=lib/env.sh
. "$PK_ROOT/lib/env.sh"
# shellcheck source=lib/evidence.sh
. "$PK_ROOT/lib/evidence.sh"

ONLY=""
CASE_ID=""
USE_LOCK=1
RESTORE_GLOBAL=0

while [ $# -gt 0 ]; do
    case "$1" in
        --only) ONLY="$2"; shift 2 ;;
        --case) CASE_ID="$2"; shift 2 ;;
        --no-lock) USE_LOCK=0; shift ;;
        --restore-global) RESTORE_GLOBAL=1; shift ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

# 用例 ID → 所属阶段
case_stage() {
    case "$1" in
        ENV-*) echo "env" ;;
        INSTALL-*) echo "install" ;;
        DRAG-*) echo "drag" ;;
        PERSIST-02) echo "persist" ;;
        BM-*|TREE-*|PERSIST-01) echo "smoke" ;;
        *) echo "" ;;
    esac
}

# 是否需要跑某个阶段
want_stage() {
    local stage="$1"
    if [ -n "$CASE_ID" ]; then
        [ "$(case_stage "$CASE_ID")" = "$stage" ]
        return $?
    fi
    [ -z "$ONLY" ] || [ "$ONLY" = "$stage" ]
}

# ////////////////  串行锁（macOS 无 flock，用 mkdir 原子性）  start  //////////////////
LOCK_DIR="/tmp/favorites-e2e.lock"
acquire_lock() {
    [ "$USE_LOCK" -eq 1 ] || return 0
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        echo "$$" >"$LOCK_DIR/pid"
        return 0
    fi
    # 已有锁：判断持有者是否还活着（pid 文件可能滞后）
    local holder
    holder="$(cat "$LOCK_DIR/pid" 2>/dev/null || echo '')"
    if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
        pk_err "另一个测试进程正在运行（pid=${holder}，锁 ${LOCK_DIR}），为避免 GUI 抢焦点已中止"
        return 1
    fi
    pk_warn "发现残留锁 ${LOCK_DIR}（持有者已不存在），清理后继续"
    rm -rf "$LOCK_DIR"
    mkdir "$LOCK_DIR" 2>/dev/null || return 1
    echo "$$" >"$LOCK_DIR/pid"
    return 0
}

release_lock() {
    [ "$USE_LOCK" -eq 1 ] || return 0
    rm -rf "$LOCK_DIR"
}
# ////////////////  串行锁  end  //////////////////

RUN_START="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
run_begin
export PK_RUN_ID="$RUN_ID"
export PK_EVIDENCE_DIR="$EVIDENCE_DIR"

acquire_lock || exit 1
trap 'release_lock' EXIT INT TERM

pk_log "========== Favorites Peekaboo 自动化测试开始 =========="
pk_log "run-id: $RUN_ID"
pk_log "证据目录: $EVIDENCE_DIR"
pk_log "注意：本轮会接管鼠标键盘（前台点击/按键），请勿同时操作该机器"

# ////////////////  阶段执行  start  //////////////////
STAGE_ENV_RC=0
STAGE_INSTALL_RC=0
STAGE_SMOKE_RC=0
STAGE_DRAG_RC=0
STAGE_PERSIST_RC=0

# 分阶段执行（--only env|install|smoke|drag|persist）时，把每个阶段的退出码落盘并在下次
# 启动时读回：否则单独跑某一阶段生成的 report.md 会把「本轮没跑的阶段」显示成 0（假的通过）。
STAGE_RC_FILE="$EVIDENCE_DIR/stage-rc.env"
if [ -f "$STAGE_RC_FILE" ]; then
    # shellcheck disable=SC1090
    . "$STAGE_RC_FILE"
fi

stage_rc_save() {
    printf 'STAGE_ENV_RC=%s\nSTAGE_INSTALL_RC=%s\nSTAGE_SMOKE_RC=%s\nSTAGE_DRAG_RC=%s\nSTAGE_PERSIST_RC=%s\n' \
        "$STAGE_ENV_RC" "$STAGE_INSTALL_RC" "$STAGE_SMOKE_RC" "$STAGE_DRAG_RC" "$STAGE_PERSIST_RC" >"$STAGE_RC_FILE"
}

if want_stage "env"; then
    pk_log "---------- 阶段 1/5：环境自检 ----------"
    bash "$PK_ROOT/env_check.sh"
    STAGE_ENV_RC=$?
    # 退出码 2 = 有降级项（可继续），只有 1 是阻塞
    case "$STAGE_ENV_RC" in
        0|2) pk_log "环境自检通过（rc=${STAGE_ENV_RC}，2 表示有降级项）" ;;
        *) pk_err "环境自检存在阻塞项（rc=${STAGE_ENV_RC}）" ;;
    esac
    stage_rc_save
fi

if want_stage "install"; then
    pk_log "---------- 阶段 2/5：安装与启动 ----------"
    if [ -n "$CASE_ID" ]; then
        bash "$PK_ROOT/tests/install.sh" --case "$CASE_ID"
    else
        bash "$PK_ROOT/tests/install.sh"
    fi
    STAGE_INSTALL_RC=$?
    stage_rc_save
fi

if want_stage "smoke"; then
    pk_log "---------- 阶段 3/5：P0 冒烟 ----------"
    if [ -n "$CASE_ID" ]; then
        bash "$PK_ROOT/tests/smoke.sh" --case "$CASE_ID"
    else
        bash "$PK_ROOT/tests/smoke.sh"
    fi
    STAGE_SMOKE_RC=$?
    stage_rc_save
fi

if want_stage "drag"; then
    pk_log "---------- 阶段 4/5：拖动排序 ----------"
    if [ -n "$CASE_ID" ]; then
        bash "$PK_ROOT/tests/drag.sh" --case "$CASE_ID"
    else
        bash "$PK_ROOT/tests/drag.sh"
    fi
    STAGE_DRAG_RC=$?
    stage_rc_save
fi

if want_stage "persist"; then
    pk_log "---------- 阶段 5/5：日志与持久化 ----------"
    if [ -n "$CASE_ID" ]; then
        bash "$PK_ROOT/tests/persist.sh" --case "$CASE_ID"
    else
        bash "$PK_ROOT/tests/persist.sh"
    fi
    STAGE_PERSIST_RC=$?
    stage_rc_save
fi
# ////////////////  阶段执行  end  //////////////////


# ////////////////  报告生成  start  //////////////////
RUN_END="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

python3 - "$RESULTS_TSV" "$EVIDENCE_DIR/report.md" "$RUN_ID" "$RUN_START" "$RUN_END" "$STAGE_ENV_RC" "$STAGE_INSTALL_RC" "$STAGE_SMOKE_RC" "$STAGE_DRAG_RC" "$STAGE_PERSIST_RC" <<'PY'
"""把 results.tsv 汇总成 report.md（用例表 + 失败详情 + 跳过理由）"""
import os
import sys
from collections import OrderedDict

tsv, out, run_id, start, end = sys.argv[1:6]
stage_rc = {
    'env': sys.argv[6], 'install': sys.argv[7], 'smoke': sys.argv[8],
    'drag': sys.argv[9], 'persist': sys.argv[10],
}

cases = OrderedDict()      # case_id -> result（同一用例多次跑，取最后一次）
details = {}               # case_id -> OrderedDict(name -> (result, name, detail))，同名断言取最后一次
details_order = {}         # case_id -> [name...] 保留首次出现顺序

if os.path.isfile(tsv):
    with open(tsv, encoding='utf-8') as fh:
        for line in fh:
            parts = line.rstrip('\n').split('\t')
            if len(parts) < 5:
                continue
            typ, case, result, name, detail = parts[:5]
            if typ == 'case':
                cases[case] = result
                continue
            # 分阶段/重跑会产生同名断言的多行历史，报告只保留最后一次结果，
            # 否则一条旧 FAIL 会一直挂在原因列里，误导阅读。
            bucket = details.setdefault(case, OrderedDict())
            if name not in bucket:
                details_order.setdefault(case, []).append(name)
            bucket[name] = (result, name, detail)
    for case, bucket in list(details.items()):
        details[case] = [bucket[n] for n in details_order.get(case, [])]

order = {'ENV': 0, 'INSTALL': 1, 'BM': 2, 'TREE': 3, 'DRAG': 4, 'PERSIST': 5}
def sort_key(cid):
    dom = cid.split('-')[0]
    return (order.get(dom, 9), cid)

lines = []
lines.append('# Favorites × PhpStorm 2026.3 GUI 自动化测试报告\n')
lines.append('- run-id: `%s`' % run_id)
lines.append('- 开始: %s' % start)
lines.append('- 结束: %s' % end)
lines.append('- 证据目录: `%s`' % os.path.dirname(tsv))
lines.append('- 执行环境: gs-mac（macOS + PhpStorm 2026.3，Peekaboo 4.9.10，Screen Recording 未授予，全部断言走 AX/XML/日志）\n')

lines.append('## 阶段退出码\n')
lines.append('| 阶段 | 退出码 | 说明 |')
lines.append('|---|---|---|')
for stage, label, note in [
    ('env', '环境自检', '0 全通；2 有降级项；1 阻塞'),
    ('install', '安装与启动', '0 全通'),
    ('smoke', 'P0 冒烟', '0 全通'),
    ('drag', '拖动排序', '0 全通（允许 BLOCKED）'),
    ('persist', '日志与持久化', '0 全通'),
]:
    lines.append('| %s | %s | %s |' % (label, stage_rc[stage], note))
lines.append('')

lines.append('## 用例结果\n')
lines.append('| 用例 | 结果 | 证据目录 | 关键失败/跳过原因 |')
lines.append('|---|---|---|---|')
pass_n = fail_n = skip_n = 0
for cid in sorted(cases, key=sort_key):
    result = cases[cid]
    if result == 'PASS':
        pass_n += 1
    elif result == 'FAIL':
        fail_n += 1
    else:
        skip_n += 1
    reasons = []
    for r, name, detail in details.get(cid, []):
        if r in ('FAIL', 'SKIP'):
            reasons.append('%s: %s %s' % (r, name, detail))
    reason_text = '; '.join(reasons[:3]).replace('|', '/')
    if len(reasons) > 3:
        reason_text += ' …(+%d)' % (len(reasons) - 3)
    lines.append('| %s | **%s** | `%s/%s` | %s |' % (cid, result, os.path.dirname(tsv), cid, reason_text))
if not cases:
    lines.append('| - | - | - | 本轮没有产生任何用例结果（见阶段退出码与控制台输出） |')
lines.append('')
lines.append('**合计**: PASS=%d FAIL=%d SKIP=%d\n' % (pass_n, fail_n, skip_n))

if fail_n:
    lines.append('## 失败详情\n')
    for cid in sorted(cases, key=sort_key):
        if cases[cid] != 'FAIL':
            continue
        lines.append('### %s\n' % cid)
        for r, name, detail in details.get(cid, []):
            if r == 'FAIL':
                lines.append('- `%s` — %s' % (name, detail))
        lines.append('')

skips = [(cid, name, detail) for cid, rows in details.items() for r, name, detail in rows if r == 'SKIP']
if skips:
    lines.append('## 跳过/降级说明\n')
    seen = set()
    for cid, name, detail in skips:
        key = (cid, name)
        if key in seen:
            continue
        seen.add(key)
        lines.append('- `%s` `%s` — %s' % (cid, name, detail))
    lines.append('')

lines.append('## 判定口径\n')
lines.append('- 唯一强断言：`.idea/favorites.xml` / `favorites.global.xml` / `favorites.shared.xml` / `favorites.rules.xml` 的语义（忽略 `createdTime`）')
lines.append('- 次强断言：`idea.log` 增量关键字（拖动排序、gutter provider、异常关键字必须为 0）')
lines.append('- 界面断言：`peekaboo see --tree --no-screenshot --json` 的元素 label/role/bounds（Screen Recording 未授予，像素截图不作为判定依据）')
lines.append('- 拖拽本身不可验证：以 XML 顺序 + 日志为准，未生效记 SKIP/BLOCKED 并保留坐标与快照')

with open(out, 'w', encoding='utf-8') as fh:
    fh.write('\n'.join(lines) + '\n')
print('report: %s' % out)
print('PASS=%d FAIL=%d SKIP=%d' % (pass_n, fail_n, skip_n))
PY
# ////////////////  报告生成  end  //////////////////


# ////////////////  全局配置恢复（可选）  start  //////////////////
if [ "$RESTORE_GLOBAL" -eq 1 ]; then
    pk_log "按 --restore-global 恢复三份全局 XML（备份目录: $EVIDENCE_DIR/_global-backup）"
    global_restore
fi
# ////////////////  全局配置恢复（可选）  end  //////////////////


# ////////////////  控制台摘要  start  //////////////////
pk_log "========== 一轮测试结束 =========="
pk_log "报告: $EVIDENCE_DIR/report.md"
if [ -f "$EVIDENCE_DIR/report.md" ]; then
    grep -E '^\*\*合计\*\*|^\| 合计' "$EVIDENCE_DIR/report.md" 2>/dev/null || true
fi
printf '\n阶段退出码: env=%s install=%s smoke=%s drag=%s persist=%s\n' \
    "$STAGE_ENV_RC" "$STAGE_INSTALL_RC" "$STAGE_SMOKE_RC" "$STAGE_DRAG_RC" "$STAGE_PERSIST_RC"
printf '证据目录: %s\n' "$EVIDENCE_DIR"
printf '查看报告: less "%s/report.md"\n' "$EVIDENCE_DIR"
# ////////////////  控制台摘要  end  //////////////////

# 退出码：环境阻塞或任一用例 FAIL 都算失败
if [ "$STAGE_ENV_RC" -eq 1 ]; then
    exit 1
fi
if grep -q '	FAIL	' "$RESULTS_TSV" 2>/dev/null; then
    # 只统计 case 级别 FAIL
    if awk -F'\t' '$1=="case" && $3=="FAIL" {found=1} END {exit found?0:1}' "$RESULTS_TSV"; then
        exit 1
    fi
fi
exit 0
