"""Static documentation checks. This does not run Godot or validate balance."""
from pathlib import Path
from collections import Counter, deque
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parents[3]
DOCS = ROOT / '_bmad-output/planning-artifacts/demo档案'
OUT = Path(__file__).resolve().parent
checks = []
errors = []

def record(name, ok, detail):
    checks.append({'name': name, 'passed': bool(ok), 'detail': detail})
    if not ok:
        errors.append(name)

files = sorted(DOCS.rglob('*.md'))
texts = {p.relative_to(DOCS).as_posix(): p.read_text(encoding='utf-8-sig') for p in files}
missing = []
duplicates = []
tables = []
for name, text in texts.items():
    p = DOCS / name
    record('frontmatter/' + name, text.startswith('---\n') and '\n---\n' in text[4:], '文档元信息边界')
    record('encoding/' + name, '\ufffd' not in text and '\x00' not in text, '无替换字符或NUL')
    for match in re.finditer(r'\[[^\]]*\]\(([^\n]*?)\)', text):
        target = match.group(1).split('#')[0]
        if target.startswith(('https:', 'http:', 'mailto:')) or not target:
            continue
        if not (p.parent / target).exists():
            missing.append([name, target])
    headings = [line for line in text.splitlines() if line.startswith('## ')]
    duplicates.extend([name, h] for h, n in Counter(headings).items() if n > 1)
    width = None
    for n, line in enumerate(text.splitlines(), 1):
        if not line.startswith('|'):
            width = None
            continue
        columns = len(re.split(r'(?<!\\)\|', line)) - 2
        if width is None:
            width = columns
        elif columns != width:
            tables.append([name, n, width, columns])
record('links', not missing, missing)
record('duplicate_h2', not duplicates, duplicates)
record('table_columns', not tables, tables)

characters = texts['01-玩法系统/角色成长与队伍系统案.md']
character_rows = [l for l in characters.splitlines() if l.startswith('| `char.')]
record('character_count', len(character_rows) == 5, len(character_rows))
for row in character_rows:
    cells = row.split('|')
    values = [int(v) for v in cells[3].strip().split(' / ')]
    record('stats/' + cells[1].strip(), len(values) == 6 and sum(values) == 48 and min(values) >= 4 and max(values) <= 12, values)
record('growth_base_80', '六项属性基础成长概率均为 80%' in characters, '80% + 职业百分点')
record('growth_100', '主属性为 100%' in characters and '次属性为 90%' in characters, '主属性100、次属性90、负修正70、其余80')
record('injury_caps', all(t in characters for t in ['0.80', '0.50', 'max(1, floor(基础最大生命值 × 伤病倍率))']), '健康1，轻伤0.8，重伤0.5')
record('end_restore_scope', all(t in characters for t in ['全体已入会冒险者', '团灭待选择', '委托三', '同样适用于免费派遣']), '全体/失败/取消重试/派遣范围明确')

potion = texts['01-玩法系统/战棋战斗系统案.md']
record('potion_unlimited', '没有单角色每回合、每战或每委托使用次数限制' in potion, '保留每次1AP与库存约束')
record('stale_potion_limit', not any('每名角色每自身回合最多使用一次' in s for s in texts.values()), '移除原审阅稿药剂限制')
record('review_migrated', not (DOCS / '05-开发待办/设计案（审阅稿）.md').exists() and (DOCS / '05-开发待办/设计落地索引.md').exists(), '完整方案已分入责任案')

# Read coordinate data from Markdown and check simple static reachability.
level = texts['01-玩法系统/关卡与遭遇设计案.md']
coordinate = re.compile(r'\((\d+),(\d+)\)')
map_rows = [l for l in level.splitlines() if l.startswith('| `encounter.')]
record('encounter_count', len(map_rows) == 10, len(map_rows))
wall_headers = level.index('### 棋盘阻挡与完整部署')
wall_lines = level[wall_headers:].split('### 节点连接')[0].splitlines()
wall_table = {}
for line in wall_lines:
    if line.startswith('|') and not line.startswith(('| 地图', '| ---')):
        cells = line.split('|')
        wall_table[cells[1].strip()] = {tuple(map(int, m)) for m in coordinate.findall(cells[2])}
lookup = {
    'opening': '初遇', 'shelter': '石棚', 'ritual': '仪式', 'guard': '目标守卫',
    'breakout': '正面突围', 'detour_normal': '两种绕行', 'detour_critical': '两种绕行',
    'elimination': '前置歼灭', 'elite': '指定精英', 'final': '最终战',
}
for row in map_rows:
    cells = row.split('|')
    encounter = cells[1].strip(' `')
    key = encounter.rsplit('.', 1)[1]
    blocked = wall_table[lookup[key]]
    player_positions = [tuple(map(int, m)) for m in coordinate.findall(cells[2])]
    enemy_positions = [tuple(map(int, m)) for m in coordinate.findall(cells[3])]
    all_positions = player_positions + enemy_positions
    record('bounds/' + encounter, all(0 <= x < 12 and 0 <= y < 10 for x, y in all_positions + list(blocked)), all_positions)
    record('blocked_deployment/' + encounter, not (set(all_positions) & blocked), sorted(set(all_positions) & blocked))
    record('distinct_deployment/' + encounter, len(all_positions) == len(set(all_positions)), all_positions)
    seen = {player_positions[0]}
    queue = deque(seen)
    while queue:
        x, y = queue.popleft()
        for p in [(x, y-1), (x+1, y), (x, y+1), (x-1, y)]:
            if 0 <= p[0] < 12 and 0 <= p[1] < 10 and p not in blocked and p not in seen:
                seen.add(p)
                queue.append(p)
    record('static_connectivity/' + encounter, all(p in seen for p in all_positions), len(seen))
    if key == 'breakout':
        record('exit_reachable', (0, 4) in seen and (1, 4) in seen, '仅检查静态墙格，不模拟敌人和撤离命令')
    if key == 'final':
        record('device_neighbors', all(p in seen for p in [(4,4),(6,4),(5,3),(5,5)]), '四邻操作格静态可达')
    if key == 'ritual':
        record('cage_neighbors', all(p in seen for p in [(7,4),(9,4),(8,3),(8,5)]), '不考虑当前Boss占格的几何连通')

plan = texts['00-总案/制作范围与交付计划案.md']
start = plan.index('## Demo 流程与时间预算')
end = plan.index('## Demo 范围', start)
budgets = [int(m) for m in re.findall(r'^\|[^|]+\|\s*(\d+) 分钟\s*\|', plan[start:end], re.M)]
record('duration_150', len(budgets) == 8 and sum(budgets) == 150, budgets)

test = texts['04-数值与验收/测试、验收与试玩案.md']
new = test[test.index('## 当前设计基线新增验收'):]
cases = [l.split('|')[1:4] for l in new.splitlines() if re.match(r'^\| [A-Z][A-Z0-9-]+ \| P[01] \|', l)]
case_ids = [r[0].strip() for r in cases]
record('new_cases_29', len(cases) == 29, len(cases))
record('case_ids_unique', len(case_ids) == len(set(case_ids)), case_ids)
record('case_priority_counts', sum(c[1].strip() == 'P0' for c in cases) == 15 and sum(c[1].strip() == 'P1' for c in cases) == 14, 'P0 15，P1 14')

report = {
    'scope': '文档静态验证，不运行Godot、不执行玩法回归、不证明平衡或玩家体验',
    'documents': len(files), 'checks': len(checks), 'passed': len(checks) - len(errors),
    'failed': errors, 'details': checks,
    'sha256': {name: hashlib.sha256((DOCS/name).read_bytes()).hexdigest() for name in texts},
}
(OUT/'results.json').write_text(json.dumps(report, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
print(json.dumps({k:v for k,v in report.items() if k not in ['details','sha256']},ensure_ascii=False,indent=2))
raise SystemExit(bool(errors))
