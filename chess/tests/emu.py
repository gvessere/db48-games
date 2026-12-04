#!/usr/bin/env python3
# Run Chess.txt (assembled with GNU as) in Unicorn with a fake DMCP:
# screen buffer, line/full refresh, key queue, clock. Records what the LCD
# shows (only what was sent with write_line / forced refresh).
import struct, subprocess, re, os
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(ROOT, 'build', 'chess.bin')
from unicorn import *
from unicorn.arm_const import *
from PIL import Image

# CHESS_MODEL=dm42 emulates the original DM42 (other DMCP and SDB addresses),
# to test code built with tools/cross.py --model dm42
MODEL = os.environ.get('CHESS_MODEL', 'dm32')
DMCP = 0x08000201 if MODEL == 'dm42' else 0x08000301
SDB = 0x10002000 if MODEL == 'dm42' else 0x20000000
FUNCS = {24: 'LCD_POWER_ON', 28: 'LCD_POWER_OFF', 228: 'RTC_WAKEUP_DELAY', 500: 'SYS_TIMER_DISABLE',
         528: 'SYS_CRITICAL_START', 532: 'SYS_CRITICAL_END', 536: 'SYS_SLEEP', 648: 'LCD_REFRESH_WAIT',
         32: 'LCD_WRITE_LINE', 40: 'LINE_ADDR', 44: 'CLEAR_BUF', 52: 'FORCED_REFRESH',
         380: 'KEY_EMPTY', 392: 'KEY_POP', 516: 'SYS_DELAY', 524: 'CURRENT_MS', 592: 'READ_KEY'}
CODE, FB, STACK_TOP = 0x20100000, 0x20180000, 0x20080000
STUB0 = DMCP - 1

def build():
    subprocess.check_call([os.path.join(ROOT, 'tools', 'build.sh')])
    return open(BIN, 'rb').read()

def symbols():
    out = subprocess.check_output(['arm-none-eabi-nm', os.path.join(ROOT, 'build', 'chess.o')]).decode()
    return {l.split()[2]: int(l.split()[0], 16) for l in out.splitlines() if len(l.split()) == 3}

API = ['Version','Depth','PushInteger','PopInteger','PushUnsigned','PushReal','PopReal','PushFloat','PopFloat','PushText','PopText','Evaluate','Error','Interrupted']
TABLE, ASTUB = 0x30001000, 0x30000000

class Game:
    def __init__(self, code=None, ms_step=7, rvars=None):
        self.code = code or build()
        self.mu = mu = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
        mu.mem_map(0x08000000, 0x10000)
        mu.mem_map(0x20000000, 0x200000)
        if SDB < 0x20000000:
            mu.mem_map(SDB & ~0xFFFF, 0x10000)
        mu.mem_write(CODE, self.code)
        for off in FUNCS:
            mu.mem_write(STUB0 + off, b'\x70\x47')
        mu.hook_add(UC_HOOK_CODE, self.hook, begin=STUB0, end=STUB0 + 700)
        self.lcd_on = True
        self.sleeps = 0
        self.shown = bytearray(b'\xff' * (52 * 240))
        self.keys = []
        self.clock = 1000
        self.ms_step = ms_step
        self.frames = []
        self.dirty = False
        self.idle = False
        self.wake = False
        self.calls = {}
        mu.mem_write(FB, b'\xff' * (52 * 241))
        mu.mem_map(0x30000000, 0x10000)
        for i in range(len(API)):
            mu.mem_write(ASTUB + 4*i, b'\x70\x47\x00\xbf')
            mu.mem_write(TABLE + 4*i, struct.pack('<I', (ASTUB + 4*i) | 1))
        mu.hook_add(UC_HOOK_CODE, self.api, begin=ASTUB, end=ASTUB + 4*len(API) - 1)
        self.rpl = []
        self.rvars = {} if rvars is None else rvars
        self.rlog = []

    def api(self, mu, addr, size, ud):
        name = API[(addr - ASTUB) // 4]
        r0, r1 = mu.reg_read(UC_ARM_REG_R0), mu.reg_read(UC_ARM_REG_R1)
        lr = mu.reg_read(UC_ARM_REG_LR)
        where = 'from code' if CODE <= lr < CODE + len(self.code) else 'tail call'
        res = 0
        if name == 'Depth':
            res = len(self.rpl)
        elif name == 'PushText':
            self.rpl.append(bytes(mu.mem_read(r0, r1)).decode())
        elif name == 'PopText':
            v = self.rpl.pop(); assert isinstance(v, str)
            b = v.encode(); cap = struct.unpack('<I', mu.mem_read(r1, 4))[0]
            mu.mem_write(r0, b[:cap]); mu.mem_write(r1, struct.pack('<I', len(b)))
        elif name == 'PushInteger':
            self.rpl.append(struct.unpack('<i', struct.pack('<I', r0))[0])
        elif name == 'Evaluate':
            src = bytes(mu.mem_read(r0, r1)).decode()
            self.rlog.append((src, where))
            self.rpl_eval(src.split())
        else:
            raise RuntimeError('unexpected API ' + name)
        mu.reg_write(UC_ARM_REG_R0, res)

    def hook(self, mu, addr, size, ud):
        name = FUNCS[addr - STUB0]
        self.calls[name] = self.calls.get(name, 0) + 1
        r0 = mu.reg_read(UC_ARM_REG_R0)
        res = 0
        if name == 'LINE_ADDR':
            res = FB + 2 + 52 * r0
        elif name == 'LCD_WRITE_LINE':
            hdr = bytes(mu.mem_read(r0, 2))
            y = 240 - hdr[1]
            assert hdr[0] == 1 and 0 <= y < 240, hdr
            self.shown[52 * y:52 * y + 52] = mu.mem_read(r0, 52)
            self.dirty = True
        elif name == 'FORCED_REFRESH':
            self.shown[:] = mu.mem_read(FB, 52 * 240)
            self.dirty = True
            self.snap()
        elif name == 'CLEAR_BUF':
            mu.mem_write(FB, b'\xff' * (52 * 240))
        elif name == 'KEY_EMPTY':
            res = 0 if self.keys else 1
        elif name == 'KEY_POP':
            res = self.keys.pop(0) if self.keys else 0
        elif name == 'SYS_SLEEP':
            self.sleeps += 1
            if self.wake:              # Woken by whatever run() brought
                self.wake = False
            elif not self.keys:          # Sleeping until a key we don't have
                self.idle = True
                mu.emu_stop()
        elif name == 'LCD_POWER_OFF':
            self.lcd_on = False
        elif name == 'LCD_POWER_ON':
            self.lcd_on = True
        elif name in ('RTC_WAKEUP_DELAY', 'SYS_TIMER_DISABLE', 'SYS_CRITICAL_START', 'SYS_CRITICAL_END', 'LCD_REFRESH_WAIT'):
            pass
        elif name == 'SYS_DELAY':
            self.clock += r0
            if not self.keys:          # Waiting for a key we don't have
                self.idle = True
                mu.emu_stop()
        elif name == 'CURRENT_MS':
            if self.dirty:
                self.snap()
            self.clock += self.ms_step
            res = self.clock
        mu.reg_write(UC_ARM_REG_R0, res & 0xFFFFFFFF)

    def rpl_eval(self, toks):
        # Tiny RPL: names, RCL STO PURGE SWAP + DROP, IFERR..THEN..END.
        # On error the arguments of the failing command are put back.
        i = 0
        while i < len(toks):
            t = toks[i]
            if t == 'IFERR':
                j = toks.index('THEN', i); k = toks.index('END', j)
                try:
                    self.rpl_eval(toks[i+1:j])
                except KeyError:
                    self.rpl_eval(toks[j+1:k])
                i = k + 1
                continue
            if t.startswith("'"): self.rpl.append(('name', t.strip("'")))
            elif t == 'RCL':
                n = self.rpl.pop()[1]
                if n not in self.rvars: self.rpl.append(('name', n)); raise KeyError(n)
                self.rpl.append(self.rvars[n])
            elif t == 'STO':
                n = self.rpl.pop()[1]; self.rvars[n] = self.rpl.pop()
            elif t == 'PURGE':
                n = self.rpl.pop()[1]
                if n not in self.rvars: self.rpl.append(('name', n)); raise KeyError(n)
                del self.rvars[n]
            elif t == 'SWAP': self.rpl[-1], self.rpl[-2] = self.rpl[-2], self.rpl[-1]
            elif t == '+':
                y = self.rpl.pop(); x = self.rpl.pop(); assert isinstance(x, str) and isinstance(y, str); self.rpl.append(x + y)
            elif t == 'DROP': self.rpl.pop()
            else: raise RuntimeError('rpl: ' + t)
            i += 1

    def snap(self):
        self.frames.append(self.image())
        self.dirty = False

    def image(self, data=None):
        data = self.shown if data is None else data
        im = Image.new('L', (400, 240), 255)
        px = im.load()
        for y in range(240):
            line = data[52 * y + 2:52 * y + 52]
            for x in range(400):
                b = 399 - x
                if not (line[b >> 3] >> (b & 7)) & 1:
                    px[x, y] = 0
        return im

    def start(self):
        mu = self.mu
        mu.reg_write(UC_ARM_REG_SP, STACK_TOP)
        for r, v in ((UC_ARM_REG_R4, 0x44), (UC_ARM_REG_R11, 0xBB)):
            mu.reg_write(r, v)
        mu.reg_write(UC_ARM_REG_R0, TABLE)
        mu.reg_write(UC_ARM_REG_R9, TABLE)
        self.ret = 0x20000100
        mu.mem_write(self.ret, b'\x00\xbf\x00\xbf')
        mu.reg_write(UC_ARM_REG_LR, self.ret | 1)
        self.pc = CODE | 1
        self.done = False
        self.minsp = STACK_TOP
        return self.run([])

    def run(self, keys):
        self.keys += keys
        self.idle = False
        self.wake = True
        self.mu.emu_start(self.pc, self.ret)
        pc = self.mu.reg_read(UC_ARM_REG_PC)
        if pc == self.ret:
            self.done = True
        else:
            self.pc = pc | 1
            # resume inside SYS_DELAY stub: it will return normally
        return self

    def calc_state(self, set_bits=0, clear_bits=0):
        v = struct.unpack('<I', self.mu.mem_read(SDB, 4))[0]
        v = (v | set_bits) & ~clear_bits
        self.mu.mem_write(SDB, struct.pack('<I', v))
        return v

    def save(self, path, scale=2):
        self.image().resize((400 * scale, 240 * scale), Image.NEAREST).save(path)

K = dict(ENTER=13, BSP=17, UP=18, K8=20, DOWN=23, K4=24, K5=25, K6=26, K1=29, K2=30, K3=31,
         SUB=32, EXIT=33, ADD=37, F1=38, F2=39, F3=40)
