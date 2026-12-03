package com.aogg.favorites.action

import com.aogg.favorites.model.Bookmark
import com.aogg.favorites.model.BookmarkType
import com.aogg.favorites.model.FavoriteScope
import com.aogg.favorites.model.FavoritesScopeResolver
import com.aogg.favorites.model.GlobalBookmarkManager
import com.aogg.favorites.model.BookmarkManager
import com.aogg.favorites.ui.ScopedBookmark
import com.intellij.ide.projectView.impl.AbstractProjectViewPane
import com.intellij.openapi.actionSystem.AnActionEvent
import com.intellij.openapi.actionSystem.CommonDataKeys
import com.intellij.openapi.actionSystem.PlatformCoreDataKeys
import com.intellij.openapi.fileEditor.OpenFileDescriptor
import com.intellij.openapi.project.Project
import com.intellij.openapi.vfs.VirtualFile
import com.intellij.pom.Navigatable
import com.intellij.psi.PsiElement
import com.intellij.psi.util.PsiUtilCore
import java.io.File

/**
 * 「固定作用域」执行契约（内部，1.4.x 原生书签快捷键接管新增）
 *
 * 1.8.9 起原生 `ToggleBookmark`（F11）/ `ToggleBookmarkWithMnemonic`（⇧F11）已归还原生书签，
 * 本插件不再有「键盘快捷键接管」的调用方；契约保留给「固定作用域直达」语义
 * （Ctrl+点击行号区手势仍按当前项目作用域切换，见 FavoritesGutterGestureListener）。
 *
 * 实现者：添加类收藏动作（[AddAnonymousBookmarkAction]/[AddMnemonicBookmarkAction]）。
 * - 固定作用域路径：直接执行、不弹 [com.aogg.favorites.ui.ScopeGroupChooserPopup] 分组树选择；
 *   目标分组取「该作用域上次使用的分组」，无记忆/记忆已删除则回退默认「收藏」（[resolveTargetGroup]）；
 * - **菜单/工具栏/右键菜单/查找操作等**原入口仍走分组树选择（弹出「项目/共享/全局及各自列表」，
 *   默认高亮并记住上次选择），行为不变。
 */
interface ScopedAddAction {

    /**
     * 以固定作用域执行添加/切换
     *
     * @param e 动作事件（透传原数据上下文，编辑器/项目视图等上下文可用）
     * @param scope 固定作用域（当前项目路径固定为 [FavoriteScope.PROJECT]）
     */
    fun performWithFixedScope(e: AnActionEvent, scope: FavoriteScope)
}

/**
 * 添加收藏动作的共享支撑（1.2.0 新增，1.7.0 起三作用域）
 *
 * 统一"目标位置"描述与三作用域的存在性检测，供匿名/助记符两个添加动作复用：
 * - 项目作用域按【相对路径】匹配；共享/全局作用域按【绝对路径】匹配（共享收藏写入绝对路径）；
 * - 项目外的位置只可能存在于共享/全局作用域（项目收藏无法保存）。
 */
object AddActionSupport {

    /**
     * 待添加的目标位置
     *
     * @param type 收藏类型（行/文件/文件夹）
     * @param absolutePath 规范化（正斜杠）绝对路径
     * @param relativePath 项目内相对路径；位于项目之外时为 null
     * @param lineNumber 行收藏为 0 基行号；文件/文件夹收藏为 -1
     */
    data class PendingLocation(
        val type: BookmarkType,
        val absolutePath: String,
        val relativePath: String?,
        val lineNumber: Int
    )

    /**
     * 由虚拟文件构造目标位置（自动判定类型与相对路径）
     *
     * @param lineNumber 行收藏传 0 基行号；文件/文件夹传 -1
     */
    fun locationOf(project: Project, virtualFile: VirtualFile, lineNumber: Int): PendingLocation {
        // ////////////////  准备数据：绝对路径规范化 + 相对路径换算  start  //////////////////
        val absolutePath = virtualFile.path.replace('\\', '/')
        // ////////////////  准备数据  end  /////////////////////////////////////////////

        // ////////////////  返回  start  /////////////////////////////////////////////
        return PendingLocation(
            type = if (virtualFile.isDirectory) BookmarkType.FOLDER else BookmarkType.FILE,
            absolutePath = absolutePath,
            relativePath = relativePathOf(project, absolutePath),
            lineNumber = lineNumber
        )
        // ////////////////  返回  end  ///////////////////////////////////////////////
    }

    /**
     * 绝对路径转项目内相对路径（位于项目外返回 null）
     */
    fun relativePathOf(project: Project, absolutePath: String): String? {
        // ////////////////  校验参数：无项目根无法换算  start  /////////////////////////////
        val basePath = project.basePath ?: return null
        // ////////////////  校验参数  end  ///////////////////////////////////////////

        // ////////////////  核心逻辑：前缀判定（目录边界对齐）后截取  start  //////////////
        val normalizedBase = basePath.replace('\\', '/').trimEnd('/')
        val normalizedPath = absolutePath.replace('\\', '/')
        val underBase = normalizedPath == normalizedBase || normalizedPath.startsWith("$normalizedBase/")
        return if (underBase) {
            normalizedPath.removePrefix(normalizedBase).trimStart('/')
        } else {
            null
        }
        // ////////////////  核心逻辑  end  ///////////////////////////////////////////
    }

    /**
     * 按作用域取该位置的存储路径
     *
     * @return 项目作用域→相对路径；共享/全局作用域→绝对路径；项目作用域+项目外→null（无法收藏）
     */
    fun storagePathFor(scope: FavoriteScope, location: PendingLocation): String? = when (scope) {
        FavoriteScope.PROJECT -> location.relativePath
        FavoriteScope.SHARED, FavoriteScope.GLOBAL -> location.absolutePath
    }

    /**
     * 解析作用域的有效目标分组（1.5.x 分组选择新增）
     *
     * 读取「该作用域上次使用的分组」记忆（FavoritesSettings.lastGroupPerScope，与 lastAddScope 同一存储）；
     * 记忆为空或分组已被删除时回退默认列表 [com.aogg.favorites.model.Bookmark.DEFAULT_LIST_NAME]。
     * 供原生快捷键接管路径（不弹窗）与分组树弹窗的默认选中共用，存在性检测以当前管理器为准。
     *
     * @param project 当前项目（PROJECT 作用域解析管理器需要）
     * @param scope 目标作用域
     * @return 有效目标分组名（恒为该作用域下已存在的分组）
     */
    fun resolveTargetGroup(project: Project, scope: FavoriteScope): String {
        // ////////////////  准备数据：读取记忆中的上次分组  start  ///////////////////////
        val remembered = runCatching {
            com.aogg.favorites.settings.FavoritesSettings.getInstance().getLastGroupForScope(scope)
        }.getOrNull()
        // ////////////////  准备数据  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：记忆有效则用之，否则回退默认列表  start  ////////////
        val manager = FavoritesScopeResolver.managerFor(project, scope)
        val rememberedValid = remembered != null && runCatching { manager.hasList(remembered) }.getOrDefault(false)
        return if (rememberedValid) remembered!! else com.aogg.favorites.model.Bookmark.DEFAULT_LIST_NAME
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////
    }

    /**
     * 检测某位置在各作用域内是否已存在收藏（1.8.4 起用于「多列表重复收藏」语义下的
     * 既有信息统计：弹窗标识已收藏分组、通知文案统计其它列表数量），不再承担
     * 旧版「任一作用域已存在→全局切换移除」的决策（见 [decideTargetGroupToggle]）
     *
     * @param extra 附加过滤（如仅匿名收藏、仅助记符收藏），与历史行为保持一致
     * @return 命中的收藏（带作用域；项目作用域按相对路径匹配，共享/全局作用域按绝对路径匹配，
     *         顺序 项目 → 共享 → 全局；同一位置可同时存在于多个分组/作用域）
     */
    fun findExisting(
        project: Project,
        location: PendingLocation,
        extra: (Bookmark) -> Boolean = { true }
    ): List<ScopedBookmark> {
        // ////////////////  核心逻辑：项目作用域按相对路径匹配  start  ///////////////////
        val result = mutableListOf<ScopedBookmark>()
        val relativePath = location.relativePath
        if (relativePath != null) {
            BookmarkManager.getInstance(project).getAllBookmarks()
                .filter { matchesLocation(it, relativePath, location, extra) }
                .forEach { result.add(ScopedBookmark(FavoriteScope.PROJECT, it)) }
        }
        // ////////////////  核心逻辑：项目作用域  end  /////////////////////////////////

        // ////////////////  核心逻辑：共享作用域按绝对路径匹配（自己+订阅集合聚合）  start  /
        com.aogg.favorites.model.SharedBookmarkManager.getInstance(project).getAllBookmarks()
            .filter { matchesLocation(it, location.absolutePath, location, extra) }
            .forEach { result.add(ScopedBookmark(FavoriteScope.SHARED, it)) }
        // ////////////////  核心逻辑：共享作用域  end  /////////////////////////////////

        // ////////////////  核心逻辑：全局作用域按绝对路径匹配  start  ///////////////////
        GlobalBookmarkManager.getInstance().getAllBookmarks()
            .filter { matchesLocation(it, location.absolutePath, location, extra) }
            .forEach { result.add(ScopedBookmark(FavoriteScope.GLOBAL, it)) }
        // ////////////////  核心逻辑：全局作用域  end  /////////////////////////////////

        // ////////////////  返回  start  /////////////////////////////////////////////
        return result
        // ////////////////  返回  end  ///////////////////////////////////////////////
    }

    /**
     * 单个收藏是否命中目标位置（类型/路径/行号一致且满足附加过滤）
     */
    private fun matchesLocation(
        bookmark: Bookmark,
        path: String,
        location: PendingLocation,
        extra: (Bookmark) -> Boolean
    ): Boolean {
        // 文件/文件夹收藏行号恒为 -1，统一比较行号即等价于历史行为
        return bookmark.type == location.type &&
            bookmark.filePath == path &&
            bookmark.lineNumber == location.lineNumber &&
            extra(bookmark)
    }

    /**
     * 目标分组切换决策结果（1.8.4「按 (作用域,分组) 切换」新语义）
     *
     * @param toggle [TargetGroupToggle.ADD]=目标分组未包含该位置→加入；
     *               [TargetGroupToggle.REMOVE]=目标分组已包含→只从该分组移除
     */
    enum class TargetGroupToggle { ADD, REMOVE }

    /**
     * 按目标分组是否已包含该位置，决策「加入 / 只从该分组移除」（1.8.4 新语义核心纯函数，可单测）
     *
     * 新语义（替代旧版「任一作用域已存在→切换移除/移动」）：
     * - 目标 (作用域,分组) 已包含 → [TargetGroupToggle.REMOVE]：只从该分组移除该条；
     * - 未包含 → [TargetGroupToggle.ADD]：加入该分组；
     * - 该位置在其它分组/作用域的既有收藏一律不动（保留，形成同内容多列表重复）——
     *   「其它列表包含集合」不参与本决策，仅用于通知文案（[otherListsNote]）与弹窗标识。
     *
     * @param targetGroupContains 目标 (作用域,分组) 是否已包含该位置（以写入同一管理器的查询为准）
     * @return 切换决策
     */
    fun decideTargetGroupToggle(targetGroupContains: Boolean): TargetGroupToggle =
        if (targetGroupContains) TargetGroupToggle.REMOVE else TargetGroupToggle.ADD

    /**
     * 通知附注：该位置在其它列表已有收藏时的提示后缀（1.8.4 多列表语义新增，可单测）
     *
     * @param otherListCount 其它 (作用域,分组) 的命中数量（不含目标分组；0=无）
     * @return 非零返回「（该收藏已存在于 N 个其它列表）」；0 返回 null（不加附注）
     */
    fun otherListsNote(otherListCount: Int): String? =
        if (otherListCount > 0) "（该收藏已存在于 $otherListCount 个其它列表）" else null

    /**
     * 检测某位置在指定「作用域+分组」内是否已存在收藏（1.8.4 新增）
     *
     * 与写入路径同一管理器（[FavoritesScopeResolver.managerFor]，共享作用域含订阅集合的聚合视图），
     * 保证「目标分组已包含」判定与切换写入/移除（performToggleAtTarget）落在同一数据上。
     *
     * @param extra 附加过滤（匿名/助记符/行上下文全类型），与 [findExisting] 同语义
     * @return 该 (作用域,分组) 内命中的收藏（命中多条时全部返回；一般至多一条）
     */
    fun findExistingInGroup(
        project: Project,
        location: PendingLocation,
        scope: FavoriteScope,
        listName: String,
        extra: (Bookmark) -> Boolean = { true }
    ): List<ScopedBookmark> {
        // ////////////////  准备数据：与写入路径同一管理器的该分组收藏  start  ///////////////
        val manager = FavoritesScopeResolver.managerFor(project, scope)
        val path = storagePathFor(scope, location) ?: return emptyList()
        // ////////////////  准备数据  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：按该分组名过滤命中  start  /////////////////////////
        return manager.getAllBookmarks()
            .filter { it.listName == listName && matchesLocation(it, path, location, extra) }
            .map { ScopedBookmark(scope, it) }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////
    }

    /**
     * 菜单 update() 可见性判定的「选中文件集合」解析（1.8.2 项目视图右键收藏缺失修复）
     *
     * 根因背景：2022.3+ 平台对未声明更新线程的动作默认在后台线程（BGT）执行 update()，
     * 右键菜单的数据上下文是弹窗打开瞬间的快照（PreCachedDataContext）。项目视图上下文里
     * VIRTUAL_FILE_ARRAY 并非直供键：要靠平台 CONTEXT 规则（VirtualFileArrayRule）从
     * SELECTED_ITEMS / PSI_ELEMENT_ARRAY / VIRTUAL_FILE 推导，或走 BGT_DATA_PROVIDER 的
     * 项目视图选区快照兜底；不同平台版本（233~262）对这些推导键的可达性不一致，
     * 推导为空时可见性判定误判「无选中」→ 整组隐藏 → 项目视图右键看不到「收藏」组
     * （编辑器标签页直供 VIRTUAL_FILE 不受影响，故该位置一直正常）。
     *
     * 按「直供键优先、推导键兜底」解析，全部为只读快速取值（PsiUtilCore.getVirtualFile
     * 不触发索引，BGT/EDT 均安全）：VIRTUAL_FILE_ARRAY → VIRTUAL_FILE →
     * NAVIGATABLE_ARRAY/NAVIGATABLE → PSI_ELEMENT_ARRAY → PSI_FILE/PSI_ELEMENT →
     * SELECTED_ITEMS（项目视图原始选区节点）→ BGT_DATA_PROVIDER 回查。
     *
     * @param e 动作事件
     * @return 选中的虚拟文件数组（解析不到返回空数组）
     */
    fun selectedFilesForUpdate(e: AnActionEvent): Array<VirtualFile> {
        // ////////////////  核心逻辑：多选数组/单文件直供键优先  start  ///////////////////
        val array = e.getData(CommonDataKeys.VIRTUAL_FILE_ARRAY)
        if (!array.isNullOrEmpty()) return array
        e.getData(CommonDataKeys.VIRTUAL_FILE)?.let { return arrayOf(it) }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：Navigatable 选区 → VirtualFile  start  /////////////
        val navigatables = e.getData(CommonDataKeys.NAVIGATABLE_ARRAY)
            ?: e.getData(CommonDataKeys.NAVIGATABLE)?.let { arrayOf<Navigatable>(it) }
            ?: Navigatable.EMPTY_NAVIGATABLE_ARRAY
        val fromNavigatable = navigatables.mapNotNull { virtualFileOfNavigatable(it) }
        if (fromNavigatable.isNotEmpty()) return fromNavigatable.toTypedArray()
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：PSI 选区 → VirtualFile  start  ////////////////////
        val psiElements = e.getData(PlatformCoreDataKeys.PSI_ELEMENT_ARRAY)
            ?: e.getData(CommonDataKeys.PSI_FILE)?.let { arrayOf<PsiElement>(it) }
            ?: e.getData(CommonDataKeys.PSI_ELEMENT)?.let { arrayOf<PsiElement>(it) }
            ?: PsiElement.EMPTY_ARRAY
        val fromPsi = psiElements.mapNotNull { PsiUtilCore.getVirtualFile(it) }
        if (fromPsi.isNotEmpty()) return fromPsi.toTypedArray()
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：项目视图原始选区节点（SELECTED_ITEMS）兜底  start  //
        val selectedItems = e.getData(PlatformCoreDataKeys.SELECTED_ITEMS)
        if (selectedItems != null && selectedItems.isNotEmpty()) {
            val fromNodes = selectedItems.mapNotNull { item ->
                when (val value = AbstractProjectViewPane.extractValueFromNode(item)) {
                    is VirtualFile -> value
                    is PsiElement -> PsiUtilCore.getVirtualFile(value)
                    else -> null
                }
            }
            if (fromNodes.isNotEmpty()) return fromNodes.toTypedArray()
        }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：BGT_DATA_PROVIDER 回查（平台后台更新官方兜底）  start
        val bgtProvider = e.getData(PlatformCoreDataKeys.BGT_DATA_PROVIDER)
            ?: return VirtualFile.EMPTY_ARRAY
        val viaBgt = bgtProvider.getData(CommonDataKeys.VIRTUAL_FILE_ARRAY.name)
        return (viaBgt as? Array<VirtualFile>) ?: VirtualFile.EMPTY_ARRAY
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////
    }

    /**
     * Navigatable 尽力转 VirtualFile：PsiElement 直接取虚拟文件；OpenFileDescriptor 取其文件；
     * 其余类型（如自定义 Navigatable）解析不了返回 null
     */
    private fun virtualFileOfNavigatable(navigatable: Navigatable): VirtualFile? = when (navigatable) {
        is PsiElement -> PsiUtilCore.getVirtualFile(navigatable)
        is OpenFileDescriptor -> navigatable.file
        else -> null
    }

    /**
     * 绝对路径兜底工具（保留 File 语义，供外部复用）
     */
    fun isAbsolute(path: String): Boolean = File(path).isAbsolute
}
