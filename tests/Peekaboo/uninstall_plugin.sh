#!/usr/bin/env bash
# uninstall_plugin.sh —— 从 IDE 卸载 Favorites 插件（为「干净重装」做准备）
#
# 做法：退出 IDE（优雅 → TERM → KILL）→ 删除 <IDE 配置>/plugins/favorites → 可选重启 IDE。
# 说明：本轮 INSTALL-01 要验证「GUI 安装」这条路，必须先把上一轮用文件系统兜底装上的插件删掉，
#       否则 GUI 入口会走「已安装/更新」分支，无法证明它真的能完成一次全新安装。
#
# 用法：
#   bash uninstall_plugin.sh [--no-restart] [--keep-backup]
# 退出码：0=已卸载（或本来就没装）；1=失败
# 注意：本脚本会关闭 IDE；执行前请确保没有别的人在操作这台机器。

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/env.sh
. "$SCRIPT_DIR/lib/env.sh"
. "$SCRIPT_DIR/lib/os.sh"
. "$SCRIPT_DIR/lib/pk.sh"
. "$SCRIPT_DIR/lib/ax.sh"
. "$SCRIPT_DIR/lib/xml.sh"
. "$SCRIPT_DIR/lib/assert.sh"
. "$SCRIPT_DIR/lib/evidence.sh"
. "$SCRIPT_DIR/lib/ide.sh"

NO_RESTART=0
KEEP_BACKUP=0
while [ $# -gt 0 ]; do
    case "$1" in
        --no-restart) NO_RESTART=1; shift ;;
        --keep-backup) KEEP_BACKUP=1; shift ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

TARGET_DIR="$IDE_PLUGINS_DIR/$PLUGIN_NAME"
pk_log "===== 卸载插件: $TARGET_DIR ====="

# 1) 退出 IDE
if ide_running; then
    pk_log "退出 IDE（会先尝试优雅退出，20s 后 TERM）"
    if ! os_quit_ide "$T_IDE_START"; then
        pk_err "IDE 无法退出，放弃卸载"
        exit 1
    fi
fi

# 2) 删除插件目录
if [ -d "$TARGET_DIR" ]; then
    if [ "$KEEP_BACKUP" -eq 1 ]; then
        BAK="$TARGET_DIR.bak-$(date -u +%Y%m%dT%H%M%SZ)"
        pk_log "备份到 $BAK"
        mv "$TARGET_DIR" "$BAK" || { pk_err "备份失败"; exit 1; }
    else
        rm -rf "$TARGET_DIR" || { pk_err "删除失败: $TARGET_DIR"; exit 1; }
    fi
    pk_log "已删除 $TARGET_DIR"
else
    pk_log "插件目录不存在（本来就没装）: $TARGET_DIR"
fi

# 3) 可选重启
if [ "$NO_RESTART" -eq 0 ]; then
    pk_log "重新启动 IDE 打开项目: $PROJ"
    ide_start "$PROJ" || { pk_err "IDE 启动失败"; exit 1; }
    os_dismiss_blocking_dialogs 3
fi

echo "STATUS=UNINSTALLED"
echo "TARGET=$TARGET_DIR"
exit 0
