#!/usr/bin/env python3
"""Build the checksummed LG G5 webOS 26 app IPK offline."""
import argparse
import hashlib
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

R = Path(__file__).resolve().parents[1]


def write_sums(folder, names, manifest='SHA256SUMS'):
    (folder / manifest).write_text(''.join(
        f'{hashlib.sha256((folder / name).read_bytes()).hexdigest()}  {name}\n'
        for name in names
    ))


def package_app(earc_dir, packager):
    """Bundle the working controller with the user's local, pinned kernel module."""
    if not shutil.which(packager):
        raise SystemExit('Install the webOS TV CLI or pass --ares-package PATH')

    controller = R / 'tools/webos26/controller'
    probe = R / 'tools/webos26/gate/dts_gate.ko'
    external = {
        'earc_route-6.12.ko': (controller / 'earc_route-6.12.sha256').read_text().split()[0],
        'earc-route-load.sh': '709777ec9a690b58cea9b0273101503dc94aa3498ba94c8eb72f0bbf37355df9',
    }
    for name, expected in external.items():
        source = earc_dir / name
        if not source.is_file() or hashlib.sha256(source.read_bytes()).hexdigest() != expected:
            raise SystemExit(f'Missing or mismatched webos25-2.86.7 input: {source}')
    if not probe.is_file():
        raise SystemExit('Build the webOS 26 gate probe with scripts/build.sh first')

    source_app = R / 'webos26'
    build = R / 'build'
    build.mkdir(exist_ok=True)
    metadata = json.loads((source_app / 'app/appinfo.json').read_text())
    filename = f"{metadata['id']}_{metadata['version']}_all.ipk"
    ipk = build / filename
    with tempfile.TemporaryDirectory(prefix='webos26-app-', dir=build) as temporary:
        staging = Path(temporary)
        app = staging / 'app'
        payload = app / 'payload'
        payload.mkdir(parents=True)
        for name in ('appinfo.json', 'app.js', 'index.html', 'style.css', 'dts.png', 'icon.png', 'largeIcon.png'):
            shutil.copyfile(source_app / 'app' / name, app / name)

        sources = [source_app / 'payload' / name for name in ('boot-hook.sh', 'control.sh')]
        sources += [controller / name for name in ('enable-dts.sh', 'disable-dts.sh', 'earc_route-6.12.sha256')]
        sources += [earc_dir / name for name in external] + [probe]
        for source in sources:
            shutil.copyfile(source, payload / source.name)
        (payload / 'boot-hook.sh').chmod(0o755)
        write_sums(payload, sorted(source.name for source in sources))
        subprocess.run([packager, '--no-minify', '--outdir', str(staging), str(app)], check=True)
        (staging / filename).replace(ipk)

    write_sums(build, [filename], f'{filename}.sha256')
    print(ipk)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--earc-dir', type=Path, default=R / 'inputs/webos26',
                        help='directory containing the pinned module and loader (default: inputs/webos26)')
    parser.add_argument('--ares-package', default='ares-package', help='path to the webOS TV CLI packager')
    parser.add_argument('--webos26-app', action='store_true', help=argparse.SUPPRESS)
    args = parser.parse_args()
    package_app(args.earc_dir, args.ares_package)
