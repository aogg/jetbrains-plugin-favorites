package com.aogg.favorites.action

import com.aogg.favorites.helper.BookmarkRefreshHelper
import com.aogg.favorites.helper.FavoritesActionTexts
import com.aogg.favorites.model.Bookmark
import com.aogg.favorites.model.BookmarkType
import com.aogg.favorites.model.FavoriteScope
import com.aogg.favorites.model.FavoritesScopeResolver
import com.intellij.openapi.actionSystem.AnAction
import com.intellij.openapi.actionSystem.AnActionEvent
import com.intellij.openapi.actionSystem.CommonDataKeys
import com.intellij.openapi.actionSystem.PlatformDataKeys
import com.intellij.openapi.diagnostic.Logger
import com.intellij.openapi.editor.Editor
import com.intellij.openapi.fileEditor.FileDocumentManager
import com.intellij.openapi.fileEditor.FileEditorManager
import com.intellij.openapi.project.Project
import com.intellij.openapi.ui.Messages
import com.intellij.openapi.vfs.VirtualFile
import java.awt.Component
import java.util.*

/**
 * 添加匿名收藏动作
 * 支持编辑器、项目窗口、标签页上下文
 *
 * 1.2.0 双作用域语义（1.8.4 重订）：
 * - 1.8.4 起「按 (作用域,分组) 切换 + 允许重复加入多个列表」：
 *   目标分组已包含该位置→只从该分组移除；未包含→加入该分组；
 *   其它分组/作用域的既有收藏一律保留（同一内容可同时存在于多个收藏列表）；
 *   弹窗路径一律弹选择（不再有「全部已存在→不弹窗直接移除」捷径）；
 * - 弹出选择（1.5.x 起 [com.aogg.favorites.ui.ScopeGroupChooserPopup] 分组树：
 *   默认高亮上次使用的「作用域+分组」，选择后记住；1.8.4 起树上以 ✓ 标识已收藏分组），
 *   加入 GLOBAL/SHARED 时写入绝对路径；项目外位置只能加入 GLOBAL/SHARED；
 * - 项目视图多选批量：只弹一次选择，全部加入同一「作用域+分组」。
 *
 * 1.4.x 原生书签快捷键接管：实现 [ScopedAddAction]，
 * **键盘快捷键入口**（如原生 ToggleBookmark 的 F11 键位）与 **Ctrl+点击行号区手势**不弹作用域选择，
 * 直接按指定作用域的目标分组切换；1.5.x 起目标分组取「该作用域上次使用的分组」，
 * 无记忆/记忆已删除则回退默认「收藏」；**菜单/工具栏/右键菜单/查找操作等**原入口行为不变
 * （1.7.2 起弹「作用域+分组」选择，见 [com.aogg.favorites.nativebookmarks.isKeyboardShortcutInvocation]）。
 */
class AddAnonymousBookmarkAction : AnAction("添加收藏", "添加收藏", null), ScopedAddAction {

    override fun actionPerformed(e: AnActionEvent) {
        handleAction(e, fixedScope = null)
    }

    /**
     * 固定作用域执行入口（原生动作接管路径专用）：不弹作用域二选一，直接按 [scope] 执行
     */
    override fun performWithFixedScope(e: AnActionEvent, scope: FavoriteScope) {
        handleAction(e, fixedScope = scope)
    }

    /**
     * 统一入口：按上下文收集目标位置后处理（fixedScope 为空时保持原作用域选择行为）
     */
    private fun handleAction(e: AnActionEvent, fixedScope: FavoriteScope?) {
        val project = e.project ?: return

        // 弹窗锚点：触发动作的窗口/组件（1.8.3 修复多显示器多项目窗口并开时弹窗跑到另一屏幕：
        // 不能按「全局焦点窗口」定位，必须跟随触发 action 的窗口）
        val anchor = e.getData(PlatformDataKeys.CONTEXT_COMPONENT)

        // 尝试从编辑器获取位置
        val editor = e.getData(CommonDataKeys.EDITOR)
        if (editor != null) {
            handleEditorContext(project, editor, fixedScope, anchor)
            return
        }

        // 尝试从项目窗口获取文件/文件夹
        val virtualFiles = e.getData(CommonDataKeys.VIRTUAL_FILE_ARRAY)
        if (virtualFiles != null && virtualFiles.isNotEmpty()) {
            handleProjectContext(project, virtualFiles, fixedScope, anchor)
            return
        }

        // 尝试从标签页右键菜单获取文件（EditorTabPopupMenu）
        val virtualFile = e.getData(CommonDataKeys.VIRTUAL_FILE)
        if (virtualFile != null) {
            handleFileContext(project, virtualFile, editor, fixedScope, anchor)
            return
        }

        // 尝试从当前打开的文件获取
        val fileEditorManager = FileEditorManager.getInstance(project)
        val selectedFiles = fileEditorManager.selectedFiles
        if (selectedFiles.isNotEmpty()) {
            handleFileContext(project, selectedFiles[0], editor, fixedScope, anchor)
            return
        }

        Messages.showWarningDialog(
            project,
            "无法确定要收藏的位置。请在编辑器中选择一行，或在项目窗口中选择文件/文件夹。",
            "添加收藏失败"
        )
    }

    /**
     * 处理编辑器上下文（代码行收藏）
     */
    private fun handleEditorContext(project: Project, editor: Editor, fixedScope: FavoriteScope?, anchor: Component? = null) {
        val document = editor.document
        val currentOffset = editor.caretModel.offset
        val lineNumber = document.getLineNumber(currentOffset)

        val virtualFile = FileDocumentManager.getInstance()
            .getFile(document) ?: return

        // 构造行收藏目标位置（项目外文件 relativePath 为 null，只能加入全局收藏）
        val location = AddActionSupport.locationOf(project, virtualFile, lineNumber)
        processLocations(project, listOf(location.copy(type = BookmarkType.LINE)), lineMode = true, fixedScope = fixedScope, anchor = anchor)
    }

    /**
     * 处理项目窗口上下文（文件/文件夹收藏，支持多选批量）
     *
     * internal：文件/文件夹收藏的唯一实现——项目视图/编辑器标签页/导航栏右键的「添加收藏」由本类
     * actionPerformed 调用；收藏树右键的「添加收藏」经动作 id Favorites.AddAnonymousBookmark 复用本流程
     * （1.8.5 已删除「收藏文件夹/收藏文件」直捷动作，不再有第二个入口实现）。
     */
    internal fun handleProjectContext(project: Project, virtualFiles: Array<VirtualFile>, fixedScope: FavoriteScope?, anchor: Component? = null) {
        val locations = virtualFiles.map { AddActionSupport.locationOf(project, it, -1) }
        processLocations(project, locations, lineMode = false, fixedScope = fixedScope, anchor = anchor)
    }

    /**
     * 处理文件上下文（标签页收藏）
     */
    private fun handleFileContext(project: Project, virtualFile: VirtualFile, editor: Editor?, fixedScope: FavoriteScope?, anchor: Component? = null) {
        if (editor != null) {
            // 如果有编辑器，收藏当前行
            handleEditorContext(project, editor, fixedScope, anchor)
        } else {
            // 否则收藏文件
            processLocations(project, listOf(AddActionSupport.locationOf(project, virtualFile, -1)), lineMode = false, fixedScope = fixedScope, anchor = anchor)
        }
    }

    /**
     * 统一处理目标位置集合（1.8.4「按 (作用域,分组) 切换 + 允许重复加入多个列表」新语义）：
     * - 弹窗路径：一律弹 [com.aogg.favorites.ui.ScopeGroupChooserPopup]
     *   （删除旧版「全部已存在→不弹窗直接移除」捷径；弹窗树上标识已收藏分组）；
     *   确认 (scope, group) 后逐位置在目标分组上切换：目标分组已包含→只从该分组移除；
     *   未包含→加入该分组；其它分组/作用域的既有收藏一律不动（保留，形成同内容多列表重复）；
     * - 固定作用域路径（快捷键/gutter 手势，[ScopedAddAction.performWithFixedScope]）：
     *   目标分组=该作用域上次使用的分组，同样只在目标分组上切换，其它分组不动。
     *
     * @param lineMode true=编辑器行上下文（切换检测不限匿名/助记符）；false=文件/文件夹上下文（仅检测匿名收藏）
     * @param fixedScope 非空时直接按该作用域的目标分组切换（不弹选择）；null 时弹分组树选择并记住选择
     */
    private fun processLocations(
        project: Project,
        locations: List<AddActionSupport.PendingLocation>,
        lineMode: Boolean,
        fixedScope: FavoriteScope? = null,
        anchor: Component? = null
    ) {
        // ////////////////  校验参数  start  //////////////////////////////////////////
        if (locations.isEmpty()) return
        // 历史行为：行上下文切换检测该行全部类型收藏；文件/文件夹上下文仅检测匿名收藏
        val extra: (Bookmark) -> Boolean = if (lineMode) {
            { _: Bookmark -> true }
        } else {
            { it.isAnonymous() }
        }
        // ////////////////  校验参数  end  ////////////////////////////////////////////

        // ////////////////  准备数据：各位置的既有收藏（弹窗标识已收藏分组用）  start  //////
        // 多位置批量：任意一个位置命中的 (作用域,分组) 都标识（与弹窗「任一位置命中即标」口径一致）
        val existingGroups = locations
            .flatMap { AddActionSupport.findExisting(project, it, extra) }
            .map { it.scope to it.bookmark.listName }
            .toSet()
        // ////////////////  准备数据  end  ////////////////////////////////////////////

        // ////////////////  核心逻辑：固定作用域 → 读记忆取目标分组直接切换  start  /////////
        if (fixedScope != null) {
            // 不弹窗路径（原生快捷键接管/gutter 手势）：目标分组 = 该作用域上次使用的分组，无记忆则默认「收藏」
            val targetGroup = AddActionSupport.resolveTargetGroup(project, fixedScope)
            performToggleAtTarget(project, fixedScope, targetGroup, locations, extra, lineMode)
            return
        }
        // ////////////////  核心逻辑  end  ////////////////////////////////////////////

        // ////////////////  核心逻辑：弹窗路径一律弹分组树（1.8.4 起不再有"全部已存在直接移除"捷径）  start
        // 弹窗内已收藏分组带 ✓ 标识；确认 (作用域,分组) 后在目标分组上切换
        com.aogg.favorites.ui.ScopeGroupChooserPopup.chooseScopeAndGroup(
            project,
            anchor = anchor,
            existingGroups = existingGroups
        ) { scope, group ->
            performToggleAtTarget(project, scope, group, locations, extra, lineMode)
        }
        // ////////////////  核心逻辑  end  ////////////////////////////////////////////
    }

    /**
     * 在指定「作用域+分组」上执行切换（1.8.4 新语义统一写入路径，替代旧版 performAdd 的
     * 「先把各作用域命中全删再加」=移动语义）：
     * - 目标分组已包含该位置 → 只从该分组移除该条（其它分组/作用域不动）；
     * - 目标分组未包含 → 加入该分组（其它分组/作用域不动，允许同内容重复存在于多个列表）；
     * - 项目作用域下项目外位置无法保存，跳过并计入提示。
     *
     * @param targetGroup 目标分组名（作用域内已存在的分组；写入收藏的 listName）
     */
    private fun performToggleAtTarget(
        project: Project,
        scope: FavoriteScope,
        targetGroup: String,
        locations: List<AddActionSupport.PendingLocation>,
        extra: (Bookmark) -> Boolean,
        lineMode: Boolean
    ) {
        // ////////////////  准备数据：写入路径同一管理器  start  /////////////////////////
        val manager = FavoritesScopeResolver.managerFor(project, scope)
        // ////////////////  准备数据  end  ///////////////////////////////////////////

        // ////////////////  准备数据：各位置在目标分组的包含状态（移除前快照）  start  ////////
        // 必须先整体快照再分派增删：切换语义要求"目标分组是否已包含"按进入本方法时的状态判定，
        // 若先删后查会把 REMOVE 分支误判成 ADD（删掉后查不到→又加回，切换变成原地重写）
        val targetSnapshot = locations.map { location ->
            location to AddActionSupport.findExistingInGroup(project, location, scope, targetGroup, extra)
        }
        // ////////////////  准备数据  end  ///////////////////////////////////////////

        // ////////////////  核心逻辑一：目标分组已包含的位置 → 只从该分组移除  start  ///////
        var removedCount = 0
        for ((_, hits) in targetSnapshot) {
            hits.forEach { hit ->
                if (manager.removeBookmark(hit.bookmark.id)) removedCount++
            }
        }
        // ////////////////  核心逻辑一  end  /////////////////////////////////////////

        // ////////////////  核心逻辑二：目标分组未包含的位置 → 加入该分组  start  ///////////
        var successCount = 0
        var skipped = 0
        val otherListHits = HashSet<Pair<FavoriteScope, String>>()
        for ((location, hitsInTarget) in targetSnapshot) {
            if (hitsInTarget.isNotEmpty()) {
                continue // 快照里目标分组已包含：上面已移除，本分支不再加入（= 切换到移除）
            }
            val storagePath = AddActionSupport.storagePathFor(scope, location)
            if (storagePath == null) {
                // 项目外位置无法加入项目收藏（全局收藏可存绝对路径）
                skipped++
                continue
            }
            val bookmark = Bookmark(
                id = UUID.randomUUID().toString(),
                type = location.type,
                filePath = storagePath,
                lineNumber = location.lineNumber,
                mnemonic = null,
                description = null,
                listName = targetGroup
            )
            if (manager.addBookmark(bookmark)) {
                successCount++
                // 多列表重复提示：该位置在其它 (作用域,分组) 的既有收藏集合（不含目标分组）
                AddActionSupport.findExisting(project, location, extra)
                    .filter { it.scope != scope || it.bookmark.listName != targetGroup }
                    .forEach { otherListHits.add(it.scope to it.bookmark.listName) }
            }
        }
        // ////////////////  核心逻辑二  end  /////////////////////////////////////////

        // ////////////////  逻辑后：结果通知与刷新  start  //////////////////////////////
        // 通知文案带目标分组路径（如「项目收藏/父组/子组」），与分组选择语义对应
        val scopeText = "${scope.label}/$targetGroup"
        // 加进目标分组但其它列表已有同内容 → 附一句多列表重复说明（多位置取并集数量）
        val otherNote = if (successCount > 0) AddActionSupport.otherListsNote(otherListHits.size) else null
        val message = when {
            successCount > 0 && removedCount > 0 ->
                "已添加 $successCount 个收藏到「$scopeText」，并从该分组移除 $removedCount 个已有收藏"
            successCount > 0 && locations.size == 1 && lineMode ->
                "已添加收藏（行 ${locations.first().lineNumber + 1}）到「$scopeText」"
            successCount > 0 -> "已添加 $successCount 个收藏到「$scopeText」"
            removedCount > 0 && lineMode -> "已从「$scopeText」移除该行的收藏"
            removedCount > 0 -> "已从「$scopeText」移除收藏"
            else -> "未发生变更"
        }.let { base ->
            val withNote = otherNote?.let { "$base$it" } ?: base
            if (skipped > 0) "$withNote\n（跳过 $skipped 个项目外位置：项目收藏仅支持项目内路径）" else withNote
        }
        val changed = successCount > 0 || removedCount > 0
        if (changed || skipped > 0) {
            val title = when {
                successCount > 0 -> "添加收藏成功"
                removedCount > 0 -> "移除收藏"
                else -> "收藏操作"
            }
            Messages.showInfoMessage(project, message, title)
            // 仅真实增删才触发全局刷新（纯跳过提示不刷新）
            if (changed) BookmarkRefreshHelper.refreshAfterChange(project)
        }
        // ////////////////  逻辑后  end  //////////////////////////////////////////////
    }

    /**
     * 按上下文启用：编辑器→行收藏；项目视图/标签页→文件/文件夹收藏。
     * 无有效上下文时隐藏，避免灰色无效项常驻。
     *
     * 1.8.0：菜单文案按「隐藏原生书签界面」开关实时计算（隐藏=开 用短名，关闭时加「（Favorites）」后缀），
     * 菜单每次打开都会走 update，所以切换设置后无需重启即生效。
     *
     * 1.8.2：可见性判定改用 [AddActionSupport.selectedFilesForUpdate] 多键回退解析——
     * BGT 后台 update + 菜单快照上下文里项目视图的 VIRTUAL_FILE_ARRAY 可能推导为空导致本项整项隐藏，
     * 判定不再单点依赖该键（详见该方法的根因说明）。
     */
    override fun update(e: AnActionEvent) {
        val project = e.project
        val hasContext = project != null &&
            (e.getData(CommonDataKeys.EDITOR) != null ||
                AddActionSupport.selectedFilesForUpdate(e).isNotEmpty())
        e.presentation.isEnabledAndVisible = hasContext
        // 1.8.0 菜单文案：短名 / 短名+插件名后缀（按设置实时切换）
        e.presentation.text = FavoritesActionTexts.of(BASE_TEXT)
    }

    companion object {

        /** 菜单 base 文案（是否加「（Favorites）」后缀由 FavoritesActionTexts 决定） */
        private const val BASE_TEXT = "添加收藏"

        private val log = Logger.getInstance(AddAnonymousBookmarkAction::class.java)

        /**
         * gutter 手势入口（Ctrl/⌘+点击行号区/图标区）：把编辑器指定行切换加入/移出「当前项目」匿名收藏
         *
         * - 固定当前项目作用域，不弹作用域二选一（原生书签手势接管语义）；
         * - 1.8.4 切换语义：只在目标分组（该作用域上次使用的分组）上切换——目标分组已有该行
         *   收藏（任意类型）→ 只从该分组移除；没有 → 加入该分组；其它分组/作用域一律不动；
         * - 由 FavoritesGutterGestureListener 调用；任何一步失败仅记日志。
         *
         * @param project 当前项目
         * @param editor 事件所在编辑器
         * @param lineNumber 点击位置对应的 0 基行号
         */
        @JvmStatic
        fun toggleProjectLineBookmark(project: Project, editor: Editor, lineNumber: Int) {
            runCatching {
                // ////////////////  校验参数：行号与文件  start  /////////////////////////
                if (lineNumber < 0 || lineNumber >= editor.document.lineCount) return
                val virtualFile = FileDocumentManager.getInstance().getFile(editor.document) ?: return
                // ////////////////  校验参数  end  /////////////////////////////////////

                // ////////////////  核心逻辑：项目外位置提示后直接返回  start  /////////////
                val location = AddActionSupport.locationOf(project, virtualFile, lineNumber)
                    .copy(type = BookmarkType.LINE)
                if (location.relativePath == null) {
                    Messages.showInfoMessage(
                        project,
                        "当前文件在项目目录之外，无法加入「当前项目」收藏。",
                        "添加收藏失败"
                    )
                    return
                }
                // ////////////////  核心逻辑  end  /////////////////////////////////////

                // ////////////////  核心逻辑：固定项目作用域切换  start  ///////////////////
                AddAnonymousBookmarkAction().processLocations(
                    project,
                    listOf(location),
                    lineMode = true,
                    fixedScope = FavoriteScope.PROJECT
                )
                // ////////////////  核心逻辑  end  /////////////////////////////////////
            }.onFailure { log.warn("gutter 手势切换当前项目匿名收藏失败（忽略）", it) }
        }
    }
}
