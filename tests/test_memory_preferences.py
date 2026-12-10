from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'dots/.config/quickshell/ii/scripts'))
import memory_preferences as pref


class Preferences(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        folder=Path(tmp.name)
        self.policy=folder/'policy.conf'
        self.policy.write_text('TIER3_IDLE_AGE=43200\nWRITEBACK_ENABLED=1\nWRITEBACK_PASS_MIB=1024\n')
        self.enterContext(patch.object(pref,'SETTINGS',folder/'manual'))
        self.enterContext(patch.object(pref,'policy_path',return_value=self.policy))

    def test_reviewed_recompression_preserves_explicit_arguments_and_owner(self):
        opts = ['huge-idle','2','900','64']
        for native, helper in ((True, pref.NATIVE), (False, pref.LOCAL)):
            self.assertEqual(pref.resolve('recompress-run', opts, native), ('recompress-run', [str(helper),'recompress',*opts]))
        self.assertEqual(pref.resolve('recompress-run', ['tier3','3',''], True)[1][-1], '')
        for invalid in (['tier1','2',''], ['idle','4','900'], ['idle','2','-1'], ['all','3','','0']):
            with self.assertRaises(ValueError):
                pref.resolve('recompress-run', invalid, True)

    def test_stale_unrelated_preference_does_not_block_manual_override(self):
        with patch.object(pref, 'manual', return_value={'WRITEBACK_MODE':'retired','RECOMPRESS_TIER':'tier2','AGE_IDLE':17}):
            self.assertEqual(pref.resolve('writeback-idle', None, True)[1][-1], '17')
            self.assertEqual(pref.resolve('recompress-run', None, True)[1][2], 'tier2')
            with self.assertRaisesRegex(ValueError, 'Writeback tile action'):
                pref.resolve('writeback-selected', None, True)
        with patch.object(pref, 'schema', side_effect=ValueError('bad preferences')):
            self.assertEqual(pref.resolve('writeback-idle', 44, True)[1][-1], '44')
            self.assertEqual(pref.resolve('writeback-auto', None, True)[1][-1], 'all')

    def test_writeback_choices_and_positional_override(self):
        self.assertEqual(pref.resolve('writeback-selected',None,True), ('writeback-auto',[str(pref.NATIVE),'writeback','all']))
        for mode in pref.MODES:
            action='writeback-'+mode
            self.assertEqual(pref.resolve(action,None,True)[1][:3],[str(pref.NATIVE),'writeback','all' if mode=='auto' else mode])
        pref.change('WRITEBACK_MODE','huge-idle',True)
        pref.change('AGE_HUGE_IDLE','1234',True)
        self.assertEqual(pref.resolve('writeback-selected',None,True),
                         ('writeback-huge-idle',[str(pref.NATIVE),'writeback','huge-idle','1234']))
        self.assertEqual(pref.resolve('writeback-selected','3600',True)[1][-1],'3600')

    def test_tier_and_bounds(self):
        pref.change('RECOMPRESS_TIER','tier3',True)
        self.assertEqual((pref.SETTINGS/'recompress-mode').read_text().strip(),'tier3')
        for scope in ('all','huge','huge-idle','idle','tier-default'):
            pref.change('RECOMPRESS_SCOPE',scope,True)
            pref.change('RECOMPRESS_MAX_PAGES','128',True)
            self.assertEqual(pref.resolve('recompress-run',None,True)[1],
                             [str(pref.NATIVE),'recompress','tier3' if scope=='tier-default' else scope,'3','43200','128'])
        with self.assertRaises(ValueError): pref.change('RECOMPRESS_TIER','unknown',True)
        with self.assertRaises(ValueError): pref.resolve('writeback-idle','-3',True)
        with self.assertRaises(ValueError): pref.resolve('gpu-evict','one',True)

    def test_policy_uses_selected_helper_and_readback(self):
        cli=self.policy.with_name('cli')
        settings=self.policy
        cli.write_text('#!/bin/sh\ntest "$1:$2:$3:$4" = "policy:set:WRITEBACK_ENABLED:0" || exit 1\nsed -i s/ENABLED=1/ENABLED=0/ "' + str(settings) + '"\n')
        cli.chmod(0o755)
        with patch.object(pref,'cli',return_value=cli):
            pref.change('WRITEBACK_ENABLED','false',True)
            self.assertEqual(next(x['value'] for x in pref.schema(True) if x['key']=='WRITEBACK_ENABLED'),False)

    def test_group_edit_checks_before_writes_and_preserves_pending_changes(self):
        self.policy.write_text("TIER1_INTERVAL=300\nTIER2_INTERVAL=900\nWRITEBACK_PASS_MIB=512\n")
        def set_value(key, value, native):
            if key == 'TIER2_INTERVAL':
                raise OSError("fixture failure")
            self.policy.write_text(self.policy.read_text().replace(key + "=300", key + "=" + str(value)))
        edits = {'TIER1_INTERVAL': {'before': 300, 'value': 120}, 'TIER2_INTERVAL': {'before': 800, 'value': 600}}
        with patch.object(pref, 'set_policy_value', side_effect=set_value) as setter:
            with self.assertRaisesRegex(ValueError, 'changed elsewhere'):
                pref.save_automatic(edits, True)
            self.assertFalse(setter.called)
            edits['TIER2_INTERVAL']['before'] = 900
            with self.assertRaisesRegex(ValueError, 'Saved 1 of 2'):
                pref.save_automatic(edits, True)
        self.assertIn("TIER1_INTERVAL=120", self.policy.read_text())
        self.assertIn("WRITEBACK_PASS_MIB=512", self.policy.read_text())

if __name__=='__main__':
    unittest.main()
