package com.aogg.favorites.nativebookmarks

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/**
 * 原生书签界面可见性策略（[NativeBookmarkVisibilityPolicy]）单元测试
 * （纯 JVM，不依赖 ActionManager / IDE 运行时；1.8.8 隐藏机制重写后替代旧的
 * NativeBookmarkMenuGroupMatcherTest）
 *
 * 背景（2026.3 真机 bug）：263 平台菜单构建会先重置 presentation 可见性再按需调用 update()，
 * 没有自定义 update() 的 XML 组改 templatePresentation.isVisible 完全无效（还会报平台错误）。
 * 1.8.8 改为「原生菜单组 → 包装组、原生残项动作 → 包装动作」，两者都在自己的 update() 里
 * 调本文件的纯函数判可见性，于是本测试同时守住三条红线：
 * 1) 隐藏=开：项目视图/标签页/编辑菜单的原生「书签 ▸」组不可见；
 * 2) 隐藏=开：行号区里只隐藏原生残项（添加书签/编辑书签/删除助记符/按助记符显示），
 *    **不能**隐藏整个内联组（那会带走接管的「添加收藏 F3」「添加助记收藏 ⇧F3」）；
 * 3) 隐藏=关：原生组与原生项全部恢复可见；本插件自己的组/委托动作任何模式下都不被误隐藏。
 */
class NativeBookmarkVisibilityPolicyTest {

    // ==================== 跨版本组 id 清单守卫 ====================

    @Test
    fun `native menu group id list should cover project view tab and edit menu`() {
        val ids = NativeBookmarkVisibilityPolicy.NATIVE_MENU_GROUP_IDS
        // 2026.3 platform-bookmarks-plugin 里实测的组 id（项目视图/标签页右键、编辑菜单「书签」组、老版本总组）
        assertTrue("popup@ExpandableBookmarkContextMenu" in ids, "项目视图/标签页右键的「书签 ▸」组 id 必须在包装清单里")
        assertTrue("EditBookmarksGroup" in ids, "编辑菜单「书签」组（251+）必须在包装清单里")
        assertTrue("Bookmarks" in ids, "老版本书签总组（233~251）必须在包装清单里")
        assertFalse(
            "popup@BookmarkContextMenu" in ids,
            "行号区内联组不能整组包装：它里面就是接管的 ToggleBookmark/WithMnemonic（添加收藏 F3/⇧F3），" +
                "整组隐藏会把两个入口一起干掉（2026-12-03 真机实测）"
        )
        assertEquals(3, ids.size, "包装清单不应悄悄增删（变更需同步 README / 真机回归）")
    }

    @Test
    fun `residual native action list should keep gutter delegate items`() {
        val ids = NativeBookmarkVisibilityPolicy.NATIVE_RESIDUAL_ACTION_IDS
        assertTrue("AddAnotherBookmark" in ids, "添加书签属于原生残项")
        assertTrue("EditBookmark" in ids, "编辑书签属于原生残项")
        assertTrue("DeleteMnemonicFromBookmark" in ids, "删除助记符属于原生残项")
        assertTrue("ShowTypeBookmarks" in ids, "按助记符显示书签属于原生残项")
        // 接管的两个动作绝不能进残项清单（否则行号区一级项会被隐藏）
        assertFalse("ToggleBookmark" in ids, "ToggleBookmark 已接管为「添加收藏」，不能被当作残项隐藏")
        assertFalse("ToggleBookmarkWithMnemonic" in ids, "ToggleBookmarkWithMnemonic 已接管为「添加助记收藏」，不能被隐藏")
        assertEquals(4, ids.size, "残项清单不应悄悄增删")
    }

    // ==================== id / 类名匹配 ====================

    @Test
    fun `known group ids and bookmark classes should match`() {
        assertTrue(
            NativeBookmarkVisibilityPolicy.isNativeBookmarkGroup(
                "popup@ExpandableBookmarkContextMenu", "com.intellij.openapi.actionSystem.DefaultActionGroup"
            ),
            "已知组 id 应命中（跨版本稳定，261/263 实测不变）"
        )
        assertTrue(
            NativeBookmarkVisibilityPolicy.isNativeBookmarkGroup(
                "SomeUnknownId", "com.intellij.ide.bookmark.actions.ExpandableBookmarkContextMenu"
            ),
            "类包名 / 类简单名命中时也应视为原生书签组（防某版本换类或换 id）"
        )
        assertTrue(
            NativeBookmarkVisibilityPolicy.isNativeBookmarkGroup(
                null, "com.example.widget.BookmarkContextMenu"
            ),
            "任意包下的 BookmarkContextMenu 简单名应命中"
        )
        assertFalse(
            NativeBookmarkVisibilityPolicy.isNativeBookmarkGroup(
                null, "com.intellij.ide.bookmarksX.FakeGroup"
            ),
            "包名前缀必须精确到 bookmark.（bookmarksX 这类相似包不得命中）"
        )
    }

    // ==================== 误伤防护：本插件自己的动作/组 ====================

    @Test
    fun `favorites owned actions must never be hidden`() {
        val ourClass = "com.aogg.favorites.action.FavoritesActionGroup"
        assertFalse(
            NativeBookmarkVisibilityPolicy.isNativeBookmarkGroup("Bookmarks", ourClass),
            "自家类名即使 id 撞上原生组 id 也不能算原生书签组"
        )
        assertTrue(
            NativeBookmarkVisibilityPolicy.shouldNativeUiBeVisible(true, "Bookmarks", ourClass),
            "隐藏=开 时本插件自己的组/委托动作必须保持可见"
        )
    }

    // ==================== 可见性决策：隐藏=开 / 隐藏=关 ====================

    @Test
    fun `hide enabled hides every native bookmark group`() {
        for (groupId in NativeBookmarkVisibilityPolicy.NATIVE_MENU_GROUP_IDS) {
            assertFalse(
                NativeBookmarkVisibilityPolicy.shouldNativeUiBeVisible(
                    true, groupId, "com.intellij.openapi.actionSystem.DefaultActionGroup"
                ),
                "隐藏=开 时原生书签组必须不可见：$groupId"
            )
        }
    }

    @Test
    fun `hide disabled restores every native bookmark group`() {
        for (groupId in NativeBookmarkVisibilityPolicy.NATIVE_MENU_GROUP_IDS) {
            assertTrue(
                NativeBookmarkVisibilityPolicy.shouldNativeUiBeVisible(
                    false, groupId, "com.intellij.openapi.actionSystem.DefaultActionGroup"
                ),
                "隐藏=关 时原生书签组必须恢复可见（与「收藏（Favorites） ▸」同屏）：$groupId"
            )
        }
    }

    @Test
    fun `hide enabled hides only residual native actions`() {
        for (actionId in NativeBookmarkVisibilityPolicy.NATIVE_RESIDUAL_ACTION_IDS) {
            assertFalse(
                NativeBookmarkVisibilityPolicy.shouldNativeActionBeVisible(true, actionId),
                "隐藏=开 时原生残项必须不可见：$actionId"
            )
        }
        // 接管的委托项与无关动作不受影响（行号区一级项保留）
        assertTrue(NativeBookmarkVisibilityPolicy.shouldNativeActionBeVisible(true, "ToggleBookmark"))
        assertTrue(NativeBookmarkVisibilityPolicy.shouldNativeActionBeVisible(true, "ToggleBookmarkWithMnemonic"))
        assertTrue(NativeBookmarkVisibilityPolicy.shouldNativeActionBeVisible(true, "SomeOtherAction"))
        assertTrue(NativeBookmarkVisibilityPolicy.shouldNativeActionBeVisible(true, null))
    }

    @Test
    fun `hide disabled restores residual native actions`() {
        for (actionId in NativeBookmarkVisibilityPolicy.NATIVE_RESIDUAL_ACTION_IDS) {
            assertTrue(
                NativeBookmarkVisibilityPolicy.shouldNativeActionBeVisible(false, actionId),
                "隐藏=关 时原生残项必须恢复可见：$actionId"
            )
        }
    }

    @Test
    fun `unrelated actions are untouched in both modes`() {
        for (hide in listOf(true, false)) {
            assertTrue(
                NativeBookmarkVisibilityPolicy.shouldNativeUiBeVisible(
                    hide, "SomeOtherAction", "com.example.plugin.SomeAction"
                ),
                "无关动作/组不参与显隐（hide=$hide）"
            )
        }
    }

    @Test
    fun `unknown group id is not treated as native bookmark group`() {
        assertFalse(
            NativeBookmarkVisibilityPolicy.isNativeBookmarkGroup(
                "Favorites.Group", "com.intellij.openapi.actionSystem.DefaultActionGroup"
            ),
            "未知 id + 平台默认组类不属于原生书签组（不会被包装）"
        )
        assertFalse(
            NativeBookmarkVisibilityPolicy.isNativeBookmarkGroup(null, null),
            "id 与类名都为 null 时不命中"
        )
    }
}
