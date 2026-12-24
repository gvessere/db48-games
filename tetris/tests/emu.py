#!/usr/bin/env python3
# Run build/tetris.bin (made by tools/build.py) in a Cortex-M4 emulator with fake DMCP and DB48x API calls.
import os, struct, sys, random
from unicorn import *
from unicorn.arm_const import *
from PIL import Image

CODE, STACK_TOP, API, APISTUB = 0x20010000, 0x20008000, 0x20040000, 0x20041000
DATA_HEAP = 0x31000000
LCDBASE = 0x20050887            # Odd, like the real DM32
# CALC_MODEL=dm42 runs the program as on the original DM42: a Cortex-M4 in
# CPUID, with DMCP and its system data (SDB) at the DM42's addresses. The
# default is the DM42n (Cortex-M33), whose addresses the DM32 shares.
MODEL = os.environ.get('CALC_MODEL', os.environ.get('CHESS_MODEL', 'dm42n'))
CPUID = 0x410FC241 if MODEL == 'dm42' else 0x411FD210
D = 0x08000200 if MODEL == 'dm42' else 0x08000300   # DMCP's table
SENTINEL = 0x20042000

class Sim:
    def __init__(self, script, snaps=(), maxtime=60000, best=1234, poke=None, binfile='tetris.bin', rot=False, ghost=False):
        self.ghost = ghost
        self.rot = rot
        self.mu = mu = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
        mu.ctl_set_cpu_model(UC_CPU_ARM_CORTEX_M4)
        mu.mem_map(0x20000000, 0x100000)
        mu.mem_map(0x08000000, 0x1000)
        mu.mem_write(0x08000000, b'\x70\x47' * 0x800)       # bx lr
        mu.mem_map(0xE000E000, 0x1000)                      # CPUID tells the model
        mu.mem_write(0xE000ED00, struct.pack('<I', CPUID))
        mu.mem_write(APISTUB, b'\x70\x47' * 64)
        mu.mem_write(SENTINEL, b'\xfe\xe7')                   # b .
        mu.mem_write(API, struct.pack('<23I', 5, *[APISTUB + 4 * i + 1 for i in range(1, 23)]))
        mu.mem_map(DATA_HEAP, 0x100000)     # Bytes of data objects
        self.heap = DATA_HEAP
        code = open(binfile, 'rb').read()
        mu.mem_write(CODE, code)
        self.code_end = CODE + len(code)
        self.t = 1000
        self.script = sorted(script)        # (time, 'p'/'r', key)
        self.queue = []
        self.held = set()
        self.snaps = sorted(snaps)
        self.frames = 0
        self.maxtime = maxtime
        self.stack = []
        self.best = best
        self.evals = []
        self.poke = poke
        self.images = []
        self.done = False
        self.disp = bytearray(52 * 240)
        self.lines_sent = 0
        self.full = 0
        self.hdr_bad = 0
        mu.hook_add(UC_HOOK_CODE, self.dmcp, None, D, D + 0x400)
        mu.hook_add(UC_HOOK_CODE, self.api, None, APISTUB, APISTUB + 4 * 23)
        mu.hook_add(UC_HOOK_MEM_UNMAPPED, self.bad)
        self.badw = []
        mu.hook_add(UC_HOOK_MEM_WRITE, self.wr, None, CODE, CODE + 0x10000)

    def wr(self, uc, acc, addr, size, val, ud):
        self.badw.append(hex(addr))

    def bad(self, uc, acc, addr, size, val, ud):
        print("BAD ACCESS", acc, hex(addr), "pc", hex(uc.reg_read(UC_ARM_REG_PC)))
        return False

    def advance(self):
        while self.script and self.script[0][0] <= self.t:
            _, kind, k = self.script.pop(0)
            if kind == 'p':
                self.queue.append(k); self.held.add(k)
            else:
                self.queue.append(0); self.held.discard(k)

    def snapshot(self, name):
        buf = self.disp
        if self.rot or name.endswith('_R.png'):                    # Show it the way the player sees it
            img = Image.new('L', (240, 400), 255)
            px = img.load()
            for u in range(240):
                for v in range(400):
                    if not buf[52 * u + (v >> 3)] >> (v & 7) & 1:
                        px[u, v] = 0
        else:
            img = Image.new('L', (400, 240), 255)
            px = img.load()
            for y in range(240):
                for x in range(400):
                    b = 399 - x
                    if not buf[52 * y + (b >> 3)] >> (b & 7) & 1:   # 0 = black
                        px[x, y] = 0
        img.save(name)

    def ret(self, val):
        mu = self.mu
        mu.reg_write(UC_ARM_REG_R0, val & 0xFFFFFFFF)

    def dmcp(self, uc, addr, size, ud):
        off = addr - D
        r0 = uc.reg_read(UC_ARM_REG_R0)
        if off == 40:
            self.ret(LCDBASE + 52 * r0)
        elif off == 44:
            uc.mem_write(LCDBASE, b"\xff" * (52 * 240))
        elif off == 32:
            line = r0 + 2 - LCDBASE
            y = line // 52
            hdr = bytes(uc.mem_read(r0, 2))
            if line % 52 or hdr != bytes([1, 240 - y]):
                self.hdr_bad += 1
            self.disp[52 * y:52 * y + 50] = uc.mem_read(r0 + 2, 50)
            self.lines_sent += 1
            if self.poke:
                self.poke(self)
            self.t += 16 / 240
            while self.snaps and self.snaps[0][0] <= self.t:
                self.snapshot(self.snaps.pop(0)[1])
        elif off == 52:
            self.disp[:] = uc.mem_read(LCDBASE, 52 * 240)
            self.full += 1
            self.frames += 1
            self.t += 16
            if self.poke:
                self.poke(self)
            while self.snaps and self.snaps[0][0] <= self.t:
                self.snapshot(self.snaps.pop(0)[1])
            if self.t > self.maxtime:
                self.done = True
                uc.emu_stop()
        elif off in (244, 248):             # Buzzer on (mHz) / off
            if not hasattr(self, 'tones'):
                self.tones = []
            self.tones.append((self.t, r0 // 1000 if off == 244 else 0))
        elif off == 380:
            self.advance()
            if not self.queue:
                self.t += 1
            self.ret(0 if self.queue else 1)
        elif off == 392:
            self.ret(self.queue.pop(0) if self.queue else -1)
        elif off == 516:
            self.t += r0
        elif off == 524:
            buf = uc.mem_read(LCDBASE, 52 * 240)
            bad = sum(1 for y in range(240) if buf[52*y:52*y+50] != self.disp[52*y:52*y+50])
            r11 = uc.reg_read(UC_ARM_REG_R11)
            full = struct.unpack('<i', bytes(uc.mem_read(r11 + 500, 4)))[0] if 0x20000000 <= r11 < 0x20100000 else 1
            if bad and not full:
                self.stale = max(getattr(self, 'stale', 0), bad)
                if not getattr(self, 'stale_shot', False):
                    self.stale_shot = True
                    print("stale at t", int(self.t), [y for y in range(240) if buf[52*y:52*y+50] != self.disp[52*y:52*y+50]][:30])
            self.advance()
            self.ret(int(self.t))
        elif off == 592:
            self.t += 0.3                   # The scan happens a moment later
            self.advance()                  # and sees keys pressed since
            r1 = uc.reg_read(UC_ARM_REG_R1)
            ks = sorted(self.held)[:2]
            if self.ghost and ks:           # Suspected DMCP behaviour: the
                self.queue.append(ks[0])    # scan queues held keys again
                self.rk_calls = getattr(self, 'rk_calls', 0) + 1
                if self.ghost == 2 and self.rk_calls % 60 == 0:
                    ks = []                 # and now and then misses one
            if len(ks) > 0: uc.mem_write(r0, struct.pack('<i', ks[0]))
            if len(ks) > 1: uc.mem_write(r1, struct.pack('<i', ks[1]))
            self.ret(len(ks))
        else:
            print("unknown DMCP call", off)

    def api(self, uc, addr, size, ud):
        i = (addr - APISTUB) // 4
        r0 = uc.reg_read(UC_ARM_REG_R0)
        r1 = uc.reg_read(UC_ARM_REG_R1)
        if i == 1:
            self.ret(len(self.stack))
        elif i == 2:
            self.stack.append(struct.unpack('<i', struct.pack('<I', r0))[0]); self.ret(0)
        elif i == 3:
            if not self.stack:
                self.ret(1); return
            uc.mem_write(r0, struct.pack('<i', self.stack.pop())); self.ret(0)
        elif i == 11:
            s = bytes(uc.mem_read(r0, r1)).decode()
            self.evals.append(s)
            # TetrisData holds the 9 words of self.cfg: best score, options,
            # 7 words of keys (a data object, at an address in the heap)
            if s.startswith("IFERR 'TetrisData' RCL"):
                cfg = getattr(self, 'cfg', None)
                self.stack.append(self.new_data(
                    struct.pack('<9i', *cfg) if cfg else b''))
            elif "IFERR 'TetrisData' STO " in s:
                addr, n = self.stack.pop()
                self.cfg = list(struct.unpack('<%di' % (n // 4),
                                              bytes(uc.mem_read(addr, n))))
            elif s == 'DROP':
                self.stack.pop()
            if s.endswith('0 FREEZE'):          # DB48x redraws its screen
                self.redraws = getattr(self, 'redraws', 0) + 1
            self.ret(0)
        elif i == 20:                       # NewData
            self.stack.append(self.new_data(bytes(r0))); self.ret(0)
        elif i == 21:                       # DataBytes
            obj = self.stack[-r0] if 0 < r0 <= len(self.stack) else None
            if isinstance(obj, tuple):
                uc.mem_write(r1, struct.pack('<I', obj[0]))
                uc.mem_write(uc.reg_read(UC_ARM_REG_R2), struct.pack('<I', obj[1]))
                self.ret(0)
            else:
                self.ret(1)
        else:
            print("unexpected API", i); self.ret(0)

    def new_data(self, contents):
        """A data object: (address, length) of its bytes in the heap."""
        addr = self.heap
        self.mu.mem_write(addr, bytes(contents))
        self.heap += (len(contents) + 7) & ~7
        return (addr, len(contents))

    def run(self):
        mu = self.mu
        mu.reg_write(UC_ARM_REG_SP, STACK_TOP)
        mu.reg_write(UC_ARM_REG_R0, API)
        mu.reg_write(UC_ARM_REG_R9, API)
        mu.reg_write(UC_ARM_REG_LR, SENTINEL | 1)
        try:
            mu.emu_start(CODE | 1, SENTINEL, count=4_000_000_000)
        except UcError as e:
            print("CRASH", e, "pc", hex(mu.reg_read(UC_ARM_REG_PC)),
                  "lr", hex(mu.reg_read(UC_ARM_REG_LR)))
            return 'crash'
        if self.done:
            return 'timeout'
        return ('returned r0=%d sp_ok=%s' %
                (mu.reg_read(UC_ARM_REG_R0), mu.reg_read(UC_ARM_REG_SP) == STACK_TOP))

    def state(self, off, n=4):
        r11 = self.mu.reg_read(UC_ARM_REG_R11)
        return bytes(self.mu.mem_read(r11 + off, n))


def press(t, k, dur=60):
    return [(t, 'p', k), (t + dur, 'r', k)]
