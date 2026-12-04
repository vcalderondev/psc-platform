#!/usr/bin/env python3
"""Put a new kernel into Sony's FIT boot image, keeping everything else as it is.

    fit-replace-kernel.py <stock BOOTIMG> <kernel.lz4> <out.img> [timestamp]

Sony's BOOTIMG (and Eris' kernel images) is a U-Boot FIT: /images/kernel@1 (lz4, legacy
frame), /images/fdt@1 (the device tree), /configurations/conf@1 with an empty
signature@1 node (no signature value: U-Boot does not verify it). Only three properties
change: /images/kernel@1/data, /images/kernel@1/hash@1/value (sha256 of the new data) and
/timestamp. The device tree, every other node and the strings block are copied byte for
byte. The result is padded with zeros to the partition size (8 MiB), like Sony's.
"""
import hashlib
import struct
import sys

PART = 8 * 1024 * 1024
FDT_BEGIN, FDT_END_NODE, FDT_PROP, FDT_NOP, FDT_END = 1, 2, 3, 4, 9


def parse(d):
    (magic, total, off_struct, off_str, off_rsv, ver, lcv, bcpu, size_str, size_struct) = \
        struct.unpack('>10I', d[:40])
    if magic != 0xd00dfeed:
        sys.exit('not a FIT/FDT image')
    strings = d[off_str:off_str + size_str]
    rsv = d[off_rsv:off_struct]
    # mkimage leaves free space after the strings block (totalsize > its end): kept as is
    slack = d[off_str + size_str:total]
    toks, p, path = [], off_struct, []
    while True:
        tok, = struct.unpack('>I', d[p:p + 4]); p += 4
        if tok == FDT_BEGIN:
            e = d.index(b'\0', p); name = d[p:e]; p = (e + 4) & ~3
            path.append(name.decode()); toks.append(('begin', name))
        elif tok == FDT_END_NODE:
            path.pop(); toks.append(('end',))
        elif tok == FDT_PROP:
            ln, no = struct.unpack('>II', d[p:p + 8]); p += 8
            val = d[p:p + ln]; p = (p + ln + 3) & ~3
            name = strings[no:strings.index(b'\0', no)].decode()
            toks.append(('prop', '/'.join(path[1:] + [name]), no, val))
        elif tok == FDT_NOP:
            continue
        elif tok == FDT_END:
            break
        else:
            sys.exit('bad token %d' % tok)
    return dict(ver=ver, lcv=lcv, bcpu=bcpu, strings=strings, rsv=rsv, slack=slack, toks=toks)


def build(f):
    body = bytearray()
    for t in f['toks']:
        if t[0] == 'begin':
            n = t[1] + b'\0'
            body += struct.pack('>I', FDT_BEGIN) + n + b'\0' * (-len(n) % 4)
        elif t[0] == 'end':
            body += struct.pack('>I', FDT_END_NODE)
        else:
            _, _, no, val = t
            body += struct.pack('>III', FDT_PROP, len(val), no) + val + b'\0' * (-len(val) % 4)
    body += struct.pack('>I', FDT_END)
    off_rsv = 40
    off_struct = off_rsv + len(f['rsv'])
    off_str = off_struct + len(body)
    total = off_str + len(f['strings']) + len(f['slack'])
    hdr = struct.pack('>10I', 0xd00dfeed, total, off_struct, off_str, off_rsv,
                      f['ver'], f['lcv'], f['bcpu'], len(f['strings']), len(body))
    return hdr + f['rsv'] + bytes(body) + f['strings'] + f['slack']


def main():
    stock, kernel, out = sys.argv[1:4]
    f = parse(open(stock, 'rb').read())
    data = open(kernel, 'rb').read()
    want = {'images/kernel@1/data': data,
            'images/kernel@1/hash@1/value': hashlib.sha256(data).digest()}
    if len(sys.argv) > 4:
        want['timestamp'] = struct.pack('>I', int(sys.argv[4]))
    done = set()
    for i, t in enumerate(f['toks']):
        if t[0] == 'prop' and t[1] in want:
            f['toks'][i] = ('prop', t[1], t[2], want[t[1]]); done.add(t[1])
        if t[0] == 'prop' and t[1] == 'images/kernel@1/hash@1/algo' and t[3] != b'sha256\0':
            sys.exit('kernel hash is not sha256')
    missing = set(want) - done
    if missing:
        sys.exit('not in the stock image: %s' % ', '.join(sorted(missing)))
    img = build(f)
    if len(img) > PART:
        sys.exit('image is %d bytes, the partition holds %d' % (len(img), PART))
    open(out, 'wb').write(img + b'\0' * (PART - len(img)))
    print('%s: FIT %d bytes, kernel %d bytes sha256 %s, %d bytes free' %
          (out, len(img), len(data), hashlib.sha256(data).hexdigest(), PART - len(img)))


if __name__ == '__main__':
    main()
