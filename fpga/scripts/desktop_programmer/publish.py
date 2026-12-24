"""Publish only a qualified, hash-matched BIT to the desktop SRAM loader."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys
import uuid

from program import check_qualification


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--qualification', required=True, type=Path)
    ap.add_argument('--root', type=Path, default=Path('D:/Project/FPGA_Programmer'))
    ap.add_argument('--desktop', required=True, type=Path)
    ap.add_argument('--vivado', type=Path, default=Path('D:/AMD_Enterprise/2025.1/Vivado/bin/vivado.bat'))
    ap.add_argument('--version', required=True)
    args = ap.parse_args()
    report = args.qualification.read_bytes()
    q = json.loads(report.decode('utf-8-sig'))
    bit = Path(q['bit'])
    digest = hashlib.sha256(bit.read_bytes()).hexdigest()
    check_qualification(q, digest)
    root = args.root.resolve()
    versions = root / 'versions'
    versions.mkdir(parents=True, exist_ok=True)
    dest = versions / digest
    if not dest.exists():
        staging = versions / ('staging-' + uuid.uuid4().hex)
        staging.mkdir()
        shutil.copy2(bit, staging / 'vapor_lidar_top.bit')
        (staging / 'qualification.json').write_bytes(report)
        if hashlib.sha256((staging / 'vapor_lidar_top.bit').read_bytes()).hexdigest() != digest:
            raise ValueError('Copy hash mismatch')
        staging.rename(dest)
    elif hashlib.sha256((dest / 'vapor_lidar_top.bit').read_bytes()).hexdigest() != digest:
        raise ValueError('Existing version has been modified')
    else:
        # This directory is immutable: the loader will see the archived report.
        archived = json.loads((dest / 'qualification.json').read_text(encoding='utf-8-sig'))
        check_qualification(archived, digest)
    for name in ('program.py', 'program.tcl'):
        temporary = root / (name + '.tmp')
        shutil.copy2(Path(__file__).parent / name, temporary)
        os.replace(temporary, root / name)
    manifest = {'version': args.version, 'directory': dest.relative_to(root).as_posix(),
                'bit_sha256': digest, 'vivado': str(args.vivado.resolve()), 'jtag_serial': '13620207920cf6',
                'source_qualification': str(args.qualification.resolve())}
    current = root / 'current.json'
    if current.exists() and json.loads(current.read_text(encoding='utf-8'))['bit_sha256'] != digest:
        shutil.copy2(current, root / 'previous.json')
    temporary = root / 'current.json.tmp'
    temporary.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
    os.replace(temporary, current)
    args.desktop.mkdir(parents=True, exist_ok=True)
    launcher = args.desktop / 'FPGA_Program.cmd'
    # cmd paths must not contain metacharacters that expand even inside quotes.
    for path in (sys.executable, str(root)):
        if any(c in path for c in '%!\r\n"'):
            raise ValueError('Unsupported launcher path')
    launcher.write_text('@echo off\r\nchcp 65001 >nul\r\n'
                        f'"{sys.executable}" -X utf8 "{root / "program.py"}" --root "{root}"\r\n'
                        'set "program_exit=%errorlevel%"\r\necho.\r\npause\r\nexit /b %program_exit%\r\n', encoding='utf-8')
    print('DESKTOP_PUBLISH_PASS ' + str(launcher))


if __name__ == '__main__':
    main()
