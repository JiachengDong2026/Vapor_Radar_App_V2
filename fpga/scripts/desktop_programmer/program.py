"""One-click SRAM loader; version pinned by an atomically published manifest."""
import argparse
import datetime
import hashlib
import json
import math
import os
from pathlib import Path
import queue
import re
from statistics import median
import subprocess
import sys
import threading
import time


BAR_WIDTH = 20
JTAG_TCK = re.compile(r'^JTAG_TCK_HZ=([1-9][0-9]*)$', re.MULTILINE)
VIVADO_TRANSFER_TIME = re.compile(
    r'^program_hw_devices: Time .*?elapsed = (\d+):(\d{2}):(\d{2})', re.MULTILINE)


def progress_bar(completed, total):
    filled = BAR_WIDTH * completed // max(total, 1)
    return '[' + '#' * filled + '-' * (BAR_WIDTH - filled) + ']'


def activity_bar(elapsed):
    travel = BAR_WIDTH - 4
    offset = abs(int(elapsed * 8) % (2 * travel) - travel)
    return '[' + '-' * offset + '####' + '-' * (travel - offset) + ']'


def estimate_transfer_seconds(log_root, manifest, tck_hz):
    samples = []
    history = sorted(log_root.glob('*/result.json'), reverse=True)
    for result_file in history[:50]:
        try:
            result = json.loads(result_file.read_text(encoding='utf-8'))
            command = result.get('command', [])
            if (result.get('pass') is not True or result.get('mode') != 'SRAM'
                    or result.get('sha256') != manifest['bit_sha256']
                    or not isinstance(command, list) or len(command) < 2
                    or command[0] != manifest['vivado'] or command[-1] != manifest['jtag_serial']):
                continue
            duration = result.get('transfer_seconds')
            sample_hz = result.get('jtag_tck_hz')
            if sample_hz is None or duration is None:
                log = result_file.with_name('vivado.log').read_text(encoding='utf-8', errors='replace')
                if sample_hz is None:
                    # Runs before the JSON field may still have the readback in Vivado's log.
                    clock = JTAG_TCK.search(log)
                    if clock:
                        sample_hz = int(clock[1])
            if sample_hz != tck_hz:
                continue
            if duration is None:
                match = VIVADO_TRANSFER_TIME.search(log)
                if not match:
                    continue
                hours, minutes, seconds = map(int, match.groups())
                duration = hours * 3600 + minutes * 60 + seconds
            if (isinstance(duration, (int, float)) and not isinstance(duration, bool)
                    and 0 < duration <= 600):
                samples.append(duration)
                if len(samples) == 5:
                    break
        except (OSError, ValueError, AttributeError):
            continue
    return median(samples) if samples else None


def estimated_transfer_status(elapsed, expected):
    percent = min(95, int(elapsed / expected * 100))
    timing = f'预计 {math.ceil(expected)} 秒' if elapsed < expected else '等待确认'
    return f'{progress_bar(percent, 100)} 传输 BIT  估算 {percent:3d}%  用时 {int(elapsed)} 秒  {timing}'


def sha256(path, show_progress):
    digest = hashlib.sha256()
    with path.open('rb') as bit_file:
        size = os.fstat(bit_file.fileno()).st_size
        read = 0
        show_progress(read, size)
        for chunk in iter(lambda: bit_file.read(1024 * 1024), b''):
            digest.update(chunk)
            read += len(chunk)
            show_progress(min(read, size), size)
    return digest.hexdigest()


def check_qualification(q, digest):
    if q.get('bit_sha256') != digest:
        raise ValueError('Qualified BIT hash mismatch')
    for key in ('pass', 'cdc_inventory_match', 'cdc_structure_pass'):
        if q.get(key) is not True:
            raise ValueError('Missing successful qualification: ' + key)
    for key in ('range_boot_100mhz_pass', 'range_link_100mhz_pass',
                'gpif_session_assertions_pass', 'usb_boot_100mhz_pass'):
        if key in q and q[key] is not True:
            raise ValueError('Simulation not qualified: ' + key)
    for key in ('wns_ns', 'whs_ns', 'bus_skew_min_slack_ns', 'wpws_ns',
                'adc_min_margin_ns', 'dac_min_margin_ns', 'tns_ns', 'ths_ns'):
        # Older packages only recorded the first three timing metrics.
        if key not in q and key not in ('wns_ns', 'whs_ns', 'bus_skew_min_slack_ns'):
            continue
        value = q.get(key)
        if (type(value) not in (float, int) or not math.isfinite(value) or value < 0
                or (key in ('tns_ns', 'ths_ns') and value != 0)):
            raise ValueError('Timing not qualified: ' + key)
    if type(q.get('route_errors')) is not int or q['route_errors'] != 0:
        raise ValueError('Invalid route_errors')
    if type(q.get('bus_skew_checks')) is not int or q['bus_skew_checks'] <= 0:
        raise ValueError('Invalid bus_skew_checks')


def validated_image(root, show_progress):
    manifest = json.loads((root / 'current.json').read_text(encoding='utf-8'))
    digest = manifest['bit_sha256']
    version = (root / manifest['directory']).resolve()
    if (not re.fullmatch('[0-9a-f]{64}', digest)
            or version != (root / 'versions').resolve() / digest):
        raise ValueError('Invalid version directory')
    q = json.loads((version / 'qualification.json').read_text(encoding='utf-8-sig'))
    check_qualification(q, digest)
    bit = version / 'vapor_lidar_top.bit'
    if sha256(bit, show_progress) != manifest['bit_sha256']:
        raise ValueError('BIT hash mismatch; refusing to program')
    return manifest, bit


def main():
    import msvcrt

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument('--check', action='store_true', help='Validate package only; no JTAG')
    args = parser.parse_args()
    root = args.root.resolve()
    stamp = datetime.datetime.now().strftime('%Y%m%d_%H%M%S_%f')
    logdir = root / 'logs' / stamp
    logdir.mkdir(parents=True)
    result = {'pass': False, 'started': stamp, 'mode': 'check' if args.check else 'SRAM'}
    lock = None
    proc = None
    with (logdir / 'session.log').open('w', encoding='utf-8') as log:
        interactive = sys.stdout.isatty()
        progress_width = 0

        def record(message):
            log.write(message + '\n')
            log.flush()

        def close_progress_line():
            nonlocal progress_width
            if progress_width:
                print(flush=True)
                progress_width = 0

        def say(message):
            close_progress_line()
            print(message, flush=True)
            record(message)

        def show_progress(message):
            nonlocal progress_width
            if interactive:
                width = sum(2 if '\u4e00' <= char <= '\u9fff' else 1 for char in message)
                padding = ' ' * max(0, progress_width - width)
                print('\r' + message + padding, end='', flush=True)
                progress_width = width

        def show_hash_progress(read, size):
            percent = 100 * read // max(size, 1)
            message = f'{progress_bar(read, size)} 校验 BIT 文件  {percent:3d}%'
            if read == 0:
                say(message)
            else:
                show_progress(message)

        try:
            lock = (root / 'program.lock').open('a+b')
            lock.seek(0)
            if not lock.read(1):
                lock.write(b'0'); lock.flush()
            lock.seek(0)
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            say('FPGA 一键烧录 / SRAM（掉电后需重新加载）')
            say('请先给板卡上电、接好 JTAG，并断开 VaporView 的设备连接。')
            say('完整日志：' + str(logdir))
            manifest, bit = validated_image(root, show_hash_progress)
            say(f'{progress_bar(1, 1)} BIT 文件 SHA256 校验通过')
            result.update(version=manifest['version'], bit=str(bit), sha256=manifest['bit_sha256'])
            say('版本：' + manifest['version'])
            say('SHA256：' + manifest['bit_sha256'])
            vivado = Path(manifest['vivado'])
            if not vivado.is_file():
                raise FileNotFoundError('Vivado missing: ' + str(vivado))
            if args.check:
                say('PACKAGE_CHECK_PASS（未连接硬件）')
                result['pass'] = True
                return 0
            transfer_estimate = None
            stages = {'START': '启动 Vivado', 'CONNECT': '连接 JTAG',
                      'TRANSFER': '传输 BIT', 'VERIFY': '核验板卡', 'CLOSE': '关闭 JTAG 会话'}
            stage = 'START'
            stage_started = started = time.monotonic()
            verify_passed, verify_total = 0, 0
            update_interval = 0.125 if interactive else 10
            next_update = started + update_interval

            def stage_status(now):
                seconds = now - stage_started
                if stage == 'VERIFY':
                    return (f'{progress_bar(verify_passed, verify_total)} {stages[stage]}  '
                            f'{verify_passed}/{verify_total} 项通过')
                if stage == 'TRANSFER' and transfer_estimate is not None:
                    return estimated_transfer_status(seconds, transfer_estimate)
                detail = '  ·  等待 Vivado 回报' if stage == 'TRANSFER' else ''
                return f'{activity_bar(seconds)} {stages[stage]}{detail}  ·  已用 {int(seconds)} 秒'

            def start_progress(now):
                message = stage_status(now)
                if interactive:
                    record(message)
                    show_progress(message)
                else:
                    say(message)

            def enter_stage(next_stage, now):
                nonlocal stage, stage_started, next_update
                if stage == 'VERIFY':
                    say(stage_status(now))
                elif stage == 'TRANSFER':
                    seconds = now - stage_started
                    result['transfer_seconds'] = round(seconds, 3)
                    say(f'{progress_bar(1, 1)} 传输 BIT 完成  ·  100%  ·  用时 {seconds:.1f} 秒')
                else:
                    say(f'{progress_bar(1, 1)} {stages[stage]}完成  ·  用时 {now - stage_started:.1f} 秒')
                stage, stage_started = next_stage, now
                next_update = now + update_interval
                start_progress(now)

            start_progress(started)
            command = [str(vivado), '-mode', 'batch', '-nojournal', '-log', str(logdir / 'vivado.log'),
                       '-source', str(root / 'program.tcl'), '-tclargs', str(bit), manifest['jtag_serial']]
            result['command'] = command
            proc = subprocess.Popen(command, cwd=logdir, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            lines = queue.Queue()

            def reader():
                for line in iter(proc.stdout.readline, b''):
                    lines.put(line.decode('utf-8', errors='replace').rstrip())
                lines.put(None)

            thread = threading.Thread(target=reader, daemon=True)
            thread.start()
            marker = False
            while True:
                now = time.monotonic()
                if now - started > 600:
                    raise TimeoutError('Vivado exceeded 10 minutes; see log and check JTAG/power')
                try:
                    line = lines.get(timeout=0.125 if interactive else 1)
                except queue.Empty:
                    line = ''
                if line is None:
                    break
                now = time.monotonic()
                if line:
                    record(line)
                    clock = JTAG_TCK.fullmatch(line)
                    if clock:
                        tck_hz = int(clock[1])
                        result['jtag_tck_hz'] = tck_hz
                        transfer_estimate = estimate_transfer_seconds(root / 'logs', manifest, tck_hz)
                    elif line.startswith('PROGRAM_STAGE '):
                        _, next_stage, *detail = line.split()
                        if next_stage == 'VERIFY':
                            verify_total = int(detail[0])
                        enter_stage(next_stage, now)
                    elif line.startswith('PROGRAM_VERIFY_OK '):
                        verify_passed = int(line.split()[1])
                        if interactive:
                            show_progress(stage_status(now))
                        else:
                            say(stage_status(now))
                        next_update = now + update_interval
                    elif line == 'FPGA_JTAG_SRAM_PROGRAM_PASS':
                        marker = True
                        enter_stage('CLOSE', now)
                    elif line.startswith(('WARNING:', 'CRITICAL WARNING:', 'ERROR:', 'FPGA_JTAG_SRAM_PROGRAM_FAIL:')):
                        close_progress_line()
                        print(line, flush=True)
                if now >= next_update:
                    if interactive:
                        show_progress(stage_status(now))
                    else:
                        say(stage_status(now))
                    next_update = now + update_interval
            returncode = proc.wait(timeout=15)
            result['returncode'] = returncode
            if returncode != 0 or not marker:
                raise RuntimeError(f'Programming failed (exit {returncode}, verified={marker})')
            result['pass'] = True
            say(f'{progress_bar(1, 1)} 烧录完成  ·  DONE 与配置错误检查通过  ·  总用时 {time.monotonic() - started:.1f} 秒')
            return 0
        except (Exception, KeyboardInterrupt) as exc:
            result['error'] = str(exc) or 'User interrupted'
            say('失败：' + result['error'])
            if proc is not None and proc.poll() is None:
                subprocess.run(['taskkill', '/PID', str(proc.pid), '/T', '/F'], capture_output=True)
            say('请保留此日志目录供排查：' + str(logdir))
            return 1
        finally:
            (logdir / 'result.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
            if lock is not None:
                lock.close()


if __name__ == '__main__':
    sys.exit(main())
