"""Musical style taxonomy, curated artist priors, and local metadata helpers.

Ported from JamesDSP-Control (SongStyles, AutomaticSelection.style, SongChoices)
with zero device-specific assumptions so any EasyEffects preset bank can map
onto these canonical styles.
"""
from pathlib import Path
import re
import unicodedata
from urllib.parse import unquote, urlparse

STYLES = (
    'Rock',
    'Electronic',
    'Vocal pop',
    'Synth pop',
    'Disco',
    'K-pop',
    'Anime',
    'Latin',
    'Rap',
    'Acoustic',
    'Atmospheric',
)

STYLE_TOKENS = (
    ('Rock', frozenset({
        'hard rock', 'alternative rock', 'alternative', 'alt rock', 'alt-rock',
        'pop rock', 'pop-rock', 'punk rock', 'pop punk', 'pop-punk',
        'gothic rock', 'symphonic metal', 'heavy metal', 'metal', 'rock',
        'soft rock', 'indie rock', 'classic rock', 'arena rock',
        'progressive rock', 'prog rock', 'post-punk', 'shoegaze', 'grunge',
        'nu metal', 'nu-metal', 'power metal', 'melodic metal', 'hardcore punk',
        'emo', 'garage rock', 'psychedelic rock', 'blues rock', 'glam rock',
        'britpop', 'rock & roll', 'rock and roll',
    })),
    ('Acoustic', frozenset({
        'acoustic', 'acoustic pop', 'folk', 'indie folk', 'folk pop',
        'folk-pop', 'singer-songwriter', 'singer/songwriter', 'country',
        'country pop', 'americana', 'bluegrass', 'unplugged', 'bossa nova',
        'mpb',
    })),
    ('Atmospheric', frozenset({
        'ambient', 'new age', 'celtic', 'classical', 'choral', 'soundtrack',
        'film score', 'score', 'orchestral', 'cinematic', 'dream pop',
        'dream-pop', 'ethereal', 'chillout', 'downtempo', 'lo-fi', 'lofi',
        'jazz', 'smooth jazz', 'blues', 'piano',
    })),
    ('Latin', frozenset({
        'reggaeton', 'reggaeton pop', 'latin', 'latin pop', 'musica latina',
        'urbano latino', 'latin urban', 'latin rock', 'merengue', 'salsa',
        'tropical', 'bachata', 'cumbia', 'samba', 'pagode', 'sertanejo',
        'forro', 'axe', 'funk brasileiro', 'brazilian funk', 'baile funk',
        'brazilian',
    })),
    ('K-pop', frozenset({
        'k-pop', 'kpop', 'korean pop', 'k-r&b', 'k-hip-hop',
    })),
    ('Anime', frozenset({
        'j-pop', 'jpop', 'anime', 'anison', 'j-rock', 'jrock', 'city pop',
        'visual kei', 'vocaloid',
    })),
    ('Synth pop', frozenset({
        'synth-pop', 'synthpop', 'synth pop', 'electropop', 'electro-pop',
        'new wave', 'synthwave', 'retrowave', 'darkwave', 'indie pop',
        'indie-pop', 'bedroom pop', 'chamber pop', 'indie',
    })),
    ('Disco', frozenset({
        'disco', 'nu-disco', 'nu disco', 'boogie', 'motown', 'dance-pop',
        'dance pop', 'hi-nrg', 'funk', 'soul', 'neo-soul', 'neo soul',
        'gospel',
    })),
    ('Electronic', frozenset({
        'dance', 'eurodance', 'trance', 'hardcore', 'happy hardcore',
        'techno', 'house', 'edm', 'electronic', 'electronica', 'electro',
        'hyperpop', 'club', 'dubstep', 'drum and bass', 'drum & bass',
        'dnb', 'd&b', 'future bass', 'progressive house', 'deep house',
        'tech house', 'big room', 'hardstyle', 'uk garage', 'breakbeat',
        'idm', 'vaporwave', 'phonk', 'nightcore',
    })),
    ('Rap', frozenset({
        'hip hop', 'hip-hop', 'rap', 'trap', 'drill', 'grime', 'boom bap',
        'gangsta rap', 'conscious hip hop', 'r&b', 'rhythm and blues',
        'contemporary r&b', 'alternative r&b',
    })),
    ('Vocal pop', frozenset({
        'pop', 'art pop', 'art-pop', 'baroque pop', 'power pop', 'teen pop',
        'ballad', 'adult contemporary',
    })),
)

BROAD_POP_TOKENS = frozenset({
    'pop', 'dance-pop', 'dance pop', 'synth-pop', 'synthpop', 'synth pop',
    'electropop', 'electro-pop',
})

ARTIST_STYLE_GROUPS = (
    ('Latin', (
        'shakira', 'karol g', 'pitbull', 'bad bunny', 'daddy yankee',
        'j balvin', 'maluma', 'anitta', 'don omar', 'natti natasha', 'becky g',
        'rosalia', 'feid', 'rauw alejandro', 'luisa sonza', 'ludmilla',
        'pabllo vittar', 'cnco',
    )),
    ('K-pop', (
        'aespa', 'blackpink', 'black pink', 'itzy', 'jennie', 'twice',
        'newjeans', 'ive', 'le sserafim', 'red velvet', 'girls generation',
        'stray kids', 'seventeen', 'enhypen', 'babymonster', 'illit',
        'katseye', 'xg', 'bts', 'exo', 'shinee', 'taeyeon', 'iu', 'chungha',
        'sunmi', 'hwasa', 'rose', 'jisoo', 'nayeon', 'nmixx', 'g-idle', 'txt',
        'ateez', 'jeon somi',
    )),
    ('Anime', (
        'lisa', 'aimer', 'ado', 'yoasobi', 'eir aoi', 'reona', 'claris',
        'kalafina', 'yousei teikoku', '妖精帝國', '妖精帝国', 'garnidelia',
        'fripside', 'rika mayama', 'reol', 'machico', 'kenshi yonezu',
        'official hige dandism', 'radwimps', 'babymetal', 'utada hikaru',
        'hikaru utada', 'perfume', 'kyary pamyu pamyu', 'fujii kaze',
        'faylan', 'galileo galilei',
    )),
    ('Disco', (
        'abba', 'donna summer', 'laura branigan', 'pet shop boys',
        'duran duran', 'a-ha', 'tears for fears', 'madonna', 'kylie minogue',
        'michael jackson', 'bee gees', 'earth, wind & fire', 'chic',
        'depeche mode', 'new order', 'cyndi lauper', 'gloria gaynor',
        'jessie ware', 'daryl hall & john oates', 'hall & oates',
        'ceelo green', 'cee-lo green', 'gnarls barkley',
    )),
    ('Rock', (
        'boston', 'guns n\' roses', 'guns n roses', 'journey', 'iron maiden',
        'inxs', 'the cranberries', 'arctic monkeys', 'roxette', 'paramore',
        'linkin park', 'evanescence', 'foo fighters', 'green day',
        'fleetwood mac', 'bon jovi', 'the killers', 'nirvana', 'metallica',
        'ac/dc', 'pat benatar', 'within temptation', 'queen', 'coldplay',
        'muse', 'system of a down', 'bring me the horizon', 'nightwish',
        'epica', 'sirenia', 'mortemia', 'radiohead', 'red hot chili peppers',
        'my chemical romance', 'fall out boy', 'blink-182', 'slipknot',
        'rammstein', 'deftones', 'manowar', 'scorpions', 'def leppard',
        'heart',
    )),
    ('Electronic', (
        's3rl', 'dj s3rl', 'nightcore', 'helblinde', 'hellblinde', 'cascada',
        'basshunter', 'scooter', 'darren styles', 'charli xcx', 'david guetta',
        'calvin harris', 'daft punk', 'avicii', 'tiesto', 'martin garrix',
        'deadmau5', 'skrillex', 'disclosure', 'fred again', 'flume',
        'porter robinson', 'madeon', 'zedd', 'kygo', 'marshmello',
        'alan walker', 'sophie', 'armin van buuren', 'pendulum', 'krewella',
        'manian', 'tune up!', 'aqua', 'la bouche', 'corona',
    )),
    ('Vocal pop', (
        'kate bush', 'cher', 'monetochka', 'монеточка', 'olivia rodrigo',
        'lady gaga', 'rihanna', 'beyonce', 'dua lipa', 'taylor swift',
        'sabrina carpenter', 'britney spears', 'chappell roan', 'bjork',
        'fka twigs', 'sza', 'leona lewis', 'carly simon', 'carole king',
        'pussycat dolls', 'sia', 'billie eilish', 'ariana grande',
        'lana del rey', 'the weeknd', 'adele', 'bruno mars', 'whitney houston',
        'mariah carey', 'celine dion', 'lorde', 'troye sivan', 'katy perry',
        'miley cyrus', 'selena gomez', 'demi lovato', 'ava max',
        'ellie goulding', 'florence + the machine', 'sam smith', 'halsey',
        'tate mcrae', 'gracie abrams', 'pink', 'p!nk', 'christina aguilera',
        'kelly clarkson', 'kesha', 'm2m', 't.a.t.u.', 'marina',
        'gwen stefani', 'no doubt', 'christina perri', 'suzanne vega',
    )),
    ('Rap', (
        'doja cat', 'nelly', 'fergie', 'eminem', 'nicki minaj',
        'kendrick lamar', 'drake', 'kanye west', 'ye', 'travis scott',
        'post malone', 'cardi b', 'megan thee stallion', 'future',
        'metro boomin', '21 savage', 'playboi carti', 'tyler, the creator',
        'frank ocean', 'jay-z', '50 cent', 'snoop dogg', 'dr. dre', 'tupac',
        '2pac', 'notorious b.i.g.', 'lil wayne', 'ice spice', 'central cee',
    )),
    ('Atmospheric', (
        'enya',
    )),
    ('Acoustic', (
        'fleet foxes', 'leann rimes',
    )),
)

_TOKEN_SPLIT = re.compile(r'[;,/|]')
_ARTIST_SPLIT = re.compile(r'\s*[;,]\s*|\s+(?:feat\.?|ft\.?)\s+', re.IGNORECASE)
_GENERIC_AUDIO_TITLES = frozenset({
    'audio', 'audio.mp3', 'audio.ogg', 'audio.wav', 'audio.flac', 'audio.m4a',
    'song', 'song.mp3', 'song.ogg', 'track', 'track.mp3',
})
_OSU_DIR_RE = re.compile(r'^(?:\d+\s+)?(.+?)\s+-\s+(.+)$')


def strip_diacritics(text: str) -> str:
    decomposed = unicodedata.normalize('NFKD', text or '')
    return ''.join(ch for ch in decomposed if unicodedata.category(ch) != 'Mn')


def norm(text: str) -> str:
    return ' '.join(unicodedata.normalize('NFKC', text or '').casefold().split())


def canonical(text: str) -> str:
    return ' '.join(strip_diacritics(unicodedata.normalize('NFKC', text or '')).casefold().split())


def split_artists(artists) -> list[str]:
    if isinstance(artists, str):
        artists = [artists]
    out = []
    for item in artists or ():
        for part in str(item).split(';'):
            part = part.strip()
            if part:
                out.append(part)
    return out


def primary_artist(artists) -> str:
    items = split_artists(artists)
    if not items:
        return ''
    first = _ARTIST_SPLIT.split(items[0], maxsplit=1)[0].strip()
    return canonical(first)


def style_from_tags(tags) -> str | None:
    tokens = set()
    for tag in tags or ():
        for part in _TOKEN_SPLIT.split(str(tag)):
            c = canonical(part)
            if c:
                tokens.add(c)
    if not tokens:
        return None
    for style, vocab in STYLE_TOKENS:
        if tokens & vocab:
            return style
    return None


def broad_pop(tags) -> bool:
    tokens = []
    for tag in tags or ():
        for part in _TOKEN_SPLIT.split(str(tag)):
            c = canonical(part)
            if c:
                tokens.append(c)
    return bool(tokens) and all(t in BROAD_POP_TOKENS for t in tokens)


def _artist_pattern(name: str) -> re.Pattern:
    return re.compile(r'(?<![\w])' + re.escape(name) + r'(?![\w])', re.UNICODE)


_COMPILED_ARTIST_STYLES = tuple(
    (style, tuple(_artist_pattern(name) for name in names))
    for style, names in ARTIST_STYLE_GROUPS
)


def artist_style(artists) -> str | None:
    joined = canonical(' ; '.join(split_artists(artists)))
    if not joined:
        return None
    for style, patterns in _COMPILED_ARTIST_STYLES:
        if any(pat.search(joined) for pat in patterns):
            return style
    return None


def title_style_hint(title: str) -> str | None:
    low = canonical(title)
    if not low:
        return None
    if 'nightcore' in low or 'hardstyle' in low or 'eurobeat' in low:
        return 'Electronic'
    if 'unplugged' in low or 'acoustic' in low:
        return 'Acoustic'
    return None


def _parse_osu_beatmap(folder: Path, audio_name: str) -> tuple[str, str] | None:
    try:
        candidates = sorted(folder.glob('*.osu'))[:8]
    except OSError:
        return None
    fallback_meta = None
    for osu_file in candidates:
        try:
            text = osu_file.read_text(encoding='utf-8', errors='ignore')
        except OSError:
            continue
        artist = title = audio = ''
        for line in text.splitlines()[:120]:
            if line.startswith('AudioFilename:'):
                audio = line.split(':', 1)[1].strip()
            elif line.startswith('Title:'):
                title = line.split(':', 1)[1].strip()
            elif line.startswith('Artist:'):
                artist = line.split(':', 1)[1].strip()
            elif line.startswith('[Difficulty]') or line.startswith('[Events]'):
                break
        if artist and title:
            if audio and audio.casefold() == audio_name.casefold():
                return artist, title
            if fallback_meta is None:
                fallback_meta = (artist, title)
    return fallback_meta


def recover_local_metadata(track: dict) -> dict:
    """Fill missing artist/title on local file:// tracks from osu! beatmap/folder names.

    Never overwrites existing non-generic MPRIS tags, and never touches remote streams.
    """
    artists = split_artists(track.get('artists', []))
    title = (track.get('title') or '').strip()
    generic_title = not title or title.casefold() in _GENERIC_AUDIO_TITLES
    if artists and not generic_title:
        return track
    url = urlparse(track.get('url') or '')
    if url.scheme != 'file' or url.netloc not in ('', 'localhost'):
        return track
    path = Path(unquote(url.path))
    folder = path.parent
    inferred_artist = ''
    inferred_title = ''

    # 1. Try filename stem "Artist - Title" (skip generic stems like audio.mp3)
    stem = path.stem.strip()
    if stem and path.name.casefold() not in _GENERIC_AUDIO_TITLES:
        m = _OSU_DIR_RE.match(stem)
        if m:
            inferred_artist, inferred_title = m.group(1).strip(), m.group(2).strip()

    # 2. Try osu! beatmap metadata or beatmap folder "<id> Artist - Title"
    if not (inferred_artist and inferred_title) and folder.name:
        m = _OSU_DIR_RE.match(folder.name.strip())
        if m:
            inferred_artist, inferred_title = m.group(1).strip(), m.group(2).strip()
        if not (inferred_artist and inferred_title):
            osu_meta = _parse_osu_beatmap(folder, path.name)
            if osu_meta:
                inferred_artist, inferred_title = osu_meta

    if not inferred_artist and not inferred_title:
        return track

    updated = dict(track)
    if not artists and inferred_artist:
        updated['artists'] = split_artists(inferred_artist)
    if generic_title and inferred_title:
        updated['title'] = inferred_title
    updated['metadata_recovered'] = True
    return updated
