import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import Mock, patch

REPO = Path(__file__).resolve().parents[1]
BIN_PATH = REPO / 'dots/.local/bin/music-eq'
LIB_DIR = REPO / 'dots/.local/lib/music-eq'
if str(LIB_DIR) not in sys.path:
    sys.path.insert(0, str(LIB_DIR))

loader = importlib.machinery.SourceFileLoader('music_eq_smart_bin', str(BIN_PATH))
spec = importlib.util.spec_from_loader(loader.name, loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)

from catalog import build_qcy_catalog_from_manifest, resolve_device_profile, select_smart  # noqa: E402
from musicbrainz import MusicBrainzClient, MusicBrainzFailure, matching_musicbrainz_recording  # noqa: E402
from styles import broad_pop, recover_local_metadata, style_from_tags  # noqa: E402


class SmartSelectionAndModularityTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def test_new_user_modular_style_mapping_with_any_output(self):
        cfg = dict(
            m.DEFAULT,
            devices=[{
                'id': 'studio',
                'name': 'My Studio Headphones',
                'match_prefixes': ['*'],
                'fallback': 'my-daily',
                'style_presets': {
                    'Rock': 'my-rock',
                    'Electronic': 'my-edm',
                    'K-pop': 'my-kpop',
                },
                'remembered_songs': {},
                'remembered_artists': {},
                'pool': 'smart',
                'pool_prefer': False,
            }],
        )
        dev, matched = resolve_device_profile(cfg, 'alsa_output.usb-Any_DAC_1234.analog-stereo')
        self.assertTrue(matched)
        self.assertEqual(dev['id'], 'studio')

        # Matches via player genre
        r1 = select_smart(dict(source='spotify', artists=['Indie Band'], title='Riff', genres=['Alternative Rock']), cfg, dev, self.root)
        self.assertEqual(r1['preset'], 'my-rock')
        self.assertFalse(r1['is_fallback'])

        # Matches via offline curated artist table when player sends no genre
        r2 = select_smart(dict(source='spotify', artists=['TWICE'], title='Candy Pop', genres=[]), cfg, dev, self.root)
        self.assertEqual(r2['preset'], 'my-kpop')

        # Unmapped style falls back to Daily and requests MusicBrainz online lookup
        r3 = select_smart(dict(source='spotify', artists=['Unknown Artist'], title='Mystery', genres=[]), cfg, dev, self.root)
        self.assertEqual(r3['preset'], 'my-daily')
        self.assertTrue(r3['is_fallback'])
        self.assertTrue(r3['wants_online_lookup'])

    def test_usb_prefix_matches_both_pro_audio_and_analog_stereo(self):
        cfg = dict(
            m.DEFAULT,
            devices=[
                {'id': 'qcy', 'name': 'QCY H3', 'match_prefixes': ['alsa_output.usb-Jieli_Technology_'], 'fallback': 'qcy-daily'},
                {'id': 'p2', 'name': 'HyperX', 'match_prefixes': ['alsa_output.pci-0000_0b_00.3.'], 'fallback': 'p2-daily'},
            ],
        )
        for sink in (
            'alsa_output.usb-Jieli_Technology_USB_Composite_Device_4250-00.pro-output-0',
            'alsa_output.usb-Jieli_Technology_USB_Composite_Device_4250-00.analog-stereo',
        ):
            dev, ok = resolve_device_profile(cfg, sink)
            self.assertTrue(ok)
            self.assertEqual(dev['id'], 'qcy')
        dev2, ok2 = resolve_device_profile(cfg, 'alsa_output.pci-0000_0b_00.3.analog-stereo')
        self.assertTrue(ok2)
        self.assertEqual(dev2['id'], 'p2')

    def test_qcy_modes_pools_and_spatial_exclusion(self):
        manifest = [
            {'name': 'qcy-h3-current-daily-anc-on', 'mode': 'on', 'classification': 'processing', 'display_name': 'Daily ON'},
            {'name': 'qcy-h3-current-daily-anc-off', 'mode': 'off', 'classification': 'processing', 'display_name': 'Daily OFF'},
            {'name': 'qcy-h3-c3-22-codex-80s-rock-anc-on', 'mode': 'on', 'classification': 'processing', 'display_name': 'Rock EQ ON'},
            {'name': 'qcy-h3-c3-22-codex-80s-rock-anc-off', 'mode': 'off', 'classification': 'processing', 'display_name': 'Rock EQ OFF'},
            {'name': 'qcy-h3-c3-27-codex-80s-rock-drc-anc-on', 'mode': 'on', 'classification': 'processing', 'display_name': 'Rock DRC ON'},
            {'name': 'qcy-h3-c3-27-codex-80s-rock-drc-anc-off', 'mode': 'off', 'classification': 'processing', 'display_name': 'Rock DRC OFF'},
            {'name': 'qcy-h3-codex-spatial-cinema-anc-on', 'mode': 'on', 'classification': 'processing', 'display_name': 'Spatial Cinema ON'},
            {'name': 'qcy-h3-native-bypass-anc-on', 'mode': 'on', 'classification': 'bypass-control', 'display_name': 'Bypass'},
        ]
        mpath = self.root / 'manifest.json'
        mpath.write_text(json.dumps(manifest))
        cat = build_qcy_catalog_from_manifest(mpath)
        cat_path = self.root / 'qcy.json'
        cat_path.write_text(json.dumps(cat))

        dev = {
            'id': 'qcy',
            'name': 'QCY H3',
            'match_prefixes': ['*'],
            'fallback': 'qcy-h3-current-daily-anc-on',
            'mode': 'on',
            'mode_labels': {'on': 'ANC ON', 'off': 'ANC OFF'},
            'mode_suffixes': {'on': '-anc-on', 'off': '-anc-off'},
            'pool': 'smart',
            'pool_prefer': False,
            'presets_catalog': str(cat_path),
            'style_presets': {},
            'remembered_songs': {},
            'remembered_artists': {},
        }
        track = dict(source='spotify', artists=['Heart'], title='Alone', genres=['Classic Rock'])
        # Smart prefers EQ-only genre over DRC, never picks Spatial Cinema
        r_on = select_smart(track, m.DEFAULT, dev, self.root)
        self.assertEqual(r_on['preset'], 'qcy-h3-c3-22-codex-80s-rock-anc-on')

        # Switching to ANC OFF adapts automatically
        dev['mode'] = 'off'
        r_off = select_smart(track, m.DEFAULT, dev, self.root)
        self.assertEqual(r_off['preset'], 'qcy-h3-c3-22-codex-80s-rock-anc-off')

        # DRC pool picks DRC preset
        dev['mode'] = 'on'
        dev['pool'] = 'drc'
        r_drc = select_smart(track, m.DEFAULT, dev, self.root)
        self.assertEqual(r_drc['preset'], 'qcy-h3-c3-27-codex-80s-rock-drc-anc-on')

        # Remembered song choice survives ANC ON -> OFF switch via mode suffix adaptation
        from catalog import song_choice_key
        dev['remembered_songs'][song_choice_key(track)] = 'qcy-h3-c3-27-codex-80s-rock-drc-anc-on'
        dev['mode'] = 'off'
        r_mem = select_smart(track, m.DEFAULT, dev, self.root)
        self.assertEqual(r_mem['preset'], 'qcy-h3-c3-27-codex-80s-rock-drc-anc-off')

    def test_musicbrainz_strict_matching_cache_and_offline_backoff(self):
        mbid = '11111111-2222-3333-4444-555555555555'
        search_payload = {
            'recordings': [
                {
                    'id': mbid,
                    'title': 'State of Grace',
                    'length': 295000,
                    'disambiguation': '',
                    'artist-credit': [{'name': 'Taylor Swift', 'joinphrase': ''}],
                    'releases': [{'title': 'Red'}],
                },
                {
                    'id': 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
                    'title': 'State of Grace',
                    'length': 295000,
                    'disambiguation': 'acoustic version',
                    'artist-credit': [{'name': 'Taylor Swift', 'joinphrase': ''}],
                    'releases': [{'title': 'Red'}],
                },
            ]
        }
        rec_payload = {
            'id': mbid,
            'genres': [{'name': 'arena rock', 'count': 3}],
            'tags': [{'name': 'pop rock', 'count': 2}],
        }
        track = dict(source='spotify', artists=['Taylor Swift'], title='State of Grace', album='Red', duration_ms=295500, genres=['Pop'])
        self.assertEqual(matching_musicbrainz_recording(search_payload, track), mbid)

        calls = []
        def fake_http(url):
            calls.append(url)
            if 'recording?fmt=json' in url:
                return 200, json.dumps(search_payload), 0.0
            return 200, json.dumps(rec_payload), 0.0

        cache_file = self.root / 'mb.json'
        client = MusicBrainzClient(cache_path=cache_file, http_get=fake_http, min_interval=0.0)
        ev = client.lookup(track)
        self.assertIsNotNone(ev)
        self.assertEqual(style_from_tags(ev['tags']), 'Rock')
        self.assertEqual(len(calls), 2)

        # Second lookup hits disk cache (zero network calls)
        client2 = MusicBrainzClient(cache_path=cache_file, http_get=fake_http, min_interval=0.0)
        ev2 = client2.lookup(track)
        self.assertEqual(ev2['tags'], ev['tags'])
        self.assertEqual(len(calls), 2)

        # Specific MusicBrainz Rock tag overrides broad "Pop" player tag!
        self.assertTrue(broad_pop(['Pop']))
        dev = {'id': 'd', 'style_presets': {'Rock': 'rock-preset', 'Vocal pop': 'pop-preset'}, 'fallback': 'daily'}
        res = select_smart(track, m.DEFAULT, dev, self.root, evidence=ev2)
        self.assertEqual(res['preset'], 'rock-preset')
        self.assertIn('MusicBrainz', res['reason'])

        # Offline transport error enters backoff and never raises
        def offline_http(url):
            raise MusicBrainzFailure('Offline', transport=True)
        offline_client = MusicBrainzClient(cache_path=self.root / 'mb_off.json', http_get=offline_http, min_interval=0.0)
        self.assertIsNone(offline_client.lookup(track))
        self.assertGreater(offline_client.status_summary()['backoff_remaining_s'], 0)

    def test_osu_folder_metadata_recovery_prevents_waiting_stall(self):
        raw = dict(
            source='jukebox',
            url="file:///mnt/SSD/Games/osu!/Songs/2383558%20Krewella%20-%20Can't%20Control%20Myself%20(Nightcore%20Mix)/audio.mp3",
            artists=[],
            title='audio.mp3',
            genres=[],
            playing=True,
        )
        recovered = recover_local_metadata(raw)
        self.assertEqual(recovered['artists'], ['Krewella'])
        self.assertEqual(recovered['title'], "Can't Control Myself (Nightcore Mix)")

    def test_timed_pause_and_daily_refinement_bypass_cooldown(self):
        with patch.object(m, 'CONFIG', self.root / 'config.json'), \
             patch.object(m, 'STATE', self.root / 'state.json'), \
             patch.object(m, 'SESSION', self.root / 'session.json'), \
             patch.object(m, 'MANUAL', self.root / 'manual.json'), \
             patch.object(m, 'PAUSE_FILE', self.root / 'pause.json'), \
             patch.object(m, 'RUNTIME', self.root), \
             patch.object(m, 'PRESETS', self.root / 'presets'):
            (self.root / 'presets').mkdir()
            for pname in ('daily', 'rock-p', 'spatial'):
                m.write(self.root / 'presets' / f'{pname}.json', {'output': {'limiter#0': {}, 'equalizer#0': {}}})
            cfg = dict(
                m.DEFAULT,
                online_lookup=True,
                cooldown_ms=120000,
                devices=[{
                    'id': 'd1', 'name': 'Headset', 'match_prefixes': ['*'],
                    'fallback': 'daily', 'style_presets': {'Rock': 'rock-p'},
                    'remembered_songs': {}, 'remembered_artists': {},
                }],
            )
            m.write(m.CONFIG, cfg)
            current = {'preset': 'spatial', 'gain': '-1.0'}
            loads = []
            def fake_ex(cmd):
                if cmd == 'get_last_loaded_preset:output': return current['preset']
                if cmd == 'get_global_bypass': return '2'
                if cmd == 'get_property:output:limiter:0:outputGain': return current['gain']
                return ''
            def fake_apply(name, gain):
                current['preset'] = name; loads.append(name)

            mb = Mock()
            mb.cached.return_value = None
            mb.status_summary.return_value = {'cached_entries': 0, 'backoff_remaining_s': 0, 'last_status': 'Ready'}

            w = m.Watcher.__new__(m.Watcher)
            w.key = None; w.last = None; w.before = None; w.held = False; w.observed = None; w.manual_id = None
            w._mb_client = mb
            track = dict(source='spotify', player='spotify', url='spotify:track:1', title='Mystery Rock', artists=['Band X'], genres=[], playing=True)
            w.tracks = lambda c: [track]
            w.check_osu_active = lambda: False

            with patch.object(m, 'run', return_value=Mock(returncode=1)), \
                 patch.object(m, 'route', return_value='sink-1'), \
                 patch.object(m, 'exchange', side_effect=fake_ex), \
                 patch.object(m, 'controls', return_value={}), \
                 patch.object(m, 'apply', side_effect=fake_apply):
                # 1. Timed pause holds current preset
                m.set_timed_pause(15)
                w.update()
                self.assertEqual(current['preset'], 'spatial')
                self.assertEqual(loads, [])

                # 2. Resume applies Daily fallback immediately
                m.clear_timed_pause()
                w.update()
                self.assertEqual(current['preset'], 'daily')

                # 3. MusicBrainz returns Rock tag 1s later -> refines immediately despite 120s cooldown!
                mb.cached.return_value = {'tags': ['hard rock'], 'source': 'MusicBrainz recording tags', 'hit': True}
                w.update()
                self.assertEqual(current['preset'], 'rock-p')
                self.assertEqual(loads, ['daily', 'rock-p'])

                # 4. Status payload merges state cleanly without duplicate keyword errors
                payload = m._build_status_payload(cfg)
                self.assertEqual(payload['active_device_id'], 'd1')
                self.assertEqual(payload['current_preset'], 'rock-p')
                self.assertEqual(payload['paused_remaining_s'], 0)

    def test_controls_skips_unexposed_plugin_properties(self):
        with patch.object(m, 'PRESETS', self.root):
            m.write(self.root / 'complex.json', {
                'output': {
                    'stereo_tools#0': {'middle-level': 0.0, 'bypass': False},
                    'limiter#0': {'output-gain': -1.0},
                }
            })
            def fake_ex(cmd):
                if 'middleLevel' in cmd:
                    return 'error: unknown property'
                if 'bypass' in cmd:
                    return 'false'
                if 'outputGain' in cmd:
                    return '-1.0'
                return ''
            with patch.object(m, 'exchange', side_effect=fake_ex):
                snap = m.controls('complex')
            self.assertNotIn('output:stereo_tools:0:middleLevel', snap)
            self.assertEqual(snap['output:stereo_tools:0:bypass'], 'false')
            self.assertEqual(snap['output:limiter:0:outputGain'], '-1.0')

    def test_route_prefers_live_pipewire_and_default_sink_over_stale_easyeffectsrc(self):
        from types import SimpleNamespace
        cfg_dir = self.root / 'cfg'
        rc = cfg_dir / 'easyeffects/db/easyeffectsrc'
        rc.parent.mkdir(parents=True)
        rc.write_text('[StreamOutputs]\noutputDevice=stale.pci.sink\n')
        fake_wpctl = SimpleNamespace(returncode=0, stdout='  * node.name = "live.usb.sink"\n', stderr='')
        with patch.dict(os.environ, {'XDG_CONFIG_HOME': str(cfg_dir)}), \
                patch.object(m, '_live_easyeffects_output', return_value=''), \
                patch.object(m, 'run', return_value=fake_wpctl):
            self.assertEqual(m.route(), 'live.usb.sink')

        # Virtual easyeffects_sink default falls back to persisted outputDevice=
        fake_virtual = SimpleNamespace(returncode=0, stdout='  * node.name = "easyeffects_sink"\n', stderr='')
        with patch.dict(os.environ, {'XDG_CONFIG_HOME': str(cfg_dir)}), \
                patch.object(m, '_live_easyeffects_output', return_value=''), \
                patch.object(m, 'run', return_value=fake_virtual):
            self.assertEqual(m.route(), 'stale.pci.sink')

        # Explicit useDefaultOutputDevice=false honors outputDevice=
        rc.write_text('[StreamOutputs]\nuseDefaultOutputDevice=false\noutputDevice=pinned.sink\n')
        with patch.dict(os.environ, {'XDG_CONFIG_HOME': str(cfg_dir)}), \
                patch.object(m, '_live_easyeffects_output', return_value='live.usb.sink'):
            self.assertEqual(m.route(), 'pinned.sink')

    def test_apply_handles_missing_limiter_on_previous_preset(self):
        m.write(self.root / 'prev.json', {'output': {'equalizer#0': {'input-gain': -2.0}}})
        m.write(self.root / 'next.json', {'output': {'limiter#0': {'output-gain': -1.0}, 'equalizer#0': {'input-gain': -3.0}}})
        self.assertIsNone(m._parse_output_gain('error_plugin_not_found'))
        self.assertEqual(m._parse_output_gain('-1.5'), '-1.5')
        with patch.object(m, 'PRESETS', self.root), \
                patch.object(m, 'exchange', side_effect=['', 'next', '-3.0']) as ex:
            m.apply('next', m._parse_output_gain('error_plugin_not_found'))
            self.assertFalse(any('set_property:output:limiter:0:outputGain' in c.args[0] for c in ex.call_args_list))

    def test_device_switch_and_other_device_preset_applies_daily_baseline_when_idle(self):
        cfg_path = self.root / 'config.json'
        state_path = self.root / 'state.json'
        session_path = self.root / 'session.json'
        manual_path = self.root / 'manual.json'
        presets_dir = self.root / 'presets'
        presets_dir.mkdir()
        for pname in (
            'qcy-h3-current-daily-anc-on',
            'qcy-h3-current-daily-anc-off',
            'qcy-h3-spatial-anc-on',
            'mkguh-stinger-dance-synth-pop',
            'mkguh-stinger-guitar-anime-rock',
        ):
            m.write(presets_dir / f'{pname}.json', {'output': {'limiter#0': {}, 'equalizer#0': {}}})

        cfg = dict(
            m.DEFAULT,
            devices=[
                {
                    'id': 'qcy-h3',
                    'name': 'QCY H3 (USB)',
                    'match_prefixes': ['alsa_output.usb-Jieli_'],
                    'fallback': 'qcy-h3-current-daily-anc-on',
                    'mode': 'on',
                    'mode_labels': {'on': 'ANC ON', 'off': 'ANC OFF'},
                    'mode_suffixes': {'on': '-anc-on', 'off': '-anc-off'},
                },
                {
                    'id': 'hyperx-stinger',
                    'name': 'HyperX Cloud Stinger (P2)',
                    'match_prefixes': ['alsa_output.pci-0000_0b_00.3.'],
                    'fallback': 'mkguh-stinger-dance-synth-pop',
                    'style_presets': {'Anime': 'mkguh-stinger-guitar-anime-rock'},
                },
            ],
        )
        m.write(cfg_path, cfg)

        live = {
            'preset': 'mkguh-stinger-guitar-anime-rock',
            'sink': 'alsa_output.usb-Jieli_Composite.analog-stereo',
            'gain': '-0.5',
            'loads': [],
        }

        def fake_exchange(cmd):
            if cmd == 'get_last_loaded_preset:output':
                return live['preset']
            if cmd == 'get_global_bypass':
                return '2'
            if cmd == 'get_property:output:limiter:0:outputGain':
                return live['gain']
            raise AssertionError(cmd)

        def fake_apply(name, gain, **kwargs):
            live['preset'] = name
            live['loads'].append(name)

        with patch.object(m, 'CONFIG', cfg_path), \
                patch.object(m, 'STATE', state_path), \
                patch.object(m, 'SESSION', session_path), \
                patch.object(m, 'MANUAL', manual_path), \
                patch.object(m, 'RUNTIME', self.root), \
                patch.object(m, 'PRESETS', presets_dir), \
                patch.object(m, 'route', side_effect=lambda: live['sink']), \
                patch.object(m, 'run', return_value=Mock(returncode=1)), \
                patch.object(m, 'exchange', side_effect=fake_exchange), \
                patch.object(m, 'controls', return_value={}), \
                patch.object(m, 'apply', side_effect=fake_apply):
            w = m.Watcher.__new__(m.Watcher)
            w.key = None; w.last = None; w.before = None; w.held = False
            w.observed = None; w.manual_id = None; w.override_device = None
            w.active_device = None; w._resume_requested = False
            w.tracks = lambda c: []
            w.check_osu_active = lambda: False

            # 1. Woke up on QCY H3 while a HyperX preset was still loaded -> auto-switches to QCY Gold Daily!
            w.update()
            self.assertEqual(live['preset'], 'qcy-h3-current-daily-anc-on')
            self.assertEqual(w.active_device, 'qcy-h3')
            self.assertIsNone(w.before)  # Must NOT record Stinger preset as restore target for QCY

            # 2. User switches QCY mode ANC ON -> ANC OFF while idle -> adapts to ANC OFF Gold Daily
            cfg['devices'][0]['mode'] = 'off'
            m.write(cfg_path, cfg)
            w.update()
            self.assertEqual(live['preset'], 'qcy-h3-current-daily-anc-off')

            # 3. User manually picks Spatial preset on QCY while playing Eglantine -> respected & held
            live['preset'] = 'qcy-h3-spatial-anc-on'
            w.update()
            self.assertTrue(w.held)
            self.assertEqual(live['preset'], 'qcy-h3-spatial-anc-on')

            # 4. User switches back to HyperX P2 -> clears QCY override & loads HyperX Daily baseline
            live['sink'] = 'alsa_output.pci-0000_0b_00.3.analog-stereo'
            w.update()
            self.assertFalse(w.held)
            self.assertEqual(live['preset'], 'mkguh-stinger-dance-synth-pop')
            self.assertEqual(w.active_device, 'hyperx-stinger')

            # 5. Disabling device_baseline stops idle auto-switching on output change
            cfg['device_baseline'] = False
            m.write(cfg_path, cfg)
            live['sink'] = 'alsa_output.usb-Jieli_Composite.analog-stereo'
            w.update()
            self.assertEqual(live['preset'], 'mkguh-stinger-dance-synth-pop')

    def test_low_latency_app_policy_per_device_preset_and_quantum_lifecycle(self):
        cfg_path = self.root / 'config.json'
        state_path = self.root / 'state.json'
        session_path = self.root / 'session.json'
        manual_path = self.root / 'manual.json'
        presets_dir = self.root / 'presets'
        presets_dir.mkdir()
        m.write(presets_dir / 'qcy-h3-current-daily-anc-on.json', {'output': {'limiter#0': {}, 'equalizer#0': {}}})
        # Zero-lookahead EQ-only preset (no limiter#0!)
        m.write(presets_dir / 'qcy-h3-low-latency-anc-on.json', {'output': {'equalizer#0': {'input-gain': -3.5}}})
        m.write(presets_dir / 'qcy-h3-low-latency-anc-off.json', {'output': {'equalizer#0': {'input-gain': -4.2}}})

        cfg = dict(
            m.DEFAULT,
            low_latency_apps=['osu!', 'cs2'],
            devices=[{
                'id': 'qcy-h3',
                'name': 'QCY H3 (USB)',
                'match_prefixes': ['alsa_output.usb-Jieli_'],
                'fallback': 'qcy-h3-current-daily-anc-on',
                'low_latency_preset': 'qcy-h3-low-latency-anc-on',
                'low_latency_quantum': 96,
                'mode': 'on',
                'mode_labels': {'on': 'ANC ON', 'off': 'ANC OFF'},
                'mode_suffixes': {'on': '-anc-on', 'off': '-anc-off'},
            }],
        )
        m.write(cfg_path, cfg)

        live = {
            'preset': 'qcy-h3-current-daily-anc-on',
            'sink': 'alsa_output.usb-Jieli_Composite.analog-stereo',
            'gain': '0.0',
            'quantum': 0,
            'active_app': '',
            'quantum_sets': [],
        }

        def fake_exchange(cmd):
            if cmd == 'get_last_loaded_preset:output':
                return live['preset']
            if cmd == 'get_global_bypass':
                return '2'
            if cmd == 'get_property:output:limiter:0:outputGain':
                return live['gain']
            raise AssertionError(cmd)

        def fake_apply(name, gain, **kwargs):
            live['preset'] = name

        def fake_set_q(q):
            live['quantum'] = int(q)
            live['quantum_sets'].append(int(q))
            return True

        with patch.object(m, 'CONFIG', cfg_path), \
                patch.object(m, 'STATE', state_path), \
                patch.object(m, 'SESSION', session_path), \
                patch.object(m, 'MANUAL', manual_path), \
                patch.object(m, 'RUNTIME', self.root), \
                patch.object(m, 'PRESETS', presets_dir), \
                patch.object(m, 'route', side_effect=lambda: live['sink']), \
                patch.object(m, 'run', return_value=Mock(returncode=1)), \
                patch.object(m, 'exchange', side_effect=fake_exchange), \
                patch.object(m, 'controls', return_value={}), \
                patch.object(m, 'apply', side_effect=fake_apply), \
                patch.object(m, '_read_force_quantum', side_effect=lambda: live['quantum']), \
                patch.object(m, '_set_force_quantum', side_effect=fake_set_q):
            w = m.Watcher.__new__(m.Watcher)
            w.key = None; w.last = None; w.before = None; w.held = False
            w.observed = None; w.manual_id = None; w.override_device = None
            w.active_device = None; w.ll_quantum_owned = 0; w.ll_bypass_owned = False
            w._resume_requested = False
            w.tracks = lambda c: []
            w.check_audio_graph = lambda apps=None: m.PlaybackState(live['active_app'])

            # 1. Idle -> stays on Gold Daily, quantum 0 (adaptive)
            w.update()
            self.assertEqual(live['preset'], 'qcy-h3-current-daily-anc-on')
            self.assertEqual(live['quantum'], 0)

            # 2. User launches cs2 (non-osu low-latency app) -> switches to zero-lookahead QCY EQ & Q=96
            live['active_app'] = 'cs2'
            w.update()
            self.assertEqual(live['preset'], 'qcy-h3-low-latency-anc-on')
            self.assertEqual(live['quantum'], 96)
            self.assertEqual(w.ll_quantum_owned, 96)

            # 3. Switching ANC ON -> OFF while app is running adapts low-latency preset to -anc-off
            cfg['devices'][0]['mode'] = 'off'
            m.write(cfg_path, cfg)
            w.update()
            self.assertEqual(live['preset'], 'qcy-h3-low-latency-anc-off')
            self.assertEqual(live['quantum'], 96)

            # 4. Closing cs2 restores both Gold Daily and adaptive quantum (0)
            live['active_app'] = ''
            w.update()
            self.assertEqual(live['preset'], 'qcy-h3-current-daily-anc-on')
            self.assertEqual(live['quantum'], 0)
            self.assertEqual(w.ll_quantum_owned, 0)

            # 5. Manually pinned quantum (e.g. 256) is never clobbered by low-latency policy
            live['quantum'] = 256
            live['active_app'] = 'cs2'
            w.update()
            self.assertEqual(live['quantum'], 256)
            self.assertEqual(w.ll_quantum_owned, 0)
            live['active_app'] = ''
            w.update()
            self.assertEqual(live['quantum'], 256)

            # 6. Direct-to-hardware (__direct__) + native 48000 Hz rate alignment + clean release
            live['quantum'] = 0
            live['rate'] = 0
            relinks = []
            cfg['devices'][0]['low_latency_preset'] = '__direct__'
            cfg['devices'][0]['low_latency_rate'] = 48000
            m.write(cfg_path, cfg)
            with patch.object(m, '_read_force_rate', side_effect=lambda: live['rate']), \
                    patch.object(m, '_set_force_rate', side_effect=lambda r: (live.__setitem__('rate', int(r)), True)[1]), \
                    patch.object(m, '_matching_running_stream_nodes', return_value=['alsa_playback.osu!']), \
                    patch.object(m, '_relink_stream_ports', side_effect=lambda s, a, b: (relinks.append((s, a, b)), True)[1]):
                live['active_app'] = 'osu!'
                w.update()
                self.assertEqual(live['rate'], 48000)
                self.assertEqual(live['quantum'], 96)
                self.assertIn(('alsa_playback.osu!', 'easyeffects_sink', live['sink']), relinks)
                live['active_app'] = ''
                w.update()
                self.assertEqual(live['rate'], 0)
                self.assertEqual(live['quantum'], 0)
                self.assertIn(('alsa_playback.osu!', live['sink'], 'easyeffects_sink'), relinks)

            # 7. Failed pw-metadata release retains ownership and retries cleanly next tick
            live['quantum'] = 0
            fail_release = {'fail': True}

            def flaky_set_q(q):
                if q == 0 and fail_release['fail']:
                    return False
                live['quantum'] = int(q)
                return True

            with patch.object(m, '_set_force_quantum', side_effect=flaky_set_q):
                live['active_app'] = 'cs2'
                w.update()
                self.assertEqual(live['quantum'], 96)
                live['active_app'] = ''
                w.update()
                self.assertEqual(w.ll_quantum_owned, 96)  # still tracked so next tick retries
                fail_release['fail'] = False
                w.update()
                self.assertEqual(live['quantum'], 0)
                self.assertEqual(w.ll_quantum_owned, 0)

    def test_list_running_audio_apps_filters_already_covered_low_latency_apps(self):
        fake_nodes = [
            {
                'info': {
                    'state': 'running',
                    'props': {
                        'media.class': 'Stream/Output/Audio',
                        'node.name': 'alsa_playback.osu!',
                        'application.name': 'PipeWire ALSA [osu!]',
                    },
                }
            },
            {
                'info': {
                    'state': 'running',
                    'props': {
                        'media.class': 'Stream/Output/Audio',
                        'node.name': 'mpv',
                        'application.name': 'mpv',
                    },
                }
            },
        ]
        from types import SimpleNamespace
        fake_res = SimpleNamespace(returncode=0, stdout=json.dumps(fake_nodes), stderr='')
        with patch.object(m, 'run', return_value=fake_res):
            all_apps = m.list_running_audio_apps()
            self.assertEqual(all_apps, ['mpv', 'PipeWire ALSA [osu!]'])
            unlisted = m.list_running_audio_apps(m.DEFAULT_LOW_LATENCY_APPS)
            self.assertEqual(unlisted, ['mpv'])


if __name__ == '__main__':
    unittest.main()
