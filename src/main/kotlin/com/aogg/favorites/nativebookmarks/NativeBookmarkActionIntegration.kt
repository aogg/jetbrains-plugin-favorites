package com.aogg.favorites.nativebookmarks

import com.aogg.favorites.action.ScopedAddAction
import com.aogg.favorites.helper.FavoritesActionTexts
import com.aogg.favorites.model.FavoriteScope
import com.aogg.favorites.settings.FavoritesSettings
import com.intellij.openapi.actionSystem.ActionGroup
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
         * 已安装「可见性包装组」的原生书签菜单组 id（1.8.8 起）
         *
         * 仅作诊断/回滚记录：真正的显隐由包装组 [NativeBookmarkVisibilityGroup] 在自己 update() 里
         * 读设置实时决定，切换开关不需要重新 replaceAction，也不会再改 templatePresentation。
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
 * 原生书签动作接管与界面隐藏（全部 null-safe + runCatching，失败只记日志不报错）
 *
 * 1.8.8 起拆成两条独立机制：
 * 1) 快捷键/语义接管（[applyTo]，无条件）：`replaceAction` 接管原生动作 id，转发到本插件动作；
 * 2) 界面隐藏（[hideNativeActions]，随「隐藏 PhpStorm 原生书签界面」开关）：
 *    把原生书签菜单组替换成包装组 [NativeBookmarkVisibilityGroup]、把行号区里的原生残项动作
 *    替换成包装动作 [NativeBookmarkVisibilityAction]，由包装者在自己的 `update()` 里按开关实时决定可见性。
 *    263 平台下改 `templatePresentation.isVisible` 已完全失效
 *    （菜单更新前会把 presentation 重置为可见，且平台报 Template presentations must not be used directly），
 *    详见 [NativeBookmarkVisibilityPolicy] 的背景说明。
 */
object NativeBookmarkActionIntegration {

    private val log = Logger.getInstance(NativeBookmarkActionIntegration::class.java)

    private const val OUR_PACKAGE_PREFIX = "com.aogg.favorites."
    private const val GOTO_BOOKMARK_PREFIX = "GotoBookmark"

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
     * 接管原生动作 + 安装原生书签菜单组包装（幂等可重复调用）
     *
     * 1) 只做 replaceAction 语义接管（id 不变 → 用户键位映射保留），不改动作可见性；
     * 2) 无条件安装原生书签菜单组包装（[installNativeBookmarkGroupWrappers]）：包装组在 `update()`
     *    里按当前设置实时决定可见性，因此「隐藏原生书签界面」开关的切换不需要重新 replaceAction，
     *    关闭开关时原生组与原生项立即恢复（菜单每次打开都会重新走 update）。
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

        // 3) 原生书签菜单组包装：无条件安装（可见性由包装组在 update 时按设置决定，切换开关无需重装）
        installNativeBookmarkGroupWrappers(actionManager)
        // 4) 原生残余书签动作包装：行号区内联组里不能整组隐藏（会带走两个委托项），只能逐动作隐藏
        installNativeBookmarkActionWrappers(actionManager)
    }

    /**
     * 安装原生书签菜单组包装（1.8.8 新增，幂等可重复调用）
     *
     * 对 [NativeBookmarkVisibilityPolicy.NATIVE_MENU_GROUP_IDS] 里的每个 id：
     * - id 不存在（不同版本）→ 跳过；
     * - 已是本插件的包装组 → 跳过（幂等，反复切换设置不会层层包装）；
     * - 取到的实例不是组 / 不是原生书签组（被别的插件占用了同名 id）→ 跳过并记日志，绝不误伤；
     * - 否则 `ActionManager.replaceAction(id, 包装组)`：平台会把所有父组里的该实例一并替换掉
     *   （含 XML `<add-to-group>` / `<reference>` 挂载），之后菜单构建时走包装组自己的 update()。
     *
     * @param actionManager 动作管理器
     */
    internal fun installNativeBookmarkGroupWrappers(actionManager: ActionManager) {
        val state = FavoritesNativeIntegrationState.getInstance().state
        // ////////////////  核心逻辑：逐组包装（版本差异/已包装/误伤防护逐个跳过）  start  ////
        for (groupId in NativeBookmarkVisibilityPolicy.NATIVE_MENU_GROUP_IDS) {
            runCatching {
                val current = actionManager.getAction(groupId) ?: return@runCatching
                if (current is NativeBookmarkVisibilityGroup) return@runCatching
                if (current !is ActionGroup) {
                    log.info("Favorites 跳过原生书签组包装：$groupId 不是动作组（${current.javaClass.name}）")
                    return@runCatching
                }
                if (!NativeBookmarkVisibilityPolicy.isNativeBookmarkGroup(groupId, current.javaClass.name)) {
                    log.info("Favorites 跳过原生书签组包装：$groupId 不是原生书签组（${current.javaClass.name}）")
                    return@runCatching
                }
                actionManager.replaceAction(groupId, NativeBookmarkVisibilityGroup(groupId, current))
                if (groupId !in state.hiddenActionIds) {
                    state.hiddenActionIds.add(groupId)
                }
                log.info(
                    "Favorites 原生书签界面：已包装原生组 groupId=$groupId, class=${current.javaClass.name}, " +
                        "hideNative=${NativeBookmarkVisibilityPolicy.isHideNativeEnabled()}"
                )
            }.onFailure { log.warn("包装原生书签菜单组失败：$groupId（不影响其它功能）", it) }
        }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////
    }

    /**
     * 安装原生残余书签动作包装（1.8.8 新增，幂等可重复调用）
     *
     * 行号区的原生书签组（`popup@BookmarkContextMenu`）是内联组，里面既有原生残项
     * （添加书签 / 编辑书签 / 删除助记符），也有本插件接管后的两个委托项
     * （添加收藏 F3 / 添加助记收藏 ⇧F3）；整组隐藏会把委托项一起干掉，所以只逐动作隐藏原生残项：
     * `ActionManager.replaceAction(id, 包装动作)`，包装动作在自己的 update() 里按开关决定可见性，
     * actionPerformed 仍委托原生动作（关闭开关后行为与原生完全一致）。
     *
     * @param actionManager 动作管理器
     */
    internal fun installNativeBookmarkActionWrappers(actionManager: ActionManager) {
        val state = FavoritesNativeIntegrationState.getInstance().state
        // ////////////////  核心逻辑：逐动作包装（版本差异/已包装/误伤防护逐个跳过）  start  ////
        for (actionId in NativeBookmarkVisibilityPolicy.NATIVE_RESIDUAL_ACTION_IDS) {
            runCatching {
                val current = actionManager.getAction(actionId) ?: return@runCatching
                if (current is NativeBookmarkVisibilityAction) return@runCatching
                if (current is ActionGroup) {
                    log.info("Favorites 跳过原生书签动作包装：$actionId 是动作组（${current.javaClass.name}）")
                    return@runCatching
                }
                if (current.javaClass.name.startsWith(OUR_PACKAGE_PREFIX)) return@runCatching
                actionManager.replaceAction(actionId, NativeBookmarkVisibilityAction(actionId, current))
                if (actionId !in state.hiddenActionIds) {
                    state.hiddenActionIds.add(actionId)
                }
                log.info(
                    "Favorites 原生书签界面：已包装原生动作 actionId=$actionId, class=${current.javaClass.name}, " +
                        "hideNative=${NativeBookmarkVisibilityPolicy.isHideNativeEnabled()}"
                )
            }.onFailure { log.warn("包装原生书签动作失败：$actionId（不影响其它功能）", it) }
        }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////
    }

    /**
     * 隐藏原生书签界面（"隐藏原生书签界面"开关开启时调用）
     *
     * 1.8.8 语义：包装组在 `update()` 里实时读开关，本方法只需确保包装已安装并做一次可见性刷新，
     * 不再改任何 `templatePresentation`（263 平台下无效且会报平台错误）。
     *
     * @param actionManager 动作管理器
     */
    fun hideNativeActions(actionManager: ActionManager) {
        runCatching {
            installNativeBookmarkGroupWrappers(actionManager)
            installNativeBookmarkActionWrappers(actionManager)
            cleanupLegacyHiddenActionIds()
        }.onFailure { log.warn("隐藏原生书签界面动作失败（不影响其它功能）", it) }
    }

    /**
     * 恢复原生界面动作可见性（"隐藏原生书签界面"开关关闭时调用）
     *
     * 1.8.8 语义：原生组包装保持安装（包装组 update() 读到的开关已是关闭 → 自动放行），
     * 因此这里不再需要把 `templatePresentation.isVisible` 改回来（263 平台下也改不动），
     * 只清理旧版本遗留的隐藏记录、刷新菜单缓存。
     *
     * @param actionManager 动作管理器
     */
    fun restoreHiddenActions(actionManager: ActionManager) {
        runCatching {
            installNativeBookmarkGroupWrappers(actionManager)
            installNativeBookmarkActionWrappers(actionManager)
            cleanupLegacyHiddenActionIds()
            log.info("Favorites 原生书签界面：已恢复显示（原生书签组与原生项按设置可见）")
        }.onFailure { log.warn("恢复原生书签界面动作失败（不影响其它功能）", it) }
    }

    /**
     * 清理旧版本（1.8.7 及以前）写在状态里的「已隐藏动作 id」记录
     *
     * 旧版靠 `templatePresentation.isVisible=false` 隐藏，记录里可能是 ToggleBookmark0-9 / ShowTypeBookmarks
     * 等原生动作 id；263 平台已不允许这样隐藏，这些记录留着也没有恢复意义，只保留包装组 id 便于诊断。
     */
    private fun cleanupLegacyHiddenActionIds() {
        runCatching {
            val state = FavoritesNativeIntegrationState.getInstance().state
            state.hiddenActionIds.removeAll {
                it !in NativeBookmarkVisibilityPolicy.NATIVE_MENU_GROUP_IDS &&
                    it !in NativeBookmarkVisibilityPolicy.NATIVE_RESIDUAL_ACTION_IDS
            }
        }.onFailure { log.warn("清理旧版原生书签隐藏记录失败（不影响其它功能）", it) }
    }

    /**
     * 全量恢复原生动作（按记录回滚 replaceAction 与可见性；仅供记录回滚/卸载路径使用，
     * 运行期设置开关不再调用——快捷键接管为无条件，界面显隐由包装组按设置实时决定）
     *
     * @param actionManager 动作管理器
     */
    fun restoreAll(actionManager: ActionManager) {
        runCatching {
            val state = FavoritesNativeIntegrationState.getInstance().state
            val originals = NativeBookmarkActionService.getInstance()

            // 1) 先解除原生书签菜单组包装（把原始组实例换回去）
            for (groupId in NativeBookmarkVisibilityPolicy.NATIVE_MENU_GROUP_IDS) {
                runCatching {
                    val current = actionManager.getAction(groupId)
                    if (current is NativeBookmarkVisibilityGroup) {
                        actionManager.replaceAction(groupId, current.original)
                    }
                }.onFailure { log.warn("解除原生书签组包装失败：$groupId", it) }
            }

            // 2) 再按记录回滚残余动作包装
            for (actionId in NativeBookmarkVisibilityPolicy.NATIVE_RESIDUAL_ACTION_IDS) {
                runCatching {
                    val current = actionManager.getAction(actionId)
                    if (current is NativeBookmarkVisibilityAction) {
                        actionManager.replaceAction(actionId, current.original)
                    }
                }.onFailure { log.warn("解除原生书签动作包装失败：$actionId", it) }
            }

            // 3) 再按记录回滚 replaceAction
            for (actionId in state.replacedActionIds.toList()) {
                runCatching rollback@{
                    val original = originals.getOriginal(actionId) ?: return@rollback
                    val current = actionManager.getAction(actionId) ?: return@rollback
                    // 仅当当前仍是我们委托动作时才恢复，避免覆盖用户后续变更
                    if (current.javaClass.name.startsWith(OUR_PACKAGE_PREFIX)) {
                        actionManager.replaceAction(actionId, original)
                    }
                    originals.clearOriginal(actionId)
                }.onFailure { log.warn("恢复原生动作失败：$actionId", it) }
            }

            state.hiddenActionIds.clear()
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
}

/**
 * ActionConfigurationCustomizer 扩展点实现（233 签名：void customize(@NotNull ActionManager)）
 *
 * 动作管理器初始化时执行一次：
 * - 无条件接管原生书签动作（与设置开关无关，快捷键始终由本插件接管）；
 * - 无条件把原生书签菜单组替换成包装组（[NativeBookmarkVisibilityGroup]），
 *   由包装组在 update() 里按「隐藏原生书签界面」开关实时决定可见性
 *   （1.8.8 修复 263 平台下 templatePresentation 隐藏失效，见 [NativeBookmarkVisibilityPolicy]）。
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
        } else {
            NativeBookmarkActionIntegration.restoreHiddenActions(actionManager)
        }
    }
}

// =====================================================================================
// 统一门面：设置变化时对所有已打开项目生效
// =====================================================================================

/**
 * 原生书签集成统一门面：
 * - 快捷键接管：无条件执行（幂等，不再随开关恢复）；
 * - "隐藏原生书签界面"开关：只控制原生书签菜单组（包装组 update 实时读设置）与原生 Bookmarks 工具窗口显隐；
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
        // 2) 原生书签菜单组可见性：随开关（包装组已安装，update() 按设置实时决定）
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
