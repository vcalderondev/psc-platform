"""Add Rockman LED checkpoints to an extracted Linux 7.3.9 tree.

Run from the kernel source root. The hooks only activate when the
dedicated loader entered the kernel at 0x41000000 with the device tree
at 0x42000000, so QEMU and other boards are unaffected.

LED legend (GPIO0 red, GPIO12 green):
  steady green   the loader branched to Linux, head.S never ran
  steady red     head.S entry, stopped before the MMU switch
  steady orange  MMU switch or early C, before the first checkpoint
  green bursts   checkpoint N reached (N short green flashes)
  red code       repeating N red flashes: timer alive, last checkpoint N
  red/green alternating  kernel panic
"""
from pathlib import Path


def insert(file, anchor, code, before=False):
    path = Path(file)
    source = path.read_text()
    if source.count(anchor) != 1:
        raise ValueError(f"Unexpected source at {file}: {anchor!r}")
    path.write_text(source.replace(anchor, code + anchor if before else anchor + code))


head = "arch/arm64/kernel/head.S"
setup = "arch/arm64/kernel/setup.c"
main = "init/main.c"

# MMU off: no stack, no literal pools, x0-x3 preserved for preserve_boot_args.
# Only the device tree address gates the signal, so a skipped check cannot hide entry.
insert(head, "SYM_CODE_START(primary_entry)\n", r"""	.macro rockman_light dtb, on, off
	mov	x9, #0x42000000
	cmp	\dtb, x9
	b.ne	.Lskip\@
	mov	x9, #0xb000
	movk	x9, #0x1000, lsl #16
	mov	w10, #\off
	str	w10, [x9, #0x108]
	mov	w10, #\on
	str	w10, [x9, #0x104]
	dsb	sy
	mov	w10, #0x2000000
.Lhold\@:
	subs	w10, w10, #1
	b.ne	.Lhold\@
.Lskip\@:
	.endm

""", before=True)
insert(head, "SYM_CODE_START(primary_entry)\n", "\trockman_light x0, 0x1, 0x1000\n")
insert(head, "SYM_FUNC_START_LOCAL(__primary_switch)\n", "\trockman_light x21, 0x1001, 0x0\n")

insert("arch/arm64/include/asm/fixmap.h", "\tFIX_EARLYCON_MEM_BASE,\n", "\tFIX_ROCKMAN_LED,\n", before=True)

insert(setup, "phys_addr_t __fdt_pointer __initdata;\n", r"""
#include <linux/io.h>
#include <linux/jiffies.h>
#include <linux/panic.h>
#include <linux/timer.h>

/* Rockman bring-up LEDs. GPIO0 is red and GPIO12 is green. */
#define ROCKMAN_RED	0x1
#define ROCKMAN_GREEN	0x1000
#define ROCKMAN_SET	0x104
#define ROCKMAN_CLR	0x108

static void __iomem *rockman_gpio;
static unsigned int rockman_stage;
static unsigned int rockman_shown;
static unsigned int rockman_tick;
static struct timer_list rockman_timer;

static void rockman_wait_ms(unsigned int ms)
{
	u64 freq = read_sysreg(cntfrq_el0);
	u64 start, cycles;

	if (!freq) {
		/* No counter frequency: fall back to a fixed spin. */
		while (ms--)
			asm volatile("mov w9, #0x80000\n"
				     "1: subs w9, w9, #1\n"
				     "b.ne 1b" ::: "x9", "cc", "memory");
		return;
	}
	cycles = freq * ms / 1000;
	isb();
	start = read_sysreg(cntvct_el0);
	do {
		cpu_relax();
		isb();
	} while (read_sysreg(cntvct_el0) - start < cycles);
}

static void rockman_led(unsigned int on, unsigned int off)
{
	if (off)
		writel_relaxed(off, rockman_gpio + ROCKMAN_CLR);
	if (on)
		writel_relaxed(on, rockman_gpio + ROCKMAN_SET);
	dsb(sy);
}

/* Flash green N times; visible even if timer interrupts never arrive. */
void rockman_checkpoint(unsigned int stage)
{
	unsigned int i;

	if (!rockman_gpio)
		return;
	WRITE_ONCE(rockman_stage, stage);
	pr_info("rockman: checkpoint %u\n", stage);
	rockman_led(0, ROCKMAN_GREEN);
	rockman_wait_ms(400);
	for (i = 0; i < stage; i++) {
		rockman_led(ROCKMAN_GREEN, 0);
		rockman_wait_ms(150);
		rockman_led(0, ROCKMAN_GREEN);
		rockman_wait_ms(300);
	}
}

/* Repeating red code: N flashes, then a pause. */
static void rockman_timer_fn(struct timer_list *unused)
{
	unsigned int stage = READ_ONCE(rockman_stage);
	unsigned int phase;

	if (stage != rockman_shown) {
		rockman_shown = stage;
		rockman_tick = 0;
	}
	phase = rockman_tick++ % (2 * stage + 8);
	if (phase < 2 * stage && !(phase & 1))
		rockman_led(ROCKMAN_RED, 0);
	else
		rockman_led(0, ROCKMAN_RED);
	if (rockman_tick == 1 && stage == 4)
		pr_info("rockman: timer running\n");
	mod_timer(&rockman_timer, jiffies + msecs_to_jiffies(250));
}

void __init rockman_timer_start(void)
{
	if (!rockman_gpio)
		return;
	timer_setup(&rockman_timer, rockman_timer_fn, 0);
	mod_timer(&rockman_timer, jiffies + msecs_to_jiffies(250));
}

static long rockman_panic_blink(int state)
{
	rockman_led(state ? ROCKMAN_RED : ROCKMAN_GREEN,
		    state ? ROCKMAN_GREEN : ROCKMAN_RED);
	rockman_wait_ms(200);
	return 0;
}

static void __init rockman_map(void)
{
	if (__fdt_pointer != 0x42000000 || __pa_symbol(_text) != 0x41000000)
		return;
	__set_fixmap(FIX_ROCKMAN_LED, 0x1000b000, FIXMAP_PAGE_IO);
	rockman_gpio = (void __iomem *)fix_to_virt(FIX_ROCKMAN_LED);
	panic_blink = rockman_panic_blink;
	rockman_led(0, ROCKMAN_RED | ROCKMAN_GREEN);
}
""")
insert(setup, "\tsetup_machine_fdt(__fdt_pointer);\n", "\trockman_map();\n\trockman_checkpoint(1);\n", before=True)
insert(setup, "\tsetup_machine_fdt(__fdt_pointer);\n", "\trockman_checkpoint(2);\n")

insert(main, "asmlinkage __visible __init __no_sanitize_address __noreturn __no_stack_protector\n",
       "void rockman_checkpoint(unsigned int stage);\nvoid __init rockman_timer_start(void);\n\n",
       before=True)
insert(main, "\tsetup_arch(&command_line);\n", "\trockman_checkpoint(3);\n")
insert(main, "\tearly_boot_irqs_disabled = false;\n\tlocal_irq_enable();\n",
       "\trockman_timer_start();\n\trockman_checkpoint(4);\n")
insert(main, "\t/* Now the scheduler is fully set up and can do blocking allocations */\n",
       "\trockman_checkpoint(5);\n", before=True)
insert(main, "\tdo_initcalls();\n", "\trockman_checkpoint(6);\n", before=True)
insert(main, "\tdo_initcalls();\n", "\trockman_checkpoint(7);\n")
insert(main, "\tif (ramdisk_execute_command) {\n\t\tret = run_init_process(ramdisk_execute_command);\n",
       "\trockman_checkpoint(8);\n", before=True)
