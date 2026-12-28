/* Controller-only, current-input authenticated commands. Names/permissions
 * share the existing atomic NVS blob. Never expose a credential in a reply. */
static cJSON *computers_snapshot(const char *id,const char *error) {
    cJSON *r=cJSON_CreateObject();
    if (!r || !cJSON_AddStringToObject(r,"event","computers.reply") ||
        !cJSON_AddStringToObject(r,"id",id) || !cJSON_AddBoolToObject(r,"ok",error==NULL)) goto failed;
    if (error) {
        if (!cJSON_AddStringToObject(r,"error",error)) goto failed;
        return r;
    }
    char revision[17];snprintf(revision,sizeof(revision),"%016llx",(unsigned long long)vibe_trusted_revision(&v_computers));
    if (!cJSON_AddStringToObject(r,"revision",revision)) goto failed;
    cJSON *rows=cJSON_AddArrayToObject(r,"computers");
    if (!rows) goto failed;
    for(unsigned i=0;i<v_computers.count;i++) {
        const vibe_trusted_computer_t *v=&v_computers.entries[i];
        cJSON *row=cJSON_CreateObject();
        if (!row || !cJSON_AddItemToArray(rows,row)) {cJSON_Delete(row);goto failed;}
        if (!cJSON_AddStringToObject(row,"client",v->client) || !cJSON_AddStringToObject(row,"name",v->name) ||
            !cJSON_AddBoolToObject(row,"alerts",!v->alerts_disabled) ||
            !cJSON_AddBoolToObject(row,"current",!strcmp(v->token,v_status.token))) goto failed;
    }
    return r;
failed:
    /* A truncated success could make a paired Mac infer it was removed. */
    cJSON_Delete(r);
    return NULL;
}
static void computers_reply(const char *id,const char *error) {
    cJSON *r=computers_snapshot(id,error);
    if (!r && !error) r=computers_snapshot(id,"设备忙，请稍后再试");
    if (r) send_object(r);
}
static void computers_command(const cJSON *o,const char *type,const char *id) {
    if(v_model.recording || vibe_network_voice_active()){computers_reply(id,"请在语音结束后操作");return;}
    if(v_status.audio_busy || v_status.provisioning){computers_reply(id,"设备忙，请稍后再试");return;}
    if(!strcmp(type,"computers.get")){computers_reply(id,NULL);return;}
    const cJSON *target=cJSON_GetObjectItemCaseSensitive(o,"target"),*base=cJSON_GetObjectItemCaseSensitive(o,"revision");
    char revision[17];snprintf(revision,sizeof(revision),"%016llx",(unsigned long long)vibe_trusted_revision(&v_computers));
    if(!cJSON_IsString(base) || strcmp(base->valuestring,revision)){computers_reply(id,"名单已更新，请检查后重试");return;}
    if(!cJSON_IsString(target) || !vibe_trusted_has(&v_computers,target->valuestring)){computers_reply(id,"这台电脑已不在配对名单中");return;}
    vibe_trusted_computers_t next=v_computers;bool remove=!strcmp(type,"computers.remove"),ok=false,self=false;
    if(remove) {
        int index=vibe_trusted_index(&next,target->valuestring);self=!strcmp(next.entries[index].token,v_status.token);
        ok=vibe_trusted_remove(&next,target->valuestring);
    } else if(!strcmp(type,"computers.set")) {
        const cJSON *name=cJSON_GetObjectItemCaseSensitive(o,"name"),*label=cJSON_GetObjectItemCaseSensitive(o,"label"),*alerts=cJSON_GetObjectItemCaseSensitive(o,"alerts");
        ok=cJSON_IsString(name) && cJSON_IsString(label) && cJSON_IsBool(alerts) &&
            vibe_trusted_configure(&next,target->valuestring,name->valuestring,label->valuestring,cJSON_IsTrue(alerts));
    } else if(!strcmp(type,"computers.identify")) {
        const cJSON *client=cJSON_GetObjectItemCaseSensitive(o,"client");int index=vibe_trusted_index(&next,target->valuestring);
        if(cJSON_IsString(client) && !strcmp(client->valuestring,target->valuestring) && !next.entries[index].name[0]) {
            const cJSON *name=cJSON_GetObjectItemCaseSensitive(o,"name"),*label=cJSON_GetObjectItemCaseSensitive(o,"label");
            ok=cJSON_IsString(name) && cJSON_IsString(label) && vibe_trusted_configure(&next,target->valuestring,name->valuestring,label->valuestring,!next.entries[index].alerts_disabled);
        } else {computers_reply(id,NULL);return;}
    }
    if(!ok){computers_reply(id,"电脑名称或设置无效");return;}
    if(!save_computers(&next)){computers_reply(id,"保存失败，原配对记录已保留");return;}
    int index=vibe_trusted_index(&next,target->valuestring);
    if(remove || (index>=0 && next.entries[index].alerts_disabled))vibe_agent_remove_computer(&v_status.agent_alert,vibe_agent_hash(target->valuestring));
    response.final=self;
    computers_reply(id,NULL);
    if(self) {
        v_status.token[0]=0;v_status.peer_seen_ms=0;v_status.peer=false;
        v_status.audio_ready=false;v_status.hotkey_ready=false;
        vibe_network_release();
    }
}
