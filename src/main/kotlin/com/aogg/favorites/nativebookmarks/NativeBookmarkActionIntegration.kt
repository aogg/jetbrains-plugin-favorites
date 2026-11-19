package com.aogg.favorites.nativebookmarks

import com.aogg.favorites.action.ScopedAddAction
import com.aogg.favorites.helper.FavoritesActionTexts
import com.aogg.favorites.model.FavoriteScope
import com.aogg.favorites.settings.FavoritesSettings
import com.intellij.openapi.actionSystem.ActionManager
import com.intellij.openapi.actionSystem.ActionPlaces
import com.intellij.openapi.actionSystem.AnAction
import com.intellij.openapi.actionSystem.AnActionEvent
import com.intellij.openapi.actionSystem.impl.ActionConfigurationCustomizer
import com.intellij.openapi.application.ApplicationManager
import com.intellij.openapi.components.PersistentStateComponent
import com.intellij.openapi.components.Service
import com.intellij.openapi.components.State
import com.intellij.openapi.components.Storage
import com.intellij.openapi.components.StoragePathMacros
import com.intellij.openapi.diagnostic.Logger
import com.intellij.openapi.project.ProjectManager
import com.intellij.util.xmlb.XmlSerializerUtil
import java.awt.event.InputEvent
import java.awt.event.KeyEvent

// =====================================================================================
// 应用级持久化状态：已替换/已隐藏的原生动作 id 集合
// =====================================================================================

/**
 * 应用级"原生书签动作接管"状态（持久化）
 *
 * - replacedActionIds：已用 replaceAction 接管的原生动作 id（供记录与防重复；接管为无条件，运行期不再恢复）
 * - hiddenActionIds：已被 templatePresentation.isVisible=false 隐藏的原生动作/组 id
 *   （随"隐藏原生书签界面"开关显隐，关闭开关时恢复）
 *
 * 注意：原动作实例只保存在内存（[NativeBookmarkActionService]）中，
 * [NativeBookmarkActionIntegration.restoreAll] 仅供记录回滚/卸载路径使用；
 * 重启后未替换的 id 自动跳过，无需处理。
 */
@State(
    name = "FavoritesNativeIntegrationState",
    storages = [Storage(value = StoragePathMacros.NON_ROAMABLE_FILE)]
)
@Service(Service.Level.APP)
class FavoritesNativeIntegrationState : PersistentStateComponent<FavoritesNativeIntegrationState.State> {

    class State {
        /**
         * 已被 replaceAction 接管的原生动作 id
         */
        var replacedActionIds: MutableList<String> = mutableListOf()

        /**
         * 已被隐藏（templatePresentation.isVisible=false）的原生动作/动作组 id
         */
        var hiddenActionIds: MutableList<String> = mutableListOf()
    }

    private var state = State()

    override fun getState(): State = state

    override fun loadState(state: State) {
        XmlSerializerUtil.copyBean(state, this.state)
    }

    companion object {
        @JvmStatic
        fun getInstance(): FavoritesNativeIntegrationState =
            ApplicationManager.getApplication().getService(FavoritesNativeIntegrationState::class.java)
    }
}

/**
 * 应用级服务：保存被替换前原生动作实例（仅内存，用于运行期恢复）
 */
@Service(Service.Level.APP)
class NativeBookmarkActionService {

    private val originalActions = HashMap<String, AnAction>()

    @Synchronized
    fun putOriginal(actionId: String, action: AnAction) {
        originalActions[actionId] = action
    }

    @Synchronized
    fun getOriginal(actionId: String): AnAction? = originalActions[actionId]

    @Synchronized
    fun clearOriginal(actionId: String) {
        originalActions.remove(actionId)
    }

    companion object {
        @JvmStatic
        fun getInstance(): NativeBookmarkActionService =
            ApplicationManager.getApplication().getService(NativeBookmarkActionService::class.java)
    }
}

// =====================================================================================
// 委托动作：单个委托类构造传参，按参数转发到对应的 Favorites 动作
// =====================================================================================

/**
 * 判断本次动作调用是否来自键盘快捷键（1.7.2 原生书签委托动作区分来源）
 *
 * 背景：原生书签动作被本插件接管后，同一个动作会从多种入口触发，语义要求不同：
 * - **键盘快捷键**（F11 / Ctrl+F11 等）：沿用原生"快捷键直达"约定——固定当前项目作用域、
 *   写入该作用域上次使用的分组，全程不弹「作用域+分组」选择；
 * - **菜单 / 工具栏 / 右键菜单 / 查找操作等**：与插件其它添加入口保持一致——弹
 *   [com.aogg.favorites.ui.ScopeGroupChooserPopup] 让用户选择「项目/共享/全局及各自列表」。
 *
 * 平台在 [AnActionEvent] 中同时提供 place 与 inputEvent：键盘快捷键调用通常携带 [KeyEvent]
 * （部分平台版本/入口会同时给出 [ActionPlaces.KEYBOARD_SHORTCUT] 位置），菜单点击则位置为
 * POPUP / MAIN_MENU / TOOLBAR 等且没有 [KeyEvent]。两者任一命中即按快捷键处理，
 * 以兼容 233 ~ 262 各版本对 place 取值的差异（IDE 升级后判定不会失灵）。
 *
 * @param place 动作触发位置（[AnActionEvent.getPlace]，可能为 null）
 * @param inputEvent 触发该动作的输入事件（[AnActionEvent.getInputEvent]，可能为 null）
 * @return true=键盘快捷键调用（固定作用域、不弹选择）；false=菜单/工具栏等普通调用（弹选择）
 */
internal fun isKeyboardShortcutInvocation(place: String?, inputEvent: InputEvent?): Boolean {
    // ////////////////  核心逻辑：输入事件与触发位置两个判据分别计算  start  ///////////
    val byInputEvent = inputEvent is KeyEvent
    val byPlace = place == ActionPlaces.KEYBOARD_SHORTCUT
    // ////////////////  核心逻辑  end  ////////////////////////////////////////////

    // ////////////////  返回：任一命中即视为键盘快捷键调用  start  ////////////////
    return byInputEvent || byPlace
    // ////////////////  返回  end  ////////////////////////////////////////////////
}

/**
 * 原生动作的委托动作：保留原生动作 id（用户键位映射不变），执行时转发到我们的动作
 *
 * 1.7.2 起按调用来源区分执行方式（同一原生动作会出现在快捷键/菜单/工具栏等多个位置）：
 * - 键盘快捷键（[isKeyboardShortcutInvocation]）：[fixedScope] 非空时按固定作用域直接执行
 *   （[ScopedAddAction.performWithFixedScope]，不弹「作用域+分组」选择，写入该作用域上次分组）；
 * - 菜单 / 工具栏 / 右键菜单 / 查找操作等其它来源：走普通 [AnAction.actionPerformed]，
 *   即弹「作用域+分组（项目/共享/全局及各自列表）」选择，不再无条件固定为当前项目作用域。
 *
 * @param nativeActionId 被接管的原生动作 id（仅用于展示文案兜底）
 * @param favoritesActionId 转发目标的 Favorites 动作 id
 * @param baseText 菜单/键位编辑器中的 base 文案（1.8.0：转发目标的 base 文案，取不到时用原生动作 id 兜底；
 *   是否追加「（Favorites）」插件名后缀由 [FavoritesActionTexts] 按「隐藏原生书签界面」开关在 update 时决定）
 * @param fixedScope 非空时“键盘快捷键调用”按该固定作用域执行（转发目标需实现 [ScopedAddAction]）；
 *   菜单/工具栏等非快捷键调用不受影响，照常弹选择
 */
class DelegateToFavoritesAction(
    private val nativeActionId: String,
    private val favoritesActionId: String,
    baseText: String?,
    private val fixedScope: FavoriteScope? = null
) : AnAction() {

    /** 生效的 base 文案（构造参数为空/空白时回退原生动作 id，保证菜单不会没有文案） */
    private val baseText: String = baseText?.takeIf { it.isNotBlank() } ?: nativeActionId

    init {
        // templatePresentation 只放 base 文案：工具窗口/键位编辑器等非菜单入口不需要后缀；
        // 菜单/查找操作的显示名由 update() 按当前设置实时追加后缀（切换设置后无需重启）
        templatePresentation.text = this.baseText
        templatePresentation.description = "由 Favorites 插件接管（原动作：$nativeActionId）"
    }

    override fun actionPerformed(e: AnActionEvent) {
        runCatching {
            val actionManager = ActionManager.getInstance()
            val target = actionManager.getAction(favoritesActionId) ?: return

            // ////////////////  核心逻辑：仅键盘快捷键路径固定作用域，其余来源走普通转发  start
            if (fixedScope != null && target is ScopedAddAction && isKeyboardShortcutInvocation(e.place, e.inputEvent)) {
                // 键盘快捷键（F11/Ctrl+F11 等）：不弹作用域选择，直接按当前项目作用域执行
                val scopedEvent = AnActionEvent.createFromDataContext(
                    "FavoritesNativeAction",
                    null,
                    e.dataContext
                )
                target.performWithFixedScope(scopedEvent, fixedScope)
                return
            }

            // 菜单/工具栏/右键菜单/查找操作等：行为与 Favorites 动作原入口一致（弹「作用域+分组」选择）
            val event = AnActionEvent.createFromDataContext(
                "FavoritesNativeAction",
                null,
                e.dataContext
            )
            target.actionPerformed(event)
            // ////////////////  核心逻辑  end  ////////////////////////////////////////
        }.onFailure { log.warn("委托动作执行失败：$nativeActionId", it) }
    }

    override fun update(e: AnActionEvent) {
        e.presentation.isEnabled = e.project != null
        // 1.8.0 委托项文案：跟随转发目标的 base 文案，并按「隐藏原生书签界面」开关追加「（Favorites）」后缀
        e.presentation.text = FavoritesActionTexts.of(baseText)
    }

    companion object {
        private val log = Logger.getInstance(DelegateToFavoritesAction::class.java)
    }
}

// =====================================================================================
// 动作接管/恢复核心逻辑
// =====================================================================================

/**
 * 原生书签动作接管（全部 null-safe + runCatching，隐藏不掉只记日志不报错）
 */
object NativeBookmarkActionIntegration {

    private val log = Logger.getInstance(NativeBookmarkActionIntegration::class.java)

    private const val OUR_PACKAGE_PREFIX = "com.aogg.favorites."
    private const val NATIVE_BOOKMARKS_GROUP_ID = "Bookmarks"
    private const val GOTO_BOOKMARK_PREFIX = "GotoBookmark"

    /**
     * 原生「书签」右键菜单组（均为无 class 的 XML DefaultActionGroup，无 update() 强制可见）：
     * - popup@ExpandableBookmarkContextMenu：项目视图右键与编辑器标签页右键的「书签」弹出组
     *   （ProjectViewPopupMenu 以 <reference> 引用；EditorTabPopupMenu 以 add-to-group 挂载；
     *   组内原子项：AddAnotherBookmark / EditBookmark / ToggleBookmark）；
     * - popup@BookmarkContextMenu：编辑器行号区右键的平铺书签组（挂 EditorGutterPopupMenu；
     *   组内原子项：AddAnotherBookmark / EditBookmark / ToggleBookmark /
     *   DeleteMnemonicFromBookmark / ToggleBookmarkWithMnemonic）。
     *
     * 1.8.4 平台调研结论（raw.githubusercontent.com 各分支核实）：
     * - 233/241/242：组定义在 platform/platform-resources/src/idea/LangActions.xml；
     *   251/252/262：书签动作整体迁到独立模块 platform/bookmarks/resources/intellij.platform.bookmarks.xml，
     *   但两组的 id 与结构完全不变，且仍然是无 class 的 XML DefaultActionGroup；
     * - 挂载点跨版本稳定：popup@BookmarkContextMenu→EditorGutterPopupMenu；
     *   popup@ExpandableBookmarkContextMenu→EditorTabPopupMenu + ProjectViewPopupMenu（reference）；
     *   251+ 额外把 BookmarkOpenTabsGroup 挂到 EditorTabsEntryPoint（新挂载位置）；
     * - 全分支均未发现组类在 update() 强制可见（组无 class，平台 DefaultActionGroup），
     *   templatePresentation.isVisible=false 隐藏可靠，无需 replaceAction 换空组兜底。
     *
     * 漏藏根因（用户在升级后的 IDE 上数据库表标签页右键仍见「书签」组）：仅按上述固定 id 在
     * ActionManager 顶层逐 id 隐藏，对「组被包在无名父组里（251+ ProjectViewPopupMenu 的 reference
     * 包裹组）/ 懒注册（251+ 书签模块动作注册时机晚于本插件 customizer）/ 新增挂载位置」等呈现
     * 路径不再全覆盖；为此 1.8.4 新增结构清扫（[sweepAndHideNativeBookmarkGroups]），
     * 在候选父组子树里按 id/类名递归识别并隐藏，本集合继续作为逐 id 隐藏的第一道隐藏保留。
     */
    private val NATIVE_BOOKMARK_MENU_GROUP_IDS = listOf(
        "popup@ExpandableBookmarkContextMenu",
        "popup@BookmarkContextMenu"
    )

    /**
     * 结构清扫的候选父组 id（1.8.4 新增）
     *
     * 覆盖原生书签组跨版本出现过的全部静态挂载位置；id 在当前版本不存在时
     * （如 EditorTabPopupMenuEx 仅部分版本注册）自动跳过，不影响其它父组。
     */
    private val SWEEP_PARENT_GROUP_IDS = listOf(
        "ProjectViewPopupMenu",
        "EditorTabPopupMenu",
        "EditorTabPopupMenuEx",
        "EditorPopupMenu",
        "EditorGutterPopupMenu",
        "NavbarPopupMenu"
    )

    /**
     * 已知原生书签右键组 id 集合（1.8.4 结构清扫用；与 [NATIVE_BOOKMARK_MENU_GROUP_IDS] 同源，
     * 独立成集合常量供 [isNativeBookmarkMenuGroup] 纯函数匹配，方便单测直接引用）
     */
    internal val NATIVE_BOOKMARK_MENU_GROUP_ID_SET: Set<String> = setOf(
        "popup@ExpandableBookmarkContextMenu",
        "popup@BookmarkContextMenu"
    )

    /**
     * 已知原生书签上下文菜单组类的简单名集合（防某版本把 XML 组换成带 class 的自定义组）
     */
    internal val NATIVE_BOOKMARK_MENU_CLASS_SIMPLE_NAMES: Set<String> = setOf(
        "ExpandableBookmarkContextMenu",
        "BookmarkContextMenu"
    )

    /**
     * 原生书签相关类的包名前缀（com.intellij.ide.bookmark.*，类名第二道匹配）
     */
    internal const val NATIVE_BOOKMARK_CLASS_PACKAGE_PREFIX = "com.intellij.ide.bookmark."

    /** 本插件自己的类名前缀（清扫绝对跳过，防误伤本插件的组/委托动作） */
    internal const val OUR_ACTION_CLASS_PREFIX = "com.aogg.favorites."

    /**
     * 判定某动作（按 id 与类全名）是否为原生书签右键组（1.8.4 结构清扫核心纯函数，可单测）
     *
     * 匹配规则（任一命中即 true）：
     * - id 命中 [NATIVE_BOOKMARK_MENU_GROUP_ID_SET]（跨版本稳定的 XML 组 id）；
     * - 类简单名命中 [NATIVE_BOOKMARK_MENU_CLASS_SIMPLE_NAMES]
     *   （防组被换成带 class 的自定义 DefaultActionGroup 子类）；
     * - 类全名以 [NATIVE_BOOKMARK_CLASS_PACKAGE_PREFIX] 开头（com.intellij.ide.bookmark.* 组类）。
     *
     * 绝不命中本插件自己的类（com.aogg.favorites.* 前缀直接 false），保证清扫不误伤
     * 本插件的组与委托动作。
     *
     * @param actionId 动作 id（可为 null：内联组/未注册 id 的组）
     * @param actionClassFqName 动作类全名（可为 null）
     * @return true=原生书签右键组（应隐藏）；false=不是（保留）
     */
    internal fun isNativeBookmarkMenuGroup(actionId: String?, actionClassFqName: String?): Boolean {
        // ////////////////  校验参数：自家类名一律跳过  start  ///////////////////////////
        if (actionClassFqName != null && actionClassFqName.startsWith(OUR_ACTION_CLASS_PREFIX)) return false
        // ////////////////  校验参数  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：id 命中已知书签组 id 集合  start  //////////////////
        if (actionId != null && actionId in NATIVE_BOOKMARK_MENU_GROUP_ID_SET) return true
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：类名命中（简单名精确匹配或包名前缀匹配）  start  ////
        if (actionClassFqName != null) {
            if (actionClassFqName.startsWith(NATIVE_BOOKMARK_CLASS_PACKAGE_PREFIX)) return true
            val simpleName = actionClassFqName.substringAfterLast('.')
            if (simpleName in NATIVE_BOOKMARK_MENU_CLASS_SIMPLE_NAMES) return true
        }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  返回  start  /////////////////////////////////////////////
        return false
        // ////////////////  返回  end  ///////////////////////////////////////////////
    }

    /**
     * 需要接管（replaceAction）的原生动作 id → 转发目标与执行方式
     * 语义（接管为无条件，与设置开关无关）：
     * ToggleBookmark→匿名收藏、ToggleBookmarkWithMnemonic→助记符收藏（添加类动作带 fixedScope）：
     * 仅键盘快捷键调用按固定当前项目作用域执行、不弹选择；菜单/工具栏/右键菜单等来源弹「作用域+分组」选择；
     * ShowBookmarks→收藏弹出列表；ActivateBookmarksToolWindow→收藏工具窗口开关
     */
    private val REPLACED_BY_FAVORITES_ACTION: Map<String, TakeoverSpec> = linkedMapOf(
        "ToggleBookmark" to TakeoverSpec("Favorites.AddAnonymousBookmark", FavoriteScope.PROJECT),
        "ToggleBookmarkWithMnemonic" to TakeoverSpec("Favorites.AddMnemonicBookmark", FavoriteScope.PROJECT),
        "ShowBookmarks" to TakeoverSpec("Favorites.ShowBookmarksPopup"),
        "ActivateBookmarksToolWindow" to TakeoverSpec("Favorites.ToggleBookmarksToolWindow")
    )

    /**
     * 接管规格
     *
     * @param favoritesActionId 转发目标的 Favorites 动作 id
     * @param fixedScope 非空时“键盘快捷键调用”按固定作用域执行（不弹「作用域+分组」选择）；
     *   菜单/工具栏等非快捷键来源仍走普通转发（弹选择）
     */
    private class TakeoverSpec(val favoritesActionId: String, val fixedScope: FavoriteScope? = null)

    /**
     * 未替换、仅随开关隐藏的原生书签动作（id 不存在时自动跳过）
     * - ToggleBookmark0..9 / ToggleBookmarkA..Z：助记符独立切换动作
     * - ShowTypeBookmarks：原生助记符书签弹出（Ctrl+Shift+F11）
     */
    private val HIDDEN_ACTION_IDS: List<String> = buildList {
        ('0'..'9').forEach { add("ToggleBookmark$it") }
        ('A'..'Z').forEach { add("ToggleBookmark$it") }
        add("ShowTypeBookmarks")
    }

    /**
     * 接管原生动作（无条件执行；动作管理器初始化与设置页 apply 共用，幂等可重复调用）
     *
     * 只做 replaceAction 语义接管（id 不变 → 用户键位映射保留），不改动作可见性；
     * 设置开关只控制[隐藏原生界面][hideNativeActions]/[restoreHiddenActions]
     */
    fun applyTo(actionManager: ActionManager) {
        runCatching {
            val state = FavoritesNativeIntegrationState.getInstance().state
            val originals = NativeBookmarkActionService.getInstance()

            // 1) replaceAction 语义接管（id 不存在自动跳过；防重复替换）
            for ((nativeId, spec) in REPLACED_BY_FAVORITES_ACTION) {
                replaceWithDelegate(actionManager, originals, state, nativeId, spec)
            }
            // 2) GotoBookmark0..9（及存在时的 A..Z 版本）→ 对应助记符跳转（按 id 尾字符分发，作用域内先项目后全局）
            for (mnemonic in ('0'..'9') + ('A'..'Z')) {
                replaceWithDelegate(
                    actionManager, originals, state,
                    "$GOTO_BOOKMARK_PREFIX$mnemonic",
                    TakeoverSpec("Favorites.JumpToMnemonic.$mnemonic")
                )
            }
        }.onFailure { log.warn("接管原生书签动作失败（不影响其它功能）", it) }
    }

    /**
     * 隐藏原生书签界面动作（"隐藏原生书签界面"开关开启时调用）
     *
     * 三道隐藏（幂等可重复调用，设置切换与启动 customizer 两条路径共用）：
     * 1) 隐藏未接管的残余原生动作（ToggleBookmark0-9/A-Z、ShowTypeBookmarks）与原生 Bookmarks 动作组；
     * 2) 按 [NATIVE_BOOKMARK_MENU_GROUP_IDS] 逐 id 隐藏原生「书签」右键菜单组（233~262 稳定 id）；
     * 3) 结构清扫（1.8.4 新增）：在候选父组子树里按 id/类名递归识别并隐藏书签右键组，
     *    覆盖固定 id 隐藏漏掉的呈现路径（无名包裹组/reference 代理/懒注册后的组/新增挂载位置）。
     */
    fun hideNativeActions(actionManager: ActionManager) {
        runCatching {
            val state = FavoritesNativeIntegrationState.getInstance().state
            for (hiddenId in HIDDEN_ACTION_IDS) {
                hideAction(actionManager, state, hiddenId)
            }
            hideAction(actionManager, state, NATIVE_BOOKMARKS_GROUP_ID)
            for (groupId in NATIVE_BOOKMARK_MENU_GROUP_IDS) {
                hideAction(actionManager, state, groupId)
            }
            sweepAndHideNativeBookmarkGroups(actionManager, state)
        }.onFailure { log.warn("隐藏原生书签界面动作失败（不影响其它功能）", it) }
    }

    /**
     * 结构清扫：在候选父组（[SWEEP_PARENT_GROUP_IDS]，id 不存在自动跳过）的子树里递归查找
     * 原生书签右键组（[isNativeBookmarkMenuGroup] 判定）并隐藏（1.8.4 新增）
     *
     * - 递归规则：DefaultActionGroup.getChildren 逐层下钻，`popup@` 合成 id 的组同样是
     *   ActionGroup 实例照常递归；已访问的动作去重（防环/防重复隐藏）；
     * - 隐藏方式：仍优先 templatePresentation.isVisible=false（调研确认 233~262 各版本
     *   书签右键组均为无 class 的 XML DefaultActionGroup，无 update() 强制可见，
     *   不需要 ActionManager.replaceAction 换不可见空组的兜底）；
     * - 恢复记录：命中组有 id（含 popup@ 合成 id）时照常记入 state.hiddenActionIds
     *   （关闭开关时随 restoreHiddenActions 一并恢复）；极少数无 id 内联组无法按 id 记录恢复，
     *   只隐藏不记录（下次开关切换/重启时重新清扫即可再次隐藏）；
     * - 防误伤：com.aogg.favorites.* 类名的动作一律跳过（不隐藏、也不再深入其子树）。
     */
    private fun sweepAndHideNativeBookmarkGroups(
        actionManager: ActionManager,
        state: FavoritesNativeIntegrationState.State
    ) {
        for (parentId in SWEEP_PARENT_GROUP_IDS) {
            // ////////////////  核心逻辑：候选父组存在才处理（版本差异自动跳过）  start  ///////
            val parent = runCatching { actionManager.getAction(parentId) }.getOrNull() ?: continue
            if (parent !is com.intellij.openapi.actionSystem.ActionGroup) continue
            // ////////////////  核心逻辑  end  /////////////////////////////////////////////

            sweepGroupChildren(actionManager, state, parent, HashSet())
        }
    }

    /**
     * 递归遍历某组的子树：对每个子组做书签组判定并按需隐藏，再继续下钻
     *
     * @param actionManager 动作管理器（取 id 用）
     * @param state 隐藏恢复记录
     * @param group 当前所在组
     * @param visited 已访问动作集合（防环/防重复）
     */
    private fun sweepGroupChildren(
        actionManager: ActionManager,
        state: FavoritesNativeIntegrationState.State,
        group: com.intellij.openapi.actionSystem.ActionGroup,
        visited: MutableSet<AnAction>
    ) {
        // ////////////////  核心逻辑：逐子项判定与下钻  start  /////////////////////////////
        val children = runCatching { group.getChildren(null) }.getOrDefault(AnAction.EMPTY_ARRAY)
        for (child in children) {
            if (child == null) continue
            // 自家组/委托动作：一律跳过（不隐藏、不深入）
            if (child.javaClass.name.startsWith(OUR_ACTION_CLASS_PREFIX)) continue
            if (!visited.add(child)) continue

            val childId = runCatching { actionManager.getId(child) }.getOrNull()
            if (child is com.intellij.openapi.actionSystem.ActionGroup) {
                if (isNativeBookmarkMenuGroup(childId, child.javaClass.name)) {
                    hideSweptGroup(actionManager, state, childId, child)
                }
                sweepGroupChildren(actionManager, state, child, visited)
            }
        }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////
    }

    /**
     * 隐藏清扫命中的书签组：有 id 走既有 hideAction（可恢复记录），无 id 直接改实例模板可见性
     * （不记录恢复，见 [sweepAndHideNativeBookmarkGroups] 的恢复记录说明）
     */
    private fun hideSweptGroup(
        actionManager: ActionManager,
        state: FavoritesNativeIntegrationState.State,
        groupId: String?,
        group: AnAction
    ) {
        if (groupId != null) {
            hideAction(actionManager, state, groupId)
        } else {
            runCatching { group.templatePresentation.isVisible = false }
                .onFailure { log.warn("隐藏无 id 原生书签组失败（不影响其它功能）", it) }
        }
    }

    /**
     * 恢复原生界面动作可见性（"隐藏原生书签界面"开关关闭时调用；不影响已接管的快捷键动作）
     */
    fun restoreHiddenActions(actionManager: ActionManager) {
        runCatching {
            val state = FavoritesNativeIntegrationState.getInstance().state
            for (actionId in state.hiddenActionIds.toList()) {
                runCatching {
                    actionManager.getAction(actionId)?.let { action ->
                        action.templatePresentation.isVisible = true
                    }
                }.onFailure { log.warn("恢复原生动作可见性失败：$actionId", it) }
            }
            state.hiddenActionIds.clear()
        }.onFailure { log.warn("恢复原生书签界面动作失败（不影响其它功能）", it) }
    }

    /**
     * 全量恢复原生动作（按记录回滚 replaceAction 与可见性；仅供记录回滚/卸载路径使用，
     * 运行期设置开关不再调用——快捷键接管为无条件）
     */
    fun restoreAll(actionManager: ActionManager) {
        runCatching {
            val state = FavoritesNativeIntegrationState.getInstance().state
            val originals = NativeBookmarkActionService.getInstance()

            for (actionId in state.replacedActionIds.toList()) {
                runCatching {
                    val original = originals.getOriginal(actionId) ?: return@runCatching
                    val current = actionManager.getAction(actionId) ?: return@runCatching
                    // 仅当当前仍是我们委托动作时才恢复，避免覆盖用户后续变更
                    if (current.javaClass.name.startsWith(OUR_PACKAGE_PREFIX)) {
                        actionManager.replaceAction(actionId, original)
                    }
                    originals.clearOriginal(actionId)
                }.onFailure { log.warn("恢复原生动作失败：$actionId", it) }
            }

            restoreHiddenActions(actionManager)
            state.replacedActionIds.clear()
        }.onFailure { log.warn("恢复原生书签动作失败", it) }
    }

    /**
     * 用委托动作替换原生动作（逐 id 判空：id 不存在直接跳过；防重复替换）
     */
    private fun replaceWithDelegate(
        actionManager: ActionManager,
        originals: NativeBookmarkActionService,
        state: FavoritesNativeIntegrationState.State,
        nativeActionId: String,
        spec: TakeoverSpec
    ) {
        runCatching {
            val current = actionManager.getAction(nativeActionId) ?: return // 不同版本无此 id，跳过
            if (current.javaClass.name.startsWith(OUR_PACKAGE_PREFIX)) return // 已是委托动作，防重复

            val favoritesAction = actionManager.getAction(spec.favoritesActionId)
            val delegate = DelegateToFavoritesAction(
                nativeActionId = nativeActionId,
                favoritesActionId = spec.favoritesActionId,
                // base 文案取转发目标动作的文本（如「添加收藏」「跳转到收藏 [3]」），取不到时由构造器回退原生动作 id
                baseText = favoritesAction?.templatePresentation?.text,
                fixedScope = spec.fixedScope
            )
            originals.putOriginal(nativeActionId, current)
            actionManager.replaceAction(nativeActionId, delegate)
            if (nativeActionId !in state.replacedActionIds) {
                state.replacedActionIds.add(nativeActionId)
            }
        }.onFailure { log.warn("接管原生动作失败：$nativeActionId", it) }
    }

    /**
     * 隐藏未替换的原生动作/动作组（仅 templatePresentation，失败只记日志）
     */
    private fun hideAction(
        actionManager: ActionManager,
        state: FavoritesNativeIntegrationState.State,
        actionId: String
    ) {
        runCatching {
            val action = actionManager.getAction(actionId) ?: return // id 不存在（不同版本），跳过
            if (action.javaClass.name.startsWith(OUR_PACKAGE_PREFIX)) return
            action.templatePresentation.isVisible = false
            if (actionId !in state.hiddenActionIds) {
                state.hiddenActionIds.add(actionId)
            }
        }.onFailure { log.warn("隐藏原生动作失败：$actionId", it) }
    }
}

/**
 * ActionConfigurationCustomizer 扩展点实现（233 签名：void customize(@NotNull ActionManager)）
 *
 * 动作管理器初始化时执行一次：
 * - 无条件接管原生书签动作（与设置开关无关，快捷键始终由本插件接管）；
 * - "隐藏原生书签界面"开关开启（默认）时额外隐藏残余原生动作与原生 Bookmarks 动作组，
 *   并对「书签」右键菜单组做按 id + 结构清扫两道隐藏（1.8.4：清扫覆盖新平台
 *   无名包裹组/懒注册/新增挂载位置的漏藏，见 [NativeBookmarkActionIntegration.hideNativeActions]）。
 * 注册：plugin.xml 中 <actionConfigurationCustomizer implementation="..."/>
 */
class NativeBookmarkActionCustomizer : ActionConfigurationCustomizer {

    override fun customize(actionManager: ActionManager) {
        // 1) 快捷键接管：无条件（幂等），不再受设置开关影响
        NativeBookmarkActionIntegration.applyTo(actionManager)
        // 2) 原生界面可见性：随"隐藏原生书签界面"开关（默认开启）
        val hideNative = runCatching {
            FavoritesSettings.getInstance().state.hideNativeBookmarks
        }.getOrDefault(true)
        if (hideNative) {
            NativeBookmarkActionIntegration.hideNativeActions(actionManager)
        }
    }
}

// =====================================================================================
// 统一门面：设置变化时对所有已打开项目生效
// =====================================================================================

/**
 * 原生书签集成统一门面：
 * - 快捷键接管：无条件执行（幂等，不再随开关恢复）；
 * - "隐藏原生书签界面"开关：只控制残余原生动作/动作组可见性与原生 Bookmarks 工具窗口显隐；
 * - 手势接管（Ctrl+点击 gutter）：由 FavoritesGutterGestureListener 在项目打开时无条件注册
 */
object FavoritesNativeIntegration {

    private val log = Logger.getInstance(FavoritesNativeIntegration::class.java)

    /**
     * 按当前设置应用到动作管理器与所有已打开项目（设置页 apply 时调用）
     */
    @JvmStatic
    fun applyOrRestore() {
        val hideNative = runCatching {
            FavoritesSettings.getInstance().state.hideNativeBookmarks
        }.getOrDefault(true)

        val actionManager = ActionManager.getInstance()
        // 1) 快捷键接管：无条件（幂等，开关只影响界面可见性）
        NativeBookmarkActionIntegration.applyTo(actionManager)
        // 2) 残余原生动作/动作组可见性：随开关
        if (hideNative) {
            NativeBookmarkActionIntegration.hideNativeActions(actionManager)
        } else {
            NativeBookmarkActionIntegration.restoreHiddenActions(actionManager)
        }

        // 3) 原生 Bookmarks 工具窗口：随开关
        val projects = runCatching {
            ProjectManager.getInstance().openProjects.toList()
        }.getOrNull().orEmpty()
        for (project in projects) {
            if (hideNative) {
                NativeBookmarksToolWindowHider.hide(project)
            } else {
                NativeBookmarksToolWindowHider.restore(project)
            }
        }
    }
}
