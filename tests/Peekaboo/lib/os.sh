#!/usr/bin/env bash
# lib/os.sh —— AppleScript（System Events）封装：激活、前台断言、键盘、粘贴、菜单、退出、通知/对话框探测
# 说明：Screen Recording 未授予时，像素截图不可用；键盘与菜单操作走 System Events（已实测可用），
#       元素级点击走 lib/pk.sh 的坐标点击（AX bounds → CGEvent）。
# 兼容性：macOS bash 3.2；所有路径/文案都加引号。

# ////////////////  AppleScript 基础  start  //////////////////

# 把文本转义进 AppleScript 字符串（反斜杠、双引号）
as_quote() {
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

# 执行 AppleScript 片段（带超时），stdout 原样返回
# 用法：os_applescript 'tell application "System Events" to ...'
os_applescript() {
    local script="$1"
    with_timeout 30 osascript -e "$script" 2>/dev/null
}

# 修饰键串 → AppleScript using 子句
# 用法：as_mods "cmd,shift" → "command down, shift down"；空串返回空
as_mods() {
    local mods="${1:-}" item out
    out=""
    [ -z "$mods" ] && { printf '%s' ""; return 0; }
    local oldifs="$IFS"
    IFS=','
    for item in $mods; do
        item="$(printf '%s' "$item" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        case "$item" in
            cmd|command) out="$out, command down" ;;
            shift) out="$out, shift down" ;;
            option|alt) out="$out, option down" ;;
            ctrl|control) out="$out, control down" ;;
            fn) out="$out, fn down" ;;
            "") : ;;
            *) pk_warn "未知修饰键: $item" ;;
        esac
    done
    IFS="$oldifs"
    # 去掉开头的 ", "
    printf '%s' "$out" | sed -e 's/^, //'
}

# ////////////////  AppleScript 基础  end  //////////////////


# ////////////////  应用与前台  start  //////////////////

# 激活应用（不启动它；未运行则返回 1）
os_activate_app() {
    local app="${1:-$IDE_NAME}"
    local probe
    probe="$(os_applescript "tell application \"System Events\" to return (exists process \"$(as_quote "$app")\")")"
    if [ "$probe" != "true" ]; then
        pk_warn "应用未运行，无法激活: $app"
        return 1
    fi
    os_applescript "tell application \"System Events\" to tell process \"$(as_quote "$app")\" to set frontmost to true" >/dev/null 2>&1
    sleep_s 0.2
    return 0
}

# 当前前台应用名
os_frontmost() {
    os_applescript "tell application \"System Events\" to return name of first application process whose frontmost is true"
}

# 应用名比较（大小写不敏感）
# 实测（gs-mac, PhpStorm 2026.3）：System Events 返回的进程名是 **[小写] `phpstorm`**，
# 而 IDE_NAME 是 `PhpStorm`；此前直接 `[ "$cur" = "$app" ]` 恒为假，导致
# os_assert_frontmost 一直返回 1，进而所有「动作前断言前台」的调用（GUI 安装、Alt+2 开
# 工具窗口、粘贴文本、查找操作）都在第一步就直接 return 1 —— 表现为 INSTALL-01 GUI 路径
# 空转 3 轮、INSTALL-04 打开工具窗口失败，但实际 IDE 一直就在前台。
os_name_eq() {
    local a b
    a="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
    b="$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')"
    [ "$a" = "$b" ]
}

# 断言目标应用在前台（不一致时尝试激活一次；仍不一致返回 1）
os_assert_frontmost() {
    local app="${1:-$IDE_NAME}"
    local cur
    cur="$(os_frontmost)"
    if os_name_eq "$cur" "$app"; then
        return 0
    fi
    pk_warn "前台应用为 [$cur]，尝试激活 [$app]"
    os_activate_app "$app" >/dev/null 2>&1 || true
    sleep_s 0.3
    cur="$(os_frontmost)"
    os_name_eq "$cur" "$app"
}

# 通用进程判断：是否有名为 <name> 的应用进程（走 pgrep -x，用于 Finder 之类）
os_app_running() {
    local name="${1:-$IDE_NAME}"
    pgrep -x "$name" >/dev/null 2>&1
}

# 判断某应用进程是否存在（走 System Events，避免 pgrep 大小写敏感问题）
# 用法：os_process_exists <应用名>
os_process_exists() {
    local app="$1"
    local out
    out="$(os_applescript "tell application \"System Events\" to return (exists process \"$(as_quote "$app")\")")"
    [ "$out" = "true" ]
}

# 判断 IDE 是否在运行（走完整路径匹配，避免误判）
os_ide_running() {
    ide_running
}

# ////////////////  应用与前台  end  //////////////////


# ////////////////  键盘与粘贴  start  //////////////////

# 发送按键（文本 keystroke），mods 形如 "cmd,shift"
# 用法：os_keystroke "v" "cmd"
os_keystroke() {
    local text="$1"
    local mods="${2:-}"
    local using q
    q="$(as_quote "$text")"
    using="$(as_mods "$mods")"
    if [ -n "$using" ]; then
        os_applescript "tell application \"System Events\" to keystroke \"$q\" using {$using}" >/dev/null 2>&1
    else
        os_applescript "tell application \"System Events\" to keystroke \"$q\"" >/dev/null 2>&1
    fi
}

# 发送物理键（key code），mods 形如 "cmd,shift"
# 常用键码：return=36 enter=76 tab=48 esc=53 delete=51 fwddelete=117 f2=120 f11=103 f12=111 up=126 down=125 left=123 right=124
#
# 实测修订（2026-12-02，GUI 会话）：
#   ① 必须写成 `tell process "phpstorm" to key code ...`：裸 `tell application "System Events" to key code`
#      在本机经常落到 Terminal / 前台窗口，按键静默丢失（表现为「Cmd+Up 不动光标」）。
#   ② 每次按键前先激活 IDE 并校验前台，避免 Terminal 抢回焦点后键事件打空。
#   ③ 事件投递有偶发丢失，动作后由调用方用 AX（光标行号/条数）验证，这里只负责投递并重试一次。
os_keycode() {
    local code="$1"
    local mods="${2:-}"
    local using app n rc
    app="${IDE_PROC_NAME:-phpstorm}"
    using="$(as_mods "$mods")"
    n=0
    while [ "$n" -lt 2 ]; do
        n=$((n + 1))
        # 轻量激活：只发 set frontmost（不做前台查询，避免模态弹窗下 osascript 长时间阻塞）
        osascript -e "tell application \"System Events\" to tell process \"$(as_quote "$app")\" to set frontmost to true" >/dev/null 2>&1 || true
        sleep_s 0.12
        if [ -n "$using" ]; then
            with_timeout "$PK_ACT_TIMEOUT" osascript -e "tell application \"System Events\" to tell process \"$(as_quote "$app")\" to key code $code using {$using}" >/dev/null 2>&1
        else
            with_timeout "$PK_ACT_TIMEOUT" osascript -e "tell application \"System Events\" to tell process \"$(as_quote "$app")\" to key code $code" >/dev/null 2>&1
        fi
        rc=$?
        [ "$rc" -eq 0 ] && break
        sleep_s 0.2
    done
    sleep_s 0.12
    return "$rc"
}

# 发送单个按键（return / esc 等常用键的语义封装）
os_press_enter() { os_keycode 36 ""; }
os_press_esc() { os_keycode 53 ""; }

# 激活 IDE 并确认它真的在前台（大小写不敏感；失败时用 open -a 兜底）
# 返回 0=已在前台；1=仍不在前台
os_activate_ide() {
    local app cur
    app="${IDE_PROC_NAME:-phpstorm}"
    if os_process_exists "$IDE_NAME" 2>/dev/null || ide_running; then
        osascript -e "tell application \"System Events\" to tell process \"$app\" to set frontmost to true" >/dev/null 2>&1 || true
    fi
    sleep_s 0.18
    cur="$(os_frontmost)"
    os_name_eq "$cur" "$IDE_NAME" && return 0
    os_name_eq "$cur" "$app" && return 0
    # 兜底：open -a 激活（会抢前台，但只在 set frontmost 无效时用）
    open -a "$IDE_APP" >/dev/null 2>&1 || true
    sleep_s 0.3
    cur="$(os_frontmost)"
    os_name_eq "$cur" "$IDE_NAME"
}

# 写入剪贴板（中文无法 keystroke，只能 pbcopy + Cmd+V）
os_copy_text() {
    printf '%s' "$1" | pbcopy
}

# 读剪贴板（用于校验粘贴是否生效）
os_clipboard_text() {
    pbpaste 2>/dev/null || true
}

# 粘贴文本：写剪贴板 → 断言前台 → Cmd+V
# 用法：os_paste_text "文本" [app]
os_paste_text() {
    local text="$1"
    local app="${2:-$IDE_NAME}"
    os_copy_text "$text"
    if ! os_assert_frontmost "$app"; then
        pk_err "粘贴前前台不是 ${app}，放弃"
        return 1
    fi
    os_keycode 9 "cmd"   # 9 = v
    sleep_s 0.3
    return 0
}

# 输入纯 ASCII 文本（走 keystroke，避免剪贴板污染）；中文一律用 os_paste_text
os_type_ascii() {
    local text="$1"
    local app="${2:-$IDE_NAME}"
    if ! os_assert_frontmost "$app"; then
        pk_err "输入前前台不是 ${app}，放弃"
        return 1
    fi
    os_keystroke "$text" ""
    sleep_s 0.2
}

# 全选并删除（清空输入框）
os_clear_field() {
    os_keycode 0 "cmd"    # 0 = a
    sleep_s 0.15
    os_keycode 51 ""      # 51 = delete
    sleep_s 0.15
}

# ////////////////  键盘与粘贴  end  //////////////////


# ////////////////  菜单  start  //////////////////

# 拆分菜单路径："A > B > C" → 全局数组 OS_SEGS / OS_SEG_N
OS_SEGS=()
OS_SEG_N=0
os_split_path() {
    OS_SEGS=()
    OS_SEG_N=0
    local norm seg oldifs
    norm="$(printf '%s' "$1" | sed -e 's/[[:space:]]*>[[:space:]]*/|/g')"
    oldifs="$IFS"
    IFS='|'
    for seg in $norm; do
        seg="$(printf '%s' "$seg" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        [ -z "$seg" ] && continue
        OS_SEGS+=("$seg")
    done
    IFS="$oldifs"
    OS_SEG_N=${#OS_SEGS[@]}
}

# 点击菜单栏路径（支持中文、支持多级子菜单）
# 用法：os_menu_click "PhpStorm > Settings…" [app]
os_menu_click() {
    local path="$1"
    local app="${2:-$IDE_NAME}"
    local cur i q
    os_split_path "$path"
    if [ "$OS_SEG_N" -lt 2 ]; then
        pk_err "菜单路径至少需要两级（菜单栏项 > 菜单项）: $path"
        return 2
    fi
    os_activate_app "$app" >/dev/null 2>&1 || true
    cur="menu bar 1"
    i=0
    while [ "$i" -lt "$OS_SEG_N" ]; do
        q="$(as_quote "${OS_SEGS[$i]}")"
        if [ "$i" -eq 0 ]; then
            cur="menu bar item \"$q\" of $cur"
        else
            cur="menu item \"$q\" of menu 1 of $cur"
        fi
        i=$((i + 1))
    done
    local rc
    os_applescript "tell application \"System Events\" to tell process \"$(as_quote "$app")\" to click $cur" >/dev/null 2>&1
    rc=$?
    sleep_s 0.3
    return $rc
}

# 判断菜单项是否存在（用于动态发现菜单文案，规避语言差异）
# 用法：os_menu_item_exists "A > B" [app]
os_menu_item_exists() {
    local path="$1"
    local app="${2:-$IDE_NAME}"
    local cur i q out
    os_split_path "$path"
    if [ "$OS_SEG_N" -lt 2 ]; then
        return 1
    fi
    cur="menu bar 1"
    i=0
    while [ "$i" -lt "$OS_SEG_N" ]; do
        q="$(as_quote "${OS_SEGS[$i]}")"
        if [ "$i" -eq 0 ]; then
            cur="menu bar item \"$q\" of $cur"
        else
            cur="menu item \"$q\" of menu 1 of $cur"
        fi
        i=$((i + 1))
    done
    out="$(os_applescript "tell application \"System Events\" to tell process \"$(as_quote "$app")\" to return (exists $cur)")"
    [ "$out" = "true" ]
}

# ////////////////  菜单  end  //////////////////


# ////////////////  IDE 生命周期  start  //////////////////

# 打开项目（无实例时新起 IDE；有实例时用 open 走既有实例）
os_open_project() {
    local proj="${1:-$PROJ}"
    [ -d "$proj" ] || { pk_err "项目目录不存在: $proj"; return 1; }
    if [ ! -d "$IDE_APP" ]; then
        pk_err "IDE 应用不存在: $IDE_APP"
        return 1
    fi
    open -na "$IDE_APP" --args "$proj"
    return $?
}

# 优雅退出任意应用：AppleScript quit → 等 pid 消失 → 超时返回 1（不 kill，调用方可自行处理）
# 用法：os_quit_app <应用名> [超时秒]
os_quit_app() {
    local app="$1"
    local tmo="${2:-60}"
    local i
    if ! os_process_exists "$app"; then
        pk_log "应用未运行: $app"
        return 0
    fi
    osascript -e "quit app \"$app\"" >/dev/null 2>&1 || \
        osascript -e "tell application \"$app\" to quit" >/dev/null 2>&1 || true
    i=0
    while [ "$i" -lt "$tmo" ]; do
        if ! os_process_exists "$app"; then
            return 0
        fi
        sleep 1
        i=$((i + 1))
    done
    return 1
}

# 优雅退出 IDE：AppleScript quit → 等 pid 消失 → TERM → KILL
# 用法：os_quit_ide [总超时秒]
# 实测修订：2026.3 上 AppleScript quit 常常不返回（被启动期气泡/模态框拦住），
# 原先会干等满 180s 才 TERM，每个用例多花约 3 分钟。现在只给 20s 优雅窗口（T_IDE_QUIT_GRACE），
# 之后立即 TERM（再 20s 不消失则 KILL），总时长仍受参数上限约束。
os_quit_ide() {
    local tmo="${1:-$T_IDE_START}"
    local grace="${T_IDE_QUIT_GRACE:-20}"
    if [ "$grace" -gt "$tmo" ]; then grace="$tmo"; fi
    local i pid_list
    if ! ide_running; then
        pk_log "IDE 未运行，无需退出"
        return 0
    fi
    pk_log "请求 IDE 优雅退出"
    osascript -e "tell application id \"$IDE_BUNDLE_ID\" to quit" >/dev/null 2>&1 || \
        osascript -e "tell application \"$IDE_NAME\" to quit" >/dev/null 2>&1 || true
    i=0
    while [ "$i" -lt "$grace" ]; do
        if ! ide_running; then
            pk_log "IDE 已退出（${i}s）"
            return 0
        fi
        sleep 1
        i=$((i + 1))
    done
    pk_warn "IDE 优雅退出超时（${grace}s），发送 SIGTERM"
    pid_list="$(ide_pids)"
    [ -n "$pid_list" ] && kill -TERM $pid_list 2>/dev/null || true
    i=0
    while [ "$i" -lt 20 ]; do
        if ! ide_running; then
            pk_log "IDE 被 SIGTERM 结束"
            return 0
        fi
        sleep 1
        i=$((i + 1))
    done
    pk_err "IDE 仍存活，发送 SIGKILL"
    pid_list="$(ide_pids)"
    [ -n "$pid_list" ] && kill -KILL $pid_list 2>/dev/null || true
    sleep 2
    ide_running && return 1
    return 0
}

# 清场：确保没有残留 IDE 实例（多个实例会导致 window list 命中错窗口）
os_clean_ide_processes() {
    local pid_list
    pid_list="$(ide_pids)"
    if [ -n "$pid_list" ]; then
        pk_warn "发现残留 IDE 进程: ${pid_list}，强制结束"
        kill -TERM $pid_list 2>/dev/null || true
        sleep 3
        pid_list="$(ide_pids)"
        [ -n "$pid_list" ] && kill -KILL $pid_list 2>/dev/null || true
        sleep 2
    fi
    ! ide_running
}

# 隐藏所有工具窗口：优先 Cmd+Shift+F12（IntelliJ 默认键位），失败再走 Find Action
os_hide_all_tool_windows() {
    if ! os_assert_frontmost "$IDE_NAME"; then
        return 1
    fi
    os_keycode 111 "cmd,shift"   # 111 = F12
    sleep_s "$T_SETTLE"
    if os_tool_window_visible; then
        pk_warn "Cmd+Shift+F12 未隐藏工具窗口，改走查找操作"
        os_find_action "$RX_HIDE_TOOLWIN"
        sleep_s "$T_SETTLE"
    fi
    return 0
}

# 通过「查找操作」执行动作
#
# 实测修订（2026-12-02，GUI 会话）：
#   ① 合成 Cmd+Shift+A **打不开** 查找操作（本轮实测：键事件被当成普通字符落进编辑器，
#      把 a.php 第 4 行写成 `class AServicea`，已用 Cmd+Z 还原）；改为走菜单栏
#      「帮助 > 查找操作…」（System Events 菜单点击稳定可用）。
#   ② 查找操作是轻量弹窗，不进 AX 树、也不进 window list，只能靠「粘贴文本 + 截图」确认；
#      因此这里只负责投递，是否命中由调用方用结果（弹窗/条数/截图）判断。
#   ③ 弹窗里第一行常被模糊匹配的无关项（如「西文」）占据，用 --down 指定需要按几次 Down。
#
# 用法：os_find_action <查询文本> [--down N] [--enter] [--no-enter]
#   默认：粘贴后按 Down 0 次、Enter 1 次（=执行高亮项）
os_find_action() {
    local query="" downs=0 do_enter=1
    while [ $# -gt 0 ]; do
        case "$1" in
            --down) downs="$2"; shift 2 ;;
            --enter) do_enter=1; shift ;;
            --no-enter) do_enter=0; shift ;;
            *) query="$1"; shift ;;
        esac
    done
    if [ -z "$query" ]; then
        pk_err "os_find_action 需要查询文本"
        return 2
    fi
    os_open_find_action || return 1
    # 确认弹窗真的出现了（System Events 的窗口数 > 1）；否则回车会落进编辑器正文
    local _n _t=0
    while [ "$_t" -lt 12 ]; do
        _n="$(osascript -e "tell application \"System Events\" to tell process \"${IDE_PROC_NAME:-phpstorm}\" to return count of windows" 2>/dev/null)"
        case "$_n" in ''|*[!0-9]*) _n=1 ;; esac
        [ "$_n" -gt 1 ] && break
        sleep_s 0.3
        _t=$((_t + 1))
    done
    if [ "${_n:-1}" -le 1 ]; then
        pk_err "查找操作弹窗未出现（窗口数=${_n:-1}）"
        return 1
    fi
    sleep_s 0.4
    os_clear_field
    os_paste_text "$query" || return 1
    sleep_s 0.7
    local i=0
    while [ "$i" -lt "$downs" ]; do
        os_keycode 125 ""      # Down
        sleep_s 0.2
        i=$((i + 1))
    done
    if [ "$do_enter" -eq 1 ]; then
        os_keycode 36 ""       # Return
        sleep_s "$T_SETTLE"
    fi
    return 0
}

# 打开「查找操作」弹窗（菜单路径：帮助 > 查找操作…；英文界面 Help > Find Action…）
os_open_find_action() {
    os_activate_ide >/dev/null 2>&1 || true
    if os_menu_click "帮助 > 查找操作…" "$IDE_NAME" >/dev/null 2>&1; then
        return 0
    fi
    if os_menu_click "Help > Find Action..." "$IDE_NAME" >/dev/null 2>&1; then
        return 0
    fi
    pk_err "无法打开查找操作（菜单 帮助 > 查找操作… 不存在？）"
    return 1
}

# 查找操作弹窗里粘贴并执行（不做 Down，直接用返回键；Down 次数由调用方决定）
# 用法：os_find_action_run <查询文本> [down次数] [额外Enter次数]
os_find_action_run() {
    local query="$1"
    local downs="${2:-0}"
    local enters="${3:-1}"
    local i
    os_find_action "$query" --down "$downs" --no-enter || return 1
    i=0
    while [ "$i" -lt "$enters" ]; do
        os_keycode 36 ""
        sleep_s "$T_SETTLE"
        i=$((i + 1))
    done
    return 0
}

# 工具窗口是否可见（用窗口列表 + AX 文案粗判；具体节点断言交给 lib/ax.sh）
os_tool_window_visible() {
    local out
    out="$(os_ui_windows)"
    printf '%s' "$out" | grep -q "${RX_FAVORITES}" && return 0
    return 1
}

# 等待 IDE 就绪：进程在跑 + AX 树有足够元素（主窗口内容已渲染）
# 用法：ide_wait_ready [超时秒]
ide_wait_ready() {
    local tmo="${1:-$T_IDE_READY}"
    local tmp i n
    tmp="$(mktemp /tmp/pk-ide-ready.XXXXXX)"
    i=0
    while [ "$i" -lt $((tmo * 2)) ]; do
        if ide_running && pk_see "$tmp" >/dev/null 2>&1; then
            n="$(ax_count "$tmp" 2>/dev/null || echo 0)"
            if [ "${n:-0}" -gt 10 ]; then
                rm -f "$tmp"
                return 0
            fi
        fi
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    rm -f "$tmp"
    return 1
}

# 启动 IDE 并等待就绪（已在运行则直接等就绪）
# 用法：ide_start [项目路径]
ide_start() {
    local proj="${1:-$PROJ}"
    if ide_running; then
        pk_warn "IDE 已在运行，跳过启动步骤"
        ide_wait_ready
        return $?
    fi
    os_open_project "$proj" || return 1
    ide_wait_ready
}

# 重启 IDE（先优雅退出，再启动）
# 用法：ide_restart [项目路径]
ide_restart() {
    local proj="${1:-$PROJ}"
    os_quit_ide "$T_IDE_START" || return 1
    sleep_s 1
    ide_start "$proj"
}

# 打开收藏工具窗口：先 Alt+2（插件接管键位），失败再用查找操作动作 id
# 依赖 lib/ax.sh 的 ax_wait_label（运行时解析）
# 实测修订：
#   ① Alt+2 是**切换**语义，工具窗口本来就开着时再按会把它关掉；必须先探测「项目收藏」根节点
#      是否已可见，已可见直接返回，不能盲按。
#   ② 探测标签必须用 RX_PROJECT_SCOPE（项目收藏），不能用 RX_FAVORITES —— 后者会命中主工具栏
#      「项目: FavoritesE2E，菜单」（含 Favorites 字样），导致「以为打开成功、实际窗口是关的」。
ide_open_tool_window() {
    if ! os_assert_frontmost "$IDE_NAME"; then
        return 1
    fi
    local probe
    probe="$(mktemp /tmp/pk-toolwin.XXXXXX)"
    if pk_see "$probe" >/dev/null 2>&1 && ax_has_label "$probe" "$RX_PROJECT_SCOPE"; then
        rm -f "$probe"
        pk_log "收藏工具窗口已打开（跳过 Alt+2，避免切换成关闭）"
        return 0
    fi
    rm -f "$probe"
    os_keycode 19 "option"     # 19 = 数字 2
    sleep_s "$T_SETTLE"
    if ax_wait_label "$RX_PROJECT_SCOPE" "$T_TREE_REFRESH"; then
        return 0
    fi
    pk_warn "Alt+2 未打开收藏工具窗口，改用查找操作动作名"
    os_find_action "显示/隐藏收藏工具窗口"
    sleep_s "$T_SETTLE"
    ax_wait_label "$RX_PROJECT_SCOPE" "$T_TREE_REFRESH"
}

# 关闭并再打开一次收藏工具窗口（用于「隐藏时元素消失」断言）
ide_toggle_tool_window() {
    if ! os_assert_frontmost "$IDE_NAME"; then
        return 1
    fi
    os_keycode 19 "option"
    sleep_s "$T_SETTLE"
}

# 处理启动期阻塞对话框（信任项目/试用/EULA/更新提示）：按正则点按钮，最多处理 5 个
# 用法：os_dismiss_blocking_dialogs [最多处理个数]
os_dismiss_blocking_dialogs() {
    local max="${1:-5}"
    local n i tmp
    n=0
    tmp="$(mktemp /tmp/pk-dialog.XXXXXX)"
    while [ "$n" -lt "$max" ]; do
        if ! os_dialog_present; then
            rm -f "$tmp"
            return 0
        fi
        os_activate_app "$IDE_NAME" >/dev/null 2>&1 || true
        if pk_see "$tmp" >/dev/null 2>&1; then
            # 按优先级尝试按钮文案：信任 > 继续 > 试用 > 确定 > 关闭
            for label in "信任|Trust" "继续|Continue" "试用|Evaluate|Start Trial" "确定|OK" "关闭|Close" "不导入|Do not import"; do
                if ax_has_label "$tmp" "$label"; then
                    ax_click_label "$tmp" "$label" >/dev/null 2>&1 || true
                    pk_log "已处理对话框按钮: $label"
                    sleep_s "$T_SETTLE"
                    break
                fi
            done
        else
            sleep_s "$T_SETTLE"
        fi
        n=$((n + 1))
    done
    rm -f "$tmp"
    return 0
}

# ////////////////  IDE 生命周期  end  //////////////////


# ////////////////  AX 探测（System Events 侧）  start  //////////////////

# 列出 IDE 的全部窗口：每行 `标题<TAB>子角色`
os_ui_windows() {
    local app="${1:-$IDE_NAME}"
    os_applescript "tell application \"System Events\"
set outText to \"\"
tell process \"$(as_quote "$app")\"
repeat with w in windows
set wName to \"\"
set wSub to \"\"
try
set wName to name of w
end try
try
set wSub to subrole of w
end try
set outText to outText & wName & tab & wSub & linefeed
end repeat
end tell
return outText
end tell"
}

# 是否存在模态对话框/表单（AXSheet / AXDialog / AXSystemDialog）
os_dialog_present() {
    local out
    out="$(os_ui_windows)"
    printf '%s' "$out" | grep -Eq "AXSheet|AXDialog|AXSystemDialog"
}

# 当前对话框的按钮文案（每行一个），用于按正则点按钮
os_dialog_buttons() {
    local app="${1:-$IDE_NAME}"
    os_applescript "tell application \"System Events\"
set outText to \"\"
tell process \"$(as_quote "$app")\"
repeat with w in windows
try
set outText to outText & (name of every button of w as text) & linefeed
end try
end repeat
end tell
return outText
end tell"
}

# 通知/提示气泡探测（AX 侧）：从 see 快照里找含通知关键字的元素
# 依赖 lib/pk.sh 的 pk_see 与 lib/ax.sh 的 ax_has_label（运行时解析，source 顺序无关）
os_notification_present() {
    local json="${1:-}"
    local rx="${2:-通知|Notification|已导入|Imported|错误|Error|警告|Warning}"
    if [ -z "$json" ] || [ ! -f "$json" ]; then
        return 1
    fi
    ax_has_label "$json" "$rx"
}

# ////////////////  AX 探测（System Events 侧）  end  //////////////////

# 在多窗口里找标签：先抓默认窗口，再依次尝试 window-index 0..3
# 用法：ide_find_label_any_window <label正则> [输出json路径]
# 命中返回 0，并把快照路径写入 AX_LAST_SEE
ide_find_label_any_window() {
    local rx="$1"
    local out="${2:-}"
    local tmp idx
    if [ -z "$out" ]; then
        tmp="$(mktemp /tmp/pk-anywin.XXXXXX)"
    else
        tmp="$out"
        ensure_dir "$(dirname "$tmp")"
    fi
    if pk_see "$tmp" >/dev/null 2>&1 && ax_has_label "$tmp" "$rx"; then
        AX_LAST_SEE="$tmp"
        return 0
    fi
    idx=0
    while [ "$idx" -le 3 ]; do
        if pk_see "$tmp" --window-index "$idx" >/dev/null 2>&1 && ax_has_label "$tmp" "$rx"; then
            AX_LAST_SEE="$tmp"
            pk_log "在 window-index=$idx 命中: $rx"
            return 0
        fi
        idx=$((idx + 1))
    done
    AX_LAST_SEE="$tmp"
    return 1
}
