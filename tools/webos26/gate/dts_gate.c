// SPDX-License-Identifier: GPL-2.0
/* LG G5 webOS 26 (43.21.96, kernel 6.12.44-352) DTS support gate.
 * Exact target only; default is a read-only probe. */
#include <linux/module.h>
#include <linux/init.h>
#include <linux/cpu.h>
#include <linux/errno.h>
#include <linux/string.h>
#include <linux/utsname.h>
#include "../target.h"

#define ORIGINAL 0x52800000U /* mov w0, #0 */
#define ENABLED 0x52800020U  /* mov w0, #1 */

static bool enable;
module_param(enable, bool, 0400);
MODULE_PARM_DESC(enable, "Apply temporary DTS gate change (default: probe only)");

static bool changed;
typedef int (*patch_fn)(void **, u32 *, int);

static int set_gate(u32 expected, u32 replacement)
{
	void *addr = (void *)DTS_SUPPORT_GATE;
	int result;

	cpus_read_lock();
	if (READ_ONCE(*(u32 *)addr) != expected ||
	    READ_ONCE(*((u32 *)addr + 1)) != 0xd65f03c0U) {
		cpus_read_unlock();
		return -EINVAL;
	}
	result = ((patch_fn)DTS_INSN_PATCH)(&addr, &replacement, 1);
	cpus_read_unlock();
	return result;
}

static int __init dts_gate_init(void)
{
	unsigned int i;
	int result;

	if (strcmp(init_utsname()->release, WEBOS26_RELEASE))
		return -EINVAL;
	for (i = 0; i < ARRAY_SIZE(webos26_checks); i++)
		if (memcmp((void *)webos26_checks[i].addr, webos26_checks[i].bytes,
			   sizeof(webos26_checks[i].bytes))) {
			pr_err("dts_gate: fingerprint mismatch %u\n", i);
			return -EINVAL;
		}
	pr_info("dts_gate: target verified; enable=%d\n", enable);
	if (!enable)
		return 0;
	result = set_gate(ORIGINAL, ENABLED);
	if (result)
		return result;
	changed = true;
	pr_info("dts_gate: temporary gate enabled\n");
	return 0;
}

static void __exit dts_gate_exit(void)
{
	if (changed) {
		int result = set_gate(ENABLED, ORIGINAL);

		pr_info("dts_gate: restore result=%d\n", result);
	} else {
		pr_info("dts_gate: probe unloaded; no changes\n");
	}
}

module_init(dts_gate_init);
module_exit(dts_gate_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Temporary, version-locked LG 43.21.96 DTS gate experiment");
