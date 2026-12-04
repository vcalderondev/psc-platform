// SPDX-License-Identifier: GPL-2.0
/*
 * psc_boot_host: Lumen's kernel only. Makes the PlayStation Classic's rear micro-USB port
 * (USB0, MUSB) a USB host at boot, so a Lumen stick on a powered OTG adapter there is found
 * by Sony's usb_watch (it polls blkid for a SONY-labelled sda1/sdb1 every 2 s, on any port).
 *
 * Copied into drivers/misc/mediatek/usb20/mt8167/ by build-otg-kernel.sh and built in; the
 * kernel config stays Sony's own. The switch is MediaTek's own host branch of
 * musb_id_pin_sw_work() (usb20_host.c), which the stock build compiles out with
 * CONFIG_USB_MTK_OTG: it forces IDDIG=0 and VBUS/session valid in the PHY, it never reads the
 * ID pin. Same sequence as psc-otg.ko, run from a work item once the USB driver has registered
 * its host controller. Not musb->is_ready: the driver sets that only when a USB gadget pulls
 * up (musb_gadget_pullup), which never happens on a console that is not a USB device, so a
 * first build that waited for it gave up after 30 s and left the port a device.
 *
 * The console does not drive VBUS on that port: devices there need an adapter that injects
 * 5 V (it powers the console as well). With a plain power cable the port is a host with
 * nothing on it, which costs nothing.
 */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/delay.h>
#include <linux/workqueue.h>
#include <linux/usb.h>
#include <linux/usb/hcd.h>
#include <linux/usb/otg.h>

#include "musb_core.h"
#include "mtk_musb.h"
#include "musb_host.h"


static struct delayed_work boot_host_work;
static int tries;

static void psc_boot_host_fn(struct work_struct *w)
{
	struct musb *musb = mtk_musb;
	unsigned long flags;
	u8 devctl;

	/* the host controller is registered at the end of musb's probe (musb_gadget_setup) */
	if (!musb || !musb_to_hcd(musb) || !musb_to_hcd(musb)->rh_registered) {
		if (++tries <= 60) {	/* 30 s */
			schedule_delayed_work(&boot_host_work, msecs_to_jiffies(500));
			return;
		}
		pr_err("psc_boot_host: USB0 host controller not registered, port left as a device\n");
		return;
	}
	if (musb->is_host) {
		pr_info("psc_boot_host: USB0 is already a host\n");
		return;
	}

	spin_lock_irqsave(&musb->lock, flags);
	musb_generic_disable(musb);
	spin_unlock_irqrestore(&musb->lock, flags);

	down(&musb->musb_lock);
	/* first: the connection work (VBUS/charger events) returns while is_host is set */
	musb->is_host = true;
	musb_platform_enable(musb);
	ep_config_from_table_for_host(musb);
	wake_lock(&musb->usb_lock);
	musb_platform_set_vbus(musb, 1);
	msleep(100);

	/* clear the session, PHY idle: VBUSVALID=0 AVALID=0 BVALID=0 SESSEND=1 */
	devctl = musb_readb(musb->mregs, MUSB_DEVCTL);
	musb_writeb(musb->mregs, MUSB_DEVCTL, devctl & ~MUSB_DEVCTL_SESSION);
	USBPHY_SET8(0x6c, 0x10);
	USBPHY_CLR8(0x6c, 0x2e);
	USBPHY_SET8(0x6d, 0x3e);
	mdelay(5);

	/* ignore babble: NOISE_STILL_SOF=1, BABBLE_CLR_EN=0 */
	devctl = musb_readb(musb->mregs, MUSB_ULPI_REG_DATA);
	musb_writeb(musb->mregs, MUSB_ULPI_REG_DATA, (devctl | 0x80) & 0xbf);
	mdelay(5);

	/* session on, PHY as A-device: VBUSVALID=1 AVALID=1 BVALID=1 SESSEND=0 IDDIG=0 */
	devctl = musb_readb(musb->mregs, MUSB_DEVCTL);
	musb_writeb(musb->mregs, MUSB_DEVCTL, devctl | MUSB_DEVCTL_SESSION);
	USBPHY_CLR8(0x6c, 0x10);
	USBPHY_SET8(0x6c, 0x2c);
	USBPHY_SET8(0x6d, 0x3e);

	/* full host start, not musb_start()'s short path for an already active port */
	musb->is_active = 0;
	musb_start(musb);
	MUSB_HST_MODE(musb);
#ifdef CONFIG_PM
	musb->is_active = 0;
#endif
	up(&musb->musb_lock);

	pr_info("psc_boot_host: USB0 is a host: devctl=0x%02x phy 0x6c=0x%02x 0x6d=0x%02x\n",
		musb_readb(musb->mregs, MUSB_DEVCTL), USBPHY_READ8(0x6c), USBPHY_READ8(0x6d));
}

static int __init psc_boot_host_init(void)
{
	INIT_DELAYED_WORK(&boot_host_work, psc_boot_host_fn);
	schedule_delayed_work(&boot_host_work, msecs_to_jiffies(500));
	return 0;
}
late_initcall(psc_boot_host_init);
