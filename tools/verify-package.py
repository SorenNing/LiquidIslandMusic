#!/usr/bin/env python3
"""Strict verification of LiquidIslandMusic .deb packages (rootless & roothide)."""
from pathlib import Path
import argparse, hashlib, io, json, plistlib, struct, subprocess, tarfile, tempfile

EXPECTED_SUBTYPE = {'rootless': 0x0, 'roothide': 0x80000002}


def read_ar_members(deb_bytes):
    if not deb_bytes.startswith(b'!<arch>\n'):
        raise SystemExit('Invalid ar header')
    pos = 8
    members = {}
    while pos < len(deb_bytes):
        hdr = deb_bytes[pos:pos + 60]
        if len(hdr) < 60:
            break
        name = hdr[:16].decode('ascii').strip().rstrip('/')
        size = int(hdr[48:58].decode('ascii').strip())
        pos += 60
        members[name] = deb_bytes[pos:pos + size]
        pos += size + (size & 1)
    return members


def macho_info(data):
    magic, cputype, cpusubtype = struct.unpack('<III', data[:12])
    if magic != 0xFEEDFACF or cputype != 0x0100000C:
        raise SystemExit(f'Unexpected Mach-O header: magic={hex(magic)} cputype={hex(cputype)}')
    return {'cputype': hex(cputype), 'cpusubtype': hex(cpusubtype)}


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--scheme', required=True, choices=['rootless', 'roothide'])
    a.add_argument('--deb', type=Path, required=True)
    args = a.parse_args()

    raw = args.deb.read_bytes()
    members = read_ar_members(raw)
    assert members.get('debian-binary') == b'2.0\n', 'Bad debian-binary'
    ctrl_tar = tarfile.open(fileobj=io.BytesIO(members['control.tar.gz']), mode='r:gz')
    ctrl_text = ctrl_tar.extractfile('./control').read().decode() if './control' in ctrl_tar.getnames() else ctrl_tar.extractfile('control').read().decode()

    expected_arch = 'iphoneos-arm64' if args.scheme == 'rootless' else 'iphoneos-arm64e'
    assert f'Architecture: {expected_arch}\n' in ctrl_text, 'Architecture mismatch'
    assert 'Package: com.ning.liquidislandmusic\n' in ctrl_text, 'Package mismatch'
    assert 'Author: Ning\n' in ctrl_text and 'Maintainer: Ning\n' in ctrl_text, 'Author/Maintainer mismatch'
    if args.scheme == 'roothide':
        assert 'roothide (>= 0.0.1)' in ctrl_text, 'Missing roothide dependency'
    else:
        assert 'roothide' not in ctrl_text, 'Rootless must not depend on roothide'

    data_tar = tarfile.open(fileobj=io.BytesIO(members['data.tar.gz']), mode='r:gz')
    prefix = './var/jb/' if args.scheme == 'rootless' else './'
    names = set(data_tar.getnames())

    expected_files = [
        prefix + 'Library/MobileSubstrate/DynamicLibraries/LiquidIslandMusic.dylib',
        prefix + 'Library/MobileSubstrate/DynamicLibraries/LiquidIslandMusic.plist',
        prefix + 'Library/MobileSubstrate/DynamicLibraries/LiquidIslandMusicBackboard.dylib',
        prefix + 'Library/MobileSubstrate/DynamicLibraries/LiquidIslandMusicBackboard.plist',
    ]
    report = {
        'deb': args.deb.name,
        'scheme': args.scheme,
        'size': len(raw),
        'sha256': hashlib.sha256(raw).hexdigest(),
        'binaries': {},
    }

    with tempfile.TemporaryDirectory() as td:
        for path in expected_files:
            alt = path[2:] if path.startswith('./') else path
            member_name = path if path in names else alt
            assert member_name in names, f'Missing package file: {path}'
            payload = data_tar.extractfile(member_name).read()
            if path.endswith('.plist'):
                pl = plistlib.loads(payload)
                bundles = pl['Filter']['Bundles']
                if 'Backboard' in path:
                    assert bundles == ['com.apple.backboardd'], f'Bad backboard Filter.plist: {bundles}'
                else:
                    assert bundles == ['com.apple.springboard', 'com.apple.MediaRemoteUI', 'com.apple.MediaRemoteUIService'], f'Bad SpringBoard Filter.plist: {bundles}'
            elif path.endswith('.dylib'):
                info = macho_info(payload)
                want = hex(EXPECTED_SUBTYPE[args.scheme])
                assert info['cpusubtype'] == want, f'{path}: got {info["cpusubtype"]}, want {want}'
                if args.scheme == 'roothide':
                    assert b'libroothide.dylib' in payload, f'{path}: missing libroothide.dylib'
                else:
                    assert b'libroothide.dylib' not in payload, f'{path}: unexpected libroothide.dylib'
                assert b'glassfolder' not in payload, f'{path}: leaked glassfolder string'
                if 'Backboard' in path:
                    assert b'com.ning.liquidislandmusic.theseus.' in payload, 'Missing filter prefix'
                else:
                    assert b'LIIslandBackdropView' in payload, 'Missing LIIslandBackdropView'
                    assert b'systemApertureElementIdentifierNowPlaying' in payload, 'Missing NowPlaying identifier'
                tmp_bin = Path(td) / Path(path).name
                tmp_bin.write_bytes(payload)
                subprocess.run(['codesign', '--verify', '--strict', str(tmp_bin)], check=True)
                report['binaries'][Path(path).name] = info

    out_json = args.deb.with_name(args.deb.stem + '-verification.json')
    out_json.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
