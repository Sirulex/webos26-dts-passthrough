// SPDX-License-Identifier: GPL-2.0
/* Read-only ADEC state probe for LG G5 webOS 26 (43.21.96, 6.12.44-352).
 * Compares the two candidate per-port decoder structures recovered from
 * _proc_adec_status_show and adecoder_codec(). Patches nothing. */
#include <linux/module.h>
#include <linux/init.h>
#include <linux/timer.h>
#include <linux/errno.h>
#include <linux/string.h>
#include <linux/utsname.h>
#include "../target.h"

static unsigned int hold_seconds = 20;
module_param(hold_seconds, uint, 0400);
MODULE_PARM_DESC(hold_seconds, "Watch decoder state this long after load");
static struct timer_list watch;
static u32 last[2];
static bool watching;

/* _proc_adec_status_show(): 0xffffffc082a86f00 + 0x20 + port * 0x60 */
#define STATUS_BASE 0xffffffc082a86f20UL
#define STATUS_STRIDE 0x60UL
/* adecoder_codec(): 0xffffffc0827acf38 + port * 0x38 */
#define DECODER_BASE 0xffffffc0827acf38UL
#define DECODER_STRIDE 0x38UL

static void dump(const char *tag, unsigned long base, unsigned long stride,
		 unsigned long len)
{
	unsigned int i, b;
	u8 *p;

	for (i = 0; i < 2; i++) {
		p = (u8 *)(base + i * stride);
		pr_info("dts_probe: %s[%u] @%px:", tag, i, p);
		for (b = 0; b < len; b++)
			pr_cont(" %02x", READ_ONCE(p[b]));
		pr_cont("\n");
	}
}

static u32 state_of(unsigned int i)
{
	u8 *s = (u8 *)(STATUS_BASE + i * STATUS_STRIDE);

	return (READ_ONCE(s[0x08]) & 1) | (READ_ONCE(s[0x0a]) << 8) |
	       (READ_ONCE(*(u32 *)(s + 0x0c)) << 16) |
	       (READ_ONCE(*(u32 *)(s + 0x14)) << 24);
}

static void watch_fn(struct timer_list *t)
{
	unsigned int i;
	u32 now;
	u8 *s;

	(void)t;
	for (i = 0; i < 2; i++) {
		now = state_of(i);
		if (now == last[i])
			continue;
		last[i] = now;
		s = (u8 *)(STATUS_BASE + i * STATUS_STRIDE);
		pr_info("dts_probe: change status[%u] open=%u started=%u connect=%u src=%u user=%u @col4=%u col1c=%u\n",
			i, now & 1, (now >> 8) & 1, (now >> 16) & 0xff,
			(now >> 24) & 0xff, READ_ONCE(*(u32 *)(s + 0x18)),
			READ_ONCE(*(u32 *)(s + 0x4c)),
			READ_ONCE(*(u32 *)(s + 0x1c)));
	}
	if (hold_seconds)
		mod_timer(&watch, jiffies + msecs_to_jiffies(250));
}

/* Kernel break-hook list used by register_kernel_break_hook() in this build:
 * list head 0xffffffc08253c890, struct break_hook {node; fn; u16 imm; u16 mask;}. */
#define BREAK_LIST 0xffffffc08253c890UL

static void probe_break_list(void)
{
	unsigned long head = BREAK_LIST;
	unsigned long node = READ_ONCE(*(unsigned long *)head);
	unsigned int i;

	for (i = 0; i < 12 && node && node != head; i++) {
		u16 imm = READ_ONCE(*(u16 *)(node + 0x18));
		u16 mask = READ_ONCE(*(u16 *)(node + 0x1a));

		pr_info("dts_probe: break_hook[%u] @%lx fn=%px imm=%u mask=%u\n",
			i, node, (void *)READ_ONCE(*(unsigned long *)(node + 0x10)),
			imm, mask);
		node = READ_ONCE(*(unsigned long *)node);
	}
	if (i == 0)
		pr_info("dts_probe: break_hook list is empty\n");
}

#define EARC_CTX 0xffffffc082a87050UL

static void probe_earc_flags(void)
{
	u8 *c = (u8 *)EARC_CTX;

	pr_info("dts_probe: earc_ctx [1a8]=%02x [1a9]=%02x [1ec]=%u [228]=%u [23c]=%08x\n",
		READ_ONCE(c[0x1a8]), READ_ONCE(c[0x1a9]),
		READ_ONCE(*(u32 *)(c + 0x1ec)), READ_ONCE(*(u32 *)(c + 0x228)),
		READ_ONCE(*(u32 *)(c + 0x23c)));
}

static int __init dts_probe_init(void)
{
	unsigned int i;
	u8 *s;

	if (strcmp(init_utsname()->release, WEBOS26_RELEASE))
		return -EINVAL;
	/* The gate entry is verified against both states: the probe must also work
	 * while the gate module holds the temporary 'mov w0, #1' patch. */
	if (memcmp((void *)DTS_SUPPORT_GATE, webos26_checks[0].bytes, 4) &&
	    READ_ONCE(*(u32 *)DTS_SUPPORT_GATE) != 0x52800020U)
		return -EINVAL;
	for (i = 1; i < ARRAY_SIZE(webos26_checks); i++)
		if (memcmp((void *)webos26_checks[i].addr, webos26_checks[i].bytes,
			   sizeof(webos26_checks[i].bytes)))
			return -EINVAL;
	for (i = 0; i < 2; i++) {
		s = (u8 *)(STATUS_BASE + i * STATUS_STRIDE);
		pr_info("dts_probe: status[%u] open=%u byte0a=%u port=%u codec=%u\n",
			i, READ_ONCE(s[0x08]) & 1, READ_ONCE(s[0x0a]),
			READ_ONCE(*(u32 *)(s + 0x0c)),
			READ_ONCE(*(u32 *)(s + 0x18)));
	}
	dump("status", STATUS_BASE, STATUS_STRIDE, STATUS_STRIDE);
	dump("decoder", DECODER_BASE, DECODER_STRIDE, DECODER_STRIDE);
	pr_info("dts_probe: gate insn now %08x\n",
		READ_ONCE(*(u32 *)DTS_SUPPORT_GATE));
	probe_break_list();
	probe_earc_flags();
	if (hold_seconds) {
		if (hold_seconds > 300)
			hold_seconds = 300;
		for (i = 0; i < 2; i++)
			last[i] = state_of(i);
		timer_setup(&watch, watch_fn, 0);
		watching = true;
		mod_timer(&watch, jiffies + msecs_to_jiffies(250));
	}
	return 0;
}

static void __exit dts_probe_exit(void)
{
	if (watching)
		timer_shutdown_sync(&watch);
	pr_info("dts_probe: read-only probe unloaded\n");
}

module_init(dts_probe_init);
module_exit(dts_probe_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Read-only ADEC state probe for LG 43.21.96");
