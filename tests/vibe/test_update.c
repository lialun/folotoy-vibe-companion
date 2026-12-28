#include "update.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

#define SHA "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
int main(int argc,char **argv) {
    assert(update_version("1.10.0")>update_version("1.9.99"));
    assert(update_version("0.0.0")==0 && update_version("999.999.999")==999999999);
    assert(update_version("1.2")<0 && update_version("1.2.3beta")<0 && update_version("01.2.3")<0);
    assert(update_version("1234.0.1")<0 && update_version("..")<0);
    assert(!update_power_ok(-1) && !update_power_ok(50) && update_power_ok(51) && !update_power_ok(101));
    vibe_update_view_t u={.current="1.2.0",.latest="1.2.1",.phase=UPDATE_AVAILABLE};
    vibe_update_session_t session={0};
    assert(update_result(&session,&u,0,"1.2.1",SHA,V_UPDATE_FULL));
    assert(u.phase==UPDATE_AVAILABLE && !update_busy(u.phase));
    update_request(&session,&u,41,5);
    assert(u.phase==UPDATE_CHECKING && !update_result(&session,&u,0,"2.0.0",SHA,V_UPDATE_FULL));
    assert(!update_result(&session,&u,40,"2.0.0",SHA,V_UPDATE_FULL));
    update_timeout(&session,&u,30004);assert(u.phase==UPDATE_CHECKING);
    update_timeout(&session,&u,30005);assert(u.phase==UPDATE_CHECK_FAILED);
    assert(update_decide(&u,true,100)==UPDATE_CHECK_FAILED);
    assert(!update_result(&session,&u,41,"2.0.0",SHA,V_UPDATE_FULL));
    assert(!update_result(&session,&u,0,"1.2.1","bad",V_UPDATE_FULL));
    assert(update_result(&session,&u,0,"1.1.0",SHA,2824544) && u.phase==UPDATE_CURRENT);
    assert(update_result(&session,&u,0,"1.2.1",SHA,2824544) && u.phase==UPDATE_INCOMPATIBLE);
    update_request(&session,&u,42,40000);
    assert(update_result(&session,&u,42,"1.2.1",SHA,V_UPDATE_FULL) && u.phase==UPDATE_AVAILABLE);
    assert(!update_result(&session,&u,42,"1.2.1",SHA,V_UPDATE_FULL));
    assert(update_decide(&u,true,50)==UPDATE_LOW && update_decide(&u,false,90)==UPDATE_FAILED);
    u.phase=update_decide(&u,true,51);
    assert(u.phase==UPDATE_CONFIRM && !update_result(&session,&u,0,"2.0.0",SHA,V_UPDATE_FULL));
    assert(update_decide(&u,true,-1)==UPDATE_LOW && update_decide(&u,true,51)==UPDATE_INSTALLING);
    u.phase=UPDATE_FAILED;u.error=UPDATE_TIMEOUT;u.percent=31;
    assert(!update_result(&session,&u,0,"2.0.0",SHA,V_UPDATE_FULL));
    assert(u.phase==UPDATE_FAILED && u.error==UPDATE_TIMEOUT && u.percent==31);
    update_request(&session,&u,44,41000);
    assert(u.phase==UPDATE_CHECKING && u.error==UPDATE_OK);
    assert(update_result(&session,&u,44,"1.2.1",SHA,V_UPDATE_FULL));
    u.phase=UPDATE_INSTALLING;assert(!update_result(&session,&u,0,"2.0.0",SHA,V_UPDATE_FULL));
    update_request(&session,&u,43,40001);assert(!session.nonce && u.phase==UPDATE_INSTALLING);
    u.phase=UPDATE_CURRENT;strcpy(u.latest,"1.1.9");assert(update_decide(&u,true,90)==UPDATE_CURRENT);
    assert(update_slots(0x10000,0x360000,0x340000,0x352000));
    assert(update_slots(0x360000,0x10000,0x340000,0x352000));
    assert(!update_slots(0x10000,0x10000,0x340000,0x352000));
    assert(!update_slots(0x10000,0x360000,0x340000,0x352001));
    uint8_t digest[32];
    for (int i=0;i<32;i++) digest[i]=0x01+0x22*(i%8);
    assert(update_digest(&session.offer,digest));digest[31]^=1;assert(!update_digest(&session.offer,digest));
    uint8_t h[256]={0xe9,6,[12]=5,[32]=0x32,0x54,0xcd,0xab};
    char v[V_UPDATE_VERSION];strcpy((char *)h+48,"1.2.0");strcpy((char *)h+80,"FoloToy-AI-Passport");
    assert(update_header(h,sizeof(h),v) && !strcmp(v,"1.2.0"));
    uint8_t block[V_UPDATE_BLOCK]={0},table[V_UPDATE_TABLE]={0};
    unsigned written=0;
    for (unsigned pos=0;pos<V_UPDATE_FULL;pos+=V_UPDATE_BLOCK) {
        if (pos==V_UPDATE_APP) memcpy(block,h,sizeof(h));
        vibe_block_t action=update_block(pos,block,sizeof(block),table,v);
        if (pos<0x10000 || pos>=0x350000) assert(action==BLOCK_SKIP);
        else { assert(action==(written?BLOCK_WRITE:BLOCK_START)); written+=sizeof(block); }
    }
    assert(written==V_UPDATE_SLOT);
    assert(update_block(0x8000,block,sizeof(block),table,v)==BLOCK_REJECT);
    assert(update_block(V_UPDATE_APP,block,sizeof(block),table,"1.2.1")==BLOCK_REJECT);
    assert(update_block(V_UPDATE_APP,block,100,table,v)==BLOCK_REJECT);
    assert(update_block(V_UPDATE_FULL,block,sizeof(block),table,v)==BLOCK_REJECT);
    h[12]=1;assert(!update_header(h,sizeof(h),v));h[12]=5;
    h[80]=0;assert(!update_header(h,sizeof(h),v));
    if (argc==3) {
        FILE *file=fopen(argv[1],"rb"),*app=fopen(argv[2],"rb");assert(file && app);
        assert(!fseek(file,0x8000,SEEK_SET) && fread(table,1,sizeof(table),file)==sizeof(table));
        assert(!fseek(file,V_UPDATE_APP,SEEK_SET) && fread(h,1,256,file)==256 && update_header(h,256,v));
        rewind(file);unsigned count=0;
        for (unsigned pos=0;pos<V_UPDATE_FULL;pos+=sizeof(block)) {
            assert(fread(block,1,sizeof(block),file)==sizeof(block));
            vibe_block_t action=update_block(pos,block,sizeof(block),table,v);
            assert(action!=BLOCK_REJECT);
            if (action==BLOCK_SKIP) continue;
            for (unsigned i=0;i<sizeof(block);i++) {
                int ch=fgetc(app);
                if (ch==EOF) assert(block[i]==255);
                else {assert(block[i]==ch);++count;}
            }
        }
        assert(fgetc(file)==EOF && fgetc(app)==EOF);
        printf("Signed image %s: %u application bytes matched\n",v,count);
        fclose(file);fclose(app);
    }
    puts("Update metadata, manual requests, power, confirmation and slot checks PASS");
}
