"""Run the patched suspend predicate against mocked port, OTG and power state.

Compile the actual added helper so an accidental change in the guard fails
the test. This does not simulate controller timing, system PM or USB resume.
"""
from pathlib import Path
import subprocess, tempfile
patch = (Path(__file__).resolve().parent / "otg/musb-suspend-guarded.patch").read_text()
def extract(name):
 start=patch.index('+'+name)
 return '\n'.join(l[1:] for l in patch[start:patch.index('\n+}',start)+3].splitlines())+'\n'
c='''#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
typedef unsigned int u32;
typedef unsigned char u8;
enum { USB_PORT_STAT_CONNECTION=1, USB_PORT_STAT_ENABLE=2, USB_PORT_STAT_SUSPEND=4, USB_PORT_STAT_RESET=16 };
#define MUSB_PORT_STAT_RESUME (1U<<31)
enum { MUSB_POWER=1, MUSB_POWER_SUSPENDM=2, MUSB_POWER_RESUME=4, MUSB_POWER_RESET=8, OTG_STATE_A_HOST=9 };
struct host { int b_hnp_enable; };
struct otg { struct host *host; int state; };
struct phy { struct otg *otg; };
struct musb { struct phy *xceiv; int power,is_host,is_active; u32 port1_status; u8 mregs; };
static int locked,calls;
#define spin_lock_irqsave(l,f) do { assert(!locked); locked=1; f=1; } while(0)
#define spin_unlock_irqrestore(l,f) do { assert(locked && f); locked=0; } while(0)
#define musb_readb(m,r) (m)
#define pr_info(...) ((void)0)
#define is_host_active(m) ((m)->is_host)
static void musb_port_suspend(struct musb *m,bool suspend){assert(locked && suspend && m->power); calls++;}
''' + extract('static void psc_suspend_active_port') + '''
int main(void) {
 struct host h={0}; struct otg o={&h,OTG_STATE_A_HOST}; struct phy phy={&o};
 struct musb base={&phy,1,1,1,3,0},m;
 for(unsigned bits=0;bits<8192;bits++) {
   m=base;
   if(bits&1) m.power=0;
   if(bits&2) m.is_host=0;
   if(bits&4) m.is_active=0;
   if(bits&8) m.port1_status &= ~1U;
   if(bits&16) m.port1_status &= ~2U;
   if(bits&32) m.port1_status |= 4;
   if(bits&64) m.port1_status |= 16;
   if(bits&128) m.port1_status |= 1U<<31;
   m.mregs=(bits>>8&7)*2;
   h.b_hnp_enable=!!(bits&2048);
   o.state=(bits&4096)?0:OTG_STATE_A_HOST;
   calls=0; psc_suspend_active_port(&m);
   assert(!locked && calls==(bits==0));
 }
 puts("8192 simulated suspend guard combinations passed");
}
'''
with tempfile.TemporaryDirectory() as d:
 exe=d+'/guard'
 subprocess.run(['cc','-std=c99','-Wall','-Werror','-x','c','-','-o',exe],input=c,text=True,check=True)
 subprocess.run([exe],check=True)
