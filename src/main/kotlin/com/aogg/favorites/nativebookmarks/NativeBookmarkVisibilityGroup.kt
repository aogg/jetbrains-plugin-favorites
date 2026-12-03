package com.aogg.favorites.nativebookmarks

import com.aogg.favorites.settings.FavoritesSettings
import com.intellij.openapi.actionSystem.ActionGroup
import com.intellij.openapi.actionSystem.AnAction
import com.intellij.openapi.actionSystem.AnActionEvent
import com.intellij.openapi.actionSystem.DefaultActionGroup
import com.intellij.openapi.diagnostic.Logger

// =====================================================================================
// 原生书签界面可见性策略（纯函数，可单测；不依赖 IDE 运行时）
// =====================================================================================

/**
 * 原生书签界面可见性策略（1.8.8 新增）
 *
 * 背景（2026.3 真机修复）：平台 263 起动作组渲染改走 `AnActionEvent.updateSession`，
 * 菜单构建时会先把每个动作的 presentation 重置为「可见」，再按需调用 `update()`：
 * - 没有自定义 `update()` 的动作/组（如 XML 注册的 `DefaultActionGroup`）根本不会再跑 update，
 *   于是「改 templatePresentation.isVisible」完全不生效（平台还会打
 *   `Template presentations must not be used directly`）；
 * - 只有自定义了 `update()` 的动作/组，才能在 update 里把 `presentation.isVisible` 置为 false。
 *
 * 因此 1.8.8 把「隐藏原生书签菜单组」改成「替换成自定义包装组」：
 * 包装组 [NativeBookmarkVisibilityGroup] 自己实现 update()，按本策略的决策函数决定可见性，
 * 并把子项委托给原生组，关闭开关时原生项照旧可用。
 *
 * 本对象只放常量与纯函数，方便单测直接验证跨版本 id 清单与决策规则。
 */
internal object NativeBookmarkVisibilityPolicy {

    /**
     * 需要按「隐藏原生书签界面」开关显隐的原生书签菜单组 id（跨版本合集，不存在自动跳过）
     *
     * - popup@ExpandableBookmarkContextMenu：项目视图右键 / 编辑器标签页右键的「书签 ▸」弹出组
     *   （2026.3 平台在 platform-bookmarks-plugin 内以 `<add-to-group>` 挂到
     *   ProjectViewPopupMenu / EditorTabPopupMenu；233~262 同名同结构）；
     * - EditBookmarksGroup：编辑菜单「书签」弹出组（251+ 书签动作迁独立模块后的入口）；
     * - Bookmarks：老版本（233~251）编辑菜单与键位分组里的书签总组。
     *
     * 刻意 **不包装** `popup@BookmarkContextMenu`：2026.3 里它是挂在 `EditorGutterPopupMenu` 上的
     * **非弹窗内联组**，同时被编辑菜单的书签组引用；1.8.8 时组内是接管的两个委托项
     * （行号区一级项「添加收藏 F3」「添加助记收藏 ⇧F3」），整组隐藏会把插件入口一起干掉
     * （2026-12-03 真机实测）；1.8.9 起插件入口改成独立的「收藏（收藏插件） ▸」子菜单组，
     * 行号区的原生项也归还原生，但整组包装仍会连带影响编辑菜单里的同一个内联组，
     * 所以继续只逐动作隐藏组内的**原生书签动作**（见 [NATIVE_RESIDUAL_ACTION_IDS]）。
     */
    internal val NATIVE_MENU_GROUP_IDS: Set<String> = linkedSetOf(
        "Bookmarks",
        "EditBookmarksGroup",
        "popup@ExpandableBookmarkContextMenu"
    )

    /**
     * 需要按开关隐藏的**原生残余书签动作** id（不作为整组隐藏，只隐藏动作本身）
     *
     * 这些动作同处一个内联组（行号区/编辑菜单共用的 `popup@BookmarkContextMenu`），
     * 整组不能包装（会连带影响到编辑菜单里的同一实例），只能逐动作隐藏：
     * - AddAnotherBookmark：添加书签；
     * - EditBookmark：编辑书签；
     * - DeleteMnemonicFromBookmark：删除助记符；
     * - ShowTypeBookmarks：按助记符显示书签（Ctrl+Shift+F11，1.8.7 起即属于「残余原生动作」）；
     * - ToggleBookmark：切换书签（F11）——1.8.9 起**归还原生书签**（不再被本插件接管为「添加收藏」）；
     * - ToggleBookmarkWithMnemonic：添加助记书签…（⇧F11）——1.8.9 起同样归还原生。
     *
     * 隐藏方式同样是包装动作（[NativeBookmarkVisibilityAction]）：自定义 update() 里判可见性，
     * 执行仍委托原生动作 → 关闭开关后原生行为完全恢复；键位映射始终指向原生动作 id，
     * 因此「隐藏 = 开」时 F11 / ⇧F11 仍是原生书签行为，只是菜单里不显示这两项。
     */
    internal val NATIVE_RESIDUAL_ACTION_IDS: Set<String> = linkedSetOf(
        "AddAnotherBookmark",
        "EditBookmark",
        "DeleteMnemonicFromBookmark",
        "ShowTypeBookmarks",
        "ToggleBookmark",
        "ToggleBookmarkWithMnemonic"
    )

    /** 本插件自己的类名前缀（绝对不隐藏、不包装，防误伤委托动作与自家菜单组） */
    internal const val OUR_ACTION_CLASS_PREFIX = "com.aogg.favorites."

    /** 原生书签相关类包名前缀（com.intellij.ide.bookmark.*，类名第二道匹配） */
    internal const val NATIVE_BOOKMARK_CLASS_PACKAGE_PREFIX = "com.intellij.ide.bookmark."

    /** 已知原生书签弹出组的类简单名（防某版本把 XML 组换成带 class 的自定义组） */
    internal val NATIVE_BOOKMARK_MENU_CLASS_SIMPLE_NAMES: Set<String> = setOf(
        "ExpandableBookmarkContextMenu",
        "BookmarkContextMenu"
    )

    /**
     * 判定类名是否属于本插件（自家动作/组一律不隐藏）
     *
     * @param actionClassFqName 动作类全名（可为 null）
     * @return true=本插件自己的类
     */
    internal fun isFavoritesOwnedClass(actionClassFqName: String?): Boolean =
        actionClassFqName != null && actionClassFqName.startsWith(OUR_ACTION_CLASS_PREFIX)

    /**
     * 判定某动作（按 id 与类全名）是否为原生书签菜单组
     *
     * 匹配规则（任一命中即 true，本插件自己的类直接 false）：
     * - id 命中 [NATIVE_MENU_GROUP_IDS]（跨版本稳定的 XML 组 id）；
     * - 类全名以 [NATIVE_BOOKMARK_CLASS_PACKAGE_PREFIX] 开头；
     * - 类简单名命中 [NATIVE_BOOKMARK_MENU_CLASS_SIMPLE_NAMES]。
     *
     * @param actionId 动作 id（可为 null）
     * @param actionClassFqName 动作类全名（可为 null）
     * @return true=原生书签菜单组
     */
    internal fun isNativeBookmarkGroup(actionId: String?, actionClassFqName: String?): Boolean {
        // ////////////////  校验参数：自家类名一律跳过  start  ///////////////////////////
        if (isFavoritesOwnedClass(actionClassFqName)) return false
        // ////////////////  校验参数  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：id 命中已知书签组 id 集合  start  //////////////////
        if (actionId != null && actionId in NATIVE_MENU_GROUP_IDS) return true
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：类名命中（包名前缀或简单名）  start  ///////////////
        if (actionClassFqName != null) {
            if (actionClassFqName.startsWith(NATIVE_BOOKMARK_CLASS_PACKAGE_PREFIX)) return true
            if (actionClassFqName.substringAfterLast('.') in NATIVE_BOOKMARK_MENU_CLASS_SIMPLE_NAMES) return true
        }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  返回  start  ////////////////////////////////////////////
        return false
        // ////////////////  返回  end  //////////////////////////////////////////////
    }

    /**
     * 可见性决策（[NativeBookmarkVisibilityGroup.update] 直接调用，纯函数可单测）
     *
     * - 本插件自己的动作/组：永远可见（不参与隐藏，防止误伤「收藏」组与委托项）；
     * - 原生书签组：隐藏开关开启时不可见，关闭时可见；
     * - 其它无关动作：不受影响（始终可见）。
     *
     * @param hideNativeEnabled 「隐藏 PhpStorm 原生书签界面」是否开启
     * @param actionId 动作 id（可为 null）
     * @param actionClassFqName 动作类全名（可为 null）
     * @return true=该动作/组应当可见
     */
    internal fun shouldNativeUiBeVisible(
        hideNativeEnabled: Boolean,
        actionId: String?,
        actionClassFqName: String?
    ): Boolean {
        if (isFavoritesOwnedClass(actionClassFqName)) return true
        if (!isNativeBookmarkGroup(actionId, actionClassFqName)) return true
        return !hideNativeEnabled
    }

    /**
     * 原生残余动作的可见性决策（[NativeBookmarkVisibilityAction.update] 直接调用，纯函数可单测）
     *
     * @param hideNativeEnabled 「隐藏 PhpStorm 原生书签界面」是否开启
     * @param actionId 原生动作 id（可为 null）
     * @return true=该动作应当可见（关闭开关时一律可见；开启时只隐藏 [NATIVE_RESIDUAL_ACTION_IDS]）
     */
    internal fun shouldNativeActionBeVisible(hideNativeEnabled: Boolean, actionId: String?): Boolean {
        if (!hideNativeEnabled) return true
        if (actionId == null) return true
        return actionId !in NATIVE_RESIDUAL_ACTION_IDS
    }

    /**
     * 读取当前「隐藏原生书签界面」设置（读取失败按默认值 true 保守隐藏，与插件默认一致）
     */
    internal fun isHideNativeEnabled(): Boolean =
        runCatching { FavoritesSettings.getInstance().state.hideNativeBookmarks }.getOrDefault(true)
}

// =====================================================================================
// 包装组：替换原生书签菜单组实例，按开关决定自身可见性，子项全部委托给原生组
// =====================================================================================

/**
 * 原生书签菜单组的「可见性包装组」（1.8.8 新增，修复 2026.3 隐藏失效）
 *
 * 为什么需要包装（而不是直接改原生组的 templatePresentation）：
 * - 263 平台在菜单构建时用 `AnActionEvent.updateSession` 统一重置 presentation 可见性，
 *   只有自定义了 `update()` 的动作才能决定自己是否可见；XML 注册的 `DefaultActionGroup`
 *   没有自定义 update，改 template 无效（且平台报 `Template presentations must not be used directly`）。
 * - 通过 `ActionManager.replaceAction(组id, 包装组)` 替换（平台会把所有父组里的该实例一并换掉），
 *   包装组自己实现 [update]，把可见性交给 [NativeBookmarkVisibilityPolicy.shouldNativeUiBeVisible]。
 *
 * 行为保证：
 * - 隐藏 = 开：`update()` 把 presentation 置为不可见 → 菜单里整组消失（组内子项不再露出）；
 * - 隐藏 = 关：保持可见，[getChildren] / [actionPerformed] 全部委托原生组 → 原生「书签 ▸」
 *   与原生项照旧可用（与「收藏（Favorites） ▸」同屏）；
 * - 本类只包装原生组，绝不包装本插件自己的动作/组（安装侧有策略校验）。
 *
 * 兼容 233~263：只用到 233 起就稳定的 `DefaultActionGroup` / `AnActionEvent` 公开 API，
 * 全程 null-safe，任何环节失败只记日志不抛异常。
 *
 * @param nativeGroupId 被包装的原生书签组 id（用于可见性决策，如 popup@ExpandableBookmarkContextMenu）
 * @param original 被包装的原生书签组实例（包装组把子项与执行全部委托给它）
 * @param hideNativeSupplier 读取「隐藏原生书签界面」是否开启（默认读应用级设置，便于单测注入）
 */
class NativeBookmarkVisibilityGroup(
    val nativeGroupId: String,
    val original: ActionGroup,
    private val hideNativeSupplier: () -> Boolean = { NativeBookmarkVisibilityPolicy.isHideNativeEnabled() }
) : DefaultActionGroup() {

    init {
        // ////////////////  初始化：复制原生组的模板 presentation / 弹出组标记  start  /////
        runCatching {
            isPopup = original.isPopup
            isSearchable = original.isSearchable
            templatePresentation.copyFrom(original.templatePresentation)
            shortcutSet = original.shortcutSet
        }.onFailure { log.warn("初始化原生书签包装组失败（不影响其它功能）", it) }
        // ////////////////  初始化  end  //////////////////////////////////////////////
    }

    /**
     * 子项全部委托原生组（隐藏=关时菜单里显示的就是原生书签项；隐藏=开时整组不渲染）
     */
    override fun getChildren(e: AnActionEvent?): Array<AnAction> {
        // ////////////////  核心逻辑：委托原生组取子项，异常降级为空  start  ////////////
        return runCatching { original.getChildren(e) }.getOrElse { error ->
            log.warn("原生书签包装组取子项失败：${original.javaClass.name}", error)
            AnAction.EMPTY_ARRAY
        }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////
    }

    /**
     * 可见性决策：先让原生组按自身逻辑更新，再按「隐藏原生书签界面」开关决定是否隐藏
     */
    override fun update(e: AnActionEvent) {
        // ////////////////  核心逻辑：原生组自身更新（文案/启用态等）  start  ////////////
        runCatching { original.update(e) }.onFailure {
            log.warn("原生书签包装组更新失败：${original.javaClass.name}", it)
        }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：按策略隐藏（关闭开关时保持原生可见性）  start  //////
        val hideNative = runCatching { hideNativeSupplier() }.getOrDefault(true)
        if (!NativeBookmarkVisibilityPolicy.shouldNativeUiBeVisible(
                hideNative,
                nativeGroupId,
                original.javaClass.name
            )
        ) {
            e.presentation.isVisible = false
        }
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////
    }

    /**
     * 执行委托原生组（弹出组本身通常没有 actionPerformed，保留以兼容极端版本）
     */
    override fun actionPerformed(e: AnActionEvent) {
        runCatching { original.actionPerformed(e) }.onFailure {
            log.warn("原生书签包装组执行失败：${original.javaClass.name}", it)
        }
    }

    companion object {
        private val log = Logger.getInstance(NativeBookmarkVisibilityGroup::class.java)
    }
}

// =====================================================================================
// 包装动作：替换原生残余书签动作，按开关隐藏自身，执行委托原生动作
// =====================================================================================

/**
 * 原生残余书签动作的「可见性包装动作」（1.8.8 新增）
 *
 * 用途：行号区（`EditorGutterPopupMenu`）与编辑菜单共用的原生书签组是**内联组**，
 * 组内是添加书签 / 切换书签 / 添加助记书签… / 编辑书签 / 删除助记符 等原生项；
 * 整组包装会连带影响编辑菜单里的同一实例，所以只能逐动作隐藏原生项。
 *
 * 1.8.9 起本插件不再接管 `ToggleBookmark`/`ToggleBookmarkWithMnemonic`，它们也走本包装动作：
 * 隐藏=开：`update()` 里把 presentation 置为不可见 → 行号区只显示插件的
 * 「收藏（收藏插件） ▸」子菜单（键位 F11/⇧F11 仍按原生动作执行，只是不在菜单里出现）；
 * 隐藏=关：完全放行（原生 update 的启用/可见性照旧），`actionPerformed` 也委托原生动作，
 * 快捷键、右键菜单行为与原生一致。
 *
 * @param nativeActionId 被包装的原生动作 id
 * @param original 被包装的原生动作实例
 * @param hideNativeSupplier 读取「隐藏原生书签界面」是否开启（默认读应用级设置，便于单测注入）
 */
class NativeBookmarkVisibilityAction(
    val nativeActionId: String,
    val original: AnAction,
    private val hideNativeSupplier: () -> Boolean = { NativeBookmarkVisibilityPolicy.isHideNativeEnabled() }
) : AnAction() {

    init {
        // ////////////////  初始化：复制原生动作的模板 presentation 与快捷键  start  ///////
        runCatching {
            templatePresentation.copyFrom(original.templatePresentation)
            shortcutSet = original.shortcutSet
        }.onFailure { log.warn("初始化原生书签包装动作失败（不影响其它功能）", it) }
        // ////////////////  初始化  end  //////////////////////////////////////////////
    }

    override fun actionPerformed(e: AnActionEvent) {
        runCatching { original.actionPerformed(e) }.onFailure {
            log.warn("原生书签包装动作执行失败：$nativeActionId", it)
        }
    }

    override fun update(e: AnActionEvent) {
        // 原生动作自身的 update 必须先跑（启用态/可见性/文案都依赖它）
        runCatching { original.update(e) }.onFailure {
            log.warn("原生书签包装动作更新失败：$nativeActionId", it)
        }
        val hideNative = runCatching { hideNativeSupplier() }.getOrDefault(true)
        if (!NativeBookmarkVisibilityPolicy.shouldNativeActionBeVisible(hideNative, nativeActionId)) {
            e.presentation.isVisible = false
        }
    }

    companion object {
        private val log = Logger.getInstance(NativeBookmarkVisibilityAction::class.java)
    }
}
