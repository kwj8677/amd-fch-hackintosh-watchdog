// x64 Microsoft ABI. Service offsets below include the EFI table header.
// Read the request once, then require evidence of deletion before arming.
// An outstanding stage 1 always takes precedence over a fresh request.
#ifndef EFI_TEST
#include "fch.h"
#endif
typedef unsigned long long Word;
typedef unsigned char Byte;
typedef unsigned short Char;
typedef struct { unsigned a; Char b,c; Byte d[8]; } Guid;
typedef struct {
    Word prefix[9];
    Word (*get)(Char*,Guid*,unsigned*,Word*,void*);
    Word enumerate;
    Word (*set)(Char*,Guid*,unsigned,Word,void*);
    Word mono;
    void (*reset)(unsigned,Word,Word,void*);
} Runtime;
typedef struct { Word prefix[31]; Word (*stall)(Word); } Boot;
typedef struct { Word prefix[11]; Runtime *rt; Boot *bs; } System;
#define AT(t,f,n) _Static_assert(__builtin_offsetof(t,f)==n,#f)
AT(Runtime,get,72);
AT(Runtime,set,88);
AT(Runtime,reset,104);
AT(Boot,stall,248);
AT(System,rt,88);
AT(System,bs,96);
#define MISSING 0x800000000000000eULL
static Guid han={0x78f63922,0x7812,0x4efd,{0x92,0x23,0x75,0x7e,0xee,0xdc,0x28,0x10}};
static Guid oc={0x4d1fda02,0x38c7,0x4a6a,{0x9c,0xc6,0x4b,0xcc,0xa8,0xb3,1,2}};
static Char req[]=L"HanRequest", res[]=L"HanResult", next[]=L"OCBtNext";
static Runtime *rt;
static Word readvar(Char *name,Guid *g,Byte *b,Word size){
    unsigned attr=0;
    Word n=size, status=rt->get(name,g,&attr,&n,b);
    if(status) return status;
    return n!=size || attr!=7;
}
static int erase(Char *name,Guid *g){
    Byte check;
    return rt->set(name,g,7,0,0) || readvar(name,g,&check,1)!=MISSING;
}
static void le32(Byte *b,unsigned v){
    for(unsigned i=0;i<4;i++) b[i]=(Byte)(v>>(8*i));
}
// Each stage replaces the previous snapshot. Verify all bytes before proceeding.
static int record(Byte *b,Byte stage){
    Byte check[30];
    b[17]=stage;
    le32(b+18,fch_pm);
    le32(b+22,fch_ctl);
    le32(b+26,fch_count);
    if(rt->set(res,&han,7,30,b) || readvar(res,&han,check,30)) return 1;
    for(unsigned i=0;i<30;i++) if(check[i]!=b[i]) return 1;
    return 0;
}
static int valid(Byte *b){
    return b[0]==1 || b[0]==2;
}
// If the target cannot be removed, shut down instead of endlessly rebooting.
static void abort_trial(void){
    rt->reset(erase(next,&oc)?2:0,0,0,0);
#ifdef EFI_TEST
    __builtin_trap();
#else
    for(;;) __asm__ volatile("hlt");
#endif
}
Word efi_main(void *image,System *st){
    (void)image;
    rt=st->rt;
    Byte b[30]={0}, prior[30], target[2];
    Word request=readvar(req,&han,b,17);
    Word previous=readvar(res,&han,prior,30);
    // HanResult survives reset. A return leg must never fall through to arm.
    int returning=!previous && valid(prior) && prior[17]==1;
    if(request==MISSING && !returning) return 0;
    int consumed=request!=MISSING && !erase(req,&han);
    Word t=readvar(next,&oc,target,2);
    int trial=!t && target[0]==0x80 && target[1]==0;
    if(returning){
        unsigned pm=0;
        for(unsigned i=0;i<4;i++) pm|=(unsigned)prior[18+i]<<(8*i);
        int stop=fch_return(pm);
        record(prior,stop?5:(fch_ctl&2)?2:3);
        if(trial) abort_trial();
        return 0;
    }
    if(!trial){
        if(t && t!=MISSING) abort_trial();
        return 0;
    }
    if(request || !consumed || !valid(b) || (previous && previous!=MISSING)){
        if(!request) record(b,4);
        abort_trial();
    }
    int arm=fch_arm(b[0]==1?60:1200);
    if(arm){
        record(b,arm==10?5:4);
        abort_trial();
    }
    // A successful register write alone does not prove that time advances.
    unsigned start=fch_count;
    if(st->bs->stall(2100000) || fch_probe() || (fch_ctl&15)!=1 ||
       fch_count>=start || start-fch_count>4 || record(b,1)){
        int stop=fch_stop();
        record(b,stop?5:4);
        abort_trial();
    }
    return 0;
}
// Retain a relocation directory for firmware image loaders.
#ifndef EFI_TEST
void *efi_anchor=&han;
#endif
