"""Modular device profiles, preset catalogs, and James-Control-parity SmartSelection.

Supports both:
- Simple user setups: pick any output (or a PipeWire sink prefix), set a Daily
  baseline preset, and map any of the 11 canonical styles to EasyEffects presets.
- Rich multi-mode preset catalogs (such as a 276-preset ANC ON/OFF library with
  pools, Codex DRC vs EQ-only genres, artist sessions, listening sessions, and
  spatial/manual-only exclusions).
"""
import hashlib
import json
from pathlib import Path
import re
from urllib.parse import unquote, urlparse

from styles import (
    STYLES,
    artist_style,
    broad_pop,
    canonical,
    norm,
    primary_artist,
    split_artists,
    style_from_tags,
    title_style_hint,
)

POOLS = (
    ('smart', 'Smart · whole library'),
    ('daily', 'Default / daily styles'),
    ('drc', 'Dynamic / DRC genres'),
    ('genres', 'EQ-only genres'),
    ('artists', 'Artist sessions'),
    ('sessions', 'Listening sessions'),
    ('spatial', 'Spatial / IR'),
)
POOL_IDS = frozenset(p[0] for p in POOLS)

# Reviewed offline recording tags (ported from LibraryRecordingTags.kt)
REVIEWED_RECORDING_TAGS = (
    ('JEON SOMI', 'What You Waiting For', 'What You Waiting For', 175327, ('K-Pop',)),
    ('JEON SOMI', 'DUMB DUMB', 'DUMB DUMB', 149447, ('K-Pop',)),
    ('JEON SOMI', 'Fast Forward', 'GAME PLAN', 160578, ('K-Pop',)),
    ('BTS', 'DNA', "Love Yourself 承 'Her'", 223123, ('K-Pop',)),
    ('Kesha', "C'Mon", 'Warrior (Expanded Edition)', 214307, ('Pop',)),
    ('Kesha', 'Your Love Is My Drug', 'Animal (Expanded Edition)', 187133, ('Pop',)),
    ('Kesha', 'Die Young', 'Die Young', 211920, ('Pop',)),
    ('Aqua', 'Barbie Girl', 'Aquarium (Special Edition)', 197907, ('Pop',)),
)

# Reviewed listening sessions (ported from LibraryProfiles.kt)
SIA_RECORDINGS = {
    'chandelier': (frozenset({'sia'}), '1000 forms of fear (deluxe version)', 216120),
    'elastic heart': (frozenset({'sia'}), '1000 forms of fear (deluxe version)', 257200),
    'cheap thrills': (frozenset({'sia'}), 'cheap thrills', 210973),
    'the greatest': (frozenset({'sia'}), 'this is acting (deluxe version)', 210907),
    'the greatest (feat. kendrick lamar)': (frozenset({'sia', 'sia;kendrick lamar'}), 'this is acting (deluxe version)', 210907),
    'titanium (feat. sia)': (frozenset({'david guetta', 'david guetta;sia'}), 'nothing but the beat (ultimate edition)', 245040),
}
SESSION_TRACKS = {
    ('shakira', 'addicted to you'): 'Tropical Latin Percussion',
    ('karol g', 'si antes te hubiera conocido'): 'Tropical Latin Percussion',
    ('shakira', 'loca (feat. el cata)'): 'Tropical Latin Percussion',
    ('shakira', 'rabiosa (feat. pitbull)'): 'Tropical Latin Percussion',
    ('lady gaga', 'dance in the dark'): 'Nocturnal Synth Pop',
    ('lady gaga', 'monster'): 'Nocturnal Synth Pop',
    ('m83', 'midnight city'): 'Nocturnal Synth Pop',
    ('gwen stefani', 'what you waiting for?'): 'Nocturnal Synth Pop',
    ('leann rimes', "you've ruined me"): 'Vocal Storytellers',
    ('lady gaga', 'speechless'): 'Vocal Storytellers',
    ('spice girls', 'goodbye - single edit'): 'Vocal Storytellers',
    ('carly simon', 'you know what to do'): 'Vocal Storytellers',
    ('aqua', 'doctor jones'): 'Eurodance and 90s Pop',
    ('la bouche', 'be my lover'): 'Eurodance and 90s Pop',
    ('corona', 'the rhythm of the night'): 'Eurodance and 90s Pop',
    ('ava max', 'my head & my heart'): 'Eurodance and 90s Pop',
}

ARTIST_SESSION_ALIASES = (
    ('Enya', ('enya',)),
    ('Kate Bush', ('kate bush',)),
    ('Charli XCX', ('charli xcx',)),
    ('Yousei / Kalafina', ('yousei teikoku', '妖精帝國', '妖精帝国', 'kalafina')),
    ('MARINA', ('marina',)),
    ('Cher', ('cher',)),
    ('Gwen / No Doubt', ('gwen stefani', 'no doubt')),
    ('Paramore', ('paramore',)),
    ('Heart', ('heart',)),
    ('CeeLo / Gnarls', ('ceelo green', 'cee-lo green', 'cee lo green', 'gnarls barkley')),
    ('Sia', ('sia',)),
)


def song_choice_key(track: dict) -> str:
    """Version-specific identity for saved per-song choices (never strips live/remix)."""
    source = track.get('source', '')
    media_id = track.get('url') or track.get('track_id') or ''
    artist = canonical('; '.join(split_artists(track.get('artists', []))))
    title = canonical(track.get('title', ''))
    album = canonical(track.get('album', ''))
    payload = '\0'.join((source, media_id, artist, title, album))
    return hashlib.sha256(payload.encode('utf-8')).hexdigest()


def artist_choice_key(track: dict) -> str:
    return primary_artist(track.get('artists', []))


def lookup_reviewed_recording_tags(track: dict) -> dict | None:
    artists = split_artists(track.get('artists', []))
    title = track.get('title', '')
    album = track.get('album', '')
    duration_ms = int(track.get('duration_ms') or 0)
    if not artists or not title or not album or duration_ms <= 0:
        return None
    artist_str = canonical('; '.join(artists))
    matches = [
        tags for a, t, alb, dur, tags in REVIEWED_RECORDING_TAGS
        if canonical(a) == artist_str
        and canonical(t) == canonical(title)
        and canonical(alb) == canonical(album)
        and abs(dur - duration_ms) <= 3000
    ]
    if len(matches) != 1:
        return None
    return {'tags': list(matches[0]), 'source': 'Reviewed library file tags', 'reference': 'bundled:recording-tags'}


def reviewed_session_for_track(track: dict) -> str | None:
    artists = split_artists(track.get('artists', []))
    title = canonical(track.get('title', ''))
    album = canonical(track.get('album', ''))
    duration_ms = int(track.get('duration_ms') or 0)
    if not artists or not title:
        return None

    credits = ';'.join(canonical(a) for a in artists)
    if title in SIA_RECORDINGS:
        allowed_credits, exp_album, exp_dur = SIA_RECORDINGS[title]
        if credits in allowed_credits and (not album or album == exp_album) and (duration_ms <= 0 or abs(duration_ms - exp_dur) <= 3000):
            return 'Sia Power and Chandelier'

    if credits == 'within temptation' and title == 'iron':
        if (not album or album == 'the unforgiving') and (duration_ms <= 0 or abs(duration_ms - 341006) <= 3000):
            return 'Within Temptation - Iron'
    if credits in ('sirenia & mortemia', 'sirenia;mortemia') and title == 'the path to decay':
        if (not album or album == 'arcane astral aeons') and (duration_ms <= 0 or abs(duration_ms - 257886) <= 3000):
            return 'Sirenia / Mortemia - The Path To Decay'

    primary = primary_artist(artists)
    return SESSION_TRACKS.get((primary, title))


def artist_session_for_track(track: dict) -> str | None:
    artists = {canonical(a) for a in split_artists(track.get('artists', []))}
    primary = primary_artist(track.get('artists', []))
    if primary:
        artists.add(primary)
    for label, names in ARTIST_SESSION_ALIASES:
        if any(n in artists for n in names):
            return label
    if 'daryl hall & john oates' in artists or 'hall & oates' in artists or ({'daryl hall', 'john oates'} <= artists):
        return 'Hall & Oates'
    return None


def reviewed_artist_for_track(track: dict, recording_tags=()) -> str | None:
    if artist_session_for_track(track) != 'CeeLo / Gnarls':
        return None
    style = style_from_tags(list(track.get('genres', [])) + list(recording_tags or ()))
    if style is not None and style not in ('Disco', 'Vocal pop', 'Synth pop', 'Rap'):
        return None
    artists = {canonical(a) for a in split_artists(track.get('artists', []))}
    title = canonical(track.get('title', ''))
    solo = bool(artists & {'ceelo green', 'cee-lo green', 'cee lo green'})
    if (solo and title in ('fuck you', 'bright lights bigger city', "it's ok", 'cry baby')) or (
        'gnarls barkley' in artists and title == 'crazy'
    ):
        return 'CeeLo / Gnarls'
    return None


def load_catalog_entries(device: dict, config_dir: Path, available_presets: set[str] | None = None) -> list[dict]:
    """Load catalog entries from inline list or JSON file referenced by `presets_catalog`."""
    raw = device.get('catalog')
    if not raw and device.get('presets_catalog'):
        p = Path(device['presets_catalog']).expanduser()
        if not p.is_absolute():
            p = config_dir / p
        try:
            raw = json.loads(p.read_text(encoding='utf-8'))
        except (FileNotFoundError, json.JSONDecodeError, OSError):
            raw = []
    if not isinstance(raw, list):
        return []
    entries = []
    for item in raw:
        if not isinstance(item, dict) or not item.get('id'):
            continue
        if available_presets is not None and item['id'] not in available_presets:
            continue
        entries.append(item)
    return entries


def resolve_mode_preset(preset_id: str, device: dict, available_presets: set[str] | None = None) -> str:
    """Adapt a preset name to the device's active mode suffix if a sibling exists."""
    if not preset_id:
        return ''
    mode = device.get('mode') or ''
    suffixes = device.get('mode_suffixes') or {}
    if not mode or mode not in suffixes:
        return preset_id
    target_suffix = suffixes[mode]
    base = preset_id
    for suf in suffixes.values():
        if suf and base.endswith(suf):
            base = base[:-len(suf)]
            break
    candidate = base + target_suffix
    if available_presets is None or candidate in available_presets:
        return candidate
    return preset_id


def device_matches_sink(device: dict, current_sink: str) -> bool:
    prefixes = device.get('match_prefixes')
    if not prefixes:
        return True
    for pref in prefixes:
        if pref in ('', '*'):
            return True
        if current_sink and (current_sink == pref or current_sink.startswith(pref)):
            return True
    return False


def resolve_device_profile(cfg: dict, current_sink: str) -> tuple[dict | None, bool]:
    """Resolve active device profile from v2 `devices` or legacy `routes`/`route`.

    Returns `(device_profile, matched_strictly)`.
    """
    devices = cfg.get('devices')
    if isinstance(devices, list) and devices:
        # Prefer specific prefix matches over wildcard ("*") device profiles.
        wildcard = None
        for dev in devices:
            if not isinstance(dev, dict):
                continue
            prefixes = dev.get('match_prefixes') or []
            if any(p in ('', '*') for p in prefixes) or not prefixes:
                if wildcard is None:
                    wildcard = dev
                continue
            if device_matches_sink(dev, current_sink):
                return _merge_device_with_global(dev, cfg), True
        if wildcard is not None:
            return _merge_device_with_global(wildcard, cfg), True
        return None, False

    # Legacy v1 compatibility: check `routes` then top-level `route`
    routes = cfg.get('routes') or {}
    for prefix, overlay in routes.items():
        if current_sink and (current_sink == prefix or current_sink.startswith(prefix)):
            merged = dict(cfg)
            if isinstance(overlay, dict):
                merged.update(overlay)
            merged['id'] = prefix
            merged['name'] = prefix
            merged['match_prefixes'] = [prefix]
            merged['route'] = prefix
            return merged, True

    top_route = cfg.get('route') or ''
    if top_route and current_sink and current_sink != top_route and not current_sink.startswith(top_route):
        return None, False

    legacy = dict(cfg)
    legacy.setdefault('id', 'default')
    legacy.setdefault('name', 'Default output')
    legacy.setdefault('match_prefixes', [top_route] if top_route else ['*'])
    return legacy, True


def _merge_device_with_global(dev: dict, cfg: dict) -> dict:
    out = dict(dev)
    if dev.get('inherit_top_level'):
        for key in ('tracks', 'artist_rules', 'genre_rules', 'file_rules'):
            if not out.get(key) and cfg.get(key):
                out[key] = cfg[key]
        if not out.get('fallback') and cfg.get('fallback'):
            out['fallback'] = cfg['fallback']
    out.setdefault('tracks', [])
    out.setdefault('artist_rules', {})
    out.setdefault('genre_rules', {})
    out.setdefault('file_rules', {})
    out.setdefault('style_presets', {})
    out.setdefault('remembered_songs', {})
    out.setdefault('remembered_artists', {})
    out.setdefault('pool', 'smart')
    out.setdefault('pool_prefer', False)
    out.setdefault('mode', '')
    out.setdefault('mode_labels', {})
    out.setdefault('mode_suffixes', {})
    return out


def _is_spatial(entry: dict) -> bool:
    if entry.get('spatial'):
        return True
    rid = entry.get('rule_id') or entry.get('id', '')
    return '-ir-' in rid or rid.endswith('-warm') or rid.endswith('-hologram') or 'spatial' in rid


def _pool_eligible(entry: dict, pool: str) -> bool:
    if pool in ('', 'smart', 'current'):
        return True
    if pool == 'daily':
        return (
            not _is_spatial(entry)
            and '-codex-' not in entry.get('rule_id', '')
            and entry.get('tier') == 'daily'
        )
    if pool == 'drc':
        return bool(entry.get('genre_style')) and bool(entry.get('dynamic'))
    if pool == 'genres':
        return bool(entry.get('genre_style')) and not bool(entry.get('dynamic'))
    if pool == 'artists':
        return bool(entry.get('artist_session'))
    if pool == 'sessions':
        return bool(entry.get('session_name'))
    if pool == 'spatial':
        return _is_spatial(entry)
    if pool.startswith('collection:'):
        col = pool.split(':', 1)[1]
        return entry.get('category', '') == col
    return True


def _eligible_candidates(entries: list[dict], device: dict) -> list[dict]:
    mode = device.get('mode') or ''
    pool = device.get('pool') or 'smart'
    prefer = bool(device.get('pool_prefer', False))
    out = []
    for e in entries:
        if e.get('archived') or e.get('manual_only'):
            continue
        if mode and e.get('mode') and e.get('mode') != mode:
            continue
        if pool not in ('', 'smart', 'current') and not prefer and not _pool_eligible(e, pool):
            continue
        out.append(e)
    return out


def _pick_best(items: list[dict], pool: str) -> dict | None:
    if not items:
        return None
    def sort_key(e: dict):
        in_pool = 1 if (pool not in ('', 'smart', 'current') and _pool_eligible(e, pool)) else 0
        priority = int(e.get('priority', 0))
        return (-in_pool, -priority, e['id'])
    return sorted(items, key=sort_key)[0]


def _style_score(entry: dict, style: str) -> int:
    if entry.get('artist_session') or entry.get('session_name'):
        return 0
    if entry.get('genre_style'):
        if entry['genre_style'] == style:
            return 130 if entry.get('dynamic') else 140
        return 0
    styles = entry.get('styles') or ()
    if style in styles:
        return int(entry.get('style_score', 110))
    return 0


def _pick_catalog_style(entries: list[dict], style: str, pool: str) -> dict | None:
    scored = []
    for e in entries:
        sc = _style_score(e, style)
        if sc > 0:
            bonus = 20 if (pool not in ('', 'smart', 'current') and _pool_eligible(e, pool)) else 0
            scored.append((sc + bonus, e['id'], e))
    if not scored:
        return None
    scored.sort(key=lambda x: (-x[0], x[1]))
    return scored[0][2]


def file_preset_for_track(track: dict, device: dict) -> str | None:
    if track.get('source') not in ('jukebox', 'mpv'):
        return None
    url = urlparse(track.get('url', ''))
    if url.scheme != 'file' or url.netloc not in ('', 'localhost'):
        return None
    return (device.get('file_rules') or {}).get(unquote(url.path))


def select_smart(
    track: dict,
    cfg: dict,
    device: dict,
    config_dir: Path,
    evidence: dict | None = None,
    available_presets: set[str] | None = None,
) -> dict:
    """James-Control-parity SmartSelection cascade.

    Returns dict:
      {
        'preset': str,
        'reason': str,
        'style': str | None,
        'evidence_source': str,
        'is_fallback': bool,
        'wants_online_lookup': bool,
      }
    """
    def res(preset: str, reason: str, style: str | None = None, evidence_source: str = '', is_fallback: bool = False, wants_online: bool = False):
        resolved = resolve_mode_preset(preset, device, available_presets)
        return {
            'preset': resolved,
            'reason': reason,
            'style': style,
            'evidence_source': evidence_source,
            'is_fallback': is_fallback,
            'wants_online_lookup': wants_online,
        }

    # 1. Exact local recording file_rules (Jukebox/mpv local file://)
    exact_file = file_preset_for_track(track, device)
    if exact_file:
        return res(exact_file, 'local recording rule', evidence_source='Exact file rule')

    artists_list = split_artists(track.get('artists', []))
    artists_norm = {norm(a) for a in artists_list}
    if artists_list:
        artists_norm.add(norm('; '.join(artists_list)))
    title = (track.get('title') or '').strip()
    genres = list(track.get('genres') or ())

    # 2. User's saved choice for this exact song + device
    skey = song_choice_key(track)
    saved_song = (device.get('remembered_songs') or {}).get(skey)
    if saved_song:
        return res(saved_song, 'Your saved choice for this song and device', evidence_source='Saved song choice')

    # 3. Explicit tracks list (backwards compatible with music-eq-lab register_rules.py)
    for rule in device.get('tracks') or ():
        if norm(rule.get('artist', '')) in artists_norm and norm(rule.get('title', '')) == norm(title):
            return res(rule['preset'], 'song rule', evidence_source='Song rule')

    # 4. User's remembered choice for this artist + device
    akey = artist_choice_key(track)
    saved_artist = (device.get('remembered_artists') or {}).get(akey) if akey else None
    if saved_artist:
        return res(saved_artist, 'Your remembered choice for this artist and device', evidence_source='Saved artist choice')

    # Load optional rich preset catalog
    pool = device.get('pool') or 'smart'
    prefer = bool(device.get('pool_prefer', False))
    entries = load_catalog_entries(device, config_dir, available_presets)
    candidates = _eligible_candidates(entries, device)
    ordinary = [
        e for e in candidates
        if not _is_spatial(e) or pool == 'spatial' or (pool.startswith('collection:') and not prefer)
    ]

    # 5. Reviewed listening session match (exact song + album/duration guard)
    session_name = reviewed_session_for_track(track)
    if session_name and ordinary:
        match = _pick_best([e for e in ordinary if e.get('session_name') == session_name], pool)
        if match:
            return res(match['id'], f'Reviewed song match · {session_name}', evidence_source='Reviewed session')

    # 6. Reviewed artist track match (e.g. CeeLo / Gnarls)
    mb_tags = list((evidence or {}).get('tags') or ())
    rev_artist = reviewed_artist_for_track(track, mb_tags)
    if rev_artist and ordinary:
        match = _pick_best([e for e in ordinary if e.get('artist_session') == rev_artist], pool)
        if match:
            return res(match['id'], f'Reviewed song match · {rev_artist}', evidence_source='Reviewed artist track')

    # 7. Song style determination (player tags vs MusicBrainz vs reviewed recording tags)
    allow_artists = cfg.get('artists', True)
    allow_genres = cfg.get('genres', True)
    art_style = artist_style(artists_list) if allow_artists else None
    player_style = style_from_tags(genres) if allow_genres else None
    rec_evidence = evidence if (evidence and style_from_tags(evidence.get('tags')) is not None) else lookup_reviewed_recording_tags(track)
    rec_tags = list((rec_evidence or {}).get('tags') or ())
    rec_style = style_from_tags(rec_tags)

    use_player = player_style is not None and not (
        broad_pop(genres) and rec_style is not None and not broad_pop(rec_tags)
    )
    song_tags = genres if use_player else rec_tags
    inferred_regional = art_style in ('K-pop', 'Anime') and broad_pop(song_tags)
    song_style = art_style if inferred_regional else style_from_tags(song_tags)
    if song_style is None and allow_genres:
        hint = title_style_hint(title)
        if hint:
            song_style = hint
            ev_source = 'Title edition hint'
        else:
            ev_source = ''
    else:
        ev_source = 'Player song genre' if use_player else (rec_evidence or {}).get('source', '')

    # Helper to resolve a canonical style against user style_presets then catalog
    style_presets = device.get('style_presets') or {}
    def resolve_style_preset(style_name: str) -> str | None:
        custom = style_presets.get(style_name)
        if custom:
            resolved = resolve_mode_preset(custom, device, available_presets)
            if available_presets is None or resolved in available_presets:
                return resolved
        if ordinary:
            picked = _pick_catalog_style(ordinary, style_name, pool)
            if picked:
                return picked['id']
        return None

    # Want online MusicBrainz lookup if we don't yet have specific recording/non-broad-pop tags
    wants_online = (
        not (evidence and evidence.get('hit'))
        and (player_style is None or broad_pop(genres))
        and bool(artists_list and title)
    )

    if song_style is not None:
        # Artist session compatible with this song's style wins if installed
        art_sess = artist_session_for_track(track)
        if art_sess and ordinary:
            match = _pick_best([
                e for e in ordinary
                if e.get('artist_session') == art_sess and song_style in (e.get('artist_styles') or ())
            ], pool)
            if match:
                return res(match['id'], f'Artist session · {art_sess} · {song_style}', style=song_style, evidence_source=ev_source, wants_online=wants_online)
        sp = resolve_style_preset(song_style)
        if sp:
            suffix = ' with artist context' if inferred_regional else ''
            why = f'{ev_source or "Song style"} · {song_style}{suffix}'
            return res(sp, why, style=song_style, evidence_source=ev_source, wants_online=wants_online)

    # 8. Artist session / explicit artist_rules
    if allow_artists:
        art_sess = artist_session_for_track(track)
        if art_sess and ordinary:
            match = _pick_best([e for e in ordinary if e.get('artist_session') == art_sess], pool)
            if match:
                return res(match['id'], f'Artist session · {art_sess}', evidence_source='Artist session', wants_online=wants_online)
        for artist_key, preset_name in (device.get('artist_rules') or {}).items():
            if norm(artist_key) in artists_norm:
                return res(preset_name, 'Artist rule', evidence_source='Artist rule', wants_online=wants_online)

    # 9. Curated ~180-artist style table fallback
    if allow_artists and art_style is not None:
        sp = resolve_style_preset(art_style)
        if sp:
            return res(sp, f'Artist fallback · {art_style}', style=art_style, evidence_source='Local artist table', wants_online=wants_online)

    # 10. Legacy explicit genre_rules
    if allow_genres:
        for genre in genres:
            for gkey, preset_name in (device.get('genre_rules') or {}).items():
                if norm(gkey) == norm(genre):
                    return res(preset_name, f'Genre rule · {genre}', evidence_source='Genre rule', wants_online=wants_online)

    # 11. Daily / baseline fallback
    daily_preset = device_daily_preset(device, config_dir, available_presets)
    if daily_preset:
        return res(daily_preset, 'Daily fallback · no confident song-style match', evidence_source='Baseline', is_fallback=True, wants_online=wants_online)

    return res('', 'Unmapped song; keeping current preset', is_fallback=True, wants_online=wants_online)


def device_daily_preset(
    device: dict,
    config_dir: Path,
    available_presets: set[str] | None = None,
) -> str:
    """Resolve the device's Daily baseline preset (explicit fallback -> catalog is_daily)."""
    if not device:
        return ''
    fallback = (device.get('fallback') or '').strip()
    if fallback:
        resolved = resolve_mode_preset(fallback, device, available_presets)
        if available_presets is None or resolved in available_presets:
            return resolved
        if fallback in available_presets:
            return fallback
    entries = load_catalog_entries(device, config_dir, available_presets)
    if entries:
        pool = device.get('pool') or 'smart'
        candidates = _eligible_candidates(entries, device)
        ordinary = [e for e in candidates if not _is_spatial(e)]
        daily = _pick_best([e for e in ordinary if e.get('is_daily')], pool)
        if daily:
            return daily['id']
    return ''


def _device_known_presets(
    device: dict,
    cfg: dict,
    config_dir: Path,
    available_presets: set[str] | None = None,
) -> set[str]:
    """Collect preset names associated with a device profile."""
    merged = _merge_device_with_global(device, cfg)
    known: set[str] = set()
    for p in (merged.get('fallback'), merged.get('low_latency_preset')):
        if p and p not in ('__bypass__', '__direct__'):
            known.add(p)
            resolved = resolve_mode_preset(p, merged, available_presets)
            if resolved:
                known.add(resolved)
    for mapping_key in ('style_presets', 'artist_rules', 'genre_rules', 'file_rules', 'remembered_songs', 'remembered_artists'):
        for p in (merged.get(mapping_key) or {}).values():
            if p:
                known.add(p)
    for rule in merged.get('tracks') or ():
        p = rule.get('preset')
        if p:
            known.add(p)
    for entry in load_catalog_entries(merged, config_dir, available_presets):
        if entry.get('id'):
            known.add(entry['id'])
    return known


def preset_belongs_to_other_device(
    preset_name: str,
    active_device: dict,
    cfg: dict,
    config_dir: Path,
    available_presets: set[str] | None = None,
) -> bool:
    """Return True when `preset_name` belongs to a different configured device profile."""
    if not preset_name or not active_device:
        return False
    devices = cfg.get('devices') or []
    if len(devices) < 2:
        return False
    active_id = active_device.get('id', '')
    active_known = _device_known_presets(active_device, cfg, config_dir, available_presets)
    if preset_name in active_known:
        return False
    for other in devices:
        if not isinstance(other, dict) or other.get('id', '') == active_id:
            continue
        if preset_name in _device_known_presets(other, cfg, config_dir, available_presets):
            return True
    return False


def build_qcy_catalog_from_manifest(manifest_path: Path) -> list[dict]:
    """Convert a QCY H3 EasyEffects export manifest.json into a modular catalog JSON."""
    raw = json.loads(manifest_path.read_text(encoding='utf-8'))
    entries = []

    genre_map = {
        'qcy-h3-c3-18-codex-latin-pulse': ('Latin', False),
        'qcy-h3-c3-23-codex-latin-pulse-drc': ('Latin', True),
        'qcy-h3-c3-19-codex-k-pop-punch': ('K-pop', False),
        'qcy-h3-c3-24-codex-k-pop-punch-drc': ('K-pop', True),
        'qcy-h3-c3-20-codex-anime-drive': ('Anime', False),
        'qcy-h3-c3-25-codex-anime-drive-drc': ('Anime', True),
        'qcy-h3-c3-21-codex-donna-disco': ('Disco', False),
        'qcy-h3-c3-26-codex-donna-disco-drc': ('Disco', True),
        'qcy-h3-c3-22-codex-80s-rock': ('Rock', False),
        'qcy-h3-c3-27-codex-80s-rock-drc': ('Rock', True),
    }
    session_map = {
        'qcy-h3-lab-20261024-latin-tropical': 'Tropical Latin Percussion',
        'qcy-h3-lab-20261024-nocturnal-synth-pop': 'Nocturnal Synth Pop',
        'qcy-h3-lab-20261024-vocal-storytellers': 'Vocal Storytellers',
        'qcy-h3-20261107-iron': 'Within Temptation - Iron',
        'qcy-h3-20261107-path-to-decay': 'Sirenia / Mortemia - The Path To Decay',
        'qcy-h3-20261119-sia-power': 'Sia Power and Chandelier',
    }
    artist_map = {
        'qcy-h3-c3-28-enya-deep-water': ('Enya', ('Atmospheric', 'Acoustic', 'Vocal pop')),
        'qcy-h3-c3-29-yousei-kalafina-cathedral': ('Yousei / Kalafina', ('Anime', 'Rock', 'Atmospheric')),
        'qcy-h3-c3-30-kate-bush-art-and-voice': ('Kate Bush', ('Vocal pop', 'Synth pop', 'Atmospheric', 'Rock')),
        'qcy-h3-current-xcx': ('Charli XCX', ('Electronic', 'Synth pop', 'Vocal pop', 'Disco')),
        'qcy-h3-20261119-sia-power': ('Sia', ('Vocal pop', 'Synth pop', 'Electronic')),
    }
    daily_style_map = {
        'qcy-h3-current-rock': (['Rock'], 100),
        'qcy-h3-c3-04-guitar-harmony': (['Rock'], 98),
        'qcy-h3-current-vocal': (['Vocal pop', 'Synth pop', 'Acoustic', 'Atmospheric'], 100),
        'qcy-h3-c3-03-vocal-pop': (['Vocal pop', 'Synth pop'], 96),
        'qcy-h3-pc-mkguh-stinger-vocal-acoustic': (['Acoustic'], 105),
        'qcy-h3-current-eighties': (['Disco'], 100),
        'qcy-h3-c3-06-eighties-and-disco': (['Disco'], 98),
        'qcy-h3-current-rave': (['Electronic'], 100),
        'qcy-h3-c3-05-s3rl-and-nightcore': (['Electronic'], 99),
        'qcy-h3-c3-02-xcx-unified': (['Electronic'], 97),
        'qcy-h3-c3-08-rap-articulation': (['Rap'], 100),
        'qcy-h3-rnb': (['Rap'], 95),
        'qcy-h3-current-pop': (['Vocal pop', 'K-pop', 'Anime'], 94),
        'qcy-h3-jkpop': (['K-pop', 'Anime'], 96),
    }

    for row in raw:
        name = row.get('name', '')
        if not name:
            continue
        mode = row.get('mode', '')
        base = name
        if base.endswith('-anc-on'):
            base = base[:-7]
        elif base.endswith('-anc-off'):
            base = base[:-8]
        classification = row.get('classification', 'processing')
        display = row.get('display_name', name)

        is_archived = 'archive' in base or 'native-' in base or 'saved-native-' in base
        is_manual_only = classification != 'processing'
        is_spatial = (
            'spatial' in base or '-ir-' in base or 'warm-immersive' in base
            or 'holographic' in base or base.endswith('-warm')
        )

        # Derive clean collection/category name
        if 'c3-' in base and 'codex-' in base and '-drc' in base:
            category = 'Codex DRC'
        elif 'c3-' in base and 'codex-' in base:
            category = 'Codex Genres'
        elif 'astra-' in base:
            category = 'Astra H3'
        elif 'pc-mkguh-' in base or '-pc-' in base:
            category = 'Desktop Ports'
        elif 'spatial' in base or '-ir-' in base or 'warm-immersive' in base:
            category = 'Spatial & Immersive'
        elif 'current-' in base:
            category = 'Daily & Core'
        elif 'lab-' in base or '202611' in base:
            category = 'Listening Sessions'
        elif is_archived:
            category = 'Archive'
        else:
            category = 'QCY H3 Library'

        entry = {
            'id': name,
            'rule_id': base,
            'label': display,
            'mode': mode,
            'category': category,
            'archived': is_archived,
            'manual_only': is_manual_only,
            'spatial': is_spatial,
            'is_daily': base == 'qcy-h3-current-daily',
            'tier': 'daily' if base.startswith('qcy-h3-current-') else '',
            'priority': 1 if mode == 'on' else 0,
        }
        if base in genre_map:
            entry['genre_style'], entry['dynamic'] = genre_map[base]
        if base in session_map:
            entry['session_name'] = session_map[base]
        if base in artist_map:
            entry['artist_session'], entry['artist_styles'] = artist_map[base][0], list(artist_map[base][1])
        if base in daily_style_map:
            entry['styles'], entry['style_score'] = daily_style_map[base]
        entries.append(entry)

    return entries
