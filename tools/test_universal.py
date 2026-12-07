#!/usr/bin/env python3
"""Run the start-up stub of each game's release program in an emulator.

For each CPU (the DM42's Cortex-M4, the Cortex-M33 of the DM32 / DM42n,
and an unknown one), the stub must stop at the program's first
instruction with memory exactly as that model's program, and with r0, r9,
sp and lr as on entry. It also runs on a copy already patched for the
other model, as happens when a program is moved between calculators.

Needs the build/ files from each game's tools/build.py, and unicorn.
"""
import os
import sys
from unicorn import Uc, UC_ARCH_ARM, UC_MODE_THUMB, UC_MODE_MCLASS
from unicorn.arm_const import (UC_ARM_REG_R0, UC_ARM_REG_R4, UC_ARM_REG_R5,
                               UC_ARM_REG_R9, UC_ARM_REG_SP, UC_ARM_REG_LR,
                               UC_ARM_REG_PC)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CODE = 0x20010000
CPUS = [('Cortex-M4 (DM42)', 0x410FC241, 'dm42'),
        ('Cortex-M33 (DM32 / DM42n)', 0x411FD210, ''),
        ('another CPU', 0x412FC230, '')]
ENTRY = {UC_ARM_REG_R0: 0x30001000, UC_ARM_REG_R9: 0x30001000,
         UC_ARM_REG_SP: 0x20008000, UC_ARM_REG_LR: 0x20000101,
         UC_ARM_REG_R4: 0x4444, UC_ARM_REG_R5: 0x5555}


def run_stub(mem, cpuid, stub_len):
    mu = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
    mu.mem_map(0x20000000, 0x100000)
    mu.mem_map(0xE000E000, 0x1000)
    mu.mem_write(0xE000ED00, cpuid.to_bytes(4, 'little'))
    mu.mem_write(CODE, mem)
    for reg, val in ENTRY.items():
        mu.reg_write(reg, val)
    mu.emu_start(CODE | 1, CODE + stub_len, count=100000)
    if mu.reg_read(UC_ARM_REG_PC) != CODE + stub_len:
        raise AssertionError('the stub did not reach the program')
    for reg, val in ENTRY.items():
        if mu.reg_read(reg) != val:
            raise AssertionError(f'register {reg} changed')
    return bytes(mu.mem_read(CODE, len(mem)))


def main():
    games = sorted(g for g in os.listdir(ROOT)
                   if os.path.isfile(os.path.join(ROOT, g, 'tools', 'build.py')))
    bad = 0
    for game in games:
        b = os.path.join(ROOT, game, 'build', game)
        try:
            universal = open(b + '-all.bin', 'rb').read()
            progs = {'': open(b + '.bin', 'rb').read(),
                     'dm42': open(b + '-dm42.bin', 'rb').read()}
        except OSError:
            sys.exit(f'{game}: build it first (tools/build.py)')
        stub_len = len(universal) - len(progs[''])
        stub = universal[:stub_len]
        for name, cpuid, model in CPUS:
            want = stub + progs[model]
            other = stub + progs['' if model else 'dm42']
            for start, how in ((universal, 'as released'),
                               (other, 'after the other model')):
                ok = run_stub(start, cpuid, stub_len) == want
                bad += not ok
                print(f'{"ok  " if ok else "FAIL"} {game} on {name}, {how}')
    if bad:
        sys.exit(f'{bad} failures')
    print('PASS')


if __name__ == '__main__':
    main()
