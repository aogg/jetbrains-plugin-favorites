#!/usr/bin/env bash
# lib/xml.sh —— Favorites 持久化 XML 的解析与断言（python3 + xml.etree）
# 说明：
#   - 禁止用 grep 解析 XML（属性顺序/转义会误判），一律 python3 解析；
#   - 兼容 IntelliJ 两种序列化形态：`<option name="x"><list>…</list></option>` 与扁平重复元素；
#   - 语义比较忽略 createdTime（写入时间会变），列表顺序是拖动排序断言的核心依据。

# 已确认的持久化位置（PLAN 附录 A.1）
xml_path() {
    case "$1" in
        project) printf '%s' "$PROJ_XML" ;;
        rules) printf '%s' "$PROJ_RULES_XML" ;;
        global) printf '%s' "$GLOBAL_XML" ;;
        shared) printf '%s' "$SHARED_XML" ;;
        refs) printf '%s' "$SHARED_REFS_XML" ;;
        srcproject) printf '%s' "$SRC_PROJ/.idea/favorites.xml" ;;
        *) return 2 ;;
    esac
}

# ////////////////  python 解析器  start  //////////////////
# 子命令：info / count / lists / entries / sha / norm / cmp / validate / attr
xml_py() {
    python3 - "$@" <<'PY'
import hashlib
import json
import sys
import xml.etree.ElementTree as ET

CMD = sys.argv[1] if len(sys.argv) > 1 else 'help'


def parse(path):
    """解析 XML，返回根元素（失败抛异常）"""
    return ET.parse(path).getroot()


def has_bookmark_attrs(attrs):
    """判断节点字段是否描述一条收藏（filePath/type 为特征字段）"""
    return 'filePath' in attrs or 'type' in attrs


def bean_fields(node):
    """把 bean 节点归一成字段字典，兼容两种序列化形态：

    A) 属性式（旧脚本的假设，实际**不是** IntelliJ XmlSerializer 的输出）：
         <BookmarkData id="x" type="LINE" filePath="a.php" .../>
    B) 子 option 式（**实测真实格式**，2026-12-02 用 IDE 自带 JBR 跑
       com.intellij.util.xmlb.XmlSerializer 序列化同类 State 得到）：
         <BookmarkData>
           <option name="id" value="x"/>
           <option name="type" value="LINE"/>
           ...
         </BookmarkData>

    用属性式写 seed 不会报错但字段全空，插件读出来是 type=""，
    启动时抛 `No enum constant com.aogg.favorites.model.BookmarkType.`，
    收藏/列表全部丢失（树只剩四个空根节点）。所以解析与 seed 都必须按 B 写。
    """
    d = dict(node.attrib)
    for c in list(node):
        if c.tag == 'option' and c.get('name') is not None:
            d[c.get('name')] = c.get('value', '')
    return d


def collect(root):
    """把 XML 归一化成 {anonymous, mnemonic, lists} 三类记录"""
    out = {
        'root': root.tag,
        'component': root.get('name') or '',
        'anonymous': [],
        'mnemonic': [],
        'lists': [],
    }

    def rec_entry(node, ctx, map_key):
        a = bean_fields(node)
        out[ctx].append({
            'key': map_key or a.get('key') or '',
            'id': a.get('id') or '',
            'type': a.get('type') or '',
            'filePath': a.get('filePath') or '',
            'lineNumber': a.get('lineNumber') or '',
            'mnemonic': a.get('mnemonic') or map_key or '',
            'description': a.get('description') or '',
            'listName': a.get('listName') or '',
            'createdTime': a.get('createdTime') or '',
        })

    def rec(node, ctx, map_key):
        tag = node.tag
        cname = tag if tag != 'option' else (node.get('name') or '')
        # 容器：收藏匿名列表
        if cname == 'anonymousBookmarks':
            if has_bookmark_attrs(bean_fields(node)):
                rec_entry(node, 'anonymous', None)
                return
            for c in list(node):
                rec(c, 'anonymous', None)
            return
        # 容器：助记符映射
        if cname == 'mnemonicBookmarks':
            if has_bookmark_attrs(bean_fields(node)):
                rec_entry(node, 'mnemonic', node.get('key'))
                return
            for c in list(node):
                rec(c, 'mnemonic', None)
            return
        # 容器：列表元信息
        if cname == 'lists':
            # <option name="lists"> 是容器（本身也带 name 属性，不能当成一条列表记录），必须继续下钻
            f = bean_fields(node)
            if tag != 'option' and f.get('name') is not None:
                out['lists'].append({
                    'name': f.get('name') or '',
                    'sortType': f.get('sortType') or '',
                    'id': f.get('id') or '',
                    'parentId': f.get('parentId') or '',
                })
                return
            for c in list(node):
                rec(c, 'lists', None)
            return
        # 纯包装层
        if tag in ('list', 'map') and ctx:
            for c in list(node):
                rec(c, ctx, map_key)
            return
        # 映射条目：<entry key="3"><value …/></entry>
        if tag == 'entry' and ctx == 'mnemonic':
            key = node.get('key')
            if has_bookmark_attrs(bean_fields(node)):
                rec_entry(node, 'mnemonic', key)
            for c in list(node):
                rec(c, 'mnemonic', key)
            return
        # 列表记录（ListData / 扁平 lists 子项）
        if ctx == 'lists':
            f = bean_fields(node)
            if tag != 'option' and f.get('name') is not None:
                out['lists'].append({
                    'name': f.get('name') or '',
                    'sortType': f.get('sortType') or '',
                    'id': f.get('id') or '',
                    'parentId': f.get('parentId') or '',
                })
                return
            for c in list(node):
                rec(c, 'lists', None)
            return
        # 收藏条目（BookmarkData / value / 扁平 anonymousBookmarks）
        if ctx in ('anonymous', 'mnemonic') and tag != 'option' and has_bookmark_attrs(bean_fields(node)):
            rec_entry(node, ctx, map_key)
            return
        for c in list(node):
            rec(c, ctx, map_key)

    rec(root, None, None)
    return out


def norm(path):
    """语义归一化：忽略 createdTime"""
    c = collect(parse(path))
    def strip(e):
        d = dict(e)
        d.pop('createdTime', None)
        return d
    return {
        'component': c['component'],
        'anonymous': [strip(e) for e in c['anonymous']],
        'mnemonic': [strip(e) for e in sorted(c['mnemonic'], key=lambda x: str(x.get('key')))],
        'lists': [dict(l) for l in c['lists']],
    }


if CMD == 'info':
    path = sys.argv[2]
    try:
        root = parse(path)
    except Exception as exc:  # 解析失败也要给证据
        print(json.dumps({'exists': True, 'parse_ok': False, 'error': str(exc)}, ensure_ascii=False))
        print('PARSE_ERROR', file=sys.stderr)
        sys.exit(3)
    c = collect(root)
    print(json.dumps({
        'exists': True,
        'parse_ok': True,
        'root': c['root'],
        'component': c['component'],
        'anonymous_count': len(c['anonymous']),
        'mnemonic_count': len(c['mnemonic']),
        'bookmark_count': len(c['anonymous']) + len(c['mnemonic']),
        'list_count': len(c['lists']),
    }, ensure_ascii=False))
    sys.exit(0)

if CMD == 'count':
    c = collect(parse(sys.argv[2]))
    print(len(c['anonymous']) + len(c['mnemonic']))
    sys.exit(0)

if CMD == 'lists':
    c = collect(parse(sys.argv[2]))
    for i, l in enumerate(c['lists']):
        print('%d\t%s\t%s\t%s\t%s' % (i, l['name'], l['sortType'], l['id'], l['parentId']))
    sys.exit(0)

if CMD == 'entries':
    c = collect(parse(sys.argv[2]))
    for i, e in enumerate(c['anonymous']):
        print('A%d\tanonymous\t%s\t%s\t%s\t%s\t%s\t%s\t%s' % (
            i, e['key'], e['type'], e['filePath'], e['lineNumber'], e['mnemonic'], e['listName'], e['description']))
    for i, e in enumerate(c['mnemonic']):
        print('M%d\tmnemonic\t%s\t%s\t%s\t%s\t%s\t%s\t%s' % (
            i, e['key'], e['type'], e['filePath'], e['lineNumber'], e['mnemonic'], e['listName'], e['description']))
    sys.exit(0)

if CMD == 'sha':
    with open(sys.argv[2], 'rb') as fh:
        print(hashlib.sha256(fh.read()).hexdigest())
    sys.exit(0)

if CMD == 'norm':
    print(json.dumps(norm(sys.argv[2]), ensure_ascii=False, indent=1, sort_keys=True))
    sys.exit(0)

if CMD == 'cmp':
    a, b = sys.argv[2], sys.argv[3]
    try:
        na, nb = norm(a), norm(b)
    except Exception as exc:
        print('PARSE_ERROR: %s' % exc)
        sys.exit(3)
    if na == nb:
        print('EQUAL')
        sys.exit(0)
    # 精简差异输出（只报哪一段不同）
    for key in ('component', 'anonymous', 'mnemonic', 'lists'):
        if na.get(key) != nb.get(key):
            print('DIFF %s:\n  A=%s\n  B=%s' % (
                key,
                json.dumps(na.get(key), ensure_ascii=False)[:800],
                json.dumps(nb.get(key), ensure_ascii=False)[:800]))
    sys.exit(1)

if CMD == 'validate':
    try:
        parse(sys.argv[2])
    except Exception as exc:
        print('PARSE_ERROR: %s' % exc)
        sys.exit(3)
    print('OK')
    sys.exit(0)

if CMD == 'attr':
    path, attr = sys.argv[2], sys.argv[3]
    for el in parse(path).iter():
        if attr in el.attrib:
            print(el.attrib[attr])
    sys.exit(0)

print('unknown xml_py command: %s' % CMD, file=sys.stderr)
sys.exit(2)
PY
}
# ////////////////  python 解析器  end  //////////////////


# ////////////////  查询  start  //////////////////

# 文件是否存在（1=不存在）
xml_exists() {
    [ -f "$1" ]
}

# 文件 sha256（不存在返回空）
xml_sha() {
    [ -f "$1" ] || return 1
    xml_py sha "$1"
}

# 结构摘要（JSON 一行）
xml_info() {
    [ -f "$1" ] || { printf '%s' '{"exists": false}'; return 1; }
    xml_py info "$1"
}

# 收藏总数（匿名 + 助记）
xml_count() {
    xml_py count "$1"
}

# 列表元信息：`序号 name sortType id parentId`
xml_lists() {
    xml_py lists "$1"
}

# 列表顺序（仅名称，逗号分隔，拖动排序断言用）
xml_list_order() {
    xml_py lists "$1" | cut -f2 | paste -sd ',' - 2>/dev/null || true
}

# 全部收藏条目
xml_entries() {
    xml_py entries "$1"
}

# 语义归一化 JSON 落盘
xml_norm() {
    xml_py norm "$1" >"$2" 2>&1
}

# 语义比较：0=相等，1=不同，3=解析失败
xml_cmp() {
    xml_py cmp "$1" "$2"
}

# 解析是否合法（0=合法）
xml_validate() {
    xml_py validate "$1" >/dev/null 2>&1
}

# 取某个属性的全部值（例如全部 parentId）
xml_attr_values() {
    xml_py attr "$1" "$2"
}

# 列表名称集合（用于断言某分组存在）
xml_has_list() {
    local path="$1"
    local name="$2"
    xml_lists "$path" 2>/dev/null | cut -f2 | grep -Fxq "$name"
}

# 某条收藏的字段值（按 filePath 匹配，输出第一个匹配行的整行）
xml_find_entry() {
    local path="$1"
    local file_path="$2"
    xml_entries "$path" 2>/dev/null | grep -F "$file_path" | head -n 1
}

# ////////////////  查询  end  //////////////////


# ////////////////  断言  start  //////////////////

# 断言文件存在
xml_assert_exists() {
    local path="$1"
    local name="$2"
    if [ -f "$path" ]; then
        assert_pass "$name" "文件存在: $path"
        return 0
    fi
    assert_fail "$name" "文件不存在: $path"
    return 1
}

# 断言收藏条数
xml_assert_count() {
    local path="$1"
    local expected="$2"
    local name="$3"
    local actual
    if [ ! -f "$path" ]; then
        assert_fail "$name" "文件不存在，无法计数: $path"
        return 1
    fi
    actual="$(xml_count "$path" 2>/dev/null)"
    if [ "$actual" = "$expected" ]; then
        assert_pass "$name" "count=$actual"
        return 0
    fi
    assert_fail "$name" "期望 count=${expected}，实际 count=$actual"
    return 1
}

# 断言列表顺序（参数为逗号分隔的期望名称）
xml_assert_list_order() {
    local path="$1"
    local expected="$2"
    local name="$3"
    local actual
    if [ ! -f "$path" ]; then
        assert_fail "$name" "文件不存在: $path"
        return 1
    fi
    actual="$(xml_list_order "$path")"
    if [ "$actual" = "$expected" ]; then
        assert_pass "$name" "顺序=$actual"
        return 0
    fi
    assert_fail "$name" "期望顺序=${expected}，实际顺序=$actual"
    return 1
}

# 断言两份 XML 语义相等（忽略 createdTime）
xml_assert_semantic_equal() {
    local before="$1"
    local after="$2"
    local name="$3"
    local out rc
    if [ ! -f "$before" ] || [ ! -f "$after" ]; then
        assert_fail "$name" "缺少比较文件 before=$before after=$after"
        return 1
    fi
    out="$(xml_cmp "$before" "$after" 2>&1)"
    rc=$?
    if [ "$rc" -eq 0 ]; then
        assert_pass "$name" "语义一致"
        return 0
    fi
    assert_fail "$name" "语义不一致: $out"
    return 1
}

# ////////////////  断言  end  //////////////////

# 轮询等待收藏条数变成期望值（IDE 落盘有延迟）
# 用法：xml_wait_count <路径> <期望条数> [超时秒]
xml_wait_count() {
    local path="$1"
    local expected="$2"
    local tmo="${3:-$T_XML}"
    local i=0 cnt
    while [ "$i" -lt $((tmo * 2)) ]; do
        if [ -f "$path" ]; then
            cnt="$(xml_count "$path" 2>/dev/null || echo -1)"
            if [ "$cnt" = "$expected" ]; then
                return 0
            fi
        fi
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}

# 轮询等待 XML 中出现指定固定字符串
# 用法：xml_wait_contains <路径> <固定字符串> [超时秒]
xml_wait_contains() {
    local path="$1"
    local needle="$2"
    local tmo="${3:-$T_XML}"
    local i=0
    while [ "$i" -lt $((tmo * 2)) ]; do
        if [ -f "$path" ] && grep -Fq -- "$needle" "$path" 2>/dev/null; then
            return 0
        fi
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}
