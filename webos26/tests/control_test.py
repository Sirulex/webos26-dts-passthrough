#!/usr/bin/env python3
"""Exercise app actions against disposable directories and mocked TV commands."""
import fcntl
import hashlib
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import unittest


SOURCE = Path(__file__).resolve().parents[1] / 'payload'
RELEASE = '6.12.44-352'
SYMBOLS = '''ffffffc081056b38 t aud_hal_dts_supported
ffffffc0814cf84c T aarch64_insn_patch_text
ffffffc08103bff4 t _set_output
ffffffc081016700 t _cb_output_status
'''


class ControllerTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.app = self.root / 'app'
        self.app.mkdir()
        commands = self.root / 'bin'
        commands.mkdir()
        self.run_dir = self.root / 'run/lg-dts-webos26'
        self.boot_payload = self.root / 'var/lib/lg-dts-webos26/payload'
        self.hook = self.root / 'var/lib/webosbrew/init.d/90-lg-dts-webos26'
        self.startup = self.root / 'var/lib/webosbrew/startup.sh'
        self.startup.parent.mkdir(parents=True)
        self.startup.touch()
        self.route = self.root / 'sys/module/earc_route'
        self.trace = self.root / 'trace'
        self.release = self.root / 'release'
        self.release.write_text(RELEASE)
        self.kallsyms = self.root / 'proc/kallsyms'
        self.kallsyms.parent.mkdir()
        self.kallsyms.write_text(SYMBOLS)
        (self.root / 'proc/lgtv-driver/audio').mkdir(parents=True)
        (self.root / 'proc/lgtv-driver/audio/sndout').touch()
        (self.root / 'proc/aaudio/processors').mkdir(parents=True)

        # Alter paths in the test copy only. The shipped controller always uses
        # absolute TV paths and has no environment overrides for its checks.
        control = (SOURCE / 'control.sh').read_text().replace(
            'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
            f'PATH={shlex.quote(str(commands))}:$PATH',
        )
        for prefix in ('/sys/', '/var/', '/run/', '/proc/'):
            control = control.replace(prefix, str(self.root) + prefix)
        self.write(self.app / 'control.sh', control)
        shutil.copyfile(SOURCE / 'boot-hook.sh', self.app / 'boot-hook.sh')
        self.write(commands / 'id', 'echo 0\n', executable=True)
        self.write(commands / 'uname', f'cat {self.release}\n', executable=True)
        self.write(commands / 'insmod', f'echo "probe $*" >> {self.trace}\n', executable=True)
        self.write(commands / 'rmmod', f'echo "unload $*" >> {self.trace}\n', executable=True)
        self.write(commands / 'sleep', f'echo wait >> {self.trace}\n', executable=True)
        self.write(self.app / 'earc-route-load.sh', f'test "$1" = --check && echo check >> {self.trace}\n')
        self.write(self.app / 'disable-dts.sh', f'echo disable >> {self.trace}\nrm -rf {self.route}\n')
        self.write(self.app / 'enable-dts.sh', f'''echo enable >> {self.trace}
mkdir -p {self.route}/parameters
printf '1\n' > {self.route}/parameters/gate_open
printf '1\n' > {self.route}/parameters/selftest_passed
printf '1\n' > {self.route}/parameters/probe_registered
if [ ! -f {self.root}/partial ]; then
    printf '2\n' > {self.route}/parameters/hd_probes_registered
fi
''')
        for name in ('dts_gate.ko', 'earc_route-6.12.ko', 'earc_route-6.12.sha256'):
            self.write(self.app / name, 'mock input')
        (self.app / 'SHA256SUMS').write_text(''.join(
            f'{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}\n'
            for path in sorted(self.app.iterdir())
        ))

    @staticmethod
    def write(path, contents, executable=False):
        path.write_text(('#!/bin/sh\n' if executable else '') + contents)
        if executable:
            path.chmod(0o755)

    def call(self, command, success=True, boot=False):
        directory = self.boot_payload if boot else self.app
        result = subprocess.run(['sh', directory / 'control.sh', command], capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stderr)
        return result.stdout + result.stderr

    def status(self):
        return dict(line.split('=', 1) for line in self.call('status').splitlines())

    def test_activate_and_deactivate(self):
        self.assertEqual(self.status()['runtime'], 'inactive')
        self.call('activate')
        self.assertEqual(self.status()['runtime'], 'active')
        self.call('activate')
        self.assertEqual(self.trace.read_text().splitlines(), [
            f'probe {self.app}/dts_gate.ko enable=0', 'unload dts_gate', 'enable',
        ])
        self.call('deactivate')
        self.assertEqual(self.status()['runtime'], 'inactive')

    def test_failed_activation_cleans_up_partial_module(self):
        (self.root / 'partial').touch()
        self.assertIn('activation failed', self.call('activate', success=False))
        self.assertEqual(self.status()['runtime'], 'inactive')
        self.assertTrue(self.trace.read_text().endswith('enable\ndisable\n'))

    def test_boot_uses_persistent_copy_and_is_independent_of_deactivate(self):
        self.call('install-boot')
        self.assertEqual(self.status()['boot'], 'installed')
        self.assertEqual(self.hook.resolve(), self.boot_payload / 'boot-hook.sh')
        self.assertEqual(self.boot_payload.stat().st_mode & 0o777, 0o700)
        self.assertEqual(self.status()['runtime'], 'inactive')
        self.assertEqual(self.trace.read_text(), 'check\n')
        self.call('boot', boot=True)
        self.assertEqual(self.status()['runtime'], 'active')
        self.call('deactivate')
        self.assertEqual(self.status()['boot'], 'installed')
        self.call('remove-boot')
        self.assertEqual(self.status()['boot'], 'absent')
        self.assertFalse(self.boot_payload.exists())

    def test_boot_refuses_incompatible_target_and_can_be_removed(self):
        self.call('install-boot')
        self.release.write_text('6.12.44-other')
        self.call('boot', success=False, boot=True)
        self.assertIn('unsupported kernel', (self.run_dir / 'boot.log').read_text())
        self.assertEqual(self.trace.read_text(), 'check\n')
        self.call('remove-boot')
        self.assertEqual(self.status()['boot'], 'absent')

    def test_boot_stops_when_audio_never_becomes_ready(self):
        self.call('install-boot')
        (self.root / 'proc/lgtv-driver/audio/sndout').unlink()
        self.call('boot', success=False, boot=True)
        self.assertIn('audio driver did not become ready', (self.run_dir / 'boot.log').read_text())
        self.assertEqual(self.status()['bootFailed'], '1')
        self.assertEqual(self.trace.read_text().splitlines(), ['check'] + ['wait'] * 45)

    def test_same_release_with_different_symbols_refuses_before_probe(self):
        self.kallsyms.write_text(SYMBOLS.replace('ffffffc081056b38', 'ffffffc081056b40'))
        self.assertIn('target symbols differ', self.call('activate', success=False))
        self.assertFalse(self.trace.exists())

    def test_tampered_payload_refuses_before_probe(self):
        (self.app / 'dts_gate.ko').write_text('unexpected bytes')
        self.assertIn('payload verification failed', self.call('activate', success=False))
        self.assertFalse(self.trace.exists())

    def test_foreign_boot_hook_is_preserved(self):
        self.hook.parent.mkdir()
        self.hook.write_text('another hook')
        self.call('install-boot', success=False)
        self.call('remove-boot', success=False)
        self.assertEqual(self.status()['boot'], 'conflict')
        self.assertEqual(self.hook.read_text(), 'another hook')
        self.assertFalse(self.trace.exists())

    def test_parallel_operation_refuses(self):
        self.run_dir.mkdir(parents=True)
        with (self.run_dir / 'lock').open('w') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            self.assertEqual(self.status()['busy'], '1')
            self.assertIn('operation is in progress', self.call('activate', success=False))
        self.assertFalse(self.trace.exists())


if __name__ == '__main__':
    unittest.main()
