"""Render the completed worker's output without dispatching another memory action."""
from html import unescape
import re

from memory_results import BLUE, GREEN, RED, _amount, describe


BD = re.compile(r'^bd_stat:[ \t]+(\d+)[ \t]+(\d+)[ \t]+(\d+)[ \t]+->[ \t]+(\d+)[ \t]+(\d+)[ \t]+(\d+)[ \t]*$', re.M)
BUDGET = re.compile(r'^zram writeback exhausted its verified pass budget: (\d+) MiB written$', re.M)
EIO = 'writeback: [Errno 5] Input/output error'


def terminal_report(action, before, after, output, outcome, *, oneline, color, quota=None):
    def style(value, code):
        return f'\033[{code}m{value}\033[0m' if color else str(value)

    def delta(value):
        if value == 0:
            return 'unchanged'
        return style(('−' if value < 0 else '+') + _amount(abs(value)), '32' if value < 0 else '31')

    def painted(match):
        return style(match[2], {BLUE:'36', GREEN:'32', RED:'31'}[match[1]])

    title, body = describe(action, before, after, output, outcome)
    lines = []
    def row(label, value):
        if oneline:
            lines.append(label + ' ' + value)
        else:
            lines.append('  ' + style(f'{label:<19}', '2') + ' ' + value)

    clean = re.sub(r'\x1b\[[0-?]*[ -/]*[@-~]', '', output or '')
    counters = BD.findall(clean) if action.startswith('writeback-') else []
    confirmed_limit = False
    if len(counters) == 1:
        used0, reads0, writes0, used1, reads1, writes1 = map(int, counters[0])
        pages = writes1 - writes0
        budgets = BUDGET.findall(clean)
        markers = re.findall(r'^cryod_written_kb=(\d+)$', clean, re.M)
        confirmed_limit = (outcome == 'completed' and len(budgets) == 1 and pages > 0
                           and pages * 4096 == int(budgets[0]) * 1024**2
                           and (not markers or markers == [str(pages * 4)])
                           and clean.splitlines().count(EIO) <= 1)
        if pages >= 0:
            row('Written to backing', style(_amount(pages * 4096), '1;97') +
                ('' if oneline else '  ' + style(f'{pages:,} × 4 KiB', '2')))
        if not oneline:
            row('On backing device', _amount(used0 * 4096) + ' → ' + _amount(used1 * 4096))
            if reads1 > reads0:
                row('Read back', _amount((reads1 - reads0) * 4096))
        if 'zram_used' in before and 'zram_used' in after:
            row('System ZRAM in use', delta(after['zram_used'] - before['zram_used']))
        if confirmed_limit:
            row('Pass limit', style(_amount(pages * 4096) + ' reached', '36'))
        if not oneline and quota:
            used, total = quota
            pct = used * 100 // total
            filled = min(20, pct // 5)
            bar = style('█' * filled, '32' if pct < 60 else '33' if pct < 90 else '31') + style('░' * (20-filled), '2')
            row('Quota used now', f'{bar}  {pct}%  {_amount(used * 4096)} / {_amount(total * 4096)}')
    else:
        compressed = re.search(r'^compressed/allocated bytes:\s*(\d+) (\d+)\s*->\s*(\d+) (\d+)', clean, re.M)
        if action=='recompress-run' and compressed and not oneline:
            comp0, ram0, comp1, ram1 = map(int, compressed.groups())
            for label, a, b in [('Compressed', comp0, comp1), ('Allocated RAM', ram0, ram1)]:
                row(label, f'{_amount(a)} → {_amount(b)}   {delta(b-a)}')
        else:
            for line in body.splitlines():
                # Markup comes from describe(), which escapes helper-provided text.
                text = re.sub(r'<font color="(#[0-9a-f]{6})">([^<]*)</font>', painted, line)
                lines.append(('' if oneline else '  ') + unescape(text))

    # Show the original diagnostic unless the helper confirmed this exact
    # bounded pass with its exit and both sides of the device write counter.
    for line in clean.splitlines():
        if line == EIO and confirmed_limit:
            continue
        warning = line.removeprefix('memory-tool: WARNING: ')
        if warning != line:
            if not oneline:
                row('Warning', style(warning, '33'))
        elif '[Errno ' in line or (outcome == 'failed' and line.strip() and line not in body):
            lines.append(('' if oneline else '  ') + style(line, '31'))
    if oneline:
        return ' · '.join([title, *lines])
    return '\n' + style('▸ ' + title, '1;36') + '\n\n' + '\n'.join(lines)
