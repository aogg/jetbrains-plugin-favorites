package com.aogg.favorites.nativebookmarks

import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/**
 * 原生书签右键组匹配纯函数（[NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup]）单元测试
 * （纯 JVM，不依赖 ActionManager / IDE 运行时）
 *
 * 背景（1.8.4 数据库表标签页右键「书签」组漏藏修复）：仅按 2023.3 的固定组 id 逐个隐藏，
 * 在新平台（251+ 书签动作迁独立模块、组被无名父组包裹/懒注册/新增挂载位置）下漏命中；
 * 结构清扫在候选父组子树里按 id/类名递归识别并隐藏，匹配规则就是本纯函数。
 *
 * 覆盖：
 * - id 集合命中：popup@ExpandableBookmarkContextMenu / popup@BookmarkContextMenu（233~262 各分支核实不变）
 * - 类简单名命中：ExpandableBookmarkContextMenu / BookmarkContextMenu
 *   （防某版本把 XML 组换成带 class 的自定义 DefaultActionGroup 子类）
 * - 类包名前缀命中：com.intellij.ide.bookmark.*（任意类名）
 * - 误伤防护：com.aogg.favorites.* 自家类名一律不命中（即使 id 形似）；
 *   无关 id/类名组合不命中；id 与类名都为 null 不命中
 * - 常量集合内容守卫（防止有人改坏跨版本依赖的 id/类名清单）
 */
class NativeBookmarkMenuGroupMatcherTest {

    // ==================== id 集合命中 ====================

    @Test
    fun `known popup group ids should match`() {
        assertTrue(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                "popup@ExpandableBookmarkContextMenu", "com.intellij.openapi.actionSystem.DefaultActionGroup"
            ),
            "标签页/项目视图右键的展开书签组 id 应命中（233~262 各分支 id 不变）"
        )
        assertTrue(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                "popup@BookmarkContextMenu", "com.intellij.openapi.actionSystem.DefaultActionGroup"
            ),
            "行号区右键的平铺书签组 id 应命中"
        )
    }

    // ==================== 类简单名命中 ====================

    @Test
    fun `known class simple names should match even with unrelated id`() {
        assertTrue(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                null, "com.intellij.ide.bookmark.actions.ExpandableBookmarkContextMenu"
            ),
            "组换成带 class 的自定义组时，简单名 ExpandableBookmarkContextMenu 应命中"
        )
        assertTrue(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                "SomeOtherId", "com.example.widget.BookmarkContextMenu"
            ),
            "任意包下的 BookmarkContextMenu 简单名都应命中（类名第二道匹配不挑包）"
        )
    }

    // ==================== 类包名前缀命中 ====================

    @Test
    fun `bookmark package prefix should match any class name`() {
        assertTrue(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                null, "com.intellij.ide.bookmark.actions.EditBookmarkAction"
            ),
            "com.intellij.ide.bookmark.* 包内任意组类应命中（包名前缀第三道匹配）"
        )
        assertFalse(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                null, "com.intellij.ide.bookmarksX.FakeGroup"
            ),
            "包名前缀必须精确到 bookmark.（bookmarksX 这类前缀相似包不得命中）"
        )
    }

    // ==================== 误伤防护：本插件自己的类一律不命中 ====================

    @Test
    fun `our own classes must never match`() {
        assertFalse(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                "Favorites.Group", "com.aogg.favorites.action.FavoritesActionGroup"
            ),
            "本插件「收藏」组绝不因 id/类名被清扫命中"
        )
        assertFalse(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                "popup@BookmarkContextMenu", "com.aogg.favorites.action.FavoritesActionGroup"
            ),
            "自家类名 + 书签形似 id 的组合也不得命中（类名防护优先于 id 匹配）"
        )
        assertFalse(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                "Favorites.AddAnonymousBookmark", "com.aogg.favorites.action.AddAnonymousBookmarkAction"
            ),
            "本插件委托/添加动作不得命中"
        )
    }

    // ==================== 无关组合不命中 ====================

    @Test
    fun `unrelated id and class should not match`() {
        assertFalse(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(
                "ReopenClosedTab", "com.intellij.openapi.actionSystem.DefaultActionGroup"
            ),
            "普通平台动作组不得命中"
        )
        assertFalse(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup(null, null),
            "id 与类名都为 null（解析不到）不得命中"
        )
        assertFalse(
            NativeBookmarkActionIntegration.isNativeBookmarkMenuGroup("popup@ExpandableBookmarkContextMenuX", null),
            "id 前缀相似但多出后缀的不得命中（id 是集合精确匹配，不做模糊）"
        )
    }

    // ==================== 常量集合内容守卫 ====================

    @Test
    fun `known id set should keep cross version ids`() {
        assertTrue(
            NativeBookmarkActionIntegration.NATIVE_BOOKMARK_MENU_GROUP_ID_SET ==
                setOf("popup@ExpandableBookmarkContextMenu", "popup@BookmarkContextMenu"),
            "已知书签组 id 集合必须保持 233~262 各分支核实的两个 id（漏一个就回到漏藏问题）"
        )
        assertTrue(
            setOf("ExpandableBookmarkContextMenu", "BookmarkContextMenu") ==
                NativeBookmarkActionIntegration.NATIVE_BOOKMARK_MENU_CLASS_SIMPLE_NAMES,
            "已知书签组类简单名集合内容守卫"
        )
        assertTrue(
            "com.intellij.ide.bookmark." == NativeBookmarkActionIntegration.NATIVE_BOOKMARK_CLASS_PACKAGE_PREFIX,
            "书签类包名前缀守卫（末尾带点，防止前缀误匹配相邻包）"
        )
        assertTrue(
            "com.aogg.favorites." == NativeBookmarkActionIntegration.OUR_ACTION_CLASS_PREFIX,
            "自家类名前缀守卫（清扫误伤防护的最后一道）"
        )
    }
}
