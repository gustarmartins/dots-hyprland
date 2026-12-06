"""Online MusicBrainz recording tag lookup with persistent cache and backoff.

Ported from JamesDSP-Control (SongInsights.kt). Strictly HTTPS-only to
musicbrainz.org, no API keys, no LLM/Gemini background calls, bounded cache,
and automatic graceful offline fallback.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import threading
import time
from urllib.error import HTTPError, URLError
from urllib.parse import quote
from urllib.request import Request, urlopen

from styles import canonical, split_artists, style_from_tags

MB_HOST = 'https://musicbrainz.org/ws/2/'
USER_AGENT = 'DotsMusicEq/1.0 (https://github.com/gustarmartins/dots-hyprland)'
MAX_RESPONSE_BYTES = 2 * 1024 * 1024
MAX_CACHE_ENTRIES = 500
HIT_TTL_S = 30 * 24 * 3600
MISS_TTL_S = 24 * 3600
UUID_RE = re.compile(r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$')
VERSION_MARKERS = (
    'live', 'remix', 'acoustic', 'instrumental', 'karaoke',
    'sped up', 'slowed', 'dolby', 'atmos',
)


def default_cache_path() -> Path:
    cache_home = Path(os.environ.get('XDG_CACHE_HOME', Path.home() / '.cache'))
    return cache_home / 'music-eq' / 'musicbrainz-cache.json'


def cache_key(track: dict) -> str:
    artists = ';'.join(canonical(a) for a in split_artists(track.get('artists', [])))
    title = canonical(track.get('title', ''))
    album = canonical(track.get('album', ''))
    duration_ms = int(track.get('duration_ms') or 0)
    raw = '\0'.join(('mb-v1', artists, title, album, str(duration_ms // 1000)))
    return hashlib.sha256(raw.encode('utf-8')).hexdigest()


def matching_musicbrainz_recording(payload: dict, track: dict) -> str | None:
    """Return an unambiguous recording MBID or None.

    An ambiguous cover/live/remix is a miss, never a license to apply another
    recording's tags.
    """
    rows = payload.get('recordings')
    if not isinstance(rows, list):
        return None
    track_artists = [canonical(a) for a in split_artists(track.get('artists', []))]
    track_artist_joined = canonical(', '.join(split_artists(track.get('artists', []))))
    track_artist_semi = canonical('; '.join(split_artists(track.get('artists', []))))
    track_title = canonical(track.get('title', ''))
    track_album = canonical(track.get('album', ''))
    track_duration = int(track.get('duration_ms') or 0)

    matches = []
    for row in rows:
        if not isinstance(row, dict):
            continue
        if canonical(row.get('title', '')) != track_title:
            continue
        credits = row.get('artist-credit') or []
        names = [canonical(c.get('name', '')) for c in credits if isinstance(c, dict)]
        joined = canonical(''.join(
            (c.get('name', '') + c.get('joinphrase', ''))
            for c in credits if isinstance(c, dict)
        ))
        artist_match = (
            joined in (track_artist_joined, track_artist_semi)
            or (names and names == track_artists)
            or (len(track_artists) == 1 and joined == track_artists[0])
        )
        if not artist_match:
            continue
        disambiguation = canonical(row.get('disambiguation', ''))
        wrong_version = any(
            re.search(r'\b' + re.escape(marker) + r'\b', disambiguation)
            and marker not in track_title
            for marker in VERSION_MARKERS
        )
        if wrong_version:
            continue

        releases = row.get('releases') or []
        album_match = bool(track_album) and any(
            isinstance(rel, dict) and canonical(rel.get('title', '')) == track_album
            for rel in releases
        )
        rec_length = int(row.get('length') or 0)
        duration_match = track_duration > 0 and rec_length > 0 and abs(rec_length - track_duration) <= 3000

        # Match James Control's strict guard, while allowing artist+title exact match
        # when the player omits both album and duration only if there is a single candidate.
        if track_album and not album_match:
            continue
        if track_duration > 0 and rec_length > 0 and not duration_match:
            continue
        if not duration_match and not album_match and (track_duration > 0 or track_album):
            continue

        rec_id = str(row.get('id', ''))
        if UUID_RE.match(rec_id):
            matches.append(rec_id)

    unique = list(dict.fromkeys(matches))
    return unique[0] if len(unique) == 1 else None


class MusicBrainzFailure(Exception):
    def __init__(self, message: str, code: int = 0, retry_after: float = 0.0, transport: bool = False):
        super().__init__(message)
        self.code = code
        self.retry_after = retry_after
        self.transport = transport


def _default_http_get(url: str, timeout: float = 10.0) -> tuple[int, str, float]:
    if not url.startswith(MB_HOST):
        raise ValueError('Disallowed MusicBrainz URL')
    req = Request(url, headers={
        'Accept': 'application/json',
        'User-Agent': USER_AGENT,
    })
    try:
        with urlopen(req, timeout=timeout) as resp:
            data = resp.read(MAX_RESPONSE_BYTES + 1)
            if len(data) > MAX_RESPONSE_BYTES:
                raise MusicBrainzFailure('MusicBrainz response too large', transport=False)
            retry = 0.0
            ra = resp.headers.get('Retry-After')
            if ra and ra.isdigit():
                retry = float(min(int(ra), 86400))
            return resp.status, data.decode('utf-8', errors='replace'), retry
    except HTTPError as err:
        retry = 0.0
        ra = err.headers.get('Retry-After') if err.headers else None
        if ra and ra.isdigit():
            retry = float(min(int(ra), 86400))
        return err.code, '', retry
    except (URLError, TimeoutError, OSError) as err:
        raise MusicBrainzFailure(f'Offline or MusicBrainz unreachable ({err})', transport=True) from err


class MusicBrainzClient:
    """Rate-limited, cached MusicBrainz client with offline backoff."""

    def __init__(self, cache_path: Path | None = None, http_get=None, min_interval: float = 1.1):
        self.cache_path = cache_path or default_cache_path()
        self.http_get = http_get or _default_http_get
        self.min_interval = min_interval
        self._lock = threading.Lock()
        self._last_request = 0.0
        self._data = self._load()

    def _load(self) -> dict:
        try:
            raw = json.loads(self.cache_path.read_text(encoding='utf-8'))
            if isinstance(raw, dict):
                raw.setdefault('entries', {})
                raw.setdefault('retry_until', 0.0)
                raw.setdefault('retry_kind', '')
                raw.setdefault('last_status', 'Ready')
                return raw
        except (FileNotFoundError, json.JSONDecodeError, OSError):
            pass
        return {'entries': {}, 'retry_until': 0.0, 'retry_kind': '', 'last_status': 'Ready'}

    def _save(self) -> None:
        try:
            self.cache_path.parent.mkdir(parents=True, exist_ok=True)
            entries = self._data.get('entries', {})
            if len(entries) > MAX_CACHE_ENTRIES:
                ordered = sorted(entries.items(), key=lambda kv: kv[1].get('expires', 0))
                for k, _ in ordered[:len(entries) - MAX_CACHE_ENTRIES]:
                    entries.pop(k, None)
            tmp = self.cache_path.with_suffix('.tmp')
            tmp.write_text(json.dumps(self._data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
            tmp.chmod(0o600)
            tmp.replace(self.cache_path)
        except OSError:
            pass

    def clear_cache(self) -> None:
        with self._lock:
            self._data = {'entries': {}, 'retry_until': 0.0, 'retry_kind': '', 'last_status': 'Cache cleared'}
            self._save()

    def status_summary(self) -> dict:
        with self._lock:
            now = time.time()
            retry_until = float(self._data.get('retry_until') or 0.0)
            backoff_s = max(0, int(retry_until - now))
            return {
                'cached_entries': len(self._data.get('entries', {})),
                'backoff_remaining_s': backoff_s,
                'retry_kind': self._data.get('retry_kind', '') if backoff_s > 0 else '',
                'last_status': self._data.get('last_status', 'Ready'),
            }

    def cached(self, track: dict) -> dict | None:
        """Return cached evidence dict (`{'tags': [...], 'source': ..., 'reference': ..., 'hit': bool}`) or None."""
        key = cache_key(track)
        with self._lock:
            entry = self._data.get('entries', {}).get(key)
            if not entry or float(entry.get('expires', 0)) <= time.time():
                return None
            return dict(entry)

    def _rate_limited_get(self, path: str) -> dict:
        with self._lock:
            wait = self.min_interval - (time.monotonic() - self._last_request)
            if wait > 0:
                time.sleep(wait)
            self._last_request = time.monotonic()
        code, body, retry = self.http_get(MB_HOST + path)
        if code < 200 or code >= 300:
            raise MusicBrainzFailure(f'MusicBrainz HTTP {code}', code=code, retry_after=retry, transport=False)
        try:
            return json.loads(body)
        except json.JSONDecodeError as err:
            raise MusicBrainzFailure('Invalid MusicBrainz JSON', transport=False) from err

    def lookup(self, track: dict) -> dict | None:
        """Fetch and cache recording tags; returns evidence dict or None (never raises)."""
        title = (track.get('title') or '').strip()
        artists = split_artists(track.get('artists', []))
        if not title or not artists:
            return None

        existing = self.cached(track)
        if existing is not None:
            return existing if existing.get('tags') else None

        now = time.time()
        with self._lock:
            retry_until = float(self._data.get('retry_until') or 0.0)
            if now < retry_until:
                return None

        def esc(s: str) -> str:
            return s[:350].replace('\\', '\\\\').replace('"', '\\"')

        artist_query = artists[0]
        album = (track.get('album') or '').strip()
        query = f'recording:"{esc(title)}" AND artist:"{esc(artist_query)}"'
        if album:
            query += f' AND release:"{esc(album)}"'

        key = cache_key(track)
        try:
            search = self._rate_limited_get('recording?fmt=json&limit=5&query=' + quote(query, safe=''))
            rec_id = matching_musicbrainz_recording(search, track)
            if not rec_id and album:
                # Retry once without album constraint in case album tag is a regional/deluxe edition.
                query_no_album = f'recording:"{esc(title)}" AND artist:"{esc(artist_query)}"'
                search2 = self._rate_limited_get('recording?fmt=json&limit=5&query=' + quote(query_no_album, safe=''))
                track_no_album = dict(track, album='')
                rec_id = matching_musicbrainz_recording(search2, track_no_album)

            tags = []
            ref = ''
            if rec_id:
                rec = self._rate_limited_get(f'recording/{rec_id}?fmt=json&inc=genres+tags')
                if rec.get('id') == rec_id:
                    seen = set()
                    for field in ('genres', 'tags'):
                        for item in rec.get(field) or ():
                            if isinstance(item, dict) and int(item.get('count', 1)) > 0:
                                name = str(item.get('name', '')).strip()[:80]
                                if name and name not in seen:
                                    seen.add(name)
                                    tags.append(name)
                    tags = tags[:20]
                    ref = f'https://musicbrainz.org/recording/{rec_id}'

            valid_tags = tags if style_from_tags(tags) is not None else []
            entry = {
                'tags': valid_tags,
                'source': 'MusicBrainz recording tags' if valid_tags else '',
                'reference': ref if valid_tags else '',
                'hit': bool(valid_tags),
                'expires': time.time() + (HIT_TTL_S if valid_tags else MISS_TTL_S),
            }
            with self._lock:
                self._data.setdefault('entries', {})[key] = entry
                self._data['retry_until'] = 0.0
                self._data['retry_kind'] = ''
                self._data['last_status'] = 'Recording tags found' if valid_tags else 'Online · no recording tags'
                self._save()
            return entry if valid_tags else None
        except MusicBrainzFailure as err:
            if err.code in (401, 403, 404):
                backoff = max(err.retry_after, 30 * 60.0)
            elif err.code in (429, 503):
                backoff = max(err.retry_after, 5 * 60.0)
            else:
                backoff = max(err.retry_after, 60.0)
            with self._lock:
                self._data['retry_until'] = time.time() + backoff
                self._data['retry_kind'] = 'transport' if err.transport else 'http'
                self._data['last_status'] = (
                    'Offline · using local rules' if err.transport
                    else f'MusicBrainz HTTP {err.code} · local rules active'
                )
                self._save()
            return None
        except Exception:
            with self._lock:
                self._data['retry_until'] = time.time() + 60.0
                self._data['retry_kind'] = 'other'
                self._data['last_status'] = 'MusicBrainz unavailable · local rules active'
                self._save()
            return None
