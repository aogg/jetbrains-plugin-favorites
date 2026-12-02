#!/usr/bin/env bash
# install_plugin_fs.sh —— 文件系统兜底安装（GUI 安装明确失败时才使用）
# 做法：把插件 zip 解压到 <IDE配置目录>/plugins/favorites（剥掉 zip 顶层目录，保证 plugins/favorites/lib/*.jar），
#       再重启 IDE 让插件被加载。
# 幂等：plugins/favorites 下已有同版本 instrumented jar 时默认跳过（--force 覆盖重装）。
# 用法：
#   bash install_plugin_fs.sh [--zip <zip路径>] [--force] [--no-restart] [--evidence-dir <目录>]
# 退出码：0=安装完成（含「已安装跳过」）；1=失败
# 注意：本脚本会先确保 IDE 已退出，再改文件，最后（默认）重新启动 IDE 打开测试项目。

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

FORCE=0
NO_RESTART=0
AUX_DIR="$EVIDENCE_DIR/INSTALL-01-fs-aux"

# 解析参数
while [ $# -gt 0 ]; do
    case "$1" in
        --zip) PLUGIN_ZIP="$2"; shift 2 ;;
        --force) FORCE=1; shift ;;
        --no-restart) NO_RESTART=1; shift ;;
        --evidence-dir) AUX_DIR="$2"; shift 2 ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

ensure_dir "$AUX_DIR"
TARGET_DIR="$IDE_PLUGINS_DIR/$PLUGIN_NAME"

pk_log "===== 文件系统兜底安装开始 ====="

# ////////////////  校验参数与前置  start  //////////////////
if [ -z "${PLUGIN_ZIP:-}" ] || [ ! -f "$PLUGIN_ZIP" ]; then
    if ! env_resolve_zip; then
        pk_err "未找到插件 zip（可用 --zip 指定）"
        exit 1
    fi
fi
[ -f "$PLUGIN_ZIP" ] || { pk_err "zip 不存在: $PLUGIN_ZIP"; exit 1; }
pk_log "待安装 zip: $PLUGIN_ZIP"
# ////////////////  校验参数与前置  end  //////////////////


# ////////////////  幂等检查  start  //////////////////
EXISTING_JAR=""
if [ -d "$TARGET_DIR/lib" ]; then
    EXISTING_JAR="$(ls "$TARGET_DIR"/lib/instrumented-*-"$PLUGIN_VERSION".jar 2>/dev/null | head -n 1 || true)"
fi
if [ -n "$EXISTING_JAR" ] && [ "$FORCE" -eq 0 ]; then
    pk_log "已安装 ${PLUGIN_VERSION}（${EXISTING_JAR}），跳过解压"
    echo "STATUS=ALREADY_INSTALLED"
    echo "TARGET=$TARGET_DIR"
    exit 0
fi
# ////////////////  幂等检查  end  //////////////////


# ////////////////  停止 IDE  start  //////////////////
if ide_running; then
    pk_log "安装前先退出 IDE（文件被占用时解压会失败）"
    if ! os_quit_ide "$T_IDE_START"; then
        pk_err "IDE 无法退出，放弃文件系统安装"
        exit 1
    fi
fi
# ////////////////  停止 IDE  end  //////////////////


# ////////////////  解压  start  //////////////////
ensure_dir "$IDE_PLUGINS_DIR"
if [ -d "$TARGET_DIR" ]; then
    pk_log "清理旧安装目录: $TARGET_DIR"
    rm -rf "$TARGET_DIR"
fi
ensure_dir "$TARGET_DIR"

python3 - "$PLUGIN_ZIP" "$TARGET_DIR" <<'PY'
"""把插件 zip 解压到目标目录，并剥掉唯一的顶层目录（Gradle buildPlugin 产物带包名目录）"""
import os
import sys
import zipfile

src, dst = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(src) as z:
    names = [n for n in z.namelist() if n and not n.startswith('__MACOSX')]
    files = [n for n in names if not n.endswith('/')]
    tops = set(n.split('/')[0] for n in files)
    strip = len(tops) == 1 and all('/' in n for n in files)
    count = 0
    for name in files:
        rel = name.split('/', 1)[1] if strip and '/' in name else name
        if not rel:
            continue
        target = os.path.join(dst, rel)
        parent = os.path.dirname(target)
        if parent:
            os.makedirs(parent, exist_ok=True)
        with z.open(name) as src_fh, open(target, 'wb') as out_fh:
            out_fh.write(src_fh.read())
        count += 1
    print('extracted_files=%d strip_top=%s tops=%s' % (count, strip, sorted(tops)))
PY
# ////////////////  解压  end  //////////////////


# ////////////////  校验结构  start  //////////////////
JAR_COUNT="$(ls "$TARGET_DIR"/lib/*.jar 2>/dev/null | wc -l | tr -d ' ')"
INSTRUMENTED="$(ls "$TARGET_DIR"/lib/instrumented-*.jar 2>/dev/null | head -n 1 || true)"
PKG_XML_OK=0
[ -f "$TARGET_DIR/META-INF/plugin.xml" ] && PKG_XML_OK=1

{
    echo "target=$TARGET_DIR"
    echo "jar_count=$JAR_COUNT"
    echo "instrumented_jar=$INSTRUMENTED"
    echo "has_META-INF_plugin.xml=$PKG_XML_OK"
    ls -la "$TARGET_DIR" 2>/dev/null
    ls -la "$TARGET_DIR/lib" 2>/dev/null
} >"$AUX_DIR/fs-install.txt" 2>&1

if [ "$JAR_COUNT" -lt 1 ] || [ -z "$INSTRUMENTED" ]; then
    pk_err "解压后结构不正确（lib/*.jar 缺失或 instrumented jar 不在），详见 $AUX_DIR/fs-install.txt"
    exit 1
fi
if [ -d "$TARGET_DIR/$PLUGIN_NAME" ]; then
    pk_err "检测到嵌套目录 $TARGET_DIR/${PLUGIN_NAME}（结构错误）"
    exit 1
fi
case "$(basename "$INSTRUMENTED")" in
    *"$PLUGIN_VERSION"*) pk_log "版本校验通过: $(basename "$INSTRUMENTED")" ;;
    *) pk_err "instrumented jar 名不含版本 $PLUGIN_VERSION: $INSTRUMENTED"; exit 1 ;;
esac
# ////////////////  校验结构  end  //////////////////


# ////////////////  重启 IDE  start  //////////////////
if [ "$NO_RESTART" -eq 1 ]; then
    pk_log "--no-restart：不启动 IDE"
else
    pk_log "启动 IDE 打开项目: $PROJ"
    os_open_project "$PROJ" || { pk_err "open -na 启动失败"; exit 1; }
    # 轮询等待主窗口出现（最多 T_IDE_START 秒）
    i=0
    while [ "$i" -lt "$T_IDE_START" ]; do
        if pk_windows_json "$AUX_DIR/windows-after-fs-install.json" >/dev/null 2>&1; then
            WIN_CNT="$(python3 -c '
import json,sys
with open(sys.argv[1], encoding="utf-8") as fh:
    d = json.load(fh)
print(len((d.get("data") or {}).get("windows") or []))' "$AUX_DIR/windows-after-fs-install.json" 2>/dev/null || echo 0)"
            if [ "${WIN_CNT:-0}" -gt 0 ]; then
                pk_log "IDE 主窗口已出现（${i}s，windows=${WIN_CNT}）"
                break
            fi
        fi
        sleep 1
        i=$((i + 1))
    done
    if [ "$i" -ge "$T_IDE_START" ]; then
        pk_err "IDE 启动超时（${T_IDE_START}s 内未见窗口）"
        exit 1
    fi
fi
# ////////////////  重启 IDE  end  //////////////////

echo "STATUS=INSTALLED"
echo "TARGET=$TARGET_DIR"
echo "ZIP=$PLUGIN_ZIP"
pk_log "===== 文件系统兜底安装完成 ====="
