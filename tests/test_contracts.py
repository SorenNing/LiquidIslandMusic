#!/usr/bin/env python3
"""Contract, isolation, shader patch, and static-function ordering checks."""
from pathlib import Path
import importlib.util, re, tempfile

P = Path(__file__).resolve().parents[1]


def check_isolation():
    forbidden = re.compile(r'glassfolder|GFFolder|GF_FOLDER|\bGF[A-Z][A-Za-z0-9_]*')
    checked = 0
    for folder in ('src', 'backboard'):
        for f in sorted((P / folder).iterdir()):
            if f.suffix in ('.h', '.mm', '.plist'):
                checked += 1
                m = forbidden.search(f.read_text())
                assert not m, f'Isolation leak in {f}: {m.group(0)}'
    print(f'[OK] isolation checked ({checked} files, 0 GF/glassfolder leaks)')


def check_frontend_contracts():
    src = (P / 'src/LIIslandMusic.mm').read_text()
    required = [
        'SBSystemApertureContainerView',
        '_blobEnablingBlackFillView',
        '_gainMapView',
        'systemApertureElementIdentifierNowPlaying',
        'LIIslandBackdropView',
        'LI_ISLAND_FILTER_PREFIX',
        'LI_ISLAND_BACKBOARD_READY_STATE',
        'LIHookedSetAlpha',
        'kCACornerCurveContinuous',
    ]
    for sym in required:
        assert sym in src, f'Missing required frontend symbol: {sym}'
    assert 'majorVersion != 17' not in src, 'Do not hard-block future compatible iOS versions'
    print('[OK] frontend contracts verified')


def check_static_order():
    src = (P / 'src/LIIslandMusic.mm').read_text()
    lines = src.splitlines()
    # Verify every static function defined in LIIslandMusic.mm is declared before its first call
    def_re = re.compile(r'^static\s+(?:[\w\s\*\<\>,]+?)\b(LI[A-Za-z0-9_]+)\s*\([^;]*\)\s*\{')
    decl_re = re.compile(r'^static\s+(?:[\w\s\*\<\>,]+?)\b(LI[A-Za-z0-9_]+)\s*\([^)]*\)\s*;')
    decls = {}
    defs = {}
    for idx, line in enumerate(lines, 1):
        m = decl_re.match(line)
        if m:
            decls.setdefault(m.group(1), idx)
        m2 = def_re.match(line)
        if m2:
            defs.setdefault(m2.group(1), idx)
    for fn, def_line in defs.items():
        first_seen = decls.get(fn, def_line)
        call_re = re.compile(r'\b' + re.escape(fn) + r'\s*\(')
        for idx, line in enumerate(lines, 1):
            if idx >= first_seen:
                break
            if call_re.search(line):
                raise AssertionError(f'Static function {fn} called at line {idx} before decl/def at line {first_seen}')
    print(f'[OK] static declaration order verified ({len(defs)} static functions)')


def check_shader_lighting():
    spec = importlib.util.spec_from_file_location('island_lighting', P / 'tools/island-lighting.py')
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    with tempfile.TemporaryDirectory() as td:
        out = Path(td) / 'TheseusIsland.metal'
        proof = mod.build(out)
        text = out.read_text()
        assert proof['patchSites'] == 10, f'Unexpected patchSites: {proof["patchSites"]}'
        assert 'liIslandEdgeAmplitude' in text
        assert 'liVisibleSize' in text
        assert 'liDomeOff' in text
        assert 'gfFolderEdgeAmplitude' not in text
    print(f'[OK] shader lighting transform verified (10 patch sites, vendorSHA={proof["vendorSHA256"][:12]})')


def check_control_metadata():
    ctrl = (P / 'control').read_text()
    assert 'Package: com.ning.liquidislandmusic\n' in ctrl
    assert 'Author: Ning\n' in ctrl
    assert 'Maintainer: Ning\n' in ctrl
    print('[OK] Debian control metadata verified')


if __name__ == '__main__':
    check_isolation()
    check_frontend_contracts()
    check_static_order()
    check_shader_lighting()
    check_control_metadata()
    print('ALL CONTRACT CHECKS PASSED')
