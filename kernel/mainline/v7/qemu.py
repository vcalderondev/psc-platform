"""Check the EL2 payload in QEMU without handing control to real firmware."""
from pathlib import Path
from struct import pack
import re
import subprocess
import time

symbols = {n:int(a,16) for a,k,n in (line.split() for line in Path("symbols").read_text().splitlines())}
start = symbols["_start"]
entry = symbols["entry64"]
data = bytearray(Path("probe.bin").read_bytes())
smc = data.index(bytes.fromhex("030000d4"),entry-start)
data[smc:smc+4] = pack("<I",0x14000000)
saved = symbols["saved"]-start
data[saved:saved+16] = pack("<4I",0,0xffffffff,0x42000000,0x40008004)
Path("qemu.bin").write_bytes(data)
cmd = ["docker","run","--rm","-i","-v",f"{Path.cwd()}:/test:ro","psc-mainline-qemu",
       "timeout","12","qemu-system-aarch64","-machine","virt,virtualization=on",
       "-cpu","cortex-a35","-m","512","-display","none","-serial","none","-nic","none",
       "-monitor","stdio","-device",f"loader,file=/test/qemu.bin,addr={start:#x},force-raw=on",
       "-device",f"loader,addr={entry:#x},cpu-num=0"]
with subprocess.Popen(cmd,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT) as proc:
    time.sleep(3)
    out,_ = proc.communicate(f"xp /21bx {symbols['record']:#x}\ninfo registers\nquit\n".encode(),timeout=15)
Path("qemu.log").write_bytes(out)
rows = b" ".join(re.findall(rb"(?m)^[0-9a-f]{16}: ([^\r\n]+)",out))
record = bytes(int(v,16) for v in re.findall(rb'0x([0-9a-f]{2})\b',rows))
print(record)
assert re.fullmatch(rb'V7OK!A2CHS0B[1-9]I-{7}',record)
for key,val in dict(PC=start+smc,X00=0x82000200,X01=symbols['reader'],X02=0xffffffff,X03=0x42000000,X04=0).items():
    assert f"{key}={val:016x}".encode() in out, key
assert b'EL2h' in out
