#include "trusted_computers.h"

int vibe_trusted_index(const vibe_trusted_computers_t *s,const char *client) {
    if (!s || !client || s->count>VIBE_TRUSTED_MAX) return -1;
    for (unsigned i=0;i<s->count;i++) if (!strcmp(s->entries[i].client,client)) return (int)i;
    return -1;
}
/* Strict UTF-8, no controls, fixed byte budget. Labels are ASCII because the
 * device's small font is a subset; the desktop keeps the original name. */
bool vibe_computer_name(const char *name) {
    if (!name || !*name || strlen(name)>48) return false;
    const unsigned char *p=(const unsigned char *)name;
    while (*p) {
        unsigned c=*p++,n=0,min=0;
        if(c<0x80){if(c<32 || c==127)return false;continue;}
        if(c>=0xc2 && c<=0xdf){n=1;c&=31;min=0x80;}
        else if(c>=0xe0 && c<=0xef){n=2;c&=15;min=0x800;}
        else if(c>=0xf0 && c<=0xf4){n=3;c&=7;min=0x10000;}
        else return false;
        for(unsigned i=0;i<n;i++){if((*p&0xc0)!=0x80)return false;c=(c<<6)|(*p++&63);}
        if(c<min || c>0x10ffff || (c>=0xd800 && c<=0xdfff) || (c>=0x80 && c<=0x9f) || c==0x2028 || c==0x2029)return false;
    }
    return true;
}
bool vibe_computer_label(const char *name) {
    if(!name || !*name || strlen(name)>24)return false;
    for(const unsigned char *p=(const unsigned char *)name;*p;p++)if(*p<32 || *p>126)return false;
    return true;
}
bool vibe_trusted_matches(const vibe_trusted_computers_t *s,const char *client,const char *token) {
    int i=vibe_trusted_index(s,client);
    return i>=0 && vibe_connect_digest(token) && !strcmp(s->entries[i].token,token);
}
bool vibe_trusted_has(const vibe_trusted_computers_t *s,const char *client) {return vibe_trusted_index(s,client)>=0;}
bool vibe_trusted_put(vibe_trusted_computers_t *s,const char *client,const char *token) {
    if (!vibe_connect_identity(client) || !vibe_connect_digest(token) || s->count>VIBE_TRUSTED_MAX) return false;
    int index=vibe_trusted_index(s,client);
    for (unsigned i=0;i<s->count;i++) if ((int)i!=index && !strcmp(s->entries[i].token,token)) return false;
    if (index<0) {
        if (s->count==VIBE_TRUSTED_MAX) return false;
        index=s->count++;s->entries[index]=(vibe_trusted_computer_t){0};
    }
    strcpy(s->entries[index].client,client);strcpy(s->entries[index].token,token);return true;
}
bool vibe_trusted_configure(vibe_trusted_computers_t *s,const char *client,const char *name,const char *label,bool alerts) {
    int i=vibe_trusted_index(s,client);
    if(i<0 || !vibe_computer_name(name) || !vibe_computer_label(label))return false;
    strcpy(s->entries[i].name,name);strcpy(s->entries[i].label,label);s->entries[i].alerts_disabled=!alerts;return true;
}
bool vibe_trusted_remove(vibe_trusted_computers_t *s,const char *client) {
    int i=vibe_trusted_index(s,client);if (i<0) return false;
    memmove(&s->entries[i],&s->entries[i+1],(s->count-(unsigned)i-1)*sizeof(s->entries[0]));
    memset(&s->entries[--s->count],0,sizeof(s->entries[0]));return true;
}
size_t vibe_trusted_encode(const vibe_trusted_computers_t *s,void *bytes,size_t capacity) {
    const size_t stride=173;
    if (!s || !bytes || s->count>VIBE_TRUSTED_MAX || capacity<5+s->count*stride) return 0;
    uint8_t *out=bytes;memcpy(out,"VTC2",4);out[4]=s->count;
    for (unsigned i=0;i<s->count;i++) {
        const vibe_trusted_computer_t *v=&s->entries[i];
        if (!vibe_connect_identity(v->client) || !vibe_connect_digest(v->token) ||
            (v->name[0] && !vibe_computer_name(v->name)) || (v->label[0] && !vibe_computer_label(v->label))) return 0;
        for (unsigned j=0;j<i;j++) if (!strcmp(s->entries[j].client,v->client) || !strcmp(s->entries[j].token,v->token)) return 0;
        uint8_t *p=out+5+i*stride;memcpy(p,v->client,36);memcpy(p+36,v->token,64);
        memset(p+100,0,73);memcpy(p+100,v->name,strlen(v->name));memcpy(p+148,v->label,strlen(v->label));p[172]=v->alerts_disabled?1:0;
    }
    return 5+s->count*stride;
}
bool vibe_trusted_decode(vibe_trusted_computers_t *s,const void *bytes,size_t length) {
    const uint8_t *in=bytes;
    if (!in || length<5 || in[4]>VIBE_TRUSTED_MAX) return false;
    bool legacy=!memcmp(in,"VTC1",4);size_t stride=legacy?100:173;
    if ((!legacy && memcmp(in,"VTC2",4)) || length!=5+in[4]*stride) return false;
    vibe_trusted_computers_t next={0};
    for (unsigned i=0;i<in[4];i++) {
        const uint8_t *p=in+5+i*stride;char client[37]={0},token[65]={0};memcpy(client,p,36);memcpy(token,p+36,64);
        if (vibe_trusted_index(&next,client)>=0 || !vibe_trusted_put(&next,client,token)) return false;
        if(!legacy) {
            vibe_trusted_computer_t *v=&next.entries[i];memcpy(v->name,p+100,48);memcpy(v->label,p+148,24);
            if(p[172]>1 || (v->name[0] && !vibe_computer_name(v->name)) || (v->label[0] && !vibe_computer_label(v->label)))return false;
            v->alerts_disabled=p[172]!=0;
        }
    }
    *s=next;return true;
}

uint64_t vibe_trusted_revision(const vibe_trusted_computers_t *s) {
    uint64_t hash=14695981039346656037ULL;
    for(unsigned i=0;i<s->count;i++) {
        const vibe_trusted_computer_t *v=&s->entries[i];const char *parts[]={v->client,v->name,v->label};
        for(unsigned j=0;j<3;j++){for(const unsigned char *p=(const unsigned char *)parts[j];*p;p++){hash^=*p;hash*=1099511628211ULL;}hash^=0;hash*=1099511628211ULL;}
        hash^=v->alerts_disabled;hash*=1099511628211ULL;
    }
    return hash;
}
