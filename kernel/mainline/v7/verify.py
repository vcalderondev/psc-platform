"""Emulate the two non-secure CPU contexts, stopping at both SMCs."""
from pathlib import Path
from unicorn import Uc, UC_ARCH_ARM, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_CODE
from unicorn import arm_const as arm, arm64_const as a64

base = 0x40008000
stage = Path("stage").read_bytes()
orig = Path("original").read_bytes()
sym = {n: int(a,16) for a,k,n in (l.split() for l in Path("symbols").read_text().splitlines())}
a = Uc(UC_ARCH_ARM, UC_MODE_ARM)
b = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
for u in (a,b):
    u.mem_map(0x40000000,0x3000000)
    u.mem_map(0x1000b000,4096)
a.mem_write(base,stage)
regs = [getattr(arm, f"UC_ARM_REG_R{i}") for i in range(5)]
args = [0,0xffffffff,0x42000000]
for r,v in zip(regs,args):
    a.reg_write(r,v)
smc = base + stage.index(bytes.fromhex('700060e1'),len(orig))
a.emu_start(base,smc,count=150)
entry = sym["entry64"]
assert [a.reg_read(r) for r in regs] == [0x82000200,entry,args[2],0,1]
assert a.mem_read(base,len(orig)) == orig
b.mem_write(base,bytes(a.mem_read(base,len(stage))))
end = entry + Path("entry.bin").read_bytes().index(bytes.fromhex("030000d4"))
visited = []
def trace(u,pc,size,data):
    visited.append(pc)

b.hook_add(UC_HOOK_CODE,trace,begin=0x41000000,end=0x419fffff)
b.emu_start(entry,end,count=2000000)
assert b.reg_read(a64.UC_ARM64_REG_PC)==end
linux = {l.split()[2]:int(l.split()[0],16) for l in Path("System.map").read_text().splitlines() if len(l.split())>=3}
for name in ("_text","primary_entry","record_mmu_state","preserve_boot_args","dcache_inval_poc","__pi_create_init_idmap","__pi_map_range"):
    assert 0x41000000 + linux[name] - linux["_text"] in visited, name
assert 0x41000000 + linux["__enable_mmu"] - linux["_text"] not in visited
assert [b.reg_read(getattr(a64,f'UC_ARM64_REG_X{i}')) for i in range(5)] == [0x82000200,sym['reader'],args[1],args[2],0]
a.mem_write(sym['record'],bytes(b.mem_read(sym['record'],24)))
for r in regs+[arm.UC_ARM_REG_LR]:
    a.reg_write(r,0)
a.emu_start(sym['reader'],0x40019a40,count=300)
assert a.reg_read(arm.UC_ARM_REG_PC)==0x40019a40
assert a.reg_read(arm.UC_ARM_REG_LR)==base+4
assert [a.reg_read(r) for r in regs[:3]]==args
banner = bytes(a.mem_read(0x4070e08e,38))
print(banner)
assert banner.startswith(b'V7OK! version 4.4.22 (A') and banner[24:29]==b"CHS0B" and banner[29:30].isdigit() and banner[30:31]==b"I"
