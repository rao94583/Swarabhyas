#!/usr/bin/env python3
"""Lists the presets of a SoundFont 2 file, or writes a smaller SoundFont
containing only chosen presets (with just the instruments and samples they
use). Standard library only.

    python3 Tools/sf2_subset.py FluidR3_GM.sf2                    # list presets
    python3 Tools/sf2_subset.py FluidR3_GM.sf2 out.sf2 73 75 77   # keep bank 0 programs

Kept presets keep their bank and program numbers.
"""

import struct
import sys

PHDR, PBAG, PMOD, PGEN, INST, IBAG, IMOD, IGEN, SHDR = (
    "phdr", "pbag", "pmod", "pgen", "inst", "ibag", "imod", "igen", "shdr")
SIZES = {PHDR: 38, PBAG: 4, PMOD: 10, PGEN: 4, INST: 22, IBAG: 4, IMOD: 10, IGEN: 4, SHDR: 46}
GEN_INSTRUMENT = 41
GEN_SAMPLE_ID = 53


def chunks(data, offset, end):
    """Yields (id, payload offset, size) for RIFF chunks in data[offset:end]."""
    while offset + 8 <= end:
        cid, size = struct.unpack_from("<4sI", data, offset)
        yield cid.decode("latin-1"), offset + 8, size
        offset += 8 + size + (size & 1)


def read(path):
    data = open(path, "rb").read()
    riff, _, form = struct.unpack_from("<4sI4s", data, 0)
    if riff != b"RIFF" or form != b"sfbk":
        sys.exit(f"{path} is not a SoundFont 2 file")
    lists = {}
    for cid, off, size in chunks(data, 12, len(data)):
        if cid == "LIST":
            kind = data[off:off + 4].decode("latin-1")
            lists[kind] = {c: data[o:o + s] for c, o, s in chunks(data, off + 4, off + size)}
    pdta = lists["pdta"]
    records = {k: [pdta[k][i:i + n] for i in range(0, len(pdta[k]), n)] for k, n in SIZES.items()}
    return lists["INFO"], lists["sdta"]["smpl"], records


def name(record):
    return record[:20].split(b"\0")[0].decode("latin-1")


def list_presets(path):
    _, _, r = read(path)
    for rec in r[PHDR][:-1]:
        program, bank = struct.unpack_from("<HH", rec, 20)
        print(f"bank {bank:3d} program {program:3d}  {name(rec)}")


def subset(path, out, programs):
    info, smpl, r = read(path)
    phdr = r[PHDR]
    keep = [i for i in range(len(phdr) - 1)
            if struct.unpack_from("<HH", phdr[i], 20) in {(p, 0) for p in programs}]
    missing = set(programs) - {struct.unpack_from("<H", phdr[i], 20)[0] for i in keep}
    if missing:
        sys.exit(f"programs not found in bank 0: {sorted(missing)}")

    def bag_range(headers, i, offset):
        return range(struct.unpack_from("<H", headers[i], offset)[0],
                     struct.unpack_from("<H", headers[i + 1], offset)[0])

    def zone_range(bags, b, field):
        return range(struct.unpack_from("<H", bags[b], field)[0],
                     struct.unpack_from("<H", bags[b + 1], field)[0])

    # Instruments used by the kept presets, and samples used by those
    # (with the other half of any stereo pair).
    instruments, samples = [], []
    for p in keep:
        for b in bag_range(phdr, p, 24):
            for g in zone_range(r[PBAG], b, 0):
                oper, amount = struct.unpack("<HH", r[PGEN][g])
                if oper == GEN_INSTRUMENT and amount not in instruments:
                    instruments.append(amount)
    for i in instruments:
        for b in bag_range(r[INST], i, 20):
            for g in zone_range(r[IBAG], b, 0):
                oper, amount = struct.unpack("<HH", r[IGEN][g])
                if oper == GEN_SAMPLE_ID and amount not in samples:
                    samples.append(amount)
    for s in list(samples):
        link, kind = struct.unpack_from("<HH", r[SHDR][s], 42)
        if kind in (2, 4) and link not in samples:
            samples.append(link)
    inst_map = {old: new for new, old in enumerate(instruments)}
    sample_map = {old: new for new, old in enumerate(samples)}

    # Sample data: each sample followed by 46 zero samples, as the format requires.
    new_smpl = bytearray()
    shdr = []
    for s in samples:
        rec = r[SHDR][s]
        start, end, loop_start, loop_end, rate = struct.unpack_from("<5I", rec, 20)
        pitch, correction, link, kind = struct.unpack_from("<BbHH", rec, 40)
        base = len(new_smpl) // 2
        new_smpl += smpl[2 * start:2 * end] + bytes(2 * 46)
        shdr.append(rec[:20] + struct.pack("<5IBbHH", base, base + end - start, base + loop_start - start,
                                           base + loop_end - start, rate, pitch, correction,
                                           sample_map.get(link, 0), kind))
    shdr.append(b"EOS".ljust(46, b"\0"))

    def copy_zones(headers, keep_headers, bag_offset, bags, gens, mods, remap_oper, remap):
        """Copies the headers' bags, generators and modulators, renumbering
        indices and the generator that refers to the next level down."""
        new_headers, new_bags, new_gens, new_mods = [], [], [], []
        for h in keep_headers:
            new_headers.append(headers[h][:bag_offset]
                               + struct.pack("<H", len(new_bags)) + headers[h][bag_offset + 2:])
            for b in bag_range(headers, h, bag_offset):
                new_bags.append(struct.pack("<HH", len(new_gens), len(new_mods)))
                for g in zone_range(bags, b, 0):
                    oper, amount = struct.unpack("<HH", gens[g])
                    new_gens.append(struct.pack("<HH", oper, remap[amount] if oper == remap_oper else amount))
                new_mods += [mods[m] for m in zone_range(bags, b, 2)]
        new_bags.append(struct.pack("<HH", len(new_gens), len(new_mods)))
        new_gens.append(bytes(4))
        new_mods.append(bytes(10))
        return new_headers, new_bags, new_gens, new_mods

    new_phdr, new_pbag, new_pgen, new_pmod = copy_zones(phdr, keep, 24, r[PBAG], r[PGEN], r[PMOD],
                                                        GEN_INSTRUMENT, inst_map)
    new_phdr.append(b"EOP".ljust(20, b"\0") + struct.pack("<HHHIII", 0, 0, len(new_pbag) - 1, 0, 0, 0))
    new_inst, new_ibag, new_igen, new_imod = copy_zones(r[INST], instruments, 20, r[IBAG], r[IGEN], r[IMOD],
                                                        GEN_SAMPLE_ID, sample_map)
    new_inst.append(b"EOI".ljust(20, b"\0") + struct.pack("<H", len(new_ibag) - 1))

    def chunk(cid, payload):
        payload = bytes(payload)
        return cid.encode() + struct.pack("<I", len(payload)) + payload + (b"\0" if len(payload) & 1 else b"")

    def riff_list(kind, body):
        return chunk("LIST", kind.encode() + body)

    info_body = b"".join(chunk(k, v) for k, v in info.items() if k in ("ifil", "isng", "ICOP"))
    info_body += chunk("INAM", b"Subset of FluidR3_GM for Swarabhyas\0\0")
    pdta = b"".join(chunk(k, b"".join(v)) for k, v in [
        (PHDR, new_phdr), (PBAG, new_pbag), (PMOD, new_pmod), (PGEN, new_pgen),
        (INST, new_inst), (IBAG, new_ibag), (IMOD, new_imod), (IGEN, new_igen), (SHDR, shdr)])
    body = b"sfbk" + riff_list("INFO", info_body) + riff_list("sdta", chunk("smpl", new_smpl)) + riff_list("pdta", pdta)
    with open(out, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", len(body)) + body)
    print(f"{out}: {len(keep)} presets, {len(instruments)} instruments, {len(samples)} samples, "
          f"{len(new_smpl) / 1e6:.1f} MB of sample data")


if __name__ == "__main__":
    if len(sys.argv) == 2:
        list_presets(sys.argv[1])
    elif len(sys.argv) > 3:
        subset(sys.argv[1], sys.argv[2], [int(p) for p in sys.argv[3:]])
    else:
        sys.exit(__doc__)
