# JetBrains Plugin - Favorites

收藏插件 - 为 PhpStorm 提供代码行、文件和文件夹的收藏功能，参照 PhpStorm 原生 Bookmarks 提供列表（Lists）分组能力，行为尽量与原生保持一致，但通过独立插件实现。

## 功能特性

- **双作用域收藏（1.2.0）**：收藏分为「项目收藏」（随项目走，存相对路径于 `.idea/favorites.xml`）与「全局收藏」（跨项目共享，存绝对路径于 IDE 配置目录 `favorites.global.xml`）；添加收藏时二选一（默认高亮上次选择并记住）；右键"移动到列表"支持跨作用域转移（路径自动换算，全局→项目仅限项目内路径，助记符冲突自动降级为匿名）
- **收藏列表（Lists）**：参照 PhpStorm 原生 Bookmarks 的列表分组，支持新建/重命名/删除列表、收藏跨列表移动；默认列表"收藏"不可删除，删除列表时其收藏自动并入默认列表；两个作用域各自拥有独立列表
- **PhpStorm 风格树状视图（1.3.0）**：收藏树按 作用域 → 列表 → 文件系统树 展示：文件/行收藏按收藏路径生成上级目录虚拟链（1.6.1 起文件夹收藏从它自己开始显示、不再生成上级目录链）；行收藏挂在其所在文件的文件节点下（`行号: 行内容`）；文件收藏即文件节点本体（同路径行收藏合并为子节点）；文件夹收藏可展开并懒加载真实子文件/子文件夹（含未收藏项，逐级展开）；图标按 IDE 文件类型呈现（.php/.bat/.sql 等），主文本右侧附灰色说明（行内容/父目录路径/收藏路径）
- **规则匹配（1.4.0）**：树第一层新增第三根节点「规则匹配」（与项目收藏/全局收藏同级），支持三类规则：**正则**（遍历项目内相对路径 find，目标可按 仅文件/仅文件夹/全部 过滤，结果达上限即停防卡顿）、**SQL**（IDE 数据源优先 + 手动 JDBC 兜底，驱动缺失时从驱动 jar 动态加载，密码经 PasswordSafe 不落盘，可选"路径列"跳转）、**SSH**（读现有配置双通道：IDE SSH Configurations + `~/.ssh/config`，本机 ssh 执行自定义命令按行展示，v1 仅密钥/agent 认证）；规则节点带状态徽标（✅N/⏳/❌ tooltip=失败原因）；工具栏「新建规则」「刷新规则」（全刷新）、右键「刷新此规则」（单刷新）、打开工具窗口自动后台全刷新；规则随项目存 `.idea/favorites.rules.xml`
- **收藏分组（1.5.0）**：收藏列表升级多层级分组——分组可挂子分组（层级不限），树按分组层级嵌套展示；删除分组级联删除全部后代分组（组内收藏并入默认列表，不丢数据）；"移动到列表"按分组层级嵌套菜单；添加收藏弹「作用域+分组」树选择弹窗（记住上次作用域与分组、批量只弹一次、原生快捷键路径免弹窗直接进上次分组）
- **行收藏实时内容（1.5.0）**：行收藏显示所在行代码（`行号: 行内容`），文件变动时实时刷新（缓存优先/异步加载/VFS 监听防抖）；修复同一文件路径显示两个文件节点的问题；未识别节点图标兜底
- **匿名收藏**：无限制数量的收藏，在编辑器行号区域显示书签图标（同时匹配项目/全局两个作用域）
- **助记符收藏**：使用数字（0-9）或字母（A-Z）作为标识符，最多36个；助记符在所属作用域内全局唯一（跨列表），跳转快捷键先查项目作用域、再查全局作用域
- **收藏管理工具窗口**：PhpStorm 风格树状视图 + 实时过滤（含作用域名）+ 排序（按列表记忆，两作用域独立）+ 速度搜索 + 收藏设置按钮
- **收藏树交互（1.7.2）**：右键收藏的文件/文件夹/真实目录新增「项目视图操作」子菜单——直接复用平台项目视图动作，并注入与右键节点一致的 DataContext，删除/重命名/新建等动作作用在右键目标而不是项目视图旧选区；工具栏「全部折叠」后新增「刷新」按钮（异步刷新收藏路径的 VFS 后重建树，保留展开记忆与过滤词），文件夹收藏/真实目录右键可「刷新此目录」；「编辑描述」改名为「重命名别名」，别名立即可见（文件/文件夹主文本、行收藏灰色说明、tooltip 原名/路径/别名）
- **快速访问**：弹出窗口快速跳转到收藏位置（按「项目收藏」「全局收藏」分组，组内按「父组/子组」完整分组路径展示）
- **导入原生书签**：一键导入 PhpStorm 原生书签（运行时 API + .idea XML 容错解析双通道，自动去重、增量合并，助记符随迁）
- **收藏路径宏解析与打开失败提示（1.7.3）**：原生书签导入的收藏支持展开 `$APPLICATION_CONFIG_DIR$` / `$USER_HOME$` / `$PROJECT_DIR$` 等 IDE 路径宏（导入期展开 + 项目内外路径归约）；历史遗留的未展开宏路径（如 `file://$APPLICATION_CONFIG_DIR$/consoles/xxx/console.sql`）在打开时按候选路径自动修复解析，收藏树、快速访问弹窗、助记符跳转三个入口共用同一套「宏展开候选 → 逐候选查 VFS → 每路径一次刷新兜底」解析器；打开失败从静默返回改为明确提示——日志 + 非模态 WARNING 通知（收藏名/原始路径/已尝试候选，超长与条数自动截断），数据库控制台收藏另有按控制台 id 在 IDE 配置目录 `consoles` 下兜底查找
- **原生书签接管（1.8.9 收窄）**：`F11` / `⇧F11`（`ToggleBookmark` / `ToggleBookmarkWithMnemonic`）**已归还原生书签**（2026.3 行号区实测恢复为原生「添加书签 F3」「添加助记书签… ⇧F3」）；仍由本插件接管的是 `Shift+F11`（显示收藏列表）、`Alt+2`（收藏工具窗口）、`Ctrl+0-9`（跳转助记符收藏）与 `Ctrl+点击行号区/图标区`手势（固定当前项目收藏、不弹选择）；插件收藏改用自带键位 `Ctrl+Alt+F11` / `Ctrl+Alt+Shift+F11`；「隐藏 PhpStorm 原生书签界面」开关只控制原生书签界面（工具窗口、菜单组与原生动作菜单项）的显隐
- **多入口支持（1.8.9）**：**行号区右键**恢复原生书签项（添加书签 F3 / 添加助记书签… ⇧F3，随「隐藏原生书签界面」开关显隐），并新增插件子菜单 **「收藏（收藏插件） ▸」**（添加收藏 / 添加助记收藏，两种设置下都存在）；**编辑器正文右键**不挂「收藏」二级菜单；**项目视图右键、编辑器标签页右键、导航栏右键**保留「收藏」子菜单，子菜单只有「添加收藏」「添加助记收藏」两项（1.8.5 起移除与「添加收藏」完全等价的「收藏文件夹/收藏文件」直捷项；收藏文件/文件夹请用「添加收藏」，同样弹「作用域+分组」选择、记住上次、多选批量一次、按目标分组切换移除）；「导入原生书签」已收编为顶层动作，不再出现在右键子菜单（入口：收藏工具窗口工具栏按钮与「查找操作 Ctrl+Shift+A」）
- **菜单显示名按开关区分 + 助记符行图标（1.8.0 / 1.8.1 修复）**：未开启「隐藏 PhpStorm 原生书签界面」时，插件所有菜单项/被接管原生动作项的显示名自动追加「（Favorites）」后缀（如「添加收藏（Favorites）」「收藏（Favorites） >」），与同屏出现的原生「书签」项区分；开启隐藏（默认）时保持短名。后缀按每次菜单打开实时计算，切换设置无需重启。助记符收藏在行号区显示**平台原生助记符图标**（`BookmarkType.gutterIcon`，书签底图 + 数字/字母，0-9/A-Z 各自可见、跟随主题色与新 UI 尺寸），点击图标即跳转到收藏行（文件已打开只定位不重复开 tab，解析失败发提示通知），tooltip 补「点击图标跳转」并列出同一行的全部收藏（项目 → 共享 → 全局）；1.8.1 修复缩进行（以及任何行首缩进被合并进上一个空白 token 的行）不显示图标的问题
- **收藏列表拖动排序（1.8.6）**：收藏工具窗口树里的列表/分组节点（项目收藏、自己集合的共享收藏、全局收藏）可直接拖动调整**同级先后顺序**——拖到兄弟节点上半区=插到它之前、下半区=插到它之后/末尾，顺序随既有存储落盘（重启后保持）；只做同级排序，拖到别的父级/分组内部（想变子分组）/别的共享集合/别的作用域/「规则匹配」一律拒绝（禁止光标）；默认列表「收藏」恒第一且不可拖动（也不能拖到它前面），来源项目只读集合内的列表不可拖也不可作为落点，搜索过滤激活时禁用拖动
- **旧数据迁移**：升级后旧 favorites.xml 中无列表信息的收藏自动归入默认列表，不丢数据

## 使用说明

### 支持的收藏类型

- **匿名收藏**：
  - 无标识符，数量不限
  - 推荐用于临时标记、审查点、调试观察点等
- **助记符收藏**：
  - 使用数字 `0-9` 和字母 `A-Z` 作为标识符（最多 36 个，所属作用域内全局唯一）
  - 推荐用于常驻、需要快速跳转的位置

### 双作用域（1.2.0）

- **项目收藏**：保存在 `.idea/favorites.xml`，随项目走，换台电脑/换个项目不跟随
- **全局收藏**：保存在 IDE 配置目录 `favorites.global.xml`，跨项目共享（存绝对路径，可在任何项目中跳转）
- **添加时选择**：添加收藏/助记收藏时弹出「作用域+分组」树选择（1.5.0 起，见「收藏分组」小节），默认高亮上次使用的作用域与分组并自动记住；项目视图多选批量只弹一次选择，全部加入同一作用域与分组；同一位置已有收藏时维持原有切换（直接移除）语义；**例外**：键盘快捷键（F11/Ctrl+F11）与 Ctrl+点击行号区手势固定加入「当前项目」收藏并直接进上次分组，不弹选择（1.7.2 起菜单/工具栏等非快捷键入口统一弹选择）；**弹窗内右键可直接管理分组（1.8.1 起）**——右键作用域根节点或默认列表「收藏」新建顶级列表、右键分组节点新建子分组/重命名/级联删除（组内收藏并入默认列表），三作用域通用（共享只写自己集合），操作后弹窗不关闭并自动选中新分组，输入过滤与 Enter/Esc 行为不变
- **跨作用域转移**：右键收藏 → "移动到列表" → 展开另一作用域的列表组选择目标列表；全局→项目时若收藏位于项目目录之外会提示失败；转移后助记符在目标作用域冲突时自动降级为匿名收藏

### 共享收藏（1.7.0 引入，1.7.1 改版为配置来源项目）

- **是什么**：介于「项目收藏」与「全局收藏」之间的第三作用域——自己的共享收藏按项目分集合存放于 IDE 配置目录 `favorites.shared.xml`（存绝对路径，可写）；同时可为项目配置若干**来源项目**，共享收藏根下逐来源项目只读显示该来源项目的**项目收藏**。工具窗口树根顺序：项目收藏 → 共享收藏 → 全局收藏 → 规则匹配，共享根下按集合分组（自己的显示「我的共享（项目名）」，来源项目显示「共享自：来源项目」）
- **怎么共享**：添加收藏/助记收藏时在「作用域+分组」弹窗选择「共享收藏」即可（写入自己的集合，路径按绝对路径保存）；自己的集合节点显示为「我的共享（项目名）」
- **怎么配置来源项目（1.7.1）**：工具窗口工具栏「配置共享项目」按钮（或右键共享收藏根/集合节点 → "配置共享项目…"）打开对话框，列出 **IDE 全部已知项目**（含历史已关闭项目，不只打开中的），列=配置勾选/项目名/项目路径/状态（打开中/已关闭）/项目收藏条数（未打开项目解析其 `.idea/favorites.xml` 统计，解析失败显示 -）；**不能选择当前项目自身**（单向选择）；列表上方「刷新」按钮重新扫描项目列表与条数；「保存」后立即刷新收藏树；来源项目节点右键可「移除共享项目」，自己集合节点右键可「取消共享…」（确认框警示会删除共享数据）
- **单向只读（1.7.1）**：仅消费方保存配置，**被共享项目不需要任何开启/配置动作**；来源项目已打开时实时读其项目收藏（BookmarkManager 实时数据），未打开时解析其 `.idea/favorites.xml`（文件变更后手动刷新可见；路径已不存在的项目照常显示、条数列 "-"、树中节点为空并有 tooltip 提示）；全程绝不写来源项目的任何文件；来源收藏为只读镜像（删除/重命名别名/设置助记符/分组写操作均有只读保护）
- **旧数据迁移（1.7.1）**：1.7.0 的旧订阅引用（按集合 id）在首次读取时自动映射回来源项目路径转为来源项目配置（映射不到的丢弃），自己的共享收藏数据不受影响
- **实时可见**：项目 a 里增删改自己的共享收藏后，其它项目窗口的收藏树/gutter 即时刷新（同 IDE 进程经消息总线广播；跨 IDE 进程由后台 mtime 轮询兜底）
- **与项目/全局收藏的区别**：项目收藏随项目走、只在本项目可见；全局收藏随 IDE 应用走、所有项目直接可见（无来源概念）；共享收藏介于两者之间——自己的集合随 IDE 应用可写，来源项目收藏按项目分组只读镜像显示
- **三作用域互相切换**：右键收藏 → "移动到列表" → 展开「项目收藏/共享收藏/全局收藏」任意目标分组；→共享/全局转绝对路径，→项目仅当路径位于项目内才转相对（否则提示失败）；任何作用域 → 共享为**移动**（写入自己的集合）；外来共享（来源项目节点下）→ 其它作用域为**复制**（源保留不删）；助记符冲突自动降级为匿名收藏
- **文件变动同步**：项目内文件删除/移动/重命名时，自动清理/更新自己集合内对应的共享收藏（来源项目镜像不动）

### 收藏列表

- 新建列表：工具窗口右键 → "新建列表"（选中作用域节点或默认列表"收藏"时=新建顶级列表）
- 新建子分组（1.5.0）：右键某个分组 → "新建子分组"，子分组可继续嵌套（层级不限）
- 重命名列表：右键列表（或列表中的收藏）→ "重命名列表"（默认列表"收藏"不可重命名，改名后子分组的完整路径跟随更新）
- 删除列表：右键列表 → "删除列表"，**级联删除其全部后代子分组**，其中的收藏自动并入默认列表，**不会丢失数据**（确认框列明连删子分组数与并入收藏数）
- 移动收藏：右键收藏 → "移动到列表" → 按作用域分组、按分组层级嵌套展示选择目标（支持跨作用域转移）
- 排序：工具窗口右上角排序下拉（按添加顺序 / 按描述 / 按位置），**按列表记忆并持久化**（两个作用域各自独立）
- 拖动排序（1.8.6）：直接拖动列表/分组节点调整**同级先后顺序**（拖到兄弟上半区=之前、下半区=之后/末尾），顺序持久化、重启保持；只允许同级排序（拖到分组内部/别的父级/别的集合/别的作用域一律禁止光标），默认列表"收藏"恒第一不可拖，来源项目只读集合不可拖，搜索过滤时禁用

### 收藏分组（1.5.0）

- **多层级分组**：分组可挂子分组、层级不限；工具窗口树按 作用域 → 分组 → 子分组 嵌套展示，分组徽标显示自身收藏数，搜索命中分组名时放行整棵子树
- **同层级拖动排序（1.8.6）**：同一父级下的子分组可直接拖动调整先后（分组自身可拖，其内部收藏与子分组跟随移动），默认列表"收藏"恒第一不可拖，拖动不会改变分组层级
- **新建子分组**：右键分组 → "新建子分组"（右键作用域节点或默认列表"收藏"=新建顶级列表）；默认列表"收藏"只能作顶级，不可作子分组
- **级联删除语义**：删除分组时其全部后代子分组一并删除，组内收藏并入默认列表"收藏"（确认框列明连删子分组数与并入收藏数），**不丢数据**
- **迁移兼容**：旧 favorites.xml / favorites.global.xml 无分组 id 自动补全；parentId 指向缺失/指向自己/成环自动归顶级，默认列表"收藏"强制顶级
- **添加时分组树选择**：添加收藏/助记收藏弹「作用域+分组」树弹窗（项目/全局两作用域为根、分组按层级展开），自带输入即过滤，Enter/双击确认、Esc 取消不添加
- **记住上次**：按作用域各自记住上次选择的分组，下次打开默认高亮并滚动到位；所选分组已被删除时回退默认列表"收藏"
- **批量一次**：项目视图多选批量添加只弹一次选择，全部加入同一作用域与分组
- **快捷键路径免弹窗**：键盘快捷键（F11/Ctrl+F11）与 Ctrl+点击行号区手势固定加入「当前项目」收藏，并直接写入上次使用的分组（无记忆时进默认列表"收藏"），全程不弹选择；**菜单/工具栏等非快捷键入口**照常弹「作用域+分组」选择（1.7.2 起统一）
- **快速访问显示路径**：`Ctrl+Alt+Shift+B` 弹窗内分组条目按「父组/子组 (N)」完整分组路径平铺展示

### 快捷键（默认键位）

| 功能 | 默认键位 |
|---|---|
| 添加/移除收藏（编辑器上下文） | `Ctrl+Alt+F11` |
| 添加/移除助记收藏（编辑器上下文） | `Ctrl+Alt+Shift+F11` |
| 显示/隐藏收藏工具窗口 | `Alt+2` |
| 显示收藏弹出列表 | `Ctrl+Alt+Shift+B` |
| 跳转到助记符收藏 [0-9]（原生 `GotoBookmark0-9` 键位，接管后照旧） | `Ctrl+0-9` |
| 跳转到助记符收藏 [0-9, A-Z]（插件自带键位） | `Ctrl+Alt+0-9` / `Ctrl+Alt+A-Z` |
| 工具窗口内：跳转 | `Enter` / 双击 |
| 工具窗口内：重命名别名 | `F2` |
| 工具窗口内：删除 | `Del` |

> 说明（1.8.9 行为变化）：**`F11` / `⇧F11` 已归还原生书签**——`ToggleBookmark`（行号区菜单显示「添加书签」，F3）与
> `ToggleBookmarkWithMnemonic`（行号区「添加助记书签…」）不再被本插件接管，行号区恢复原生书签项，
> 插件收藏改用自带键位 `Ctrl+Alt+F11` / `Ctrl+Alt+Shift+F11`（见上表）。
> （macOS 默认键位方案下这两个原生动作的菜单提示是 `F3` / `⇧F3`，以 IDE 键位设置为准。）
>
> 其余原生书签动作仍由本插件**无条件接管**（与设置开关无关；原生动作 id 不变，用户自定义键位映射保留）：
>
> | 原生键位 | 原生动作 id | 接管后行为 |
> |---|---|---|
> | `Shift+F11` | `ShowBookmarks` | 收藏弹出列表 |
> | `Alt+2` | `ActivateBookmarksToolWindow` | 收藏工具窗口开关 |
> | `Ctrl+0-9` | `GotoBookmark0-9` | 跳转到对应助记符收藏（数字系列原生默认键位存在，接管后照旧生效） |
> | `Ctrl+A-Z`（**无**原生默认键位） | `GotoBookmarkA-Z` | 覆盖动作 id 后本插件 `Favorites.JumpToMnemonic.A-Z` 接管；字母跳转请用 `Ctrl+Alt+A-Z`（原生字母系列在 2023.3 只有动作 id、没有默认键位，故不占用 `Ctrl+A-Z`） |
> | `Ctrl+点击` 行号区/图标区（Mac 为 ⌘+点击） | ——（原生为硬编码鼠标手势，非动作；1.5.0 起经 `EditorMouseListener` 在 mousePressed 消费接管） | 当前项目匿名收藏切换（点击行，不弹作用域选择） |
>
> 以上接管与手势**不受任何设置开关影响**；"隐藏 PhpStorm 原生书签界面"开关**只控制原生书签界面的显隐**——
> 原生书签菜单组、原生书签动作的菜单项（含已归还的 `ToggleBookmark` / `ToggleBookmarkWithMnemonic`）
> 与原生 `Bookmarks` 工具窗口的可见性。**菜单项隐藏不影响键位**：无论开关如何，`F11` / `⇧F11`
> 执行的都是原生书签动作。
> **菜单入口弹选择（1.7.2 起）**：插件「添加收藏」「添加助记收藏」从菜单/工具栏/右键菜单/查找操作/自带快捷键
> 触发时，统一弹「项目/共享/全局及各自列表」的「作用域+分组」选择；只有 Ctrl+点击行号区手势
> 固定为「当前项目」、直接写入上次分组、不弹选择。
> 所有键位仍可在 IDE `Settings | Keymap` 中自行修改。

### 导入原生书签

- **入口**：收藏工具窗口工具栏"导入原生书签"按钮，或「查找操作」（`Ctrl+Shift+A`）搜索"导入原生书签"（已收编为顶层动作，不再出现在右键"收藏"子菜单）
- **双通道读取**（尽力而为）：
  - 通道一（首选）：运行时 `BookmarksManager` API 读取原生书签（url/行号/助记符/所属列表）
  - 通道二（兜底）：容错解析 `.idea/bookmarks.xml` / `.idea/workspace.xml`（组件 `BookmarksManager`）与旧版 `.idea/favorites.xml` 收藏列表
- **导入规则**：
  - 行书签 → 行收藏；文件/文件夹书签 → 对应收藏
  - 原生列表名存在则同名创建收藏列表，否则进"原生书签"列表
  - 原生助记符随迁；已被现有收藏占用时降级为匿名收藏
  - 与现有收藏按（相对路径+行号）/路径去重，**可重复执行（增量合并），不产生重复**
- **结果通知**：`已导入 N 条原生书签（新建 M 个列表，跳过重复 K 条）`，点击[查看]打开收藏工具窗口
- **首次引导**：打开项目检测到原生书签且未导入过时，弹出通知 `检测到 N 条 PhpStorm 原生书签，可一键导入到本插件`，可选[立即导入]或[不再提示]；可在设置页用"重置导入提示"重新触发

### 隐藏 PhpStorm 原生书签界面

- **开关语义（1.4.x 收窄，1.8.9 明确）**：只控制原生书签**界面显隐**——隐藏项目视图/编辑器标签页右键的原生「书签 ▸」组、编辑菜单里的原生「书签」组、行号区/编辑菜单共用的原生书签动作菜单项（`ToggleBookmark`、`ToggleBookmarkWithMnemonic`、`AddAnotherBookmark`、`EditBookmark`、`DeleteMnemonicFromBookmark`、`ShowTypeBookmarks`、`ToggleBookmark0-9/A-Z`）以及原生 `Bookmarks` 工具窗口；**不影响键位/手势归属**——1.8.9 起 `F11`/`⇧F11` 本来就是原生书签动作，开关只决定菜单里是否显示它们
- **默认开启**；`Settings → Tools → Favorites` 取消勾选"隐藏 PhpStorm 原生书签界面"并 Apply —— 原生「书签 ▸」组与原生项、工具窗口立即恢复显示（与「收藏（Favorites） ▸」同屏）
- **实现机制（1.8.8 重写，1.8.9 扩展）**：不再改原生组的 `templatePresentation.isVisible`（263 平台菜单渲染走 `AnActionEvent.updateSession`，会在每次菜单打开时重置 presentation，改 template 已被平台明确禁止且实测无效），而是用 `ActionManager.replaceAction` 把原生书签菜单组替换成插件自己的**包装组** `NativeBookmarkVisibilityGroup`——包装组实现自己的 `update()`，按设置实时决定整组可见性，子项全部委托原生组，因此关闭开关时原生项照旧可用；包装组只安装一次，开关往返切换幂等、无需重启。行号区（`EditorGutterPopupMenu`）与编辑菜单共用的原生书签项是**非弹窗内联组**里的动作，整组包装会连带影响另一处挂载，因此逐动作包装成 `NativeBookmarkVisibilityAction`（`AddAnotherBookmark` / `EditBookmark` / `DeleteMnemonicFromBookmark` / `ShowTypeBookmarks`，1.8.9 起再加上归还原生的 `ToggleBookmark` / `ToggleBookmarkWithMnemonic`）按开关隐藏菜单项，执行始终委托原生动作
- 隐藏为尽力而为：任何一步失败仅记录日志，不影响插件其它功能

#### 隐藏 / 不隐藏 原生书签界面：显示对照表（1.8.0）

> 同一套插件功能，在「隐藏原生书签界面」两种设置下的**全部入口显示形态**。
> 规则：**开启隐藏（默认）= 插件项用短名**；**关闭隐藏 = 插件项名称追加「（Favorites）」后缀**（`FavoritesActionTexts`，
> 每次菜单打开/查找操作刷新时按当前设置即时计算，切换设置无需重启）。动作 id、快捷键、菜单顺序均不受影响。

| 位置 / 场景 | 隐藏原生书签界面 = ☑ 开（默认） | 隐藏原生书签界面 = ☐ 关 |
|---|---|---|
| **编辑器正文右键**（`EditorPopupMenu`） | 无收藏入口（原生书签项随开关逐动作隐藏；「收藏（收藏插件） ▸」只挂行号区，正文右键不挂） | 原生书签动作恢复可见（1.8.9 未单独回归，机制同 1.8.8）；仍无插件「收藏 >」二级菜单 |
| **行号区右键**（`EditorGutterPopupMenu`） | **「收藏（收藏插件） ▸」**子菜单（置顶；子项 添加收藏 / 添加助记收藏）；原生书签项（2026.3 实测行号区只有 `ToggleBookmark`、`ToggleBookmarkWithMnemonic` 两项，中文 UI 显示为「添加书签 F3」「添加助记书签… ⇧F3」）被逐动作隐藏 | 「收藏（收藏插件） ▸」子菜单仍在（子项带「（Favorites）」后缀）；原生「添加书签 F3」「添加助记书签… ⇧F3」与子菜单同屏出现（原生项用原名） |
| **项目视图右键**（`ProjectViewPopupMenu`） | 「收藏 >」子菜单（添加收藏、添加助记收藏，均短名）+ 一级接管项；原生「书签」弹出组 `popup@ExpandableBookmarkContextMenu` 被隐藏 | 「收藏（Favorites） >」子菜单（两项文案均带后缀）+ 原生「书签」弹出组（添加书签/编辑书签/切换书签）同屏 |
| **编辑器标签页右键**（`EditorTabPopupMenu`） | 同项目视图：保留「收藏 >」子菜单 + 一级接管项；原生「书签」弹出组被隐藏 | 同项目视图：「收藏（Favorites） >」+ 原生「书签」弹出组同屏 |
| **导航栏右键**（`NavbarPopupMenu`，文件路径导航条） | 「收藏 >」子菜单（两项短名）；原生导航栏本就没有书签组 | 「收藏（Favorites） >」子菜单（两项带后缀） |
| **查找操作**（`Ctrl+Shift+A`） | 插件动作短名：添加收藏 / 添加助记收藏 / 跳转到收藏 [X] / 显示收藏列表 / 显示/隐藏收藏工具窗口 / 导入原生书签；仍被接管的原生 id（`ShowBookmarks`、`ActivateBookmarksToolWindow`、`GotoBookmark0-9/A-Z`）显示为对应的插件短名；原生书签动作（`ToggleBookmark`、`ToggleBookmarkWithMnemonic`、`AddAnotherBookmark`、`ShowTypeBookmarks` 等）不出现（菜单项已隐藏） | 插件项与接管项显示为「…（Favorites）」；原生书签动作恢复为原生名（如「切换书签」）并可搜索 |
| **编辑菜单**（`EditMenu`） | 2026.3 的原生「书签」组 `EditBookmarksGroup` 整组隐藏（组内 `popup@BookmarkContextMenu`、上一个/下一个书签、显示书签列表、按助记符显示等一并不可见） | 原生「书签 ▸」组与原生项恢复可见、可用 |
| **主菜单其它位置** | 无书签菜单项：PhpStorm 2023.3 的原生 `Bookmarks` 动作组未挂任何菜单（本次已在 `lib/app-client.jar!idea/LangActions.xml` 核实），插件本身也无主菜单入口（插件仍 best-effort 隐藏该组，防御第三方主题/插件挂载） | 同上（无书签菜单项） |
| **快捷键** | `Ctrl+Alt+F11`=添加/移除收藏、`Ctrl+Alt+Shift+F11`=添加/移除助记收藏、`Shift+F11`=显示收藏列表、`Alt+2`=收藏工具窗口、`Ctrl+0-9`=跳转助记符收藏、`Ctrl+Alt+0-9/A-Z`=插件自带跳转；**`F11`/`⇧F11` 归还原生书签**（不受开关影响） | 插件键位归属**完全不变**；原生 `F11`/`⇧F11` 同样执行原生书签动作（与开关无关，开关只影响菜单项显隐） |
| **行号区图标（gutter）** | 匿名收藏 = 原生书签图标；助记符收藏 = 「书签 + 字符」复合图标（1.8.0，0-9/A-Z 各自可见）；点击图标跳转到收藏行，tooltip 列出同一行全部收藏并提示「点击图标跳转」 | 同上：插件 gutter 图标与点击跳转不受该开关影响（原生自己的书签 gutter 图标可能与插件图标同时出现） |

> 备注（1.8.9）：行号区「收藏（收藏插件） ▸」的标题与子项文案固定带插件标识（子项在「隐藏 = 关」时再叠加「（Favorites）」后缀），
> 不与原生「书签」项混淆。`Ctrl+0-9` 的跳转键位来自原生 `GotoBookmark0-9`（`keymaps/$default.xml` 里 `control 0`…`control 9`），
> 因为接管是「换动作实现、保留动作 id」，所以键位天然延续；原生字母系列 `GotoBookmarkA-Z` 在 2023.3 只有动作 id、
> 没有默认键位，故字母跳转仍用插件自带的 `Ctrl+Alt+A-Z`（不占用 `Ctrl+A-Z`，避免与编辑器快捷键冲突）。

### 入口与场景

- **行号区（Gutter）右键（1.8.9）**：原生书签项（添加书签 F3 / 添加助记书签… ⇧F3）随「隐藏原生书签界面」开关显隐；插件入口是独立子菜单 **「收藏（收藏插件） ▸」**（添加收藏 / 添加助记收藏），两种设置下都在；**编辑器正文右键**不挂插件「收藏」二级菜单
- **项目视图 / 编辑器标签页 / 导航栏右键**：
  - 均有"收藏"子菜单（菜单置底），内含"添加收藏 / 添加助记收藏"两项（1.8.5 起移除冗余的"收藏文件夹/收藏文件"直捷项，收藏文件/文件夹请用"添加收藏"）；上下文不适用时（如项目视图空白处右键）整组隐藏
  - 编辑器上下文 → 行收藏；项目视图/标签页/导航栏 → 文件/文件夹收藏；无有效上下文时菜单项自动隐藏
  - 这些**菜单入口**（以及「收藏（收藏插件） ▸」子项）都会弹「作用域+分组（项目/共享/全局及各自列表）」选择；只有 Ctrl+点击行号区手势不弹（固定当前项目，1.7.2 起；1.8.9 起插件快捷键也走选择）
  - 未隐藏原生书签界面时，子菜单标题与项名自动带「（Favorites）」后缀（1.8.0，见上方显示对照表）
- **项目视图（Project Tool Window）**：支持多选批量收藏；右键目录/文件后从「收藏」子菜单触发「添加收藏/添加助记收藏」时同样弹「作用域+分组」选择
- **收藏工具窗口 `Favorites`**（默认停靠在左侧）：
  - 作用域 → 列表 → 文件系统树（上级目录链/文件/行收藏/文件夹懒加载），作用域节点显示总数徽标，如 `项目收藏 (12)`
  - 顶部搜索框实时过滤（按作用域名/别名/文件名/路径/列表名，过滤后目录树按命中项重建），支持 `TreeSpeedSearch` 输入即搜（别名与原名都参与匹配）
  - 工具栏：添加收藏、添加助记符、**重命名别名**、删除、全部展开/折叠、**刷新**（刷新收藏树与文件夹内容；「全部折叠」之后）、收藏设置（齿轮，直达设置页）
  - 右键菜单：跳转 / 重命名别名… / 设置助记符 / 移动到列表▸（按作用域与分组层级嵌套）/ 新建子分组 / 新建列表 / 重命名列表 / 删除列表 / 删除收藏；文件夹收藏与真实目录另有「刷新此目录」，收藏文件/文件夹/真实目录另有「项目视图操作」子菜单（1.7.2，直接复用平台项目视图动作并作用于右键目标）
  - 交互：`Enter`/双击=跳转（行→编辑器定位；文件夹→Project 视图选中）；`F2`=重命名别名；`Del`=删除；选中行收藏时预览打开文件但不抢焦点
- **助记符选择对话框**：`0-9/A-Z` 网格按钮，已占用项置灰禁用（按所选作用域检测），可输入描述（该描述即别名，树中会显示）
- **设置页**：`Settings → Tools → Favorites`
  - ☑ 隐藏 PhpStorm 原生书签界面（快捷键始终由本插件接管，收藏加入当前项目；apply 立即生效/恢复界面显隐）
  - 按钮"重置导入提示"：清空已导入/不再提示标记，重新触发首次引导

### 规则匹配（1.4.0）

**入口**：收藏工具窗口树第一层第三根节点「规则匹配」（与「项目收藏」「全局收藏」同级）。工具栏「新建规则」创建；右键规则 → 刷新此规则 / 编辑规则 / 启用|禁用 / 删除规则；规则编辑对话框底部「测试」按钮用当前表单值直接试跑并弹结果预览（不写入树结果）。

**刷新入口**：

- 工具栏「刷新规则」：全部规则后台重刷（全刷新）
- 右键规则 →「刷新此规则」：仅刷新该规则（单刷新）
- 打开工具窗口：自动后台全刷新
- 禁用的规则不参与刷新，重新启用时自动执行一次
- 规则节点状态徽标：`✅ N`（成功，N=结果条数）、`⏳`（执行中）、`❌`（失败，tooltip 显示失败原因）

**三类规则字段与用法**：

- **正则规则**：
  - 匹配目录：起始目录相对路径（留空=项目根）
  - 正则表达式：对项目内文件/文件夹的相对路径（`/` 分隔、无前导斜杠）做 find 匹配
  - 匹配目标：仅文件 / 仅文件夹 / 全部；忽略大小写：可选
  - 结果上限：达上限即停止遍历（硬上限 10000），防止大项目卡顿
  - 结果可跳转：文件→编辑器打开，文件夹→Project 视图选中
- **SQL 规则**：
  - 连接方式二选一：「IDE 数据源」（选 IDE Database 工具窗已配置的数据源，复用其连接与密码）或「手动 JDBC」（URL/用户名/密码；密码经 PasswordSafe 安全存储不落盘，编辑留空=保留原密码）
  - SQL 查询：SELECT 语句，结果按行列展示
  - 路径列（可选）：填查询结果中的列名，该列的值作为跳转目标（文件→编辑器打开，目录→Project 视图选中）
  - > 提示：手动 JDBC 依赖 IDE Database 工具窗对应数据库的驱动**已下载**；驱动缺失时插件会尝试从 IDE 已下载驱动目录或指定驱动 jar 动态加载兜底
- **SSH 规则**：
  - 主机：选 IDE SSH Configurations 或 `~/.ssh/config` 中已有的主机别名（双通道读取，别名去重），或手动填 主机/端口/用户名
  - 自定义命令：在远程主机执行，输出按行展示为结果条目
  - **v1 限制**：仅支持密钥/agent 认证（本机 ssh 命令 BatchMode 执行，禁用交互提示），**不支持密码登录**
  - 结果为纯展示（不可跳转），双击/右键「查看详情」可看完整内容

**结果条目交互**：可跳转条目（正则文件/文件夹、SQL 路径列）双击/Enter/右键「跳转」；SQL 行/SSH 行双击或右键「查看详情」弹信息框展示完整内容。

**存储位置**：规则（名称/启用状态与各类参数）随项目保存在 `.idea/favorites.rules.xml`，随项目走；SQL 手动连接的密码除外（经 PasswordSafe 存入 IDE 凭据库，不落项目文件）。

### 收藏管理

- **收藏工具窗口 `Favorites`**：统一按列表管理所有收藏（行 / 文件 / 文件夹）
- **快速访问弹出 `收藏列表`**：使用 `Ctrl+Alt+Shift+B` 打开，支持键盘导航和输入过滤

## 开发状态

### ✅ 阶段一 ~ 八：核心功能与集成（已完成）

- 收藏数据模型与管理器、持久化存储与加载
- 编辑器、项目视图、标签页右键菜单集成
- 工具窗口与弹出列表、监听器与性能优化
- 单元测试与文档

### ✅ v1.1.0 阶段A：入口修复与列表重构（已完成）

- 修复 action 误写在 `<extensions>` 内导致安装后无任何操作入口的问题（全部移入 `<actions>`，新增"收藏"右键子菜单 ×4）
- 收藏列表（List）模型：新建/重命名/删除/移动/按列表排序，助记符跨列表唯一，旧数据自动迁移进默认列表
- 工具窗口重构：ToolbarDecorator 两级树、实时过滤、排序下拉、展开/折叠、快捷键操作、选中预览
- 助记符选择对话框网格化（已占用置灰）
- 添加/删除/移动收藏后强制刷新 gutter
- 设置页与应用级/项目级状态持久化（供后续版本使用）
- 快捷键修复：工具窗口开关改为 `Alt+2`，移除 `Ctrl+Alt+2` 冲突

### ✅ v1.1.0 阶段B：原生书签集成（已完成）

- 导入 PhpStorm 原生书签：运行时 `BookmarksManager` API + `.idea` XML 容错解析双通道；同名列表创建、"原生书签"兜底列表、助记符随迁与占用降级、（路径+行号）去重、可重复执行增量合并；完成通知与首次引导 BALLOON 通知
- 隐藏原生书签入口：`ActionConfigurationCustomizer` + `replaceAction` 接管 `ToggleBookmark`/`ToggleBookmarkWithMnemonic`/`ShowBookmarks`/`ActivateBookmarksToolWindow`/`GotoBookmark0-9(A-Z)`（id 不变，键位映射保留）；残余原生动作与原生 `Bookmarks` 工具窗口隐藏（监听兜底）；关闭开关按记录恢复原生动作与工具窗口
- 设置页联动：勾选变化立即应用/恢复（覆盖所有已打开项目），新增"重置导入提示"按钮

### ✅ v1.2.0：双作用域与类型分组（已完成）

- 双作用域数据层：`FavoriteScope` 枚举 + 应用级 `GlobalBookmarkManager`/`GlobalBookmarkStorageHelper`（favorites.global.xml，绝对路径）；项目级 `BookmarkManager` 行为不变（共享内核 `BookmarkStoreCore` 避免逻辑复制）
- 跨作用域转移服务 `FavoritesTransferService`：路径换算（相对↔绝对）、项目外路径失败提示、助记符冲突降级匿名、移动而非复制
- 工具窗口四层树重构（作用域/列表/类型分组/收藏）与作用域感知右键操作、按列表排序记忆
- 添加收藏选作用域（`AddScopeChooser` 弹窗 + `lastAddScope` 记忆）、跳转/gutter/快速访问弹窗双作用域支持
- 工具栏新增「收藏设置」按钮直达设置页；设置页文案与布局整理

### ✅ v1.3.0：PhpStorm 风格树状视图（已完成）

- 收藏树重构为 作用域 → 列表 → 文件系统树：删除"类型分组"平铺层，按收藏路径计算公共祖先目录生成虚拟目录链（上级目录树，仅承载通向收藏项的路径）
- 行收藏挂在其所在文件的文件节点下（同文件多条行收藏共用文件节点，行节点显示 `行号: 行内容`，超长截断，读取失败回退收藏描述）
- 文件收藏即文件节点本体；同路径 FILE 与 LINE 收藏合并为一个文件节点
- 文件夹收藏可展开：首次展开懒加载真实子文件/子文件夹（含未收藏项），深层目录逐级懒加载，同名收藏节点去重合并；目录不存在/不可读显示缺失态（红叉）
- 图标按 IDE 文件类型呈现（.php/.bat/.sql 等，离线按文件名推断兜底）；渲染器改用 `ColoredTreeCellRenderer`，主文本右侧附灰色说明（行内容/父目录路径/收藏路径）
- 搜索过滤按命中项重建目录树；排序/跳转/右键菜单/F2/Del/行收藏预览/全部展开折叠/速度搜索全部适配；未收藏真实文件节点收藏类操作不可用；刷新（含过滤）保留目录展开状态

### ✅ v1.4.0：规则匹配（已完成）

- 收藏树新增第三根节点「规则匹配」（与项目收藏/全局收藏同级），`RuleMatchManager` 统一调度三类执行器
- 正则规则：VFS 遍历项目内相对路径 find，目标过滤（仅文件/仅文件夹/全部）、忽略大小写可选、结果上限即停防卡顿
- SQL 规则：IDE 数据源优先 + 手动 JDBC 兜底；驱动缺失时从 IDE 已下载驱动/指定 jar 动态加载（`SqlDriverLoader`）；密码走 PasswordSafe 不落盘；可选"路径列"按值跳转
- SSH 规则：读现有配置双通道（IDE SSH Configurations + `~/.ssh/config`，`SshConfigReader` 别名去重合并）；本机 ssh 命令执行自定义命令按行展示；v1 仅密钥/agent 认证
- 规则编辑对话框（按类型切换表单 + 校验 + 「测试」试跑不落缓存）、树节点状态徽标（✅N/⏳/❌ tooltip=失败原因）
- 刷新入口：工具栏「新建规则」「刷新规则」（全刷新）、右键「刷新此规则」（单刷新）、打开工具窗口自动后台全刷新；条目跳转与「查看详情」
- 规则随项目存 `.idea/favorites.rules.xml`（`RuleStorageHelper`）；新增单元测试 66 例（全量 136 例通过）

### ✅ v1.5.0：收藏分组与展示修复（已完成）

- 多层级分组：`ListInfo` 增加 `id`/`parentId`（UUID 分组树），加载时归一（缺 id 补全/断环/幽灵父级归顶级/默认列表"收藏"强制顶级），旧 favorites.xml / favorites.global.xml 缺字段直接可读，迁移不丢数据
- 分组操作：`createSubGroup`/`childrenOf`/`fullPath`/`previewCascadeDelete`/`deleteListCascade`（重名拒绝、级联删除全部后代分组、组内收藏并入默认列表）；右键「新建子分组」与「删除列表」级联确认
- 树展示：第二层起改为嵌套分组树（子分组递归 + 自身收藏骨架树），搜索命中分组名放行整棵子树；「移动到列表」按分组层级嵌套菜单
- 添加选分组：新增 `ScopeGroupChooserPopup`「作用域+分组」树弹窗（输入即过滤/Enter·双击确认/Esc 取消）、按作用域记忆上次分组（被删回退"收藏"）、项目视图批量只弹一次；原生快捷键路径经 `AddActionSupport.resolveTargetGroup` 免弹窗直写上次分组；移除无引用的 `AddScopeChooser`
- 展示修复：同一路径 FILE+LINE 收藏合并为唯一文件节点（树侧幂等物化）；行收藏显示所在行代码（`行号: 行内容`）并随文件变动实时刷新（内容缓存优先/异步加载兜底/VFS 监听防抖）；渲染器对未识别节点增加图标兜底
- 原生书签：快捷键接管改为**无条件**（"隐藏原生书签界面"开关语义收窄为只控制原生界面显隐）；新增 `FavoritesGutterGestureListener` 在 `mousePressed` 消费 Ctrl+点击行号区/图标区的硬编码手势
- 快速访问弹窗：分组条目按「父组/子组 (N)」完整分组路径平铺展示
- 回归单测新增 80 例（全量 216 例通过）

### ✅ v1.5.1：树图标加固（已完成）

- 树渲染器改为直接实现 `TreeCellRenderer`（不再继承 `ColoredTreeCellRenderer`）：自管渲染时序，绕开平台胶水层（第三方主题/图标插件环境下的可疑接管点）
- 行内容非空必有图标的双重兜底：渲染尾部 + `paintComponent` 绘制级保险（均补通用图标），任何情况下不被清掉
- 运行时取证日志：idea.log 搜 `FavoritesTree`——renderer 安装校验、前 30 次渲染节流日志、渲染器被第三方运行时替换时只报一次 error

### ✅ v1.5.2：树图标修复（已完成）

- 定位并修复 1.3.0~1.5.1 全树无图标的真正根因：`BookmarksTree`（JTree 子类）内部裸写 `cellRenderer = renderer` 被 Kotlin 编译成直接写 JTree 的 protected 字段（putfield），不触发 `CELL_RENDERER_PROPERTY` 变更事件，树 UI 构造期缓存的 `currentCellRenderer` 始终是 `NodeRenderer`（只用节点 `toString` 画文本、不设图标），自定义渲染器从未参与绘制；改为 `setCellRenderer(renderer)` 后图标恢复正常
- 渲染器与图标助手回退为 1.5.0 的原生 IDE 图标实现（`ColoredTreeCellRenderer` + `AllIcons.Nodes.*`/`General.*`/文件类型图标，兜底 `AllIcons.FileTypes.Any_type`）；移除基于错误根因的 `CharIcon` 字符图标绕行方案
- `ScopeGroupChooserPopup` 的分组选择树同步改为显式 `setCellRenderer`，避免同类陷阱

### ✅ v1.6.0：收藏目录可展开浏览（已完成）

- 修复收藏目录在收藏列表中无法展开的根因：`DefaultTreeModel` 默认 `asksAllowsChildren=false` 把无子节点的节点一律判为叶子（不出展开把手），文件夹收藏与深层虚拟目录的 `treeWillExpand` 懒加载自 1.3.0 起从未真正触发；改为显式 `asksAllowsChildren=true`，`isLeaf` 以节点 `allowsChildren` 为准
- 任意入口（右键"添加收藏"、原生快捷键、导入收编）产生的文件夹收藏（FOLDER）在收藏树中均为可展开节点：首次展开懒加载真实子文件/子文件夹（所有真实子项都显示，含未收藏项），深层目录逐级懒加载；已收藏后代以助记符前缀/灰色路径标识；目录不存在/不可读维持缺失态（红叉叶子）
- 叶子语义收口：纯文件收藏/行收藏/未收藏真实文件/规则条目显式 `allowsChildren=false` 不显示空展开把手，空分组与无结果规则保持叶子
- VFS 未收录路径（全局收藏/导入/IDE 重启后）解析兜底：`findFileByPath` 未命中时每路径一次同步刷新，目录真实存在即可正常展开，避免误显示红叉

### ✅ v1.6.1：右键收藏可用性与显示修复（已完成）

- 右键「收藏」子菜单整组按上下文显隐：无编辑器且无选中文件的上下文（如项目视图空白处右键）整组隐藏，不再出现灰色空二级菜单；组图标换为收藏工具窗口语义图标
- 文件夹收藏在列表中从它自己开始显示（顶层锚定，不再生成上级目录链）；与文件/行收藏链路目录节点同路径时复用该节点；文件/行收藏保持上级文件夹树行为
- 菜单文案统一：「添加匿名收藏」→「添加收藏」、「添加助记符收藏」→「添加助记收藏」
- 「隐藏 PhpStorm 原生书签界面」覆盖右键菜单组：项目视图/标签页右键「书签」弹出组与行号区平铺书签组一并隐藏，关闭开关立即恢复

### ✅ v1.6.2：工具栏新建规则图标区分（已完成）

- 收藏工具窗口「新建规则」按钮图标改用 AllIcons.FileTypes.Regexp（正则 `.*` 图标），不再与「添加收藏」的加号图标（AllIcons.General.Add）混淆；文案与行为不变

### ✅ v1.7.1：共享收藏改版——配置来源项目（已完成）

- 模型改版：共享收藏从「订阅集合」改为「配置来源项目」——`SharedRefStorageHelper` 新增 `sourceProjects`（来源项目根路径列表），旧订阅引用（集合 id）首次读取时经 `SharedBookmarkStore.listAllCollections()` 映射回来源项目路径自动迁移并清空旧 refs（映射不到丢弃）
- 来源数据读取：新增应用级 `SourceProjectStore`——来源项目已打开时实时读其 BookmarkManager；未打开时用 XmlSerializer 解析其 `.idea/favorites.xml`（复用 `BookmarkStorageHelper.State` 结构），按 mtime 缓存；收藏相对路径装入内存 `BookmarkStoreCore` 前统一换算为来源项目根下绝对路径，saveAll 为显式 no-op（绝不写来源项目文件）
- 树复用：来源项目节点复用 `SharedCollectionNode`（新增 `sourceProject` 标记）+ `SharedCollectionManagerView` + 既有 分组→文件树 渲染链路；空数据来源节点保持空叶子并带 tooltip 提示
- 对话框改造：`SharedRefManagerDialog` 重写为「配置共享项目」——RecentProjectsManager 全部已知项目（含已关闭）+ 当前打开项目兜底，排除当前项目自身，列=配置勾选/项目名/路径/状态/收藏条数（解析失败 "-"），列表上方「刷新」按钮，OK 保存并刷新收藏树；工具栏按钮改名「配置共享项目」
- 树交互：来源项目节点右键「移除共享项目」替换原「停止引用」，原按集合 id 的订阅/取消订阅 UI 路径移除；外来只读判定改为按「是否来自配置的来源项目」（`SharedBookmarkManager.isForeignBookmark` 覆盖来源切片）；单点查找（getBookmark/getBookmarkByMnemonic）覆盖来源切片支持复制转出与助记符跳转，聚合读不含来源切片（不影响徽标/gutter/已存在收藏判定）；「我的共享」与 SHARED 添加/转移语义不变

### ✅ v1.7.2：收藏树交互增强（已完成）

- 项目视图操作子菜单：收藏树右键 `FileNode` / 文件夹收藏 `DirNode` / `RealFileNode` 时新增「项目视图操作」，内容直接取平台 `ProjectViewPopupMenu` 动作组子项（平台动作实例，不复制实现），并经 `ActionPopupMenu.setDataContext` 注入与右键节点一致的 DataContext（PROJECT/VIRTUAL_FILE(_ARRAY)/PSI_ELEMENT/PSI_FILE/PSI_ELEMENT_ARRAY/NAVIGATABLE(_ARRAY)/IDE_VIEW/CONTEXT_COMPONENT/目标删除器）；`BookmarkTargetIdeView` 由右键目标派生目录，保证删除/重命名/新建等动作作用在右键目标而非项目视图旧选区；排除原生书签组（`popup@ExpandableBookmarkContextMenu` 等）与插件 `Favorites.Group`，取不到平台动作组时降级不显示（仅记日志）
- 刷新：工具栏「全部折叠」后新增「刷新」（`AllIcons.Actions.Refresh`）——`RefreshQueue` 异步刷新各收藏路径 VFS（不在 EDT 阻塞），回调回 EDT 调 `BookmarksTree.refreshFromDisk` 清空 VFS 兜底缓存并重建树（保留展开记忆与过滤词，项目 disposal 防护）；文件夹收藏/真实目录右键新增「刷新此目录」——异步刷新该目录后原位重新懒加载子项并恢复展开态，目录缺失/不可解析时退化为整树重建
- 重命名别名：原「编辑描述」改名为「重命名别名」（工具栏/F2/右键菜单），右键项经 `Interactions.renameAlias(item)` 直接作用于右键点中的收藏；别名（`Bookmark.description`）立即可见——文件/文件夹收藏主文本显示别名、行收藏灰色文本为「别名 · 行内容」、渲染器 tooltip 显示原名/路径/别名，`toString` 同时保留别名与原名参与速度搜索；留空即清除别名恢复默认显示，排序/过滤/跳转/共享只读等既有逻辑不变
- 菜单入口统一列表选择：`DelegateToFavoritesAction` 区分调用来源——新增 `isKeyboardShortcutInvocation(place, inputEvent)`（`KeyEvent` 或 `ActionPlaces.KEYBOARD_SHORTCUT` 命中即快捷键），只有键盘快捷键（F11/Ctrl+F11）走 `performWithFixedScope(..., PROJECT)`；菜单/工具栏/右键菜单/查找操作等改走普通 `target.actionPerformed`，弹「项目/共享/全局及各自列表」选择；Ctrl+点击行号区手势仍固定当前项目作用域

### ✅ v1.7.3：导入收藏路径宏解析与打开失败提示（已完成）

- 路径宏展开工具 `helper/BookmarkPathMacros`：`candidates(rawPath, projectBasePath)` 产出按优先级排序去重的候选路径——① 宏全部展开（`$PROJECT_DIR$` / `$APPLICATION_CONFIG_DIR$` / `$APPLICATION_SYSTEM_DIR$` / `$APPLICATION_HOME_DIR$` / `$USER_HOME$`，带不带尾随 `$`、大小写不敏感，未知宏走 `PathMacroManager` 兜底）→ ② 宏不在开头时从第一个宏位置截断再展开（修复「项目根 + 未展开宏」混拼的历史坏数据）→ ③ 原样归一；只做字符串换算，平台 API 全部包在 `runCatching` 里，无 IDE 运行时也可安全调用
- 导入期归一：`NativeBookmarkXmlParser` 导入时即展开宏并做项目内外路径归约，新导入数据直接是可用绝对路径
- 打开期修复：新增共享解析器 `helper/BookmarkFileResolver.findExistingFile(path, project, absolute)`（宏展开候选 → 逐候选查 VFS → 每候选绝对路径一次同步刷新兜底，read/write action 内不刷新），收藏树 `BookmarksTree`、快速访问弹窗 `BookmarkPopup`、助记符跳转 `JumpToMnemonicBookmarkAction` 三处统一复用，不再各写一套；收藏树的「VFS 未收录路径只尝试一次」防抖语义保留（抽到解析器内，整树刷新/刷新此目录仍可重置）
- 打开失败不再静默：新增 `helper/BookmarkOpenNotifier` 统一发非模态 WARNING 通知（标题「无法打开收藏」，内容=名称/原始路径/已尝试候选，候选最多 3 条、单条超 120 字符截断）+ 日志；数据库控制台收藏（路径尾部 `consoles/<id>/console.sql`）另有兜底：在 `PathManager.getConfigPath()/consoles` 下按 `<id>/console.sql` 做有限深度/有限条目的后台查找，命中即打开
- 渲染器图标同源：`BookmarksTreeCellRenderer` 图标解析改用同一候选列表（只查 VFS 缓存，不刷新，避免渲染期触盘）

### ✅ v1.8.0：助记符行图标与菜单显示重整（已完成）

- 菜单去重：`plugin.xml` 的 `Favorites.Group` 移除 `EditorPopupMenu`（编辑器正文右键）与 `EditorGutterPopupMenu`（行号区右键）两条 `add-to-group`——这两处原生 `ToggleBookmark`(F11) / `ToggleBookmarkWithMnemonic`(Ctrl+F11) 已被 `NativeBookmarkActionIntegration` 接管为一级菜单项，子菜单里的同名项纯属重复（用户反馈的截图问题）；项目视图 / 编辑器标签页 / 导航栏右键的子菜单保留，动作定义、快捷键、菜单顺序均未改动
- 显示名矩阵：新增 `helper/FavoritesActionTexts`（`PLUGIN_SUFFIX="（Favorites）"`、`nativeBookmarksHidden()`、`of(base)` / `of(base, nativeBookmarksHidden)`）；各动作在 `update(e)` 里用 `e.presentation.text = FavoritesActionTexts.of(base)` 动态设置（菜单每次打开都会 `update`，切换设置即时生效，无需重启），覆盖 添加收藏 / 添加助记收藏 / 收藏(文件夹/文件) / 收藏组标题 / 跳转到收藏 [X] / 显示收藏列表 / 显示隐藏收藏工具窗口 / 导入原生书签，以及 `DelegateToFavoritesAction`（构造参数改为 base 文案，`templatePresentation` 只放 base，`update` 时按设置加后缀；`replaceWithDelegate` 从转发目标动作文本取 base、取不到用原生 id 兜底）
- 助记符行图标：`BookmarkIconHelper.getMnemonicIcon` 从「所有助记符都返回同一个原生书签图标」改为复合图标 `MnemonicBookmarkIcon`（书签底图 + 居中字符、白字 + 上下左右 1px 深色描边、按字符 `ConcurrentHashMap` 缓存、`Graphics.create()/dispose()` 配对、抗锯齿/文字抗锯齿保证 HiDPI 清晰），匿名收藏仍用原生书签图标
- 行号区点击跳转：`BookmarkGutterHelper.navigateToBookmark` 补全（原为空实现）——`invokeLater` 回 EDT → `BookmarkFileResolver.findExistingFile` 解析（路径宏候选 + VFS 兜底）→ `FileEditorManager.openFile`（已打开只激活不重复开 tab）→ 按文件精确取 `TextEditor` → caret 移到收藏行（0 基越界保护）→ `scrollToCaret(CENTER)` → `requestFocus`；解析失败走 `BookmarkOpenNotifier` 的「无法打开收藏」通知（与收藏树一致，不再静默）
- tooltip 增强：首行「助记符收藏 [X]（点击图标跳转）+ 文件/行号」，同一行存在多条收藏（项目/共享/全局）时逐条列出并标记「← 图标」；图标仍优先助记符收藏（优先级 项目 → 共享 → 全局）
- 快捷键核实：PhpStorm 2023.3 的原生 `GotoBookmark0-9` / `GotoBookmarkA-Z` **动作 id 全部存在**（`lib/app-client.jar!idea/LangActions.xml`），且 `keymaps/$default.xml` 只给数字系列绑了 `control 0`…`control 9`（字母系列无默认键位）——因此 `Ctrl+0-9` 在接管后照旧可用、本次无需新增键位，字母系列继续用插件自带 `Ctrl+Alt+A-Z`；「添加助记收藏」后经 `BookmarkRefreshHelper.refreshAfterChange` → `DaemonCodeAnalyzer.restart()` 立即重绘 gutter 图标

### ✅ v1.8.1：行号区助记符图标修复 + 添加收藏弹窗右键管理分组（已完成）

- 根因（用户反馈 1.8.0 装完后行号区仍无图标）：`BookmarkGutterHelper.getLineMarkerInfo` 的锚点判定要求「元素起点 == 行首」，并提前 `return null` 掉 `PsiWhiteSpace`。而 PSI 里「换行 + 缩进」是**一个**空白 token（PhpStorm 2023.3 词法器实测：`<?php\n    $a = 1;` → 空白 token `[5,10)="\n    "`，起点 5 是上一行的换行符，第 2 行行首是 6），缩进行的行首偏移上根本没有叶子——所有缩进行（用户截图 1203 行 `    \app\common\library\DingxiaomiService::deleteRemoteOrder(...)` 必然缩进）永远拿不到图标，截图里那个图标是 PhpStorm 原生书签自己画的
- 修复：新增纯函数 `helper/BookmarkGutterAnchors`（`isLineAnchor(isLeaf, textLength, elementOffset, lineStartOffset)` = 行首叶子；`isIndentedLineAnchor(isLeaf, textLength, elementOffset, lineStartOffset, prevLeafOffset)` = 行首无叶子时取该行第一个叶子；`isAnchorOfItsLine` 组合两者），`BookmarkGutterHelper` 复用该判定，保证任意行恰好一个锚点（不重复、不遗漏）；同时按官方要求只处理叶子元素、跳过零长叶子，并删掉 `PsiWhiteSpace` 提前返回
- 图标：`BookmarkIconHelper.getMnemonicIcon(mnemonic)` 改为直接返回平台原生助记符 gutter 图标 `BookmarkType.get(mnemonic.uppercaseChar()).gutterIcon`（非法字符自然落 `DEFAULT.gutterIcon` = 普通书签），删除 1.8.0 自绘的 `MnemonicBookmarkIcon`（白字 + 深色描边复合图标，外观与原生不一致、维护成本高）；匿名收藏仍用 `AllIcons.Gutter.Bookmark`
- 诊断日志（INFO，可直接按关键词在 idea.log 搜索）：`Favorites 行收藏图标 provider 已激活（file=…）`（首次被平台调用时一条，用于证明 provider 确实在跑）；`Favorites 行收藏图标：file=…, line=…（0基）, 助记符=…`（每次成功生成图标一条，用于确认命中行与助记符）
- 顺带加固：`BookmarkGutterHelper` 实现 `DumbAware`——平台 `LineMarkersPass.getMarkerProviders()` 会用 `DumbService.filterByDumbAwareness` 过滤掉非 DumbAware 的 provider，索引进行中（大项目刚打开/刚装完）图标不显示；本插件图标只依赖内存里的收藏数据，dumb 模式下查询安全
- 全语言注册核实（2023.3 平台源码）：`codeInsight.lineMarkerProvider` 是 `LanguageExtensionPoint` 扩展点，`Language.ANY = new Language("")`（ID 即空串），`LineMarkersPass.getMarkerProviders()` → `LineMarkerProviders.allForLanguageOrAny(language)` 对任何真实语言都会拼上「ANY（空 key）」注册的 provider——因此 plugin.xml 现有 `language=""` 就是「所有语言（含 PHP）」的正确写法，无需修改；据此在 `PluginXmlStructureTest` 固化「language 必须为空串」回归守卫，并新增 `BookmarkGutterAnchorsTest` 纯函数单测（行首叶子/缩进行/零长叶子/唯一性等边界）
- 弹窗右键管理分组（新功能）：`ScopeGroupChooserPopup` 重构为 `ScopeGroupChooserController` 持有弹窗与树——右键先选中被点节点（标准树行为），再按节点类型弹上下文菜单（`JBPopupFactory.createActionGroupPopup` 在光标处显示）：右键【作用域根节点】或【默认列表「收藏」】→「新建列表」（该作用域新建顶级列表）；右键【分组节点】→「新建子分组」（该分组下）、「重命名列表」、「删除列表」（级联删除全部后代子分组，确认框说明组内收藏并入默认列表「收藏」不丢数据）；菜单项与文案完全对齐收藏工具窗口 `BookmarksTree` 的分组 CRUD（输入框 `Messages.showInputDialog` + `InputValidator` 名称唯一性校验一致，共享作用域只写自己集合）。操作完成后弹窗不关闭：原地重建弹窗树（组件与监听器复用，按「作用域/分组名」稳定 key 尽量保留展开状态），自动选中新建/重命名后的分组并滚动到位，直接 Enter 即可确认；删除分组会同步刷新背后的收藏工具窗口（收藏并入默认列表走 `BookmarkRefreshHelper` 全量刷新，新建/重命名只刷工具窗口树）；右键操作不改变「记住上次选择」（`lastGroupPerScope` 仍只在确认选择时更新）

### ✅ v1.8.8：原生书签菜单组隐藏修复（PhpStorm 2026.3）

- 用户实测 bug：设置 → 工具 → Favorites 里「隐藏 PhpStorm 原生书签界面」= 勾选（默认）时，
  项目视图右键仍出现原生「书签 ▸」组，展开只有一项「添加收藏 F3」（本插件接管 `ToggleBookmark` 后的委托项）
- 根因（gs-mac 真机 `idea.log` 证据）：平台 263 的动作渲染改走 `AnActionEvent.updateSession`，
  菜单构建时先把每个动作/组的 presentation **重置为可见**，然后只对「自定义了 `update()`」的动作调用 update；
  XML 注册的 `DefaultActionGroup` 没有自定义 update，于是 `templatePresentation.isVisible = false` 完全失效
  （平台还会记录 `Template presentations must not be used directly`）；1.8.4 的「结构清扫」也因为
  `getChildren(null)` 被平台判为非法调用并刷 `SEVERE` 日志，实际并没有把组藏掉
- 修复：新增 `NativeBookmarkVisibilityGroup`（`DefaultActionGroup` 子类）包装原生书签菜单组
  （`popup@ExpandableBookmarkContextMenu` / `EditBookmarksGroup` / `Bookmarks`），
  用 `ActionManager.replaceAction` 替换（平台会把所有父组/`<add-to-group>`/`<reference>` 里的实例一并换掉）；
  包装组在 `update()` 里读设置决定可见性，子项与执行全部委托原生组
- 行号区例外：`popup@BookmarkContextMenu` 是挂在 `EditorGutterPopupMenu` 上的**内联组**，组内就是接管的
  「添加收藏 F3」「添加助记收藏 ⇧F3」，整组隐藏会把两个入口一起干掉（首版真机实测踩到），
  因此改为只包装组内原生残项动作（`AddAnotherBookmark` / `EditBookmark` / `DeleteMnemonicFromBookmark` /
  `ShowTypeBookmarks`）逐个隐藏，接管的两个一级项保留
- 隐藏=开：项目视图右键、编辑器标签页右键、编辑菜单里的原生「书签 ▸」组整组消失；
  行号区接管项「添加收藏 F3」「添加助记收藏 ⇧F3」与插件「收藏 ▸」组不受影响
- 隐藏=关：原生「书签 ▸」与原生项立即恢复、可用（与「收藏（Favorites） ▸」同屏），可反复来回切（幂等）
- 移除 `templatePresentation` 隐藏与 `getChildren(null)` 结构清扫，消除平台告警/错误日志

### ✅ v1.8.9：行号区恢复原生书签 + 「收藏（收藏插件）」子菜单（F11 / ⇧F11 归还原生）

- 行为变化（用户确认接受）：不再接管原生 `ToggleBookmark`（行号区菜单显示「添加书签」，F11；macOS keymap 提示 F3）与
  `ToggleBookmarkWithMnemonic`（「添加助记书签…」，⇧F11；macOS 提示 ⇧F3）。行号区恢复原生书签项，
  `F11` / `⇧F11` 回到 PhpStorm 原生书签行为；插件收藏改用自带键位 `Ctrl+Alt+F11`（添加/移除收藏）与
  `Ctrl+Alt+Shift+F11`（添加/移除助记收藏）
- 新增行号区子菜单：`plugin.xml` 新增组 `Favorites.GutterGroup`（`text="收藏（收藏插件）"`、`popup=true`、
  `add-to-group group-id="EditorGutterPopupMenu" anchor="first"`），子项用 `<reference>` 复用
  `Favorites.AddAnonymousBookmark` / `Favorites.AddMnemonicBookmark`（同一 id / 同一键位，不重复定义）；
  通用组 `Favorites.Group`（项目视图 / 标签页 / 导航栏）保持不变
- 显隐：两个原生 id 从 `NativeBookmarkActionIntegration` 的接管清单移除，加入
  `NativeBookmarkVisibilityPolicy.NATIVE_RESIDUAL_ACTION_IDS`（1.8.8 的逐动作包装机制）——隐藏 = 开时
  行号区只显示「收藏（收藏插件） ▸」，隐藏 = 关时原生书签项与子菜单同屏；键位映射始终指向原生动作 id，
  因此菜单项隐藏不影响 `F11` / `⇧F11` 执行原生书签动作
- 清理：删除只服务「接管快捷键固定作用域」的委托分支与 `isKeyboardShortcutInvocation`（1.8.9 起没有
  带添加语义的接管项）；`applyTo` 启动时裁剪 1.8.8 及以前落盘的过期接管记录，
  `restoreAll` 只回滚仍在接管清单里的 id（不会误恢复这两个已归原生的 id）；其余接管项
  （`Shift+F11` / `Alt+2` / `Ctrl+0-9` / `Ctrl+点击`手势）行为不变
- 真机验证（gs-mac / PhpStorm 2026.3 中文 UI / 1.8.9 安装后，`tests/Peekaboo/evidence/gutter-189-20261203T132600Z/manifest.md`）：
  - 隐藏 = 开：行号区右键**没有任何原生书签项**，只有「收藏（收藏插件） ▸」（置顶）+ 自动换行/外观 等非书签项；
    子菜单「添加收藏 `⌃⌥F11`」「添加助记收藏 `⌃⌥⇧F11`」
  - 隐藏 = 关：原生「添加书签 F3」「添加助记书签… ⇧F3」与「收藏（收藏插件） ▸」同屏；
    子菜单两项显示为「添加收藏（Favorites）」「添加助记收藏（Favorites）」
  - 设置恢复勾选；「添加收藏」查找操作 → 作用域弹窗 → 提示「添加收藏成功 / 已添加收藏（行 22）到「项目收藏/B」」
    并出现行号区书签图标；「添加助记收藏」16/16 PASS（工具窗口 `[6] 12:` 条目、行号区 `[6]` 图标、`Ctrl+6`/点击图标跳转）
  - 平台事实（2026.3 真机）：行号区原生书签入口只有 `ToggleBookmark`（F3）与
    `ToggleBookmarkWithMnemonic`（⇧F3）两项；「编辑书签 / 删除助记符」等原生项并不在行号区菜单里
    （它们属于编辑菜单/收藏树等其它位置的原生动作，仍按开关逐动作隐藏）

## 项目结构

```
src/
├── main/
│   ├── kotlin/
│   │   └── com/
│   │       └── aogg/
│   │           └── favorites/
│   │               ├── FavoritesPlugin.kt      # 插件主类
│   │               ├── action/                  # 动作（添加收藏/助记符/跳转/工具窗口开关等）
│   │               ├── helper/                  # 持久化/gutter 图标/刷新助手
│   │               ├── listener/                # 文件变更与编辑器监听
│   │               ├── model/                   # Bookmark/ListInfo/BookmarkManager
│   │               ├── nativebookmarks/         # 原生书签导入与原生入口隐藏（阶段B）
│   │               ├── rules/                   # 规则匹配执行器（正则/SQL/SSH）、SQL 驱动加载、SSH 配置读取（1.4.0）
│   │               ├── settings/                # 设置页与应用/项目级状态
│   │               └── ui/                      # 工具窗口/树/助记符对话框/弹出列表
│   └── resources/
│       └── META-INF/
│           └── plugin.xml                      # 插件配置
```

## 构建说明

### 方式一：使用 IntelliJ IDEA（推荐）

1. 在 IntelliJ IDEA 中打开项目
2. IDE 会自动下载 Gradle wrapper
3. 在 Gradle 工具窗口中运行 `buildPlugin` 任务
4. 插件包将生成在 `build/distributions/` 目录，并自动同步复制到项目根 `distributions/` 目录

### 方式二：使用命令行

```bash
# Windows
gradlew.bat buildPlugin

# Linux/macOS
./gradlew buildPlugin
```

### 方式三：使用便捷打包脚本 bin/build.sh（推荐）

脚本自动定位 JDK17（JAVA_HOME → PATH → /usr/lib/jvm/java-17*）并执行 Gradle 打包：

```bash
# 默认执行 buildPlugin
bash bin/build.sh

# 先跑单元测试再打包
bash bin/build.sh --test

# 打包前先 clean；其余参数原样透传给 gradlew
bash bin/build.sh --clean
bash bin/build.sh --clean --test
bash bin/build.sh --clean buildPlugin --console=plain
```

构建成功后打印插件 zip 的绝对路径、大小与 sha256。zip 会同步输出到项目根 `distributions/` 目录（`build/distributions/` 仍是 Gradle 原始输出位置，CI 发布继续使用它）。

## 安装插件

1. 构建完成后，在项目根 `distributions/`（或 `build/distributions/`）目录找到生成的 zip 文件
2. 在 PhpStorm 中：`File` -> `Settings` -> `Plugins` -> `Install Plugin from Disk`
3. 选择生成的 zip 文件进行安装
4. 重启 PhpStorm

## 技术栈

- **语言**：Kotlin + JDK17
- **平台**：IntelliJ Platform SDK
- **目标IDE**：PhpStorm 2023.3+（build 233 ~ 262.*）
- **构建工具**：Gradle

## 开发计划

详见 [docs/v2-design.md](docs/v2-design.md) 与 [docs/favorites-plugin-implementation-plan.md](docs/favorites-plugin-implementation-plan.md)

## 作者

- 作者：aogg
- 官网：https://github.com/aogg

## 许可证

待定
