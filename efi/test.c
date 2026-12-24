#include <assert.h>
#include <stdio.h>
#define FCH_MOCK
static unsigned id, info, pm[5], ctl, count, writes, block, expected, starts;
static unsigned fch_pci(unsigned i) { return i ? info : id; }
static unsigned fch_read8(unsigned i) { return pm[i]; }
static void fch_write8(unsigned i, unsigned v)
{
    writes++;
    if (block != i + 1) pm[i] = v;
}
static unsigned fch_read32(unsigned a)
{
    assert(a == expected || a == expected + 4);
    return a == expected ? ctl : count;
}
static void fch_write32(unsigned a, unsigned v)
{
    writes++;
    if (a == expected + 4) {
        if (block != 6) count = v;
        return;
    }
    assert(a == expected);
    if (v & 128) assert(ctl & 1);
    if (v & 1) starts++;
    if (block != 7 || (v & 1))
        ctl = (v & ~130u) | (ctl & 2 & ~v);
}
#include "fch.h"
static void reset(void)
{
    id = 0x790b1022;
    info = 0x0c050051;
    pm[0] = 1;
    pm[1] = pm[2] = pm[4] = 0;
    pm[3] = 0xac;
    expected = 0xfeb00000;
    ctl = 0x46;
    count = writes = starts = block = 0;
}
int main(void)
{
    reset();
    assert(fch_probe() == 3 && !writes);
    assert(fch_arm(0) && fch_arm(65536) && !writes);
    assert(!fch_arm(65535) && starts == 2 && count == 65535);
    assert(fch_pm == 0xa3000081 && fch_ctl == 0x41);
    writes = 0;
    assert(fch_arm(2) == 7 && !writes);
    ctl |= 2;
    assert(!fch_stop() && fch_ctl == 0x42);
    reset();
    info--;
    assert(fch_arm(3) == 3 && !writes);
    pm[4] = 2;
    expected = 0xfed80b00;
    assert(!fch_arm(1) && count == 1 && !fch_stop());
    reset();
    id++;
    assert(fch_arm(4) == 1 && !writes);
    reset();
    info = 0x0c050048;
    assert(fch_arm(4) == 1 && !writes);
    reset();
    ctl = ~0u;
    assert(fch_arm(4) == 4 && pm[0] == 1 && !starts);
    reset();
    block = 1;
    assert(fch_arm(4) == 3 && !starts);
    reset();
    block = 4;
    assert(fch_arm(4) == 8 && pm[0] == 1 && !starts);
    reset();
    ctl |= 8;
    assert(fch_arm(4) == 8 && pm[3] == 0xac && !starts);
    reset();
    block = 6;
    assert(fch_arm(4) == 9 && !(ctl & 1) && pm[0] == 1 && pm[3] == 0xac);
    reset();
    assert(!fch_arm(120));
    block = 7;
    assert(fch_stop() == 5);

    reset();
    info=0x0c050061;
    pm[0]=0x77;pm[1]=0x0b;pm[2]=7;pm[3]=0xe3;
    ctl=2;
    assert(!fch_return(0xe3070bf7) && (fch_ctl&2) && !starts && writes==2 && pm[0]==0x77);
    ctl=0; writes=0;
    assert(!fch_return(0xe3070bf7) && !fch_ctl && !starts && writes==2 && pm[0]==0x77);
    ctl=~0u;
    assert(fch_return(0xe3070bf7) && pm[0]==0x77);
    ctl=3;
    assert(!fch_return(0xe3070bf7) && ctl==2 && !starts && pm[0]==0x77);
    writes=0;
    assert(fch_return(0xe3070b77) && !writes);
    info--;
    assert(fch_return(0xe3070bf7) && !writes);
    info++; block=1;
    assert(fch_return(0xe3070bf7) && pm[0]==0x77);
    puts("FCH mock PASS");
}
