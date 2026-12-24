#ifndef AMD_WATCHDOG_FCH_H
#define AMD_WATCHDOG_FCH_H

static unsigned fch_pm, fch_ctl, fch_count, fch_rev;
static unsigned fch_base;

#ifndef FCH_MOCK
static unsigned fch_pci(unsigned offset)
{
    unsigned saved, value;
    __asm__ volatile("inl %w1,%0" : "=a"(saved) : "d"(0xcf8));
    __asm__ volatile("outl %0,%w1" :: "a"(0x8000a000u | offset), "d"(0xcf8));
    __asm__ volatile("inl %w1,%0" : "=a"(value) : "d"(0xcfc));
    __asm__ volatile("outl %0,%w1" :: "a"(saved), "d"(0xcf8));
    return value;
}
static unsigned fch_read8(unsigned i)
{
    unsigned char value;
    if (fch_rev >= 0x51)
        return *(volatile unsigned char *)(0xfed80300ULL + i);
    __asm__ volatile("outb %b0,%w1" :: "a"(i), "d"(0xcd6));
    __asm__ volatile("inb %w1,%0" : "=a"(value) : "d"(0xcd7));
    return value;
}
static void fch_write8(unsigned i, unsigned v)
{
    if (fch_rev >= 0x51) {
        *(volatile unsigned char *)(0xfed80300ULL + i) = (unsigned char)v;
        return;
    }
    __asm__ volatile("outb %b0,%w1" :: "a"(i), "d"(0xcd6));
    __asm__ volatile("outb %b0,%w1" :: "a"(v), "d"(0xcd7));
}
#define FCH_REG(a) (*(volatile unsigned *)(unsigned long long)(a))
#define fch_read32(a) FCH_REG(a)
#define fch_write32(a,v) (FCH_REG(a) = (v))
#endif

// PCI 00:14.0. A supported ID alone does not establish a usable MMIO base.
static int fch_locate(void)
{
    fch_base = fch_pm = fch_ctl = fch_count = fch_rev = 0;
    if (fch_pci(0) != 0x790b1022u) return 1;
    unsigned info = fch_pci(8);
    fch_rev = info & 255;
    if ((info >> 8) != 0x0c0500 || fch_rev < 0x49 || fch_rev == 255)
        return 1;
    for (unsigned i = 0; i < 4; i++)
        fch_pm |= fch_read8(i) << (8*i);
    if (fch_pm == ~0u) return 2;
    if (fch_pm & 128) fch_base = 0xfeb00000;
    else if (fch_rev < 0x51) {
        unsigned isa = fch_read8(4);
        if (isa != 255 && (isa & 2)) fch_base = 0xfed80b00;
    }
    return 0;
}

static int fch_snapshot(void)
{
    if (!fch_base) return 3;
    fch_ctl = fch_read32(fch_base);
    fch_count = fch_read32(fch_base + 4);
    return (fch_ctl == ~0u || fch_count > 65535) ? 4 : 0;
}

static inline int fch_probe(void)
{
    int error = fch_locate();
    return error ? error : fch_snapshot();
}

static inline int fch_stop(void)
{
    int error = fch_probe();
    if (error || !(fch_ctl & 1)) return error;
    /* Fired is W1C. Don't acknowledge it while stopping. */
    fch_write32(fch_base, fch_ctl & ~0x83u);
    return (fch_snapshot() || (fch_ctl & 1)) ? 5 : 0;
}

// Narrow rev 0x61 return quirk: expose the timer only for this known
// register transition. Undo the temporary decode even on a failed stop.
static inline int fch_return(unsigned prior)
{
    int err = fch_locate();
    if (err) return err;
    if (fch_base) return fch_stop();
    unsigned original = fch_pm & 255;
    if (fch_rev != 0x61 || !(prior & 128) ||
        (prior & 0xffffff7fu) != fch_pm || fch_pm != 0xe3070b77u)
        return 3;
    fch_write8(0, original | 128);
    if (fch_read8(0) != (original | 128)) {
        err = 3;
    } else {
        err = fch_stop();
    }
    fch_write8(0, original);
    if (fch_read8(0) != original) return 5;
    fch_pm = (fch_pm & ~255u) | original;
    fch_base = 0;
    return err;
}
// Errors after programming unwind the resolution and decode in reverse order.
// Once armed, the hardware owns the countdown across ExitBootServices.
static inline int fch_arm(unsigned seconds)
{
    if (!seconds || seconds > 65535) return 6;
    int error = fch_locate();
    if (error) return error;
    unsigned saved = fch_pm;
    if (!fch_base && fch_rev >= 0x51) {
        fch_write8(0, (saved & 255) | 128);
        if (!(fch_read8(0) & 128)) return 3;
        fch_pm |= 128;
        fch_base = 0xfeb00000;
    }
    error = fch_snapshot();
    if (error) goto restore_decode;
    if (fch_ctl & 1) {
        error = 7;
        goto restore_decode;
    }
    unsigned res = ((saved >> 24) & 0xf0) | 3;
    fch_write8(3, res);
    fch_pm = (fch_pm & 0xffffff) | (fch_read8(3) << 24);
    error = 8;
    if ((fch_pm >> 24) != res || fch_snapshot() || (fch_ctl & 9))
        goto restore_resolution;
    /* Reset action = 0. Acknowledge previous fired flag before this trial. */
    unsigned control = fch_ctl & ~0x87u;
    fch_write32(fch_base, control | (fch_ctl & 2));
    if (fch_snapshot() || (fch_ctl & 15)) goto restore_resolution;
    fch_write32(fch_base + 4, seconds);
    fch_write32(fch_base, control | 1);
    fch_write32(fch_base, control | 0x81);
    if (!fch_snapshot() && (fch_ctl & 15) == 1 &&
        fch_count && fch_count <= seconds && seconds - fch_count <= 1)
        return 0;
    error = fch_stop() ? 10 : 9;
restore_resolution:
    fch_write8(3, saved >> 24);
restore_decode:
    if ((fch_pm ^ saved) & 128) fch_write8(0, saved & 255);
    return error;
}
#endif
