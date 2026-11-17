package com.aogg.favorites.action

import com.aogg.favorites.helper.BookmarkRefreshHelper
import com.aogg.favorites.helper.FavoritesActionTexts
import com.aogg.favorites.model.Bookmark
import com.aogg.favorites.model.BookmarkType
import com.aogg.favorites.model.FavoriteScope
import com.aogg.favorites.model.FavoritesScopeResolver
import com.aogg.favorites.ui.MnemonicSelectorDialog
import com.intellij.openapi.actionSystem.AnAction
import com.intellij.openapi.actionSystem.AnActionEvent
import com.intellij.openapi.actionSystem.CommonDataKeys
import com.intellij.openapi.actionSystem.PlatformDataKeys
import com.intellij.openapi.editor.Editor
import com.intellij.openapi.fileEditor.FileEditorManager
import com.intellij.openapi.project.Project
import com.intellij.openapi.ui.Messages
import com.intellij.openapi.vfs.VirtualFile
import java.awt.Component
import java.util.*

/**
 * 添加助记符收藏动作
 * 弹出助记符选择对话框，处理标识符冲突
 *
 * 1.2.0 双作用域语义：
 * - 先弹选择（1.5.x 升级为 [com.aogg.favorites.ui.ScopeGroupChooserPopup] 分组树：
 *   默认高亮上次使用的「作用域+分组」，选择后记住）；
 * - 再打开 MnemonicSelectorDialog（标题/提示带作用域名，占用检测按该作用域）；
 * - 同一位置的旧助记符收藏（各作用域都查）在新增时被替换，维持"重新设置助记符"语义；
 * - 加入 GLOBAL/SHARED 时写入绝对路径；项目外位置只能加入 GLOBAL/SHARED。
 *
 * 1.4.x 原生书签快捷键接管：实现 [ScopedAddAction]，
 * **键盘快捷键入口**（如原生 ToggleBookmarkWithMnemonic 的 Ctrl+F11 键位）不弹作用域选择，
 * 直接按指定作用域打开助记符对话框；1.5.x 起目标分组取「该作用域上次使用的分组」，
 * 无记忆/记忆已删除则回退默认「收藏」；**菜单/工具栏/右键菜单/查找操作等**原入口行为不变
 * （1.7.2 起弹「作用域+分组」选择，见 [com.aogg.favorites.nativebookmarks.isKeyboardShortcutInvocation]）。
 */
class AddMnemonicBookmarkAction : AnAction("添加助记收藏", "添加助记收藏", null), ScopedAddAction {

    override fun actionPerformed(e: AnActionEvent) {
        handleAction(e, fixedScope = null)
    }

    /**
     * 固定作用域执行入口（原生动作接管路径专用）：不弹作用域二选一，直接按 [scope] 打开助记符对话框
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

        val virtualFile = com.intellij.openapi.fileEditor.FileDocumentManager.getInstance()
            .getFile(document) ?: return

        // 行收藏位置（type 显式覆盖为 LINE）
        val location = AddActionSupport.locationOf(project, virtualFile, lineNumber)
            .copy(type = BookmarkType.LINE)
        processLocation(project, location, fixedScope, anchor)
    }

    /**
     * 处理项目窗口上下文（文件/文件夹收藏）
     */
    private fun handleProjectContext(project: Project, virtualFiles: Array<VirtualFile>, fixedScope: FavoriteScope?, anchor: Component? = null) {
        // 助记符收藏每个标识符只能使用一次，所以只处理第一个文件/文件夹
        // 如果选择了多个，提示用户
        if (virtualFiles.size > 1) {
            Messages.showInfoMessage(
                project,
                "助记收藏每个标识符只能使用一次，已为第一个选中的项目添加收藏。如需为多个项目添加收藏，请分别操作。",
                "批量选择提示"
            )
        }

        processLocation(project, AddActionSupport.locationOf(project, virtualFiles[0], -1), fixedScope, anchor)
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
            processLocation(project, AddActionSupport.locationOf(project, virtualFile, -1), fixedScope, anchor)
        }
    }

    /**
     * 统一处理单个目标位置：选作用域 → 助记符对话框 → 替换写入
     *
     * @param fixedScope 非空时跳过作用域选择，直接按该作用域打开助记符对话框；null 时保持原行为
     */
    private fun processLocation(
        project: Project,
        location: AddActionSupport.PendingLocation,
        fixedScope: FavoriteScope? = null,
        anchor: Component? = null
    ) {
        // ////////////////  准备数据：该位置已有助记符收藏（两作用域，用于预填）  start  ///
        val existingAtPosition = AddActionSupport.findExisting(project, location) { it.isMnemonic() }
        val prefillMnemonic = existingAtPosition.firstOrNull()?.bookmark?.mnemonic
        // ////////////////  准备数据  end  ////////////////////////////////////////////

        // ////////////////  核心逻辑：先定「作用域+分组」（固定或选择），再开助记符对话框  start  ///
        if (fixedScope != null) {
            // 不弹窗路径（原生快捷键接管）：目标分组 = 该作用域上次使用的分组，无记忆则默认「收藏」
            val targetGroup = AddActionSupport.resolveTargetGroup(project, fixedScope)
            openMnemonicDialogAndAdd(project, fixedScope, targetGroup, location, prefillMnemonic, existingAtPosition)
        } else {
            // 弹窗路径（编辑器/行号区/项目视图/标签页右键、工具窗口入口）：分组树一次选定「作用域+分组」
            com.aogg.favorites.ui.ScopeGroupChooserPopup.chooseScopeAndGroup(project, anchor = anchor) { scope, group ->
                openMnemonicDialogAndAdd(project, scope, group, location, prefillMnemonic, existingAtPosition)
            }
        }
        // ////////////////  核心逻辑  end  ////////////////////////////////////////////
    }

    /**
     * 打开助记符对话框并在确认后写入（「作用域+分组」由调用方决定：固定作用域读记忆或弹窗选择）
     *
     * @param targetGroup 目标分组名（写入收藏的 listName；作用域内已存在的分组）
     */
    private fun openMnemonicDialogAndAdd(
        project: Project,
        scope: FavoriteScope,
        targetGroup: String,
        location: AddActionSupport.PendingLocation,
        prefillMnemonic: Char?,
        existingAtPosition: List<com.aogg.favorites.ui.ScopedBookmark>
    ) {
        val dialog = MnemonicSelectorDialog(
            project,
            scope = scope,
            currentMnemonic = prefillMnemonic
        )
        if (!dialog.showAndGet()) return
        val selectedMnemonic = dialog.selectedMnemonic ?: return
        performAdd(project, scope, targetGroup, location, selectedMnemonic, dialog.description, existingAtPosition)
    }

    /**
     * 按所选「作用域+分组」写入助记符收藏（替换旧助记符/占位符，与历史语义一致）
     */
    private fun performAdd(
        project: Project,
        scope: FavoriteScope,
        targetGroup: String,
        location: AddActionSupport.PendingLocation,
        selectedMnemonic: Char,
        description: String?,
        existingAtPosition: List<com.aogg.favorites.ui.ScopedBookmark>
    ) {
        // ////////////////  校验参数：项目收藏无法保存项目外位置  start  //////////////////
        val storagePath = AddActionSupport.storagePathFor(scope, location)
        if (storagePath == null) {
            Messages.showErrorDialog(
                project,
                "该位置在项目目录之外，只能加入「全局收藏」。",
                "添加收藏失败"
            )
            return
        }
        // ////////////////  校验参数  end  ////////////////////////////////////////////

        // ////////////////  核心逻辑：清占位（按所选作用域）+ 替换同位置旧助记符  start  ///
        val manager = FavoritesScopeResolver.managerFor(project, scope)
        // 该助记符已被其它收藏占用 → 先移除（历史语义：新设置顶替旧收藏）
        manager.getBookmarkByMnemonic(selectedMnemonic)?.let {
            manager.removeBookmark(it.id)
        }
        // 同一位置的旧助记符收藏（两个作用域都清理，避免跨作用域重复）
        existingAtPosition.forEach {
            FavoritesScopeResolver.managerFor(project, it.scope).removeBookmark(it.bookmark.id)
        }
        // ////////////////  核心逻辑  end  ////////////////////////////////////////////

        // ////////////////  核心逻辑：写入新助记符收藏（GLOBAL/SHARED=绝对路径；listName=目标分组）  start  ///
        val bookmark = Bookmark(
            id = UUID.randomUUID().toString(),
            type = location.type,
            filePath = storagePath,
            lineNumber = location.lineNumber,
            mnemonic = selectedMnemonic,
            description = description,
            listName = targetGroup
        )
        // ////////////////  核心逻辑  end  ////////////////////////////////////////////

        // ////////////////  逻辑后：结果通知与刷新  start  //////////////////////////////
        if (manager.addBookmark(bookmark)) {
            val mnemonicText = "[$selectedMnemonic]"
            val descText = if (description != null) ": $description" else ""
            val typeText = when (location.type) {
                BookmarkType.LINE -> "行 ${location.lineNumber + 1}"
                BookmarkType.FILE -> "文件"
                BookmarkType.FOLDER -> "文件夹"
            }
            Messages.showInfoMessage(
                project,
                // 通知文案带目标分组路径（如「项目收藏/父组/子组」），与分组选择语义对应
                "已添加助记收藏 $mnemonicText$descText 到「${scope.label}/$targetGroup」（$typeText）",
                "添加收藏成功"
            )
            BookmarkRefreshHelper.refreshAfterChange(project)
        } else {
            Messages.showErrorDialog(
                project,
                "添加收藏失败：助记符 [$selectedMnemonic] 在「${scope.label}」中已被占用",
                "添加收藏失败"
            )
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
        private const val BASE_TEXT = "添加助记收藏"
    }
}
