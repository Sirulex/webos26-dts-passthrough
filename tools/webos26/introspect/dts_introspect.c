// SPDX-License-Identifier: GPL-2.0
/* Read-only runtime introspection of the LG G5 webOS 26 (43.21.96,
 * kernel 6.12.44-352) audio codec/type mapping.
 *
 * Dumps the machine code of the driver functions that translate an incoming
 * codec into the DSP codec/mode and the eARC/ARC type, plus optionally one
 * caller-supplied table range. Every read goes through
 * copy_from_kernel_nofault(), which cannot fault the kernel; the module
 * patches nothing, registers no probes and writes nothing.
 *
 * The dump is taken while a real stream is running so the printed code can be
 * checked against the state the driver actually produced (reference run: Dolby
 * MAT -> DSP codec=4 mode=4, eARC Codec_type=7).
 *
 * usage:
 *   insmod dts_introspect.ko                    # fixed symbol list
 *   insmod dts_introspect.ko skip_syms=1 \
 *          dump_addrs=0x...,0x... dump_lens=64,256   # table ranges
 *   dmesg -W | grep 'dts_introspect:'
 */
#include <linux/module.h>
#include <linux/init.h>
#include <linux/errno.h>
#include <linux/string.h>
#include <linux/utsname.h>
#include <linux/uaccess.h>
#include "../target.h"

/* Audio codec/type mapping symbols recovered from the live /proc/kallsyms of
 * the exact target release; sizes are the distance to the next symbol. */
struct dts_sym {
	const char *name;
	unsigned long addr;
	unsigned int size;
};

static const struct dts_sym dts_syms[] = {
	{"output_set_type", 0xffffffc08101751cUL, 0x23c},
	{"_get_output_format_set_type", 0xffffffc081037e28UL, 0x1a0},
	{"_get_output_format", 0xffffffc081038320UL, 0x580},
	{"convert_type", 0xffffffc081036bb0UL, 0x148},
	{"sndout_codec_convert_output_codec", 0xffffffc081036cf8UL, 0xd4},
	{"sndout_arc_convert_output_codec", 0xffffffc08103734cUL, 0x56c},
	{"input_codec_convert_output_codec", 0xffffffc081036af4UL, 0xbc},
	{"_decoded_info_convert_input_codec", 0xffffffc081034ea0UL, 0x94},
	{"alsa_decoder_codec", 0xffffffc08103219cUL, 0x4f4},
	{"adecoder_codec", 0xffffffc08101dab4UL, 0x1f4},
	{"decoder_get_codec", 0xffffffc081008108UL, 0x8},
	{"decoder_set_codec", 0xffffffc081008318UL, 0x2f4},
	{"audio_hal_earc_set_output_format", 0xffffffc08105b994UL, 0x324},
	{"output_set_format", 0xffffffc081016c58UL, 0xb4},
};

/* Kernel image mapping window: text and read-only data live here and reading
 * inside it cannot hit an unmapped area. copy_from_kernel_nofault() protects
 * the read anyway. */
#define IMAGE_BASE 0xffffffc080000000UL
#define IMAGE_END 0xffffffc083000000UL

#define MAX_RANGES 8

static unsigned long dump_addrs[MAX_RANGES] = { 0, 0 };
static unsigned int dump_lens[MAX_RANGES] = { 0, 0 };
static unsigned int addr_count, len_count;
module_param_array(dump_addrs, ulong, &addr_count, 0400);
MODULE_PARM_DESC(dump_addrs, "Extra read-only ranges to dump (kernel image only)");
module_param_array(dump_lens, uint, &len_count, 0400);
MODULE_PARM_DESC(dump_lens, "Matching lengths, max 65536 each");

static bool skip_syms;
module_param(skip_syms, bool, 0400);
MODULE_PARM_DESC(skip_syms, "Dump only the extra ranges");

#define LINE 16

static void dump_range(const char *tag, unsigned long addr, unsigned int len)
{
	unsigned char buf[LINE];
	unsigned long a;
	unsigned int n;
	long ret;

	pr_info("dts_introspect: ---- %s @%016lx len=%u\n", tag, addr, len);
	for (a = addr; a < addr + len; a += LINE) {
		n = min_t(unsigned int, LINE, addr + len - a);
		ret = copy_from_kernel_nofault(buf, (const void *)a, n);
		if (ret) {
			pr_info("dts_introspect: %016lx: <unreadable %ld>\n", a, ret);
			return;
		}
		pr_info("dts_introspect: %016lx: %*ph\n", a,
			(int)n, buf);
	}
}

static int __init dts_introspect_init(void)
{
	unsigned int i;

	if (strcmp(init_utsname()->release, WEBOS26_RELEASE))
		return -EINVAL;
	/* The gate entry is either the stock 'mov w0, #0; ret' or the temporary
	 * 'mov w0, #1; ret' while dts_gate holds its patch. */
	if (READ_ONCE(*(u32 *)DTS_SUPPORT_GATE) != 0x52800000U &&
	    READ_ONCE(*(u32 *)DTS_SUPPORT_GATE) != 0x52800020U)
		return -EINVAL;
	for (i = 1; i < ARRAY_SIZE(webos26_checks); i++)
		if (memcmp((void *)webos26_checks[i].addr, webos26_checks[i].bytes,
			   sizeof(webos26_checks[i].bytes))) {
			pr_err("dts_introspect: fingerprint mismatch %u\n", i);
			return -EINVAL;
		}
	pr_info("dts_introspect: target verified, read-only dump\n");
	if (!skip_syms)
		for (i = 0; i < ARRAY_SIZE(dts_syms); i++)
			dump_range(dts_syms[i].name, dts_syms[i].addr,
				   dts_syms[i].size);
	if (addr_count != len_count) {
		pr_err("dts_introspect: %u addresses but %u lengths\n",
		       addr_count, len_count);
		return -EINVAL;
	}
	for (i = 0; i < addr_count; i++) {
		unsigned long len = dump_lens[i];

		if (len > 65536)
			len = 65536;
		if (dump_addrs[i] < IMAGE_BASE || dump_addrs[i] >= IMAGE_END ||
		    dump_addrs[i] + len > IMAGE_END) {
			pr_err("dts_introspect: range %016lx+%lu outside the image\n",
			       dump_addrs[i], len);
			return -EINVAL;
		}
		dump_range("extra", dump_addrs[i], len);
	}
	pr_info("dts_introspect: dump complete\n");
	return 0;
}

static void __exit dts_introspect_exit(void)
{
	pr_info("dts_introspect: unloaded, nothing changed\n");
}

module_init(dts_introspect_init);
module_exit(dts_introspect_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Read-only codec/type table dump for LG 43.21.96");
