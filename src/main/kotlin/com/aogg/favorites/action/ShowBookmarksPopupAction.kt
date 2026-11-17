package com.aogg.favorites.action

import com.aogg.favorites.helper.FavoritesActionTexts
import com.aogg.favorites.ui.BookmarkPopup
import com.intellij.openapi.actionSystem.AnAction
import com.intellij.openapi.actionSystem.AnActionEvent
import com.intellij.openapi.actionSystem.CommonDataKeys
import com.intellij.openapi.actionSystem.PlatformDataKeys
import com.intellij.openapi.project.Project

/**
 * 显示收藏弹出窗口的动作
 * 支持过滤和搜索
 */
class ShowBookmarksPopupAction : AnAction("显示收藏列表", "显示收藏快速访问弹出窗口", null) {

    override fun actionPerformed(e: AnActionEvent) {
        val project = e.project ?: return
        val editor = e.getData(CommonDataKeys.EDITOR)
        
        // 显示弹出窗口（1.8.3 锚定修复：多显示器下弹窗跟随触发窗口，而非全局焦点窗口）
        val popup = BookmarkPopup(project, editor, e.getData(PlatformDataKeys.CONTEXT_COMPONENT))
        popup.show()
    }

    override fun update(e: AnActionEvent) {
        val project = e.project
        e.presentation.isEnabled = project != null
        // 1.8.0 菜单文案：短名 / 短名+插件名后缀（按「隐藏原生书签界面」设置实时切换）
        e.presentation.text = FavoritesActionTexts.of(BASE_TEXT)
    }

    companion object {
        /** 菜单 base 文案（是否加「（Favorites）」后缀由 FavoritesActionTexts 决定） */
        private const val BASE_TEXT = "显示收藏列表"
    }
}
