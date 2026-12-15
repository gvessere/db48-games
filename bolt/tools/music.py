"""Music and sound effects for Bolt (all original).

Tunes are written one eighth note per token: a note name (C5, F#4, Bb4),
'-' to hold the previous note one more eighth, '.' for an eighth of rest.
Bars are separated by '|' (only for reading). Effects are lists of
(note, steps). A step is 1/60 s.

Compiled form, read by sound_tick (play.s): pairs of bytes (MIDI note, 0
for a rest; duration in steps), then 255 to loop back to the start or 254
to stop.
"""

NOTE = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}
LOOP, END = 255, 254
LOW, HIGH = 40, 100                 # Range of the frequency table


def midi(name):
    pc = NOTE[name[0]]
    rest = name[1:]
    if rest[0] == '#':
        pc += 1
        rest = rest[1:]
    elif rest[0] == 'b':
        pc -= 1
        rest = rest[1:]
    return 12 * (int(rest) + 1) + pc


def tune(text, eighth, tail=LOOP):
    """Tokens -> list of (note, steps)."""
    out = []
    for tok in text.replace('|', ' ').split():
        if tok == '-':
            n, d = out[-1]
            out[-1] = (n, d + eighth)
        elif tok == '.':
            if out and out[-1][0] == 0:
                out[-1] = (0, out[-1][1] + eighth)
            else:
                out.append((0, eighth))
        else:
            out.append((midi(tok), eighth))
    return out, tail


# Level theme, 150 beats a minute: an eighth is 12 steps
MAIN = tune("""
    C5 . G4 C5 E5 D5 C5 .  | A4 C5 D5 - . G4 A4 B4 |
    C5 . G4 C5 F5 E5 D5 C5 | D5 - E5 - C5 - . .    |
    E5 . C5 E5 G5 F5 E5 .  | D5 F5 A5 - . G5 F5 E5 |
    D5 . B4 D5 G5 F5 D5 B4 | C5 - - - . . G4 B4    |
    A4 . A4 C5 E5 . D5 C5  | B4 . B4 D5 G5 - . .   |
    A4 . A4 C5 F5 . E5 D5  | E5 - G5 - E5 - D5 .   |
    C5 E5 G5 C6 - . G5 E5  | F5 A5 C6 - . A5 G5 F5 |
    E5 D5 C5 D5 E5 G5 D5 B4 | C5 - - - . . . .    |
""", 12)

# Title theme, a little slower: an eighth is 14 steps
TITLE = tune("""
    G4 C5 E5 G5 - - E5 .   | F5 - D5 - B4 - G4 .   |
    A4 C5 F5 A5 - - F5 .   | G5 - E5 - C5 - - .    |
    E5 G5 C6 - B5 - A5 .   | G5 - F5 - E5 - D5 .   |
    C5 E5 D5 F5 E5 G5 F5 D5 | C5 - - - . . . .    |
""", 14)

# Jingles: played once on the music channel
START = tune("C5 E5 G5 C6 - - - .", 7, END)
CLEAR = tune("G4 C5 E5 G5 C6 E6 G6 - - . E6 F6 G6 - - - - .", 8, END)
OVER = tune("G4 - E4 - C4 - . . A4 B4 A4 G#4 A4 - - . E4 - - - C4 - - - - . .", 9, END)
THEEND = tune("""
    C5 E5 G5 C6 - . G5 C6 | E6 - D6 - C6 - G5 . |
    A5 C6 F6 - E6 - D6 .  | C6 - - - - - . .    |
""", 10, LOOP)


def m(*names_steps):
    return [(midi(n) if n != '.' else 0, s) for n, s in names_steps], END


SFX = {
    'JUMP':   m(('E5', 2), ('G5', 2), ('C6', 3)),
    'COIN':   m(('E6', 4), ('A6', 12)),
    'STOMP':  m(('C4', 3), ('G3', 4)),
    'BUMP':   m(('C3', 5)),
    'BREAK':  m(('D3', 2), ('Bb2', 2), ('E3', 2), ('G#2', 3)),
    'SPROUT': m(('G4', 3), ('C5', 3), ('E5', 3), ('G5', 3), ('C6', 3)),
    'GROW':   m(('C5', 3), ('E5', 3), ('G5', 3), ('C6', 3), ('E6', 3), ('G6', 6)),
    'SHRINK': m(('C6', 3), ('G5', 3), ('E5', 3), ('C5', 3), ('G4', 6)),
    'KICK':   m(('G5', 3), ('G6', 3)),
    'ONEUP':  m(('E5', 6), ('G5', 6), ('E6', 6), ('C6', 6), ('D6', 6), ('G6', 10)),
    'DEATH':  m(('.', 20), ('B5', 5), ('F6', 5), ('.', 5), ('F6', 7), ('E6', 7),
                ('D6', 7), ('C6', 7), ('.', 4), ('G5', 7), ('E5', 7), ('C5', 20)),
    'FLAG':   m(*[(n, 3) for n in ('G6', 'E6', 'C6', 'A5', 'F5', 'D5', 'B4', 'G4')]),
    'HURRY':  m(('C6', 5), ('C#6', 5), ('D6', 5), ('.', 6), ('C6', 5), ('C#6', 5), ('D6', 5)),
    'PAUSE':  m(('E6', 4), ('C6', 4), ('E6', 4), ('C6', 6)),
}

TUNES = [('MUS_MAIN', MAIN), ('MUS_TITLE', TITLE), ('MUS_START', START),
         ('MUS_CLEAR', CLEAR), ('MUS_OVER', OVER), ('MUS_END', THEEND)] + \
        [('SFX_' + k, v) for k, v in SFX.items()]


def freq_mhz(n):
    return round(440000 * 2 ** ((n - 69) / 12))


def compile_all():
    """-> lines of assembler."""
    L = ['@ Sound: frequency of MIDI notes LOW..HIGH in millihertz (what',
         '@ start_buzzer_freq takes), then the tunes and effects. Each is',
         '@ (note, steps) byte pairs, note 0 = rest, then 255 loop or 254 stop.',
         f'        .equ NOTE_LOW, {LOW}',
         '        .align 2',
         'FREQS:']
    vals = [freq_mhz(n) for n in range(LOW, HIGH + 1)]
    for i in range(0, len(vals), 8):
        L.append('        .word ' + ', '.join(str(v) for v in vals[i:i + 8]))
    for name, (notes, tail) in TUNES:
        L.append(f'{name}:')
        flat = []
        for n, d in notes:
            assert n == 0 or LOW <= n <= HIGH, (name, n)
            while d > 250:
                flat += [n, 250]
                d -= 250
            flat += [n, d]
        flat += [tail, 0]
        for i in range(0, len(flat), 24):
            L.append('        .byte ' + ', '.join(str(v) for v in flat[i:i + 24]))
    L.append('        .align 2')
    return L


def wav(path, names, gap=0.4):
    """Square-wave preview of some tunes, like the beeper would play them
    (each music note cut one step short, as sound_tick does)."""
    import struct
    import wave
    rate = 22050
    data = bytearray()
    d = dict(TUNES)
    for name in names:
        notes, tail = d[name]
        reps = 2 if tail == LOOP else 1
        for _ in range(reps):
            for n, steps in notes:
                on = steps - 1 if (name.startswith('MUS') and steps > 2) else steps
                for k, st in ((n, on), (0, steps - on)):
                    cnt = int(rate * st / 60)
                    if k == 0:
                        data += b'\x80' * cnt
                    else:
                        f = freq_mhz(k) / 1000
                        for i in range(cnt):
                            data.append(0xB0 if (i * f / rate) % 1 < 0.5 else 0x50)
        data += b'\x80' * int(rate * gap)
    w = wave.open(path, 'wb')
    w.setnchannels(1)
    w.setsampwidth(1)
    w.setframerate(rate)
    w.writeframes(bytes(data))
    w.close()
