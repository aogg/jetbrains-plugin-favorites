package com.aogg.favorites.model

import com.aogg.favorites.helper.BookmarkPersistence
import com.aogg.favorites.helper.BookmarkStorageHelper
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test

/**
 * BookmarkStoreCore 分组/列表同级拖动排序核心逻辑单元测试（1.8.6 新增）
 *
 * 说明：
 * - 直接构造共享内核 [BookmarkStoreCore]，持久化用内存假实现 [FakePersistence]（构造参数即持久化提供器）
 * - 只测试纯业务逻辑，不依赖真实 IntelliJ 环境
 * - 覆盖：同级前移/后移/末位、跨父级拒绝、默认列表不可移动且恒第一、越界钳制、id 不存在、
 *   连续重排、无变化 no-op 不落盘、单子分组静默无效、非兄弟元素保持原位、
 *   落盘快照（ListData 数组顺序）与存储往返后顺序保持
 */
class BookmarkStoreCoreListOrderTest {

    /**
     * 内存假持久化：记录加载源数据与最近一次落盘快照（供顺序/落盘次数断言）
     */
    private class FakePersistence : BookmarkPersistence {
        var loadLists: List<ListInfo> = emptyList()
        var savedLists: List<ListInfo> = emptyList()
        var saveCount: Int = 0

        override fun loadAll(): Pair<List<Bookmark>, List<ListInfo>> = emptyList<Bookmark>() to loadLists

        override fun saveAll(bookmarks: List<Bookmark>, lists: List<ListInfo>) {
            savedLists = lists
            saveCount++
        }
    }

    private lateinit var persistence: FakePersistence
    private lateinit var core: BookmarkStoreCore

    @BeforeEach
    fun setUp() {
        persistence = FakePersistence()
        core = BookmarkStoreCore { persistence }
    }

    // ==================== 辅助 ====================

    /** 顶级分组名顺序（含默认列表，即 childrenOf("") 的存储顺序） */
    private fun rootNames(): List<String> = core.childrenOf(ListInfo.ROOT_PARENT_ID).map { it.name }

    /** 指定父级的分组名顺序 */
    private fun childNames(parentId: String): List<String> = core.childrenOf(parentId).map { it.name }

    /** 按名称取分组 id */
    private fun idOf(name: String): String = core.getLists().first { it.name == name }.id

    /** 默认列表「收藏」的 id */
    private fun defaultId(): String = idOf(Bookmark.DEFAULT_LIST_NAME)

    /** 建三个顶级列表：收藏(默认) / A / B / C */
    private fun buildRootLists() {
        assertTrue(core.createList("A"), "创建 A 应成功")
        assertTrue(core.createList("B"), "创建 B 应成功")
        assertTrue(core.createList("C"), "创建 C 应成功")
        assertEquals(listOf("收藏", "A", "B", "C"), rootNames(), "初始顶级顺序")
    }

    /** 建分组 P，其下三个子分组 C1/C2/C3 */
    private fun buildNestedGroups() {
        assertTrue(core.createList("P"), "创建父分组 P 应成功")
        assertTrue(core.createSubGroup("P", "C1"), "创建 C1 应成功")
        assertTrue(core.createSubGroup("P", "C2"), "创建 C2 应成功")
        assertTrue(core.createSubGroup("P", "C3"), "创建 C3 应成功")
        assertEquals(listOf("C1", "C2", "C3"), childNames(idOf("P")), "初始子分组顺序")
    }

    // ==================== 同级重排（顶级） ====================

    @Test
    fun `move list forward within root siblings should reorder`() {
        buildRootLists()
        val savesBefore = persistence.saveCount

        // B（当前下标 2）插到 A 之前（目标下标 1）
        assertTrue(core.moveList(idOf("B"), ListInfo.ROOT_PARENT_ID, 1), "同级前移应成功")

        assertEquals(listOf("收藏", "B", "A", "C"), rootNames(), "B 应插到 A 之前")
        assertEquals(savesBefore + 1, persistence.saveCount, "顺序变化应落盘一次")
    }

    @Test
    fun `move list backward within root siblings should reorder`() {
        buildRootLists()

        // A（当前下标 1）插到目标下标 3（B 之后）→ 去掉自身后插到下标 2
        assertTrue(core.moveList(idOf("A"), ListInfo.ROOT_PARENT_ID, 3), "同级后移应成功")

        assertEquals(listOf("收藏", "B", "A", "C"), rootNames(), "A 应插到 B 之后")
    }

    @Test
    fun `move list to root end should reorder`() {
        buildRootLists()

        // targetIndex = 兄弟数 表示末尾
        assertTrue(core.moveList(idOf("A"), ListInfo.ROOT_PARENT_ID, 4), "移到末位应成功")

        assertEquals(listOf("收藏", "B", "C", "A"), rootNames(), "A 应移到末位")
    }

    @Test
    fun `move list above default list should be rejected`() {
        buildRootLists()
        val savesBefore = persistence.saveCount

        // 插到默认列表之前（顶级 childIndex=0）一律拒绝，默认列表恒第一
        assertFalse(core.moveList(idOf("A"), ListInfo.ROOT_PARENT_ID, 0), "插到默认列表之前应被拒绝")

        assertEquals(listOf("收藏", "A", "B", "C"), rootNames(), "拒绝后顺序不变")
        assertEquals(savesBefore, persistence.saveCount, "拒绝不应落盘")
    }

    @Test
    fun `default list should not be movable`() {
        buildRootLists()
        val savesBefore = persistence.saveCount

        assertFalse(core.moveList(defaultId(), ListInfo.ROOT_PARENT_ID, 3), "默认列表不可移动")

        assertEquals(listOf("收藏", "A", "B", "C"), rootNames(), "默认列表仍第一")
        assertEquals(savesBefore, persistence.saveCount, "拒绝不应落盘")
    }

    // ==================== 同级重排（嵌套分组） ====================

    @Test
    fun `move nested group forward to first should reorder`() {
        buildNestedGroups()
        val parentId = idOf("P")

        assertTrue(core.moveList(idOf("C3"), parentId, 0), "子分组前移到首位应成功")

        assertEquals(listOf("C3", "C1", "C2"), childNames(parentId), "C3 应在首位")
    }

    @Test
    fun `move nested group backward to end should reorder`() {
        buildNestedGroups()
        val parentId = idOf("P")

        assertTrue(core.moveList(idOf("C1"), parentId, 3), "子分组移到末位应成功")

        assertEquals(listOf("C2", "C3", "C1"), childNames(parentId), "C1 应在末位")
    }

    @Test
    fun `moving group should keep its children attached`() {
        buildRootLists()
        assertTrue(core.createList("P"), "创建 P 应成功")
        assertTrue(core.createSubGroup("P", "P-子"), "创建子分组应成功")

        assertTrue(core.moveList(idOf("P"), ListInfo.ROOT_PARENT_ID, 1), "移动父分组应成功")

        assertEquals(listOf("收藏", "P", "A", "B", "C"), rootNames(), "P 应在 A 之前")
        assertEquals(listOf("P-子"), childNames(idOf("P")), "父分组的子分组应跟随父分组")
    }

    // ==================== 拒绝：跨父级/不存在 ====================

    @Test
    fun `cross parent move should be rejected`() {
        buildRootLists()
        assertTrue(core.createList("P"), "创建 P 应成功")
        assertTrue(core.createSubGroup("P", "C1"), "创建 C1 应成功")
        val parentId = idOf("P")

        // 子分组拖到顶级 → 父级不匹配，拒绝
        assertFalse(core.moveList(idOf("C1"), ListInfo.ROOT_PARENT_ID, 0), "子分组拖到顶级应被拒绝")
        // 顶级列表拖进分组 → 父级不匹配，拒绝
        assertFalse(core.moveList(idOf("A"), parentId, 0), "顶级列表拖进分组应被拒绝")

        assertEquals(listOf("收藏", "A", "B", "C", "P"), rootNames(), "顶级顺序不变")
        assertEquals(listOf("C1"), childNames(parentId), "分组内顺序不变")
    }

    @Test
    fun `unknown list id should be rejected`() {
        buildRootLists()
        val savesBefore = persistence.saveCount

        assertFalse(core.moveList("not-exist-id", ListInfo.ROOT_PARENT_ID, 1), "不存在的分组 id 应返回 false")

        assertEquals(listOf("收藏", "A", "B", "C"), rootNames(), "顺序不变")
        assertEquals(savesBefore, persistence.saveCount, "拒绝不应落盘")
    }

    @Test
    fun `unknown target parent should be rejected`() {
        buildRootLists()

        assertFalse(core.moveList(idOf("A"), "ghost-parent", 0), "父级不匹配应返回 false")
        assertEquals(listOf("收藏", "A", "B", "C"), rootNames(), "顺序不变")
    }

    // ==================== 边界：钳制/无变化/单子分组 ====================

    @Test
    fun `target index should be clamped`() {
        buildNestedGroups()
        val parentId = idOf("P")

        // 超出上界 → 钳到末位
        assertTrue(core.moveList(idOf("C1"), parentId, 99), "越界上标应钳到末位")
        assertEquals(listOf("C2", "C3", "C1"), childNames(parentId), "C1 应在末位")

        // 超出下界 → 钳到首位
        assertTrue(core.moveList(idOf("C1"), parentId, -5), "越界下标应钳到首位")
        assertEquals(listOf("C1", "C2", "C3"), childNames(parentId), "C1 应回到首位")
    }

    @Test
    fun `move to current position should be no-op without saving`() {
        buildRootLists()
        val savesBefore = persistence.saveCount

        // A 当前下标 1，插到下标 1 = 原地不动；插到下标 2 也是在 A 之后（同样不动）
        assertFalse(core.moveList(idOf("A"), ListInfo.ROOT_PARENT_ID, 1), "原地落点应返回 false")
        assertFalse(core.moveList(idOf("A"), ListInfo.ROOT_PARENT_ID, 2), "自身之后的落点应返回 false")

        assertEquals(listOf("收藏", "A", "B", "C"), rootNames(), "顺序不变")
        assertEquals(savesBefore, persistence.saveCount, "无变化不应落盘")
    }

    @Test
    fun `single sibling move should be silent no-op`() {
        assertTrue(core.createList("P"), "创建 P 应成功")
        assertTrue(core.createSubGroup("P", "唯一子分组"), "创建唯一子分组应成功")
        val savesBefore = persistence.saveCount

        // 只有一个子分组：不产生可见效果，也不能报错（返回 false 且不落盘）
        assertFalse(core.moveList(idOf("唯一子分组"), idOf("P"), 0), "单子分组重排应静默无效")

        assertEquals(listOf("唯一子分组"), childNames(idOf("P")), "顺序不变")
        assertEquals(savesBefore, persistence.saveCount, "无变化不应落盘")
    }

    // ==================== 连续重排 / 非兄弟保持原位 ====================

    @Test
    fun `continuous moves should keep final order`() {
        buildRootLists()

        assertTrue(core.moveList(idOf("C"), ListInfo.ROOT_PARENT_ID, 1), "C 前移应成功")
        assertEquals(listOf("收藏", "C", "A", "B"), rootNames())

        assertTrue(core.moveList(idOf("A"), ListInfo.ROOT_PARENT_ID, 4), "A 后移应成功")
        assertEquals(listOf("收藏", "C", "B", "A"), rootNames())

        assertTrue(core.moveList(idOf("B"), ListInfo.ROOT_PARENT_ID, 4), "B 移到末位应成功")
        assertEquals(listOf("收藏", "C", "A", "B"), rootNames())
    }

    @Test
    fun `reorder should keep non sibling positions`() {
        buildRootLists()
        assertTrue(core.createList("P"), "创建 P 应成功")
        assertTrue(core.createSubGroup("P", "P-子"), "创建子分组应成功")

        // 存储顺序：收藏 / A / B / C / P / P-子
        assertTrue(core.moveList(idOf("B"), ListInfo.ROOT_PARENT_ID, 4), "B 移到末位应成功")

        assertEquals(listOf("收藏", "A", "C", "B", "P"), rootNames(), "只调整顶级兄弟顺序")
        assertEquals(listOf("P-子"), childNames(idOf("P")), "子分组归属与顺序不受影响")
    }

    // ==================== 持久化 roundtrip ====================

    @Test
    fun `reordered order should be saved and survive storage roundtrip`() {
        buildRootLists()
        assertTrue(core.moveList(idOf("C"), ListInfo.ROOT_PARENT_ID, 1), "C 前移应成功")
        assertTrue(core.moveList(idOf("A"), ListInfo.ROOT_PARENT_ID, 4), "A 后移应成功")
        val expected = listOf("收藏", "C", "B", "A")

        // 1) 落盘快照顺序 = 当前内存顺序（ListData 数组顺序即持久化顺序）
        assertEquals(expected, persistence.savedLists.map { it.name }, "落盘快照应保持新顺序")

        // 2) 复用存储助手 write/read（favorites.xml 序列化数据）后顺序保持
        val state = BookmarkStorageHelper.State()
        BookmarkStorageHelper.writeToState(state, emptyList(), persistence.savedLists)
        val restored = BookmarkStorageHelper.readFromState(state).second
        assertEquals(expected, restored.map { it.name }, "存储往返后顺序保持")

        // 3) 用往返后的列表数据重建内核，getLists/childrenOf 读到的仍是新顺序
        val rereadPersistence = FakePersistence().apply { loadLists = restored }
        val rereadCore = BookmarkStoreCore { rereadPersistence }
        assertEquals(expected, rereadCore.getLists().map { it.name }, "重新加载后 getLists 顺序保持")
        assertEquals(
            expected,
            rereadCore.childrenOf(ListInfo.ROOT_PARENT_ID).map { it.name },
            "重新加载后 childrenOf 顺序保持"
        )
    }
}
