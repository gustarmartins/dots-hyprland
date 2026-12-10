"""Summarise kernel readbacks for a Memory Tools completion notification."""
from html import escape
import os
from pathlib import Path
import re
from typing import NamedTuple

ZRAM = Path('/sys/block/zram0')
DRM = Path('/sys/class/drm')
PROC = Path('/proc')
GREEN, RED, BLUE = '#36aa70', '#e45760', '#5799cf'
SIZE = r'(\d+(?:\.\d+)?)\s*(B|KiB|MiB|GiB|TiB)'
UNITS = ('B', 'KiB', 'MiB', 'GiB', 'TiB')
BUDGET = re.compile(r'^zram writeback exhausted its verified pass budget: (\d+) MiB written$', re.M)
EIO = 'writeback: [Errno 5] Input/output error'
TITLES = {
    'compact-memory': 'RAM compaction', 'compact-zram': 'ZRAM compaction',
    'drop-caches': 'Drop caches', 'recompress-run': 'Recompression', 'recompress-cycle': 'Recompression tier',
    'gpu-evict': 'VRAM eviction', 'gpu-report': 'GPU memory',
    'writeback-quota-reset': 'Writeback allowance',
}


def _read(path):
    try:
        return path.read_text().strip()
    except OSError:
        return ''


def _numbers(path):
    words = _read(path).split()
    return [int(word) for word in words] if all(word.isdecimal() for word in words) else []


def snapshot(action):
    """Read only counters relevant to this action. Missing counters stay absent."""
    data = {}
    if action in ('recompress-run', 'compact-zram') or (action.startswith('writeback-') and action != 'writeback-quota-reset'):
        mm = _numbers(ZRAM / 'mm_stat')
        if len(mm) > 2:
            data['zram_used'] = mm[2]
        if action == 'compact-zram' and len(mm) > 6:
            data['pages_compacted'] = mm[6]
        if action.startswith('writeback-'):
            bd = _numbers(ZRAM / 'bd_stat')
            if len(bd) >= 3:
                data['written'] = bd[2] * 4096  # bd_stat uses 4 KiB units on every architecture.
    elif action.startswith('gpu-'):
        cards = sorted(card for card in DRM.glob('card*') if re.fullmatch(r'card\d+', card.name))
        for card in cards:
            dev = card / 'device'
            if _read(dev / 'vendor') != '0x1002' or not (dev / 'gpu_busy_percent').is_file():
                continue
            data['card'] = str(dev.resolve())
            for key in ('used', 'total'):
                values = _numbers(dev / ('mem_info_vram_' + key))
                if values:
                    data['vram_' + key] = values[0]
            break
    elif action == 'drop-caches':
        mem = dict(re.findall(r'^(MemAvailable|Cached|SReclaimable):\s+(\d+) kB$', _read(PROC / 'meminfo'), re.M))
        if 'MemAvailable' in mem:
            data['available'] = int(mem['MemAvailable']) * 1024
        if 'Cached' in mem and 'SReclaimable' in mem:
            data['cached'] = (int(mem['Cached']) + int(mem['SReclaimable'])) * 1024
    elif action == 'compact-memory':
        # Count 2 MiB contiguous chunks available by splitting larger free blocks.
        page = os.sysconf('SC_PAGE_SIZE')
        if page <= 2**21 and 2**21 % page == 0:
            order = (2**21 // page).bit_length() - 1
            rows = re.findall(r'^Node\s+\d+,\s+zone\s+\S+\s+([\d \t]+)$', _read(PROC / 'buddyinfo'), re.M)
            if rows:
                data['chunks'] = sum(int(n) << i for row in rows for i, n in enumerate(row.split()[order:]))
    return data


def _amount(n):
    n = abs(n)
    for unit in UNITS:
        if n < 1024 or unit == UNITS[-1]:
            return f'{n:.1f}'.removesuffix('.0') + ' ' + unit
        n /= 1024


def _color(text, color):
    return f'<font color="{color}">{escape(text)}</font>'


def _change(label, diff, higher_better, fmt=_amount):
    if diff == 0:
        return f'{label} unchanged'
    sign = '+' if diff > 0 else '−'
    color = GREEN if (diff > 0) == higher_better else RED
    return f'{label} {_color(sign + fmt(abs(diff)), color)}'


def _diff(before, after, key):
    if isinstance(before.get(key), int) and isinstance(after.get(key), int):
        return after[key] - before[key]
    return None


class WriteCounts(NamedTuple):
    counters: tuple
    written: int | None
    problem: str


def write_counts(out):
    """Verify a single pair of device counters and any helper byte marker together."""
    lines = [line.strip() for line in out.splitlines()]
    raw = [line for line in lines if line.startswith('bd_stat:')]
    markers = [line for line in lines if line.startswith('cryod_written_kb=')]
    if len(raw) > 1 or len(markers) > 1:
        return WriteCounts((), None, 'Multiple helper write counters. Amount unconfirmed.')
    counters = ()
    written = None
    if raw:
        match = re.fullmatch(r'bd_stat:\s+(\d+)\s+(\d+)\s+(\d+)\s*->\s*(\d+)\s+(\d+)\s+(\d+)', raw[0])
        if not match:
            return WriteCounts((), None, 'Incomplete backing-device counters.')
        counters = tuple(map(int, match.groups()))
        if counters[5] < counters[2] or counters[4] < counters[1]:
            return WriteCounts((), None, 'Backing-device counters reset during the request.')
        written = (counters[5] - counters[2]) * 4096
    if markers:
        match = re.fullmatch(r'cryod_written_kb=(\d+)', markers[0])
        if not match:
            return WriteCounts((), None, 'Invalid helper write count.')
        marker = int(match[1]) * 1024
        if written is not None and written != marker:
            return WriteCounts((), None, 'Helper write counters disagree.')
        written = marker
    return WriteCounts(counters, written, '')


def reached_pass_limit(counts, output, outcome):
    budgets = BUDGET.findall(output)
    return (outcome == 'completed' and bool(counts.counters) and len(budgets) == 1
            and counts.written > 0 and counts.written == int(budgets[0]) * 1024**2
            and output.splitlines().count(EIO) <= 1)


def _readback(action, before, after, out):
    """Use the closest helper brackets first. Their device counters still include concurrent use."""
    lines = []
    if (action.startswith('writeback-') or action == 'recompress-run') and 'No eligible pages:' in out:
        reason = next(line.partition('No eligible pages:')[2].strip() for line in out.splitlines() if 'No eligible pages:' in line)
        return ['No pages reached the idle age.' + (' ' + escape(reason[:160]) if reason else '')]
    if action == 'writeback-quota-reset':
        cap = re.search(r'(\d+) MiB available', out)
        if cap:
            lines.append('New allowance ' + _color(_amount(int(cap[1]) * 2**20), BLUE))
        elif 'reset' in out.lower() and 'baseline' in out.lower():
            lines.append('A new accounting window is open.')
    elif action.startswith('writeback-'):
        counts = write_counts(out)
        formatted = re.search(r'(?im)^\s*wrote to NVMe\s+' + SIZE, out)
        label = 'Disk writes'
        if counts.problem:
            written = None
            lines.append(counts.problem)
        elif counts.written is not None:
            written = counts.written
        elif formatted:
            written = float(formatted[1]) * 1024 ** UNITS.index(formatted[2])
        else:
            written = _diff(before, after, 'written')
            label = 'Device-wide writes during request'
        if written is not None and written >= 0:
            lines.append(label + ' ' + _color(_amount(written), BLUE))
        change = _diff(before, after, 'zram_used')
        if change is not None:
            lines.append(_change('ZRAM in use', change, False))
    elif action == 'recompress-run':
        raw = re.search(r'compressed/allocated bytes:\s*\d+ (\d+)\s*->\s*\d+ (\d+)', out)
        result = re.search(r'ZRAM RAM (decrease|increase):\s*' + SIZE, out)
        delta = _diff(before, after, 'zram_used')
        if raw:
            delta = int(raw[2]) - int(raw[1])
        elif result:
            delta = float(result[2]) * 1024 ** UNITS.index(result[3]) * (-1 if result[1] == 'decrease' else 1)
        if delta is not None:
            lines.append(_change('ZRAM in use', delta, False))
    elif action == 'recompress-cycle':
        tier = re.search(r'\btier([123])\b', out)
        if tier:
            lines.append('Selected tier ' + tier[1])
    elif action == 'drop-caches':
        available = re.findall(r'\bMemAvailable:=?(\d+)KiB', out)
        delta = _diff(before, after, 'available')
        if len(available) == 2:
            delta = (int(available[-1]) - int(available[0])) * 1024
        if delta is not None:
            lines.append(_change('Available RAM', delta, True))
        cache_delta = _diff(before, after, 'cached')
        if cache_delta is not None:
            lines.append(_change('Cache + reclaimable slab', cache_delta, False) if cache_delta else 'Cache + reclaimable slab unchanged')
    elif action == 'compact-memory':
        delta = _diff(before, after, 'chunks')
        if delta is not None:
            lines.append(_change('Free 2 MiB chunks', delta, True, lambda n: f'{n:,}'))
    elif action == 'compact-zram':
        receipt = re.search(r'zram0 RAM:[^\n]*?allocator freed ([\d,]+) pages', out)
        pages = int(receipt[1].replace(',', '')) if receipt else _diff(before, after, 'pages_compacted')
        if pages is not None and pages >= 0:
            lines.append('Allocator released ' + _color(_amount(pages * os.sysconf('SC_PAGE_SIZE')), GREEN if pages else BLUE))
        delta = _diff(before, after, 'zram_used')
        if delta is not None:
            lines.append(_change('ZRAM in use', delta, False))
    elif action == 'gpu-report':
        used, total = after.get('vram_used'), after.get('vram_total')
        if used is not None:
            lines.append('VRAM in use ' + _color(_amount(used), BLUE) + (' / ' + _amount(total) if total else ''))
    elif action == 'gpu-evict' and before.get('card') and before['card'] == after.get('card'):
        used = re.search(r'used before: (\d+) / \d+ bytes', out)
        delta = _diff(before, after, 'vram_used')
        if used and 'vram_used' in after:
            delta = after['vram_used'] - int(used[1])
        if delta is not None:
            lines.append(_change('VRAM in use', delta, False))
    return lines


def describe(action, before, after, output, outcome):
    """Return a plain title and escaped Qt-styled body for the actual terminal outcome."""
    if isinstance(output, bytes):
        output = output.decode(errors='replace')
    out = re.sub(r'\x1b\[[0-?]*[ -/]*[@-~]', '', output or '')
    if action.startswith('writeback-') and action != 'writeback-quota-reset':
        title = 'Writeback · ' + action.removeprefix('writeback-')
    else:
        title = TITLES.get(action, 'Memory action')
    if outcome == 'failed':
        title += ' failed'
    elif outcome == 'cancelled':
        title += ' cancelled'
    readings = _readback(action, before, after, out)
    if action == 'recompress-run' and outcome == 'completed' and 'No eligible pages:' in out:
        title += ' · skipped'
    if action.startswith('writeback-') and action != 'writeback-quota-reset' and outcome == 'completed':
        counts = write_counts(out)
        if 'No eligible pages:' in out:
            title += ' · skipped'
        elif counts.problem:
            title += ' · amount unconfirmed'
        elif counts.written == 0:
            title += ' · 0 B written'
        if reached_pass_limit(counts, out, outcome):
            readings.append('Pass limit ' + _amount(counts.written) + ' reached.')
        else:
            errors = [line for line in out.splitlines() if '[Errno ' in line]
            if errors:
                readings.append(escape(errors[-1].strip()[:280]))
    if outcome == 'failed':
        diagnostics = [line.strip() for line in out.splitlines() if line.strip() and
                       not line.strip().startswith(('memory-tool: WARNING:', 'bd_stat:', 'cryod_written_kb='))]
        reason = [line for line in diagnostics if '[Errno ' in line or
                  line.startswith(('memory-tool:', 'compact_memory:', 'sudo:', 'apppark:'))]
        if not reason:
            reason = diagnostics
        brief = ' '.join((reason[-1] if reason else 'The worker returned an error.').split())[:280]
        readings.insert(0, _color(brief, RED))
    is_observation = action not in ('gpu-report', 'recompress-cycle', 'writeback-quota-reset')
    if is_observation and readings and (outcome != 'failed' or len(readings) > 1):
        readings.append('System-wide during this run.' if outcome == 'completed' else 'System-wide before the worker stopped.')
    if not readings:
        readings.append('No comparable counters.' if is_observation else 'No readback available.')
    return title, '\n'.join(readings)
