#include <assert.h>
#include <string.h>
#include <setjmp.h>
#include <stdio.h>
#define EFI_TEST
static unsigned fch_ctl,fch_count,fch_pm=0xabcd1234;
static int stop_error,arms,stops,fail,freeze,keep_req,keep_next,reset_kind;
static unsigned request_len,result_len,next_len;
static int fch_arm(unsigned s){
    assert(!request_len);
    ++arms;
    if(fail) return 7;
    fch_count=s;
    fch_ctl=1;
    return 0;
}
static int fch_stop(void){ ++stops; if(stop_error) return 5; fch_ctl&=~1u; return 0; }
static int fch_return(unsigned prior){assert(prior==0xabcd1234);return fch_stop();}
static int fch_probe(void){return 0;}
#include "efi.c"
static Byte request[17]={1,23},result[30],target[2]={0x80,0};
static jmp_buf reset_buf;
static Word get(Char *variable,Guid *g,unsigned *attr,Word *n,void *data){
    assert(g==(variable==next?&oc:&han));
    unsigned len=variable==next?next_len:variable==req?request_len:result_len;
    if(!len) return MISSING;
    if(*n<len) return 5;
    *n=len; *attr=7;
    memcpy(data,variable==next?target:variable==req?request:result,len);
    return 0;
}
static Word set(Char *variable,Guid *g,unsigned attr,Word n,void *data){
    assert(attr==7 && g==(variable==next?&oc:&han));
    if(variable==res){
        assert(n==30); memcpy(result,data,n); result_len=n;
    } else {
        assert(!n);
        if(variable==req && !keep_req) request_len=0;
        if(variable==next && !keep_next) next_len=0;
    }
    return 0;
}
static void reset(unsigned kind,Word s,Word n,void *p){
    reset_kind=kind;
    longjmp(reset_buf,1);
}
static Word stall(Word us){ assert(us==2100000); if(!freeze) fch_count-=2; return 0; }
static void run(int expected){
    Runtime runtime={.get=get,.set=set,.reset=reset};
    Boot boot={.stall=stall};
    System system={.rt=&runtime,.bs=&boot};
    reset_kind=-1;
    if(!setjmp(reset_buf)) assert(!efi_main(0,&system));
    assert(reset_kind==expected);
}
int main(void){
    next_len=2;
    run(-1);
    assert(!arms && !stops && next_len && !result_len);
    request_len=17;
    run(-1);
    assert(!memcmp(request,result,17) && result[17]==1 && result[18]==0x34 && result[21]==0xab && result[22]==1 && result[26]==58 && next_len==2);
    next_len=0; fch_ctl=2;
    run(-1); run(-1);
    assert(stops==1 && arms==1 && result[17]==2);
    request[0]=2; request_len=17; next_len=2;
    run(-1);
    assert(fch_count==1198 && result[17]==1);
    next_len=0; run(-1);
    assert(result[17]==3 && !fch_ctl);
    fail=1; request_len=17; next_len=2;
    run(0); run(-1);
    assert(result[17]==4 && !next_len && stops==2);
    fail=0; freeze=1; request_len=17; next_len=2;
    run(0); assert(stops==3 && !fch_ctl);
    keep_req=1; request_len=17; next_len=2;
    run(0); run(-1);
    assert(arms==4 && !next_len);
    keep_req=0; keep_next=1; next_len=2;
    run(2);
    assert(!request_len && arms==5);
    keep_next=0; next_len=2; request_len=16;
    run(0);
    assert(!request_len && !next_len && arms==5);
    request_len=17; next_len=2; target[0]=0;
    run(-1);
    assert(!request_len && next_len && arms==5);
    /* A return-leg failure must never authorize a second arm. */
    freeze=0; target[0]=0x80; next_len=2; request_len=17;
    run(-1);
    assert(result[17]==1 && arms==6);
    stop_error=1; next_len=0; request_len=17;
    run(-1);
    assert(result[17]==5 && !request_len && arms==6 && (fch_ctl&1));
    puts("UEFI mock PASS");
}
