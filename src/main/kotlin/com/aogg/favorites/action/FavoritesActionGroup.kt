package com.aogg.favorites.action

import com.aogg.favorites.helper.FavoritesActionTexts
import com.intellij.openapi.actionSystem.AnActionEvent
import com.intellij.openapi.actionSystem.CommonDataKeys
import com.intellij.openapi.actionSystem.DefaultActionGroup
import com.intellij.openapi.vfs.VirtualFile

/**
 * 「收藏」右键子菜单组（id=Favorites.Group，plugin.xml 以 class 挂载本类）
 *
 * 1.6.1 新增：组自身按上下文控制可见性，消除「灰色幽灵项」：
 * - 现状根因：组无 class 时为平台 DefaultActionGroup，自身 update 不改可见性；
 *   子项在「无编辑器且无选中文件」的上下文（如项目视图空白处右键，VIRTUAL_FILE_ARRAY 为空）
 *   全部隐藏后，平台对 popup 组默认不「空则隐藏」（hideIfNoVisibleChildren=false），
 *   组仍渲染为一个空的灰色二级菜单项；
 * - 目标态：有项目且（编辑器上下文 或 选中文件集合非空）时整组可见可用
 *   （行号区=EDITOR 非空；项目视图/标签页/导航栏=文件集合非空，单文件上下文回退 VIRTUAL_FILE）；
 *   上下文不适用时整组隐藏，不留灰色幽灵项；
 * - 子项自身的可见性仍由各子项 update 负责。
 *
 * 1.8.5（现状）：组内只剩「添加收藏」「添加助记收藏」两项——原「收藏文件夹/收藏文件」
 * 直捷动作与「添加收藏」完全等价（同一弹窗/同一份数据/同样按目标分组切换移除），已删除；
 * 收藏文件/文件夹请用「添加收藏」。
 *
 * 1.8.0 两点变化：
 * - 组不再挂到编辑器正文右键（EditorPopupMenu）与行号区右键（EditorGutterPopupMenu）——这两个位置
 *   原生 F11 / Ctrl+F11 已被接管为一级菜单项「添加收藏」「添加助记收藏」，子菜单纯属重复；
 *   仍挂 项目视图 / 编辑器标签页 / 导航栏 右键（收藏文件/文件夹用这三处子菜单里的「添加收藏」）；
 * - 组标题文案按「隐藏原生书签界面」开关动态加「（Favorites）」后缀（见 [FavoritesActionTexts]），
 *   与同屏出现的原生「书签」组区分；菜单每次打开都会 update，切换设置后无需重启。
 *
 * 1.8.2 项目视图右键整组消失修复：
 * - 根因：2022.3+ 平台对未声明更新线程的动作默认在后台线程（BGT）跑 update()，右键菜单数据上下文
 *   是弹窗打开瞬间的快照；项目视图上下文的 VIRTUAL_FILE_ARRAY 依赖平台规则/选区快照推导，
 *   部分版本推导为空 → 本组与各子项的可见性判定全部误判「无选中」→ 整组隐藏（注册仍在）；
 * - 修复：选中文件集合改用 [AddActionSupport.selectedFilesForUpdate] 多键回退解析
 *   （VIRTUAL_FILE_ARRAY/VIRTUAL_FILE/NAVIGATABLE/PSI/SELECTED_ITEMS/BGT_DATA_PROVIDER），
 *   判定不再单点依赖 VIRTUAL_FILE_ARRAY 的推导可达性。
 */
class FavoritesActionGroup : DefaultActionGroup() {

    /**
     * 按上下文启用/隐藏整组：有项目 +（编辑器上下文 或 选中文件集合非空）才可见，否则整组隐藏
     */
    override fun update(e: AnActionEvent) {
        // ////////////////  校验参数：无项目上下文直接隐藏  start  ///////////////////////
        val project = e.project
        if (project == null) {
            e.presentation.isEnabledAndVisible = false
            return
        }
        // ////////////////  校验参数  end  /////////////////////////////////////////////

        // ////////////////  准备数据：编辑器上下文 与 选中文件集合（多键回退解析）  start  /
        val editor = e.getData(CommonDataKeys.EDITOR)
        val files = if (editor == null) AddActionSupport.selectedFilesForUpdate(e) else VirtualFile.EMPTY_ARRAY
        // ////////////////  准备数据  end  /////////////////////////////////////////////

        // ////////////////  核心逻辑：编辑器上下文或文件集合非空才显示，其余上下文整组隐藏  start
        e.presentation.isEnabledAndVisible = editor != null || files.isNotEmpty()
        // ////////////////  核心逻辑  end  /////////////////////////////////////////////

        // ////////////////  文案动态：组标题按「隐藏原生书签界面」开关加插件名后缀（1.8.0）  start
        e.presentation.text = FavoritesActionTexts.of(BASE_TEXT)
        // ////////////////  文案动态  end  /////////////////////////////////////////////
    }

    companion object {

        /** 组标题 base 文案（是否加「（Favorites）」后缀由 FavoritesActionTexts 决定） */
        private const val BASE_TEXT = "收藏"
    }
}
