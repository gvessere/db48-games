#!/usr/bin/env python3
"""Run build/bolt.bin (made by tools/build.py) in a Cortex-M4 emulator
(unicorn) with fake DMCP and DB48x API calls: a screen buffer at an odd
address as on the calculator, a display that only shows the lines the
program sends, a key buffer that can repeat held keys, a held-key scan
that can miss, a clock, and the beeper.

    g = load()                    # the program, ready to run
    g.tap(10, K['ENTER'])         # scripted input, times in ms from now
    g.run(frames=100)             # until 100 more frames (or ms=...)
    g.save('shot.png')
"""
import re
import os
import struct
import subprocess
import sys
from unicorn import Uc, UC_ARCH_ARM, UC_MODE_THUMB, UC_MODE_MCLASS, UC_HOOK_CODE
from unicorn.arm_const import (UC_ARM_REG_R0, UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R9,
                               UC_ARM_REG_SP, UC_ARM_REG_LR, UC_ARM_REG_PC,
                               UC_ARM_REG_R11)
from PIL import Image

# CALC_MODEL=dm42 runs the program as on the original DM42: a Cortex-M4 in
# CPUID, with DMCP and its system data (SDB) at the DM42's addresses. The
# default is the DM42n (Cortex-M33), whose addresses the DM32 shares.
MODEL = os.environ.get('CALC_MODEL', os.environ.get('CHESS_MODEL', 'dm42n'))
CPUID = 0x410FC241 if MODEL == 'dm42' else 0x411FD210
DMCP = 0x08000201 if MODEL == 'dm42' else 0x08000301
SDB = 0x10002000 if MODEL == 'dm42' else 0x20000000
STUB0 = DMCP - 1
FUNCS = {244: 'BUZZER_ON', 248: 'BUZZER_OFF', 32: 'LCD_WRITE_LINE', 24: 'LCD_POWER_ON', 28: 'LCD_POWER_OFF', 40: 'LINE_ADDR',
         52: 'FORCED_REFRESH', 228: 'RTC_WAKEUP_DELAY', 380: 'KEY_EMPTY',
         392: 'KEY_POP', 500: 'SYS_TIMER_DISABLE', 516: 'SYS_DELAY',
         524: 'CURRENT_MS', 528: 'SYS_CRITICAL_START', 532: 'SYS_CRITICAL_END',
         536: 'SYS_SLEEP', 592: 'READ_KEY', 648: 'LCD_REFRESH_WAIT'}
API = ['Version', 'Depth', 'PushInteger', 'PopInteger', 'PushUnsigned',
       'PushReal', 'PopReal', 'PushFloat', 'PopFloat', 'PushText', 'PopText',
       'Evaluate', 'Error', 'Interrupted', 'ReadFile', 'WriteFile', 'Assemble',
       'SelectFile', 'SelectNewFile', 'ReadFileAt', 'NewData', 'DataBytes',
       'ResizeData']
API_VERSION = 5
DATA_HEAP = 0x31000000  # Bytes of data objects (NewData, Data "" ...)

def plain_sto(src):
    """The command that stores X where it was found, among the enclosing
    directories, as a plain STO: there are no directories here (tried on
    the real DB48x)."""
    m = re.search(r"PATH SWAP IFERR '(\w+)' RCL ", src)
    if not m:
        return src
    x = m.group(1)
    cmd = (f"PATH SWAP IFERR '{x}' RCL THEN DROP ELSE DROP WHILE IFERR PATH {{ {x} }} + RCL "
           f"THEN DROP PATH SIZE 1 > ELSE DROP 0 END REPEAT UPDIR END END IFERR '{x}' STO THEN DROP "
           "SWAP END WHILE DUP SIZE REPEAT DUP 1 GET EVAL TAIL END DROP")
    assert cmd in src, src
    return src.replace(cmd, f"'{x}' STO")


class Data:
    """A data object: its bytes live in the emulated memory, at addr."""
    def __init__(self, addr, length):
        self.addr, self.length = addr, length
CODE, FB, STACK_TOP = 0x20100000, 0x20180000, 0x20080000
LCD = FB + 5            # Line 0's header: the pixels start at an odd address, as on the calculator
TABLE, ASTUB = 0x30001000, 0x30000000
RET = 0x20000100


def symbols(obj):
    out = subprocess.check_output(['arm-none-eabi-nm', obj]).decode()
    s = {}
    for l in out.splitlines():
        p = l.split()
        if len(p) == 3:
            s[p[2]] = int(p[0], 16)
    return s


class Stop(Exception):
    pass


class Game:
    def __init__(self, code, rvars=None, refresh_ms=12, line_ms=0.05, frame_addr=None,
                 repeat_ms=None, miss_every=None):
        self.code = code
        mu = self.mu = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
        mu.mem_map(0x08000000, 0x10000)
        mu.mem_map(0x20000000, 0x200000)
        mu.mem_map(0x30000000, 0x10000)
        if SDB < 0x20000000:
            mu.mem_map(SDB & ~0xFFFF, 0x10000)
        mu.mem_map(0xE000E000, 0x1000)          # CPUID tells the model
        mu.mem_write(0xE000ED00, struct.pack('<I', CPUID))
        mu.mem_write(CODE, code)
        mu.mem_write(FB, b'\xff' * (52 * 241 + 8))
        for off in FUNCS:
            mu.mem_write(STUB0 + off, b'\x70\x47')
        mu.hook_add(UC_HOOK_CODE, self.hook, begin=STUB0, end=STUB0 + 700)
        for i in range(len(API)):
            mu.mem_write(ASTUB + 4 * i, b'\x70\x47\x00\xbf')
            mu.mem_write(TABLE + 4 * i, struct.pack('<I', (ASTUB + 4 * i) | 1))
        mu.hook_add(UC_HOOK_CODE, self.api, begin=ASTUB, end=ASTUB + 4 * len(API) - 1)
        mu.mem_write(TABLE, struct.pack('<I', API_VERSION))
        mu.mem_map(DATA_HEAP, 0x100000)
        self.heap = DATA_HEAP
        mu.mem_write(RET, b'\x00\xbf\x00\xbf')
        self.clock = 1000
        self.refresh_ms = refresh_ms
        self.line_ms = line_ms
        self.shown = bytearray(b'\xff' * (52 * 240))
        self.lines_sent = 0
        self.buzz = []          # (time ms, frequency Hz or 0)
        self.repeat_ms = repeat_ms  # DMCP repeats held keys this often
        self.last_rep = 0
        self.miss_every = miss_every  # every Nth scan sees no key
        self.scans = 0
        self.until = None
        self.mismatch = 0
        if frame_addr is not None:
            mu.hook_add(UC_HOOK_CODE, self.frame_hook, begin=CODE + frame_addr, end=CODE + frame_addr)
        self.script = []        # (t, kind, code)
        self.queue = []
        self.held = []
        self.frames = []
        self.nframes = 0
        self.target = None
        self.idle = False
        self.done = False
        self.rpl = []
        self.redraws = []       # what 0 FREEZE popped (DB48x redraws)
        self.rvars = {} if rvars is None else rvars
        self.rlog = []
        self.minsp = STACK_TOP
        self.keep_frames = False
        self.resume_at = None
        mu.reg_write(UC_ARM_REG_SP, STACK_TOP)
        mu.reg_write(UC_ARM_REG_R0, TABLE)
        mu.reg_write(UC_ARM_REG_R9, TABLE)
        mu.reg_write(UC_ARM_REG_LR, RET | 1)
        self.pc = CODE | 1

    # scripted input ------------------------------------------------------
    def at(self, t, kind, code=0):
        self.script.append((self.clock + t if t >= 0 else -t, kind, code))
        self.script.sort(key=lambda e: e[0])

    def tap(self, t, code, dur=60):
        self.at(t, 'press', code)
        self.at(t + dur, 'release', code)

    def apply(self):
        if self.repeat_ms and self.held and self.clock - self.last_rep >= self.repeat_ms:
            self.last_rep = self.clock
            self.queue.append(self.held[0])
        while self.script and self.script[0][0] <= self.clock:
            t, kind, code = self.script.pop(0)
            if kind == 'press':
                self.queue.append(code)
                self.last_rep = self.clock + 300    # first repeat comes later
                if code not in self.held:
                    self.held.append(code)
            else:
                if code in self.held:
                    self.held.remove(code)
                self.queue.append(0)

    # DMCP ------------------------------------------------------------------
    def hook(self, mu, addr, size, ud):
        name = FUNCS[addr - STUB0]
        if self.resume_at == addr:      # Resuming where we stopped: the
            self.resume_at = None       # call was already handled
            return
        r0 = mu.reg_read(UC_ARM_REG_R0)
        r1 = mu.reg_read(UC_ARM_REG_R1)
        sp = mu.reg_read(UC_ARM_REG_SP)
        self.minsp = min(self.minsp, sp)
        if name in ('FORCED_REFRESH', 'SYS_DELAY', 'READ_KEY', 'SYS_SLEEP'):
            assert sp % 8 == 0, f'{name} called with misaligned stack {sp:x}'
        res = 0
        if name == 'LINE_ADDR':
            res = LCD + 2 + 52 * r0
        elif name == 'BUZZER_ON':
            self.buzz.append((self.clock, r0 / 1000))
        elif name == 'BUZZER_OFF':
            self.buzz.append((self.clock, 0))
        elif name == 'LCD_WRITE_LINE':
            hdr = bytes(mu.mem_read(r0, 2))
            y = 240 - hdr[1]
            assert hdr[0] == 1 and 0 <= y < 240, hdr
            self.shown[52 * y:52 * y + 52] = mu.mem_read(r0, 52)
            self.clock += self.line_ms
            self.lines_sent += 1
        elif name == 'FORCED_REFRESH':
            self.shown[:] = mu.mem_read(LCD, 52 * 240)
            self.lines_sent += 240
            self.clock += self.refresh_ms
            self.nframes += 1
            if self.keep_frames:
                self.frames.append(self.image())
            if self.target is not None and self.nframes >= self.target:
                self.resume_at = addr
                mu.emu_stop()
        elif name == 'KEY_EMPTY':
            self.apply()
            res = 0 if self.queue else 1
        elif name == 'KEY_POP':
            self.apply()
            res = self.queue.pop(0) if self.queue else 0
        elif name == 'READ_KEY':
            self.apply()
            self.scans += 1
            seen = [] if self.miss_every and self.scans % self.miss_every == 0 else self.held
            k = seen[:2] + [0, 0]
            mu.mem_write(r0, struct.pack('<i', k[0]))
            mu.mem_write(r1, struct.pack('<i', k[1]))
            res = len(seen)
        elif name == 'SYS_DELAY':
            self.clock += r0
            self.apply()
        elif name == 'CURRENT_MS':
            self.clock += 1
            res = int(self.clock)
            if self.until is not None and self.clock >= self.until:
                self.until = None
                self.resume_at = addr
                self.timeout = True
                mu.emu_stop()
        elif name == 'SYS_SLEEP':
            self.apply()
            if not self.queue:
                if self.script:
                    self.clock = max(self.clock, self.script[0][0])
                    self.apply()
                else:
                    self.idle = True
                    self.resume_at = addr
                    mu.emu_stop()
        mu.reg_write(UC_ARM_REG_R0, res & 0xFFFFFFFF)

    def frame_hook(self, mu, addr, size, ud):
        if self.resume_at == addr:
            self.resume_at = None
            return
        fb = mu.mem_read(LCD, 52 * 240)       # The LCD must show the buffer
        for y in range(240):
            if fb[52 * y + 2:52 * y + 52] != self.shown[52 * y + 2:52 * y + 52]:
                self.mismatch += 1
                break
        self.nframes += 1
        if self.keep_frames:
            self.frames.append(self.image())
        if self.target is not None and self.nframes >= self.target:
            self.resume_at = addr
            mu.emu_stop()

    # DB48x API -------------------------------------------------------------
    def api(self, mu, addr, size, ud):
        name = API[(addr - ASTUB) // 4]
        r0, r1 = mu.reg_read(UC_ARM_REG_R0), mu.reg_read(UC_ARM_REG_R1)
        res = 0
        if name == 'Depth':
            res = len(self.rpl)
        elif name == 'PushInteger':
            self.rpl.append(struct.unpack('<i', struct.pack('<I', r0))[0])
            res = 1
        elif name == 'PopInteger':
            if self.rpl and isinstance(self.rpl[-1], int):
                mu.mem_write(r0, struct.pack('<i', self.rpl.pop()))
            else:
                res = 1
        elif name == 'Evaluate':
            src = plain_sto(bytes(mu.mem_read(r0, r1)).decode())
            self.rlog.append(src)
            self.rpl_eval(src.split())
        elif name == 'NewData':
            self.rpl.append(self.new_data(bytes(r0)))
        elif name == 'DataBytes':
            obj = self.rpl[-r0] if 0 < r0 <= len(self.rpl) else None
            if isinstance(obj, Data):
                mu.mem_write(r1, struct.pack('<I', obj.addr))
                mu.mem_write(mu.reg_read(UC_ARM_REG_R2), struct.pack('<I', obj.length))
            else:
                res = 1
        else:
            raise RuntimeError('unexpected API ' + name)
        mu.reg_write(UC_ARM_REG_R0, res)

    def new_data(self, contents):
        """A data object holding the given bytes, in the emulated memory."""
        obj = Data(self.heap, len(contents))
        self.mu.mem_write(self.heap, bytes(contents))
        self.heap += (len(contents) + 7) & ~7
        return obj

    def data(self, obj):
        """The bytes of a data object."""
        return bytes(self.mu.mem_read(obj.addr, obj.length))

    def rpl_eval(self, toks):
        i = 0
        while i < len(toks):
            t = toks[i]
            if t == 'IFERR':
                j = toks.index('THEN', i)
                k = toks.index('END', j)
                try:
                    self.rpl_eval(toks[i + 1:j])
                except KeyError:
                    self.rpl_eval(toks[j + 1:k])
                i = k + 1
                continue
            if t.startswith("'"):
                self.rpl.append(('name', t.strip("'")))
            elif t.lstrip('-').isdigit():
                self.rpl.append(int(t))
            elif t == 'Data' and toks[i + 1] == '""':
                self.rpl.append(self.new_data(b''))
                i += 1
            elif t == 'RCL':
                n = self.rpl.pop()[1]
                if n not in self.rvars:
                    self.rpl.append(('name', n))
                    raise KeyError(n)
                v = self.rvars[n]       # Data objects are kept as bytes
                self.rpl.append(self.new_data(v) if isinstance(v, bytes) else v)
            elif t == 'STO':
                n = self.rpl.pop()[1]
                v = self.rpl.pop()
                self.rvars[n] = self.data(v) if isinstance(v, Data) else v
            elif t == 'FREEZE':       # 0 FREEZE: DB48x redraws
                self.redraws.append(self.rpl.pop())
            elif t == 'DROP':
                self.rpl.pop()
            else:
                raise RuntimeError('rpl: ' + t)
            i += 1

    # running ---------------------------------------------------------------
    def run(self, frames=None, ms=None):
        """Run until `frames` more refreshes, or idle waiting for a key."""
        self.target = self.nframes + frames if frames else None
        self.until = self.clock + ms if ms else None
        self.timeout = False
        self.idle = False
        self.stop_here = False
        self.mu.emu_start(self.pc, RET)
        pc = self.mu.reg_read(UC_ARM_REG_PC)
        if pc == RET:
            self.done = True
        else:
            self.pc = pc | 1
        return self

    def r11(self):
        return self.mu.reg_read(UC_ARM_REG_R11)

    def word(self, off, signed=True):
        v = struct.unpack('<I', self.mu.mem_read(self.r11() + off, 4))[0]
        if signed and v & 0x80000000:
            v -= 1 << 32
        return v

    def image(self):
        data = self.shown
        im = Image.new('L', (400, 240), 255)
        px = im.load()
        for y in range(240):
            line = data[52 * y + 2:52 * y + 52]
            for x in range(400):
                b = 399 - x
                if not (line[b >> 3] >> (b & 7)) & 1:
                    px[x, y] = 0
        return im

    def save(self, path, scale=2):
        self.image().resize((400 * scale, 240 * scale), Image.NEAREST).save(path)


K = dict(ENTER=13, UP=18, K7=19, K8=20, K9=21, K4=24, K6=26, MUL=27, K1=29,
         K3=31, EXIT=33, RS=36, ADD=37)


HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.path.join(HERE, '..', 'build')

# Work area offsets (see the memory map in src/head.s)
HERO, OBJS = 1600, 96
O_X, O_Y, O_VX, O_VY, O_STATE, O_TIMER = 4, 8, 12, 16, 20, 24
U_LW, U_CAMX, H_BIG, H_GND, H_STATE, H_INV = 1644, 1660, 1664, 1672, 1676, 1684
U_SCORE, U_COINS, U_LIVES, U_TIME, U_TTICK, U_BEST = 1700, 1704, 1708, 1712, 1716, 1724
U_LEVEL, U_FRAMES, U_RESULT, U_SND, U_HURRY, CHG = 1640, 1808, 1796, 1876, 1912, 1184


def load(**kw):
    code = open(os.path.join(BUILD, 'bolt.bin'), 'rb').read()
    sym = symbols(os.path.join(BUILD, 'bolt.o'))
    return Game(code, frame_addr=sym['frame_done'], **kw)


def start_level(g):
    """From the title to the first frame of level 1-1."""
    g.run(ms=300)
    g.tap(10, K['ENTER'])
    g.run(ms=2000)
    g.run(frames=3)


def w(g, off, v):
    g.mu.mem_write(g.r11() + off, struct.pack('<i', int(v)))


def objs(g):
    out = []
    for i in range(16):
        b = OBJS + 32 * i
        t = g.word(b)
        if t:
            out.append(dict(i=i, type=t, x=g.word(b + O_X) / 256, y=g.word(b + O_Y) / 256,
                            vx=g.word(b + O_VX), state=g.word(b + O_STATE)))
    return out


def clear_objs(g):
    for i in range(16):
        w(g, OBJS + 32 * i, 0)


def hero(g):
    return dict(x=g.word(HERO + O_X) / 256, y=g.word(HERO + O_Y) / 256,
                vx=g.word(HERO + O_VX), vy=g.word(HERO + O_VY), big=g.word(H_BIG),
                state=g.word(H_STATE), inv=g.word(H_INV), gnd=g.word(H_GND))


def teleport(g, x, y=None):
    """Put the hero at x (and y), and the camera with him, as if he had
    walked there (objects far ahead of the camera would vanish)."""
    w(g, HERO + O_X, x * 256)
    if y is not None:
        w(g, HERO + O_Y, y * 256)
    w(g, HERO + O_VY, 0)
    cam = max(g.word(U_CAMX), int(x) - 176)
    w(g, U_CAMX, cam)
    w(g, 1812, cam)                         # U_PCAMX


def changed(g, c, r):
    """1 if map tile (c, r) was hit or taken."""
    idx = r * g.word(U_LW) + c
    b = g.mu.mem_read(g.r11() + CHG + idx // 8, 1)[0]
    return (b >> (idx % 8)) & 1


class Checks:
    def __init__(self):
        self.ok = True

    def __call__(self, what, good, detail=''):
        self.ok &= bool(good)
        print(f"{'ok  ' if good else 'FAIL'} {what} {detail}")

    def done(self):
        print('PASS' if self.ok else 'FAIL')
        sys.exit(0 if self.ok else 1)
