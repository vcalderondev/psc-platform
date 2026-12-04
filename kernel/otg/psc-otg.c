// SPDX-License-Identifier: GPL-2.0
/*
 * psc-otg: turn the PlayStation Classic's rear micro-USB port (USB0, MUSB "musb-hdrc")
 * into a USB host, from RAM, on Sony's stock 4.4.22 kernel.
 *
 * The stock kernel is built without CONFIG_USB_MTK_OTG, so the code that switches USB0 to
 * host when the ID pin goes low is compiled out and the port stays a device (gadget) port.
 * The host side of the driver is still built in (the "MUSB HDRC host driver", USB bus 1, is
 * registered at boot), and MediaTek's own switch does not read the ID pin at all once it
 * runs: it forces IDDIG=0 and VBUS/session valid in the PHY (registers 0x6c/0x6d). This
 * module runs that same sequence (musb_id_pin_sw_work() in usb20/mt8167/usb20_host.c, host
 * branch) against the live driver, so a powered OTG adapter on the rear port works as a
 * host port: hubs, Bluetooth dongles, pads, storage.
 *
 * VBUS: the console does not power the rear port. The adapter must inject 5 V (an OTG
 * adapter or hub with a power input), which also powers the console.
 *
 *   insmod psc-otg.ko              switch to host at load (default)
 *   insmod psc-otg.ko start_host=0 load only; switch later
 *   echo 1 > /sys/module/psc_otg/parameters/host     host
 *   echo 0 > /sys/module/psc_otg/parameters/host     back to device (gadget)
 *
 * The stock kernel has no MODULE_UNLOAD: the module stays until power-off. Nothing is
 * written to flash.
 *
 * The driver's non-exported functions are found with kallsyms_lookup_name() (exported by
 * 4.4); struct musb comes from the musb-hdrc platform device's drvdata and is checked
 * against its HCD before anything is touched.
 */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/kallsyms.h>
#include <linux/platform_device.h>
#include <linux/delay.h>
#include <linux/io.h>
#include <linux/usb.h>
#include <linux/usb/hcd.h>

#include "musb_core.h"
#include "musb_host.h"

#define MUSB_DEV_NAME "musb-hdrc.0.auto"

static void (*p_musb_start)(struct musb *musb);
static void (*p_musb_generic_disable)(struct musb *musb);
static int (*p_ep_config_from_table_for_host)(struct musb *musb);

static struct musb *musb;
static bool is_host;

/* the PHY of USB0, as mtk_musb.h addresses it (CONFIG_OF variant) */
static inline void __iomem *phy(unsigned int off)
{
	return (void __iomem *)((unsigned long)musb->xceiv->io_priv + 0x800 + off);
}
static inline u8 phy_rd(unsigned int off) { return readb(phy(off)); }
static inline void phy_set(unsigned int off, u8 m) { writeb(phy_rd(off) | m, phy(off)); }
static inline void phy_clr(unsigned int off, u8 m) { writeb(phy_rd(off) & ~m, phy(off)); }

/*
 * MAC registers, raw. The driver's musb_readb()/musb_writeb() are inlines that touch
 * globals the stock kernel does not export (mtk_usb_power, usb_io_lock, the clock helpers),
 * so a module cannot use them. They only differ from readb/writeb while the port clock is
 * off, and every access here comes after musb_platform_enable() turned it on.
 */
static inline u8 mac_rd(unsigned int off) { return readb(musb->mregs + off); }
static inline void mac_wr(unsigned int off, u8 v) { writeb(v, musb->mregs + off); }

static int find_driver(void)
{
	struct device *dev;
	struct musb *m;

	p_musb_start = (void *)kallsyms_lookup_name("musb_start");
	p_musb_generic_disable = (void *)kallsyms_lookup_name("musb_generic_disable");
	p_ep_config_from_table_for_host = (void *)kallsyms_lookup_name("ep_config_from_table_for_host");
	if (!p_musb_start || !p_musb_generic_disable || !p_ep_config_from_table_for_host) {
		pr_err("psc-otg: musb symbols not found (start %p, disable %p, ep_config %p)\n",
		       p_musb_start, p_musb_generic_disable, p_ep_config_from_table_for_host);
		return -ENOENT;
	}

	dev = bus_find_device_by_name(&platform_bus_type, NULL, MUSB_DEV_NAME);
	if (!dev) {
		pr_err("psc-otg: no %s device\n", MUSB_DEV_NAME);
		return -ENODEV;
	}
	m = dev_get_drvdata(dev);
	/* the drvdata must be the struct musb that lives inside this device's HCD */
	if (!m || !m->mregs || !m->xceiv || !m->xceiv->io_priv || !m->ops ||
	    musb_to_hcd(m)->self.controller != dev) {
		pr_err("psc-otg: %s drvdata is not the expected struct musb\n", MUSB_DEV_NAME);
		put_device(dev);
		return -EINVAL;
	}
	put_device(dev);	/* the device lives as long as the kernel: built in, never removed */
	musb = m;
	return 0;
}

static int to_host(void)
{
	unsigned long flags;
	u8 devctl;

	spin_lock_irqsave(&musb->lock, flags);
	p_musb_generic_disable(musb);
	spin_unlock_irqrestore(&musb->lock, flags);

	down(&musb->musb_lock);
	/* set first: the driver's connection work (VBUS/charger events) returns on is_host */
	musb->is_host = true;
	musb_platform_enable(musb);	/* clocks + PHY on (PORT0_LOWPOWER_MODE gates them) */
	if (!musb->power) {
		musb->is_host = false;
		up(&musb->musb_lock);
		pr_err("psc-otg: USB0 did not power up, left as it was\n");
		return -EIO;
	}
	p_ep_config_from_table_for_host(musb);
	wake_lock(&musb->usb_lock);
	musb_platform_set_vbus(musb, 1);
	msleep(100);

	/* clear the session, PHY idle: VBUSVALID=0 AVALID=0 BVALID=0 SESSEND=1 */
	devctl = mac_rd(MUSB_DEVCTL);
	mac_wr(MUSB_DEVCTL, devctl & ~MUSB_DEVCTL_SESSION);
	phy_set(0x6c, 0x10);
	phy_clr(0x6c, 0x2e);
	phy_set(0x6d, 0x3e);
	mdelay(5);

	/* ignore babble: NOISE_STILL_SOF=1, BABBLE_CLR_EN=0 */
	devctl = mac_rd(MUSB_ULPI_REG_DATA);
	mac_wr(MUSB_ULPI_REG_DATA, (devctl | 0x80) & 0xbf);
	mdelay(5);

	/* session on, PHY as A-device: VBUSVALID=1 AVALID=1 BVALID=1 SESSEND=0 IDDIG=0 */
	devctl = mac_rd(MUSB_DEVCTL);
	mac_wr(MUSB_DEVCTL, devctl | MUSB_DEVCTL_SESSION);
	phy_clr(0x6c, 0x10);
	phy_set(0x6c, 0x2c);
	phy_set(0x6d, 0x3e);

	/*
	 * musb_start() takes a short path when the port is already active (a gadget was up),
	 * which only re-enables interrupts: clear it so the full host start (interrupt masks,
	 * VBUS wait, POWER with high speed) runs.
	 */
	musb->is_active = 0;
	p_musb_start(musb);
	MUSB_HST_MODE(musb);
#ifdef CONFIG_PM
	musb->is_active = 0;
#endif
	up(&musb->musb_lock);

	pr_info("psc-otg: USB0 is a host now: devctl=0x%02x phy 0x6c=0x%02x 0x6d=0x%02x\n",
		mac_rd(MUSB_DEVCTL), phy_rd(0x6c), phy_rd(0x6d));
	return 0;
}

static void to_device(void)
{
	unsigned long flags;

	spin_lock_irqsave(&musb->lock, flags);
	p_musb_generic_disable(musb);
	spin_unlock_irqrestore(&musb->lock, flags);

	down(&musb->musb_lock);
	musb_platform_enable(musb);
	mac_wr(MUSB_DEVCTL, 0);
	if (wake_lock_active(&musb->usb_lock))
		wake_unlock(&musb->usb_lock);
	musb_platform_set_vbus(musb, 0);
	/* PHY idle; the device side comes back on the next VBUS event, as at boot */
	phy_set(0x6c, 0x10);
	phy_clr(0x6c, 0x2e);
	phy_set(0x6d, 0x3e);
	if (musb->xceiv->otg)
		musb->xceiv->otg->state = OTG_STATE_B_IDLE;
	MUSB_DEV_MODE(musb);
	up(&musb->musb_lock);

	pr_info("psc-otg: USB0 is a device port again\n");
}

static int set_host(const char *val, const struct kernel_param *kp)
{
	bool want;
	int ret = strtobool(val, &want);

	if (ret)
		return ret;
	if (!musb)
		return -ENODEV;
	if (want && !is_host) {
		ret = to_host();
		if (ret)
			return ret;
	} else if (!want && is_host) {
		to_device();
	}
	is_host = want;
	return 0;
}

static int get_host(char *buf, const struct kernel_param *kp)
{
	return sprintf(buf, "%d\n", is_host);
}

static const struct kernel_param_ops host_ops = { .set = set_host, .get = get_host };
static bool host_at_load = true;
module_param_named(start_host, host_at_load, bool, 0444);
MODULE_PARM_DESC(start_host, "switch USB0 to host when the module loads (default 1)");
module_param_cb(host, &host_ops, NULL, 0644);
MODULE_PARM_DESC(host, "USB0 role: 1 host, 0 device");

static int __init psc_otg_init(void)
{
	int ret = find_driver();

	if (ret)
		return ret;
	/*
	 * Already a host: Lumen's kernel (psc_boot_host.c) switched USB0 at boot. Running the
	 * switch again would restart the session and drop what is plugged in, the boot stick
	 * included, so only take the state over.
	 */
	if (musb->is_host) {
		is_host = true;
		pr_info("psc-otg: USB0 is already a host, left as it is\n");
		return 0;
	}
	if (host_at_load) {
		ret = to_host();
		if (ret)
			return ret;
		is_host = true;
	}
	return 0;
}
module_init(psc_otg_init);

MODULE_DESCRIPTION("PlayStation Classic rear USB port as a host (stock kernel, from RAM)");
MODULE_LICENSE("GPL");
