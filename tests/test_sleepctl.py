#!/usr/bin/env python3
"""Unit tests for dots/.local/bin/sleepctl (policy, Windows-parity actions & Sleep Doctor)."""
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]
SLEEPCTL = REPO / 'dots/.local/bin/sleepctl'


class SleepCtlTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.cfg = self.root / 'hypr'
        self.run = self.root / 'run'
        self.ps = self.root / 'power_supply'
        self.sys_root = self.root / 'sys'
        self.proc_root = self.root / 'proc'
        self.etc_root = self.root / 'etc'
        self.run_root = self.root / 'host_run'
        self.usr_root = self.root / 'usr'
        for d in (self.ps, self.sys_root, self.proc_root, self.etc_root, self.run_root, self.usr_root):
            d.mkdir(parents=True, exist_ok=True)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, path: Path, content: str | bytes):
        path.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(content, bytes):
            path.write_bytes(content)
        else:
            path.write_text(content, encoding='utf-8')

    def set_power(self, ac_online: bool | None, battery_status: str | None = 'Full'):
        for child in self.ps.iterdir():
            for sub in child.iterdir():
                sub.unlink()
            child.rmdir()
        if ac_online is not None:
            ac = self.ps / 'ACAD'
            ac.mkdir()
            (ac / 'type').write_text('Mains\n')
            (ac / 'online').write_text('1\n' if ac_online else '0\n')
        if battery_status is not None:
            bat = self.ps / 'BAT1'
            bat.mkdir()
            (bat / 'type').write_text('Battery\n')
            (bat / 'status').write_text(battery_status + '\n')

    def make_facp(self, low_power_s0: bool, rtc_s4: bool = True) -> bytes:
        buf = bytearray(128)
        buf[0:4] = b'FACP'
        flags = 0
        if rtc_s4:
            flags |= (1 << 7)
        if low_power_s0:
            flags |= (1 << 21)
        struct.pack_into('<I', buf, 112, flags)
        return bytes(buf)

    def call(self, *args, use_mock_roots: bool = False):
        env = dict(os.environ)
        env.update({
            'SLEEPCTL_CONFIG_DIR': str(self.cfg),
            'SLEEPCTL_RUNTIME_DIR': str(self.run),
            'SLEEPCTL_POWER_SUPPLY_DIR': str(self.ps),
            'SLEEPCTL_NO_SYSTEM': '1',
        })
        if use_mock_roots:
            env.update({
                'SLEEPCTL_SYS_ROOT': str(self.sys_root),
                'SLEEPCTL_PROC_ROOT': str(self.proc_root),
                'SLEEPCTL_ETC_ROOT': str(self.etc_root),
                'SLEEPCTL_RUN_ROOT': str(self.run_root),
                'SLEEPCTL_USR_ROOT': str(self.usr_root),
            })
        res = subprocess.run([str(SLEEPCTL), *args], env=env, capture_output=True, text=True, check=True)
        return json.loads(res.stdout)

    def test_defaults_on_ac_never_sleep_and_inhibit_lid(self):
        self.set_power(ac_online=True, battery_status='Full')
        status = self.call('sync')
        self.assertFalse(status['keepAwake'])
        self.assertTrue(status['hasBattery'])
        self.assertTrue(status['onAc'])
        self.assertEqual(status['effectiveSleepMinutes'], 0)
        self.assertEqual(status['effectiveLidAction'], 'ignore')
        self.assertEqual(status['acSleepAction'], 'suspend')
        self.assertEqual(status['batterySleepAction'], 'suspend-then-hibernate')
        self.assertEqual(status['hibernateDelayMinutes'], 30)
        self.assertEqual(status['criticalBatteryAction'], 'hibernate')
        self.assertTrue(status['inhibitorActive'])
        self.assertEqual(status['inhibitorWhat'], 'idle:handle-lid-switch')
        conf = (self.cfg / 'hypridle.conf').read_text()
        self.assertNotIn('listener {', conf)

    def test_on_battery_generates_hypridle_listeners(self):
        self.set_power(ac_online=False, battery_status='Discharging')
        status = self.call('sync')
        self.assertFalse(status['onAc'])
        self.assertEqual(status['powerSource'], 'battery')
        self.assertEqual(status['effectiveSleepMinutes'], 15)
        self.assertEqual(status['effectiveLidAction'], 'suspend')
        self.assertEqual(status['effectiveSleepAction'], 'suspend-then-hibernate')
        self.assertFalse(status['inhibitorActive'])
        conf = (self.cfg / 'hypridle.conf').read_text()
        self.assertIn('timeout = 720', conf)
        self.assertIn('timeout = 780', conf)
        self.assertIn('timeout = 900', conf)
        self.assertIn('sleepctl action sleep', conf)

    def test_keep_awake_overrides_battery_sleep_and_lid(self):
        self.set_power(ac_online=False, battery_status='Discharging')
        status = self.call('set', '--keep-awake', 'on')
        self.assertTrue(status['keepAwake'])
        self.assertEqual(status['effectiveSleepMinutes'], 0)
        self.assertEqual(status['effectiveLidAction'], 'ignore')
        self.assertEqual(status['inhibitorWhat'], 'idle:sleep:handle-lid-switch')
        conf = (self.cfg / 'hypridle.conf').read_text()
        self.assertNotIn('listener {', conf)

    def test_custom_ac_and_battery_timeouts_and_windows_parity_actions(self):
        self.set_power(ac_online=True, battery_status='Charging')
        status = self.call(
            'set', '--ac', '30', '--battery', '10',
            '--lid-ac', 'suspend', '--lid-battery', 'suspend-then-hibernate',
            '--ac-action', 'suspend', '--battery-action', 'hibernate',
            '--hibernate-delay', '60', '--critical-action', 'hibernate',
        )
        self.assertEqual(status['acSleepMinutes'], 30)
        self.assertEqual(status['batterySleepMinutes'], 10)
        self.assertEqual(status['effectiveSleepMinutes'], 30)
        self.assertEqual(status['effectiveLidAction'], 'suspend')
        self.assertEqual(status['effectiveSleepAction'], 'suspend')
        self.assertEqual(status['hibernateDelayMinutes'], 60)
        self.assertEqual(status['criticalBatteryAction'], 'hibernate')
        self.assertFalse(status['inhibitorActive'])
        act_ac = self.call('action', 'sleep')
        self.assertEqual(act_ac['action'], 'suspend')

        # Unplug AC -> switches immediately to 10m + hibernate sleep action
        self.set_power(ac_online=False, battery_status='Discharging')
        status2 = self.call('sync')
        self.assertEqual(status2['effectiveSleepMinutes'], 10)
        self.assertEqual(status2['effectiveLidAction'], 'suspend-then-hibernate')
        self.assertEqual(status2['effectiveSleepAction'], 'hibernate')
        act_bat = self.call('action', 'sleep')
        self.assertEqual(act_bat['action'], 'hibernate')
        act_crit = self.call('action', 'critical')
        self.assertEqual(act_crit['action'], 'hibernate')
        self.assertTrue(act_crit['critical'])

        self.call('set', '--critical-action', 'poweroff')
        self.assertEqual(self.call('action', 'critical')['action'], 'poweroff')

    def test_desktop_without_battery(self):
        self.set_power(ac_online=None, battery_status=None)
        # Peripheral batteries (mouse/controller) report scope=Device and must be ignored.
        mouse = self.ps / 'hidpp_battery_0'
        mouse.mkdir()
        (mouse / 'type').write_text('Battery\n')
        (mouse / 'scope').write_text('Device\n')
        (mouse / 'status').write_text('Discharging\n')
        status = self.call('sync')
        self.assertFalse(status['hasBattery'])
        self.assertTrue(status['onAc'])
        self.assertEqual(status['inhibitorWhat'], 'idle')
        status2 = self.call('toggle')
        self.assertTrue(status2['keepAwake'])
        self.assertEqual(status2['inhibitorWhat'], 'idle:sleep')

    def test_doctor_detects_s3_zswap_conflict_missing_swap_ac_loop_and_mt7921(self):
        self.set_power(ac_online=True, battery_status='Full')
        self.write(self.sys_root / 'class/dmi/id/sys_vendor', 'Acer\n')
        self.write(self.sys_root / 'class/dmi/id/product_name', 'Aspire A515-45\n')
        self.write(self.sys_root / 'class/dmi/id/chassis_type', '10\n')
        self.write(self.sys_root / 'power/state', 'freeze mem disk\n')
        self.write(self.sys_root / 'power/mem_sleep', '[s2idle] deep\n')
        self.write(self.sys_root / 'power/disk', '[platform] shutdown reboot suspend test_resume\n')
        self.write(self.sys_root / 'firmware/acpi/tables/FACP', self.make_facp(low_power_s0=False))
        self.write(self.sys_root / 'kernel/security/lockdown', '[none] integrity confidentiality\n')
        self.write(self.sys_root / 'module/zswap/parameters/enabled', 'Y\n')
        # Mock mt7921e driver symlink under sys/bus/pci/devices
        drv_target = self.sys_root / 'bus/pci/drivers/mt7921e'
        drv_target.mkdir(parents=True)
        pci_dev = self.sys_root / 'bus/pci/devices/0000:04:00.0'
        pci_dev.mkdir(parents=True)
        (pci_dev / 'driver').symlink_to(drv_target)

        self.write(self.proc_root / 'cpuinfo', 'vendor_id : AuthenticAMD\nmodel name : AMD Ryzen 7 5700U\n')
        self.write(self.proc_root / 'meminfo', 'MemTotal: 8000000 kB\nMemAvailable: 5000000 kB\n')
        self.write(self.proc_root / 'swaps',
                   'Filename Type Size Used Priority\n'
                   '/dev/zram0 partition 16000000 1000000 100\n')
        self.write(self.proc_root / 'cmdline', 'root=UUID=abc quiet\n')
        self.write(self.proc_root / 'acpi/wakeup',
                   'Device S-state Status Sysfs node\n'
                   'XHC0 S3 *enabled pci:0000:04:00.0\n')
        self.write(self.etc_root / 'systemd/sleep.conf.d/60-test.conf',
                   '[Sleep]\nHibernateOnACPower=no\nHibernateDelaySec=30min\n')
        self.write(self.etc_root / 'systemd/logind.conf.d/60-test.conf',
                   '[Login]\nHandleLidSwitch=suspend-then-hibernate\nHandleLidSwitchExternalPower=suspend-then-hibernate\n')

        report = self.call('doctor', '--json', use_mock_roots=True)
        self.assertEqual(report['verdict'], 'broken')
        self.assertEqual(report['firmware']['recommendedMemSleep'], 'deep')
        by_id = {c['id']: c for c in report['checks']}
        self.assertEqual(by_id['sleep-mode']['severity'], 'warn')
        self.assertEqual(by_id['sleep-mode']['fixId'], 'set-mem-sleep-deep')
        self.assertEqual(by_id['zswap-zram-conflict']['severity'], 'fail')
        self.assertEqual(by_id['zswap-zram-conflict']['fixId'], 'disable-zswap')
        self.assertEqual(by_id['hibernate-swap']['severity'], 'fail')
        self.assertEqual(by_id['hibernate-swap']['fixId'], 'setup-hibernate-swap')
        self.assertEqual(by_id['ac-wake-loop']['severity'], 'warn')
        self.assertEqual(by_id['wifi-mt7921']['severity'], 'warn')
        self.assertEqual(by_id['wifi-mt7921']['fixId'], 'install-mt7921-hook')

    def test_doctor_s0ix_ready_and_lockdown_and_offset_mismatch(self):
        self.set_power(ac_online=False, battery_status='Discharging')
        self.write(self.sys_root / 'power/state', 'freeze mem disk\n')
        self.write(self.sys_root / 'power/mem_sleep', '[s2idle]\n')
        self.write(self.sys_root / 'power/disk', '[platform] shutdown\n')
        self.write(self.sys_root / 'power/resume', '259:3\n')
        self.write(self.sys_root / 'power/resume_offset', '23801856\n')
        self.write(self.sys_root / 'firmware/acpi/tables/FACP', self.make_facp(low_power_s0=True))
        self.write(self.sys_root / 'kernel/security/lockdown', '[none] integrity confidentiality\n')
        self.write(self.sys_root / 'module/zswap/parameters/enabled', 'N\n')
        self.write(self.proc_root / 'modules', 'amd_pmc 45056 0 - Live 0x0\n')
        self.write(self.proc_root / 'cpuinfo', 'vendor_id : AuthenticAMD\nmodel name : AMD Ryzen 7 7840U\n')
        self.write(self.proc_root / 'meminfo', 'MemTotal: 8000000 kB\nMemAvailable: 5500000 kB\n')
        self.write(self.proc_root / 'swaps',
                   'Filename Type Size Used Priority\n'
                   '/dev/zram0 partition 8000000 500000 100\n'
                   '/var/lib/dots-sleep/hibernate.swap file 16777216 0 -2\n')
        self.write(self.proc_root / 'cmdline', 'resume=UUID=1234 resume_offset=23801856 zswap.enabled=0\n')
        self.write(self.etc_root / 'default/grub', 'GRUB_CMDLINE_LINUX_DEFAULT="quiet"\n')
        self.write(self.etc_root / 'mkinitcpio.conf', 'HOOKS=(base systemd autodetect filesystems)\n')
        self.write(self.usr_root / 'lib/systemd/system-sleep/50-dots-zram-hibernate', '#!/bin/sh\n')
        self.write(self.etc_root / 'systemd/logind.conf.d/60-dots-sleep-policy.conf',
                   '[Login]\nHandleLidSwitch=suspend-then-hibernate\nHandleLidSwitchExternalPower=suspend\n')
        self.write(self.etc_root / 'systemd/sleep.conf.d/60-dots-sleep.conf',
                   '[Sleep]\nMemorySleepMode=s2idle\nHibernateDelaySec=30min\nHibernateOnACPower=yes\n')

        report = self.call('doctor', '--json', use_mock_roots=True)
        self.assertEqual(report['verdict'], 'ready')
        self.assertEqual(report['score'], 100)
        self.assertEqual(report['firmware']['recommendedMemSleep'], 's2idle')

        # HibernateOnACPower=no with battery suspend-then-hibernate flags AC wake loop risk
        self.write(self.etc_root / 'systemd/sleep.conf.d/60-dots-sleep.conf',
                   '[Sleep]\nMemorySleepMode=s2idle\nHibernateDelaySec=30min\nHibernateOnACPower=no\n')
        rep_loop = self.call('doctor', '--json', use_mock_roots=True)
        self.assertEqual({c['id']: c for c in rep_loop['checks']}['ac-wake-loop']['severity'], 'warn')
        self.write(self.etc_root / 'systemd/sleep.conf.d/60-dots-sleep.conf',
                   '[Sleep]\nMemorySleepMode=s2idle\nHibernateDelaySec=30min\nHibernateOnACPower=yes\n')

        # Mismatched resume_offset warns pending reboot
        self.write(self.proc_root / 'cmdline', 'resume=UUID=1234 resume_offset=99999999\n')
        rep_off = self.call('doctor', '--json', use_mock_roots=True)
        by_id = {c['id']: c for c in rep_off['checks']}
        self.assertEqual(by_id['resume-params']['severity'], 'warn')

        # Secure Boot lockdown fails hibernation check
        self.write(self.sys_root / 'kernel/security/lockdown', 'none [integrity] confidentiality\n')
        rep_lock = self.call('doctor', '--json', use_mock_roots=True)
        self.assertEqual(rep_lock['verdict'], 'broken')
        self.assertEqual({c['id']: c for c in rep_lock['checks']}['lockdown']['severity'], 'fail')

    def test_wakeups_and_report_export(self):
        self.set_power(ac_online=True, battery_status='Full')
        self.write(self.proc_root / 'acpi/wakeup',
                   'Device S-state Status Sysfs node\n'
                   'GPP2 S4 *enabled pci:0000:00:02.2\n'
                   'XHC0 S3 *disabled pci:0000:00:08.1\n')
        wake = self.call('wakeups', '--json', use_mock_roots=True)
        self.assertEqual(len(wake['wakeupDevices']), 2)
        self.assertEqual(wake['wakeupDevices'][0]['device'], 'GPP2')
        self.assertTrue(wake['wakeupDevices'][0]['enabled'])
        self.assertFalse(wake['wakeupDevices'][1]['enabled'])

        out_path = self.root / 'sleep-study.md'
        rep = self.call('report', '--output', str(out_path), use_mock_roots=True)
        self.assertEqual(rep['path'], str(out_path))
        text = out_path.read_text(encoding='utf-8')
        self.assertIn('# Sleep & Hibernation Doctor', text)
        self.assertIn('## Checks', text)


if __name__ == '__main__':
    unittest.main()
