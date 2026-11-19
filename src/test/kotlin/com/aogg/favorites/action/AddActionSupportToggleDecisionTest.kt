package com.aogg.favorites.action

import com.aogg.favorites.action.AddActionSupport.TargetGroupToggle
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/**
 * 「按 (作用域,分组) 切换」决策纯函数单元测试（1.8.4 多列表重复收藏新语义，纯 JVM）
 *
 * 背景：旧语义「任一作用域已存在→切换移除/移动」会把同一位置在其它列表的收藏顶掉；
 * 1.8.4 改为「按目标 (作用域,分组) 切换」：
 * - 目标分组已包含 → [TargetGroupToggle.REMOVE]：只从该分组移除；
 * - 目标分组未包含 → [TargetGroupToggle.ADD]：加入该分组；
 * - 其它分组/作用域的既有收藏一律不动（允许同内容重复存在于多个列表）。
 *
 * 覆盖：
 * - [AddActionSupport.decideTargetGroupToggle]：true→REMOVE / false→ADD（目标分组是否已包含
 *   是唯一决策输入；「其它列表包含集合」不参与决策，仅用于通知文案与弹窗标识）；
 * - [AddActionSupport.otherListsNote]：0→null（无附注）；正数→「（该收藏已存在于 N 个其它列表）」；
 *   负数（异常输入防御）按无附注处理不产生怪文案
 */
class AddActionSupportToggleDecisionTest {

    // ==================== decideTargetGroupToggle ====================

    @Test
    fun `target group containing location should remove from that group only`() {
        assertEquals(
            TargetGroupToggle.REMOVE,
            AddActionSupport.decideTargetGroupToggle(targetGroupContains = true),
            "目标分组已包含该位置 → 只从该分组移除（其它分组/作用域不动）"
        )
    }

    @Test
    fun `target group not containing location should add to that group`() {
        assertEquals(
            TargetGroupToggle.ADD,
            AddActionSupport.decideTargetGroupToggle(targetGroupContains = false),
            "目标分组未包含该位置 → 加入该分组（其它列表已有同内容也照样加，形成多列表重复）"
        )
    }

    @Test
    fun `decision should only depend on target group membership`() {
        // 新语义的核心回归点：其它列表是否已存在不改变决策（旧版会因此把目标判定成"移除"）
        assertEquals(
            AddActionSupport.decideTargetGroupToggle(false),
            TargetGroupToggle.ADD,
            "决策输入只有目标分组是否已包含：其它列表已有同内容时加入决策不变"
        )
        assertEquals(
            AddActionSupport.decideTargetGroupToggle(true),
            TargetGroupToggle.REMOVE,
            "决策输入只有目标分组是否已包含：其它列表为空时移除决策不变"
        )
    }

    // ==================== otherListsNote ====================

    @Test
    fun `no other list hits should produce no note`() {
        assertNull(
            AddActionSupport.otherListsNote(0),
            "其它列表无命中时不加附注（null，文案保持原样）"
        )
    }

    @Test
    fun `other list hits should produce count note`() {
        assertEquals(
            "（该收藏已存在于 3 个其它列表）",
            AddActionSupport.otherListsNote(3),
            "其它列表命中 N 个 → 附中文说明（全角括号风格与现有消息一致）"
        )
        assertEquals(
            "（该收藏已存在于 1 个其它列表）",
            AddActionSupport.otherListsNote(1),
            "单列表命中也按数量说明（与现有消息风格一致，不单判单数措辞）"
        )
    }

    @Test
    fun `negative count is treated as no note`() {
        assertNull(
            AddActionSupport.otherListsNote(-1),
            "负数（异常输入）按无附注处理，不产生负数怪文案"
        )
    }

    // ==================== 语义组合（决策 + 附注的实际搭配） ====================

    @Test
    fun `add decision with other list hits combines add and note`() {
        val toggle = AddActionSupport.decideTargetGroupToggle(false)
        val note = AddActionSupport.otherListsNote(2)
        assertTrue(toggle == TargetGroupToggle.ADD && note != null,
            "实际搭配：加入目标分组（其它列表已有 2 个）→ 决策 ADD + 附注同时生效")
        assertEquals("（该收藏已存在于 2 个其它列表）", note,
            "附注文本与数量一致（多位置批量时取并集数量）")
    }
}
