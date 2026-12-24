"""Test harness for the programs built on common/: Mochi's calculator
emulator (mochi/tests/emu.py), with symbols, the work area's names, and a
count of the instructions executed.

    g = load('goo')
    g.tap(10, K['F2']); g.run(ms=500); g.save('shot.png')
    g.get('S_GRAV'); g.put('S_GRAV', 40)
"""
import os
import re
import struct
import subprocess
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
sys.path.insert(0, os.path.join(ROOT, 'mochi', 'tests'))
from emu import FUNCS, Data, Game, Checks, MODEL, STACK_TOP, symbols, K as MK      # noqa: E402
from emu import STUB0, ASTUB, API                          # noqa: E402
from unicorn import UC_HOOK_BLOCK                          # noqa: E402
from unicorn.arm_const import UC_ARM_REG_R0, UC_ARM_REG_R1  # noqa: E402

FUNCS[204] = 'RTC_READ'

K = dict(MK, BSP=17, DIV=22, DOWN=23, SHIFT=28, DOT=35, F1=38, F2=39, F3=40,
         F4=41, F5=42, F6=43)


def offsets(files):
    vals = {}
    for f in files:
        for line in open(f):
            m = re.match(r'\s*\.equ (\w+), (.+?)\s*(@.*)?$', line)
            if m:
                try:
                    vals[m.group(1)] = eval(m.group(2).replace('/', '//'), {}, vals)
                except Exception:
                    pass
    return vals


class App(Game):
    def __init__(self, name, code=None, count=False, queue_lag=0, **kw):
        self.queue_lag, self.late = queue_lag, []    # the key queue gets a key
        # that many ms after the scan of the keys sees it
        base = os.path.join(ROOT, name)
        if code is None:
            code = open(os.path.join(base, 'build', name + '.bin'), 'rb').read()
        self.sym = symbols(os.path.join(base, 'build', name + '.o'))
        self.O = offsets([os.path.join(ROOT, 'common', 'vars.s'),
                          os.path.join(base, 'src', 'head.s')])
        super().__init__(code, frame_addr=self.sym['frame_done'], **kw)
        self.halfwords, self.on_block = 0, None     # (see prof.py)
        if count:
            self.mu.hook_add(UC_HOOK_BLOCK, self.block)

    def apply(self):
        if not self.queue_lag:
            return super().apply()
        n = len(self.queue)
        super().apply()
        self.late += [(self.clock + self.queue_lag, k) for k in self.queue[n:]]
        del self.queue[n:]
        while self.late and self.late[0][0] <= self.clock:
            self.queue.append(self.late.pop(0)[1])

    now = (2026, 12, 23, 14, 5)         # What the clock says

    def hook(self, mu, addr, size, ud):
        if FUNCS.get(addr - STUB0) == 'RTC_READ' and self.resume_at != addr:
            y, m, d, h, mi = self.now
            mu.mem_write(mu.reg_read(UC_ARM_REG_R0), bytes([h, mi, 0, 0, 0]))
            mu.mem_write(mu.reg_read(UC_ARM_REG_R1), struct.pack('<HBB', y, m, d))
            return
        if self.queue_lag and FUNCS.get(addr - STUB0) == 'SYS_SLEEP' and self.resume_at != addr:
            self.apply()
            if not self.queue and self.late:
                self.clock += 1
                mu.reg_write(UC_ARM_REG_R0, 0)
                return
            if not self.queue and self.script:
                self.clock = max(self.clock, self.script[0][0])
                self.apply()
                mu.reg_write(UC_ARM_REG_R0, 0)
                return
        super().hook(mu, addr, size, ud)

    def api(self, mu, addr, size, ud):
        if API[(addr - ASTUB) // 4] == 'ResizeData':
            obj, n = self.rpl[-mu.reg_read(UC_ARM_REG_R0)], mu.reg_read(UC_ARM_REG_R1)
            assert n <= obj.length, 'only made smaller here'
            obj.length = n
            mu.reg_write(UC_ARM_REG_R0, 0)
            return
        super().api(mu, addr, size, ud)

    def rpl_eval(self, toks):
        if toks and toks[0].startswith('"') and toks != ['""']:   # a message left on the stack
            k = next(i for i, t in enumerate(toks) if t.endswith('"'))
            self.rpl.append(('text', ' '.join(toks[:k + 1])))
            toks = toks[k + 1:]
        super().rpl_eval(toks)

    def block(self, mu, addr, size, ud):
        self.halfwords += size // 2
        if self.on_block:
            self.on_block(mu, addr, size, ud)

    def instructions(self):
        """About how many instructions ran (they are 1.45 halfwords)"""
        return self.halfwords / 1.45

    def addr(self, name):
        return self.r11() + self.O[name]

    def get(self, name):
        return self.word(self.O[name])

    def getf(self, name):
        return struct.unpack('<f', self.mu.mem_read(self.addr(name), 4))[0]

    def put(self, name, v):
        self.mu.mem_write(self.addr(name), struct.pack('<i', v))

    def key(self, name, ms=100):
        self.tap(1, K[name], 40)
        self.run(ms=ms)
        return self

    def call(self, name, *args, limit=0):
        """Call a routine of the program (between two frames) -> r0"""
        from unicorn.arm_const import (UC_ARM_REG_R0, UC_ARM_REG_LR, UC_ARM_REG_R1,
                                       UC_ARM_REG_R2, UC_ARM_REG_R3)
        ctx = self.mu.context_save()
        for r, a in zip((UC_ARM_REG_R0, UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3), args):
            self.mu.reg_write(r, a & 0xFFFFFFFF)
        self.mu.reg_write(UC_ARM_REG_LR, 0x20000100 | 1)
        keep, self.resume_at = self.resume_at, None
        until, self.until = self.until, None
        self.mu.emu_start((0x20100000 + self.sym[name]) | 1, 0x20000100, count=limit)
        r = self.mu.reg_read(UC_ARM_REG_R0)
        self.mu.context_restore(ctx)
        self.resume_at, self.until = keep, until
        return r


def load(name, **kw):
    return App(name, **kw)


def calc_asm(name):
    """The program as the calculator's own ASM assembles it from the
    release source, or None without db48asm (see mochi/tests)."""
    import shutil
    import tempfile
    asm = os.environ.get('DB48ASM') or shutil.which('db48asm')
    if not asm:
        return None
    dist = os.path.join(ROOT, name, 'dist')
    src = [f for f in os.listdir(dist) if f.endswith('_src.txt')][0]
    with tempfile.TemporaryDirectory() as tmp:
        out = os.path.join(tmp, 'o.bin')
        r = subprocess.run([asm, os.path.join(dist, src), out], capture_output=True, text=True)
        if r.returncode:
            raise SystemExit('ASM: ' + r.stderr)
        return open(out, 'rb').read()
