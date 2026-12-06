#!/usr/bin/env python3
"""Persistent discovery originals, restorable history, and bounded storage."""
import argparse
from datetime import datetime
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from PIL import Image, ImageOps

CONFIG = Path(os.environ.get('XDG_CONFIG_HOME', Path.home() / '.config'))
STATE = Path(os.environ.get('XDG_STATE_HOME', Path.home() / '.local/state')) / 'wallpaper-discovery'
CACHE = Path(os.environ.get('XDG_CACHE_HOME', Path.home() / '.cache')) / 'wallpaper-discovery'
MIB = 1024 * 1024


ALLOWED_IMAGE_FORMATS = {'JPEG': '.jpg', 'PNG': '.png', 'WEBP': '.webp'}


class StorageFull(OSError):
    pass


def validate_image_file(path, *, min_width=1, min_height=1, check_aspect=False):
    """Verify that path is a non-empty, fully decodable raster image."""
    target = Path(path)
    if not target.is_file():
        raise FileNotFoundError(f'Wallpaper file does not exist: {target}')
    if target.stat().st_size <= 0:
        raise ValueError(f'Wallpaper file is empty (0 bytes): {target}')
    with Image.open(target) as image:
        width, height = image.size
        fmt = image.format
        image.verify()
    if fmt not in ALLOWED_IMAGE_FORMATS:
        raise ValueError(f'Unsupported wallpaper image format: {fmt}')
    with Image.open(target) as image:
        image.load()
        width, height = image.size
    if width < min_width or height < min_height:
        raise ValueError(f'Wallpaper image dimensions too small: {width}x{height}')
    if check_aspect and not 1.55 <= width / height <= 2.2:
        raise ValueError(f'Wallpaper image aspect ratio unsuitable: {width}x{height}')
    return width, height, ALLOWED_IMAGE_FORMATS[fmt]


def read_json(path, default):
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError):
        return default


def atomic_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(dir=path.parent, prefix='.' + path.name)
    try:
        with os.fdopen(fd, 'w') as output:
            json.dump(value, output, ensure_ascii=False, indent=2)
            output.write('\n')
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


def sanitize_log_field(value):
    return re.sub(r'[\r\n\t|]+', ' ', str(value or '')).strip()


def cached_image_url(identity):
    if not identity or not re.fullmatch(r'[A-Za-z0-9_-]{1,128}', str(identity)):
        return ''
    detail = read_json(CACHE / f'detail-{identity}.json', {})
    url = (detail.get('data') if isinstance(detail, dict) else None) or {}
    path = url.get('path', '') if isinstance(url, dict) else ''
    return path if isinstance(path, str) and path.startswith(('https://', 'http://')) else ''


def rotation_log_count(path):
    try:
        with Path(path).open('r', encoding='utf-8') as stream:
            return sum(1 for line in stream if line.strip() and not line.lstrip().startswith('#'))
    except OSError:
        return 0


def append_rotation_log(entry, event='applied', log_path=None):
    path = Path(log_path) if log_path else (STATE / 'rotation.log')
    raw_ts = entry.get('appliedAt') or entry.get('lastUsedAt')
    ts = float(raw_ts) if isinstance(raw_ts, (int, float)) and raw_ts > 0 else time.time()
    stamp = datetime.fromtimestamp(ts).astimezone().isoformat(timespec='seconds')
    kind = sanitize_log_field(event or 'applied') or 'applied'
    theme = sanitize_log_field(entry.get('theme') or entry.get('provider') or 'unknown') or 'unknown'
    identity = sanitize_log_field(entry.get('id') or '-') or '-'
    width, height = entry.get('width'), entry.get('height')
    dims = f'{int(width)}x{int(height)}' if isinstance(width, int) and isinstance(height, int) and width > 0 and height > 0 else '-'
    url = sanitize_log_field(entry.get('url', ''))
    file_url = sanitize_log_field(entry.get('imageUrl') or entry.get('fileUrl') or cached_image_url(entry.get('id', '')))
    source = sanitize_log_field(entry.get('source', ''))
    local_path = sanitize_log_field(entry.get('path', ''))
    parts = [stamp, kind, theme, identity, dims]
    if url:
        parts.append('url=' + url)
    if file_url:
        parts.append('file_url=' + file_url)
    if source:
        parts.append('source=' + source)
    if local_path:
        parts.append('path=' + local_path)
    line = ' | '.join(parts) + '\n'
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open('a', encoding='utf-8') as stream:
            stream.write(line)
            stream.flush()
        return True
    except OSError as error:
        print(f'Warning: could not append wallpaper rotation log: {error}', file=sys.stderr)
        return False


def pictures_dir():
    try:
        return Path(subprocess.check_output(['xdg-user-dir', 'PICTURES'], text=True).strip())
    except (OSError, subprocess.CalledProcessError):
        return Path.home() / 'Pictures'


class Library:
    def __init__(self, directory=None):
        self.directory = (directory or pictures_dir() / 'Wallpapers/Discovery').resolve()
        self.directory.mkdir(parents=True, exist_ok=True)
        STATE.mkdir(parents=True, exist_ok=True)
        (STATE / 'sources').mkdir(exist_ok=True)
        (CACHE / 'thumbnails').mkdir(parents=True, exist_ok=True)

    @property
    def settings(self):
        return read_json(CONFIG / 'illogical-impulse/config.json', {}).get('background', {}).get('discovery', {})

    @property
    def limits(self):
        settings = self.settings
        def bounded(key, default, minimum):
            try:
                return max(minimum, min(32768, int(settings.get(key, default)))) * MIB
            except (TypeError, ValueError):
                return default * MIB
        return bounded('storageLimitMiB', 1024, 1), bounded('minFreeMiB', 2048, 0)

    def metadata_path(self, identity):
        if not re.fullmatch(r'[A-Za-z0-9_-]{1,128}', identity):
            raise ValueError('Invalid wallpaper identity')
        return STATE / 'sources' / (identity + '.json')

    def thumbnail_path(self, entry):
        key = hashlib.sha256(str(Path(entry['path']).resolve()).encode()).hexdigest()
        return CACHE / 'thumbnails' / (key + '.jpg')

    def active_paths(self):
        configured = read_json(CONFIG / 'illogical-impulse/config.json', {}).get('background', {}).get('wallpaperPath')
        discovery = read_json(STATE / 'current.json', {}).get('path')
        return {str(Path(path).resolve()) for path in [configured, discovery] if path}

    def entries(self):
        active = self.active_paths()
        configured = read_json(CONFIG / 'illogical-impulse/config.json', {}).get('background', {}).get('wallpaperPath')
        configured = str(Path(configured).resolve()) if configured else None
        result = []
        for record in (STATE / 'sources').glob('*.json'):
            entry = read_json(record, {})
            if not isinstance(entry, dict) or not entry.get('path') or entry.get('id') != record.stem:
                continue
            try:
                path = Path(entry['path'])
                stat = path.stat()
                if not path.is_file() or stat.st_size <= 0:
                    continue
                resolved = path.resolve()
                # Older downloads are already managed; arbitrary user files and
                # symlink targets are never cleanup candidates.
                managed = (not path.is_symlink() and resolved.parent == self.directory
                           and path.stem == f"{entry.get('theme')}-{entry['id']}"
                           and path.suffix.lower() in {'.jpg', '.png', '.webp', '.jpeg'})
                thumb = self.thumbnail_path(entry)
                thumbnail_bytes = thumb.stat().st_size if thumb.is_file() else 0
                result.append(dict(entry, favorite=bool(entry.get('favorite', False)), managed=managed,
                    current=str(resolved) == (configured or next(iter(active), None)),
                    protected=str(resolved) in active or bool(entry.get('favorite', False)),
                    bytes=stat.st_size, storageBytes=stat.st_size + thumbnail_bytes,
                    fileIdentity=[stat.st_dev, stat.st_ino, stat.st_mtime_ns],
                    thumbnail=str(thumb) if thumbnail_bytes else '',
                    lastUsedAt=next((entry[key] for key in ['lastUsedAt', 'appliedAt', 'fetchedAt'] if isinstance(entry.get(key), (int, float))), int(stat.st_mtime))))
            except (OSError, ValueError, TypeError):
                continue
        return sorted(result, key=lambda entry: (entry['lastUsedAt'], entry['id']), reverse=True)

    def thumbnails(self, entries):
        total = sum(entry['storageBytes'] for entry in entries)
        for entry in entries:
            if entry['thumbnail']:
                continue
            try:
                # Browsing does not trigger cleanup or encroach on the disk reserve.
                if shutil.disk_usage(CACHE).free < self.limits[1] + MIB:
                    continue
                target = self.thumbnail_path(entry)
                with Image.open(entry['path']) as original:
                    preview = ImageOps.exif_transpose(original)
                    preview.thumbnail((360, 220))
                    preview = preview.convert('RGB')
                    fd, temp = tempfile.mkstemp(dir=target.parent, prefix='.thumbnail-')
                    try:
                        with os.fdopen(fd, 'wb') as output:
                            preview.save(output, 'JPEG', quality=80)
                        size = Path(temp).stat().st_size
                        if total + size > self.limits[0]:
                            continue
                        os.replace(temp, target)
                        total += size
                    finally:
                        Path(temp).unlink(missing_ok=True)
            except (OSError, ValueError):
                continue

    @property
    def rotation_log_path(self):
        return STATE / 'rotation.log'

    def log_rotation(self, entry, event='applied'):
        return append_rotation_log(entry, event=event, log_path=self.rotation_log_path)

    def snapshot(self, generate_thumbnails=False):
        entries = self.entries()
        if generate_thumbnails:
            self.thumbnails(entries)
            entries = self.entries()
        limit, reserve = self.limits
        tracked = {str(Path(entry['path']).resolve()) for entry in entries}
        untracked_bytes = 0
        for path in self.directory.iterdir():
            if path.is_file() and path.suffix.lower() in {'.jpg', '.png', '.webp', '.jpeg'} and str(path.resolve()) not in tracked:
                untracked_bytes += path.stat().st_size
        total = sum(entry['storageBytes'] for entry in entries) + untracked_bytes
        free = shutil.disk_usage(self.directory).free
        summary = dict(entries=entries, count=len(entries), totalBytes=total, limitBytes=limit,
            freeBytes=free, minimumFreeBytes=reserve, directory=str(self.directory),
            queuedCount=sum(bool(entry.get('queued')) for entry in entries),
            untrackedBytes=untracked_bytes,
            keptCount=sum(entry['favorite'] for entry in entries),
            protectedBytes=sum(entry['storageBytes'] for entry in entries if entry['protected']),
            overBudget=total > limit, lowSpace=free < reserve,
            rotationLogPath=str(self.rotation_log_path),
            rotationLogCount=rotation_log_count(self.rotation_log_path),
            updatedAt=int(time.time()))
        atomic_json(STATE / 'library.json', summary)
        return summary

    def enforce(self, incoming_bytes=0, extra_protected=(), allocated=False):
        """Oldest unkept managed originals first; never delete active/user files."""
        limit, reserve = self.limits
        entries = self.entries()
        total = self.snapshot()['totalBytes']
        protected = {str(Path(path).resolve()) for path in extra_protected}
        removed = []
        disk_incoming = 0 if allocated else incoming_bytes
        for entry in reversed(entries):
            if total + incoming_bytes <= limit and shutil.disk_usage(self.directory).free >= reserve + disk_incoming:
                break
            if not entry['managed'] or entry['protected'] or str(Path(entry['path']).resolve()) in protected:
                continue
            # Recheck identity and active wallpaper immediately before unlinking.
            path = Path(entry['path'])
            before = path.stat()
            if path.is_symlink() or path.resolve().parent != self.directory or str(path.resolve()) in self.active_paths():
                continue
            if [before.st_dev, before.st_ino, before.st_mtime_ns] != entry['fileIdentity'] or before.st_size != entry['bytes']:
                continue
            path.unlink()
            self.thumbnail_path(entry).unlink(missing_ok=True)
            self.metadata_path(entry['id']).unlink(missing_ok=True)
            total -= entry['storageBytes']
            removed.append(entry['id'])
        summary = self.snapshot()
        summary['removed'] = removed
        if summary['freeBytes'] < reserve + disk_incoming:
            free_mib = summary['freeBytes'] // MIB
            required_mib = (reserve + disk_incoming + MIB - 1) // MIB
            raise StorageFull(f'Wallpaper downloads paused. {free_mib:,} MiB free on the wallpaper drive, '
                              f'{required_mib:,} MiB required by the free-space reserve and download.')
        if summary['totalBytes'] + incoming_bytes > limit:
            raise StorageFull('Wallpaper storage is full. Increase its limit or unkeep an older image; your current and kept wallpapers are protected.')
        return summary

    def remember(self, entry):
        path = self.metadata_path(entry['id'])
        previous = read_json(path, {})
        stored = dict(previous, **entry)
        stored['favorite'] = bool(previous.get('favorite', False))
        for key in ['thumbnail', 'bytes', 'storageBytes', 'managed', 'current', 'protected', 'fileIdentity']:
            stored.pop(key, None)
        atomic_json(path, stored)
        self.snapshot(generate_thumbnails=True)
        return stored

    def keep(self, identity, favorite):
        path = self.metadata_path(identity)
        entry = read_json(path, {})
        if not entry or not Path(entry.get('path', '')).is_file():
            raise FileNotFoundError('That wallpaper is no longer stored locally')
        entry['favorite'] = favorite
        atomic_json(path, entry)
        return self.snapshot()

    def drop_corrupt(self, entry):
        """Remove a broken/unreadable managed entry so rotation never retries it."""
        identity = entry.get('id', '')
        path = Path(entry.get('path', '')) if entry.get('path') else None
        if path and path.is_file() and not path.is_symlink():
            try:
                resolved = path.resolve()
                managed = (resolved.parent == self.directory
                           and path.stem == f"{entry.get('theme')}-{identity}"
                           and path.suffix.lower() in {'.jpg', '.png', '.webp', '.jpeg'})
                if managed and str(resolved) not in self.active_paths():
                    path.unlink(missing_ok=True)
            except OSError:
                pass
        if entry.get('path'):
            try:
                self.thumbnail_path(entry).unlink(missing_ok=True)
            except OSError:
                pass
        if identity:
            try:
                self.metadata_path(identity).unlink(missing_ok=True)
            except (OSError, ValueError):
                pass
        return self.snapshot()

    def restore(self, identity):
        entry = read_json(self.metadata_path(identity), {})
        path = Path(entry.get('path', ''))
        if not path.is_file():
            raise FileNotFoundError('That wallpaper is no longer stored locally')
        validate_image_file(path)
        script = Path(__file__).resolve().parent.parent / 'switchwall.sh'
        with (STATE / 'apply.log').open('w') as log:
            subprocess.run([str(script), '--image', str(path)], stdin=subprocess.DEVNULL,
                stdout=log, stderr=log, check=True, timeout=90)
        entry['appliedAt'] = entry['lastUsedAt'] = int(time.time())
        entry['queued'] = False
        if not entry.get('imageUrl'):
            cached = cached_image_url(identity)
            if cached:
                entry['imageUrl'] = cached
        atomic_json(self.metadata_path(identity), entry)
        atomic_json(STATE / 'current.json', entry)
        self.log_rotation(entry, event='restored')
        history = read_json(STATE / 'history.json', [])
        atomic_json(STATE / 'history.json', (history + [entry])[-150:])
        return self.snapshot()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['list', 'prune', 'keep', 'restore', 'log-rotation'])
    parser.add_argument('identity', nargs='?')
    parser.add_argument('--value', choices=['true', 'false'], default='true')
    parser.add_argument('--event', default='applied')
    parser.add_argument('--theme', default='')
    parser.add_argument('--url', default='')
    parser.add_argument('--file-url', default='')
    parser.add_argument('--source', default='')
    parser.add_argument('--path', default='')
    parser.add_argument('--width', type=int, default=0)
    parser.add_argument('--height', type=int, default=0)
    args = parser.parse_args()
    STATE.mkdir(parents=True, exist_ok=True)
    if args.action == 'log-rotation':
        width, height = args.width, args.height
        if (width <= 0 or height <= 0) and args.path and Path(args.path).is_file():
            try:
                with Image.open(args.path) as image:
                    width, height = image.size
            except (OSError, ValueError):
                pass
        logged = append_rotation_log(dict(
            id=args.identity or '-', theme=args.theme, url=args.url,
            imageUrl=args.file_url, source=args.source, path=args.path,
            width=width, height=height, appliedAt=int(time.time()),
        ), event=args.event)
        with (STATE / 'fetch.lock').open('a') as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                pass
            else:
                Library().snapshot()
        print(json.dumps({'logged': logged, 'rotationLogPath': str(STATE / 'rotation.log')}))
        return 0 if logged else 1
    with (STATE / 'fetch.lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print(json.dumps({'error': 'A wallpaper operation is already running. Try again when it finishes.'}))
            return 2
        library = Library()
        restoring = args.action == 'restore'
        if restoring:
            atomic_json(STATE / 'status.json', dict(message='Restoring your saved wallpaper…', busy=True,
                startedAt=int(time.time()), updatedAt=int(time.time())))
        try:
            if args.action == 'list':
                summary = library.snapshot(generate_thumbnails=True)
            elif args.action == 'prune':
                summary = library.enforce()
            elif args.action == 'keep':
                summary = library.keep(args.identity or '', args.value == 'true')
            else:
                summary = library.restore(args.identity or '')
            if restoring:
                atomic_json(STATE / 'status.json', dict(message='Restored from your saved wallpapers.', busy=False, updatedAt=int(time.time())))
            print(json.dumps({'library': summary}))
            return 0
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            if restoring:
                atomic_json(STATE / 'status.json', dict(message='Could not restore that wallpaper. Your saved copy was kept.', busy=False, updatedAt=int(time.time())))
            print(json.dumps({'error': str(error), 'library': library.snapshot()}))
            return 1


if __name__ == '__main__':
    sys.exit(main())
