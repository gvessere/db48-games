"""Where the time goes: estimated Cortex-M33 cycles per routine.
    prof(g, ms) -> prints the routines that cost most, returns the total in
    millions of cycles a second. Cycle costs are estimates (loads 1.5,
    taken branches 2, float divide and square root 14, udiv 6)."""
import bisect
from harness import *                       # noqa: F401,F403
import capstone

CODE = 0x20100000


def prof(g, ms, top=14, show=True):
    md = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_THUMB | capstone.CS_MODE_MCLASS)
    syms = sorted((v, k) for k, v in g.sym.items() if v < len(g.code) and k[0].islower())
    addrs = [s[0] for s in syms]
    cost, cache = {}, {}

    def block(mu, addr, size, ud):
        if not CODE <= addr < CODE + len(g.code):
            return
        if addr not in cache:
            c = 0
            for ins in md.disasm(bytes(mu.mem_read(addr, size)), addr):
                m = ins.mnemonic
                c += (14 if m.startswith(('vdiv', 'vsqrt')) else 6 if m.startswith(('udiv', 'sdiv'))
                      else 1.5 if m.startswith(('ldr', 'vldr')) else
                      1 + len(ins.op_str.split(',')) if m.startswith(('push', 'pop', 'ldm', 'stm', 'vpush', 'vpop'))
                      else 2 if m.startswith(('vmla', 'vmls')) else 1)
            cache[addr] = (c + 1.5, bisect.bisect_right(addrs, addr - CODE) - 1)
        c, i = cache[addr]
        cost[i] = cost.get(i, 0) + c
    g.on_block = block          # (needs load(name, count=True))
    t0, f0 = g.clock, g.get('U_FRAMES')
    g.run(ms=ms)
    g.on_block = None
    # local labels: grouped by the prefix before _
    tot, by = sum(cost.values()), {}
    for i, c in cost.items():
        n = syms[i][1]
        by[n.split('_')[0]] = by.get(n.split('_')[0], 0) + c
    dt = g.clock - t0
    if show:
        print(f'{tot / dt / 1000:.1f} Mcycles/s, {(g.get("U_FRAMES") - f0) * 1000 / dt:.0f} frames/s: ' +
              '  '.join(f'{n} {100 * c / tot:.0f}%' for n, c in sorted(by.items(), key=lambda x: -x[1])[:top]))
    return tot / dt / 1000
