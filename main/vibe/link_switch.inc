/* Network-worker-owned, bounded handover. The old computer must first release
 * its input session. A request is bound to this boot and owner generation, so
 * a delayed mirror can never take the device back after another handover. */
static struct {
    bool active,ble,mirrored;
    uint32_t owner;
    uint64_t until,sent;
    struct sockaddr_in target,alternate;
    char client[37],token[65],request[37],name[49];
} computer_switch;

static bool switch_uint(cJSON *o,const char *key,uint32_t *out) {
    const cJSON *v=cJSON_GetObjectItemCaseSensitive(o,key);
    if (!cJSON_IsNumber(v) || !(v->valuedouble>=0 && v->valuedouble<=UINT32_MAX) ||
        v->valuedouble!=(double)(uint32_t)v->valuedouble) return false;
    *out=(uint32_t)v->valuedouble;return true;
}
static bool switch_input_busy(void) {
    return update_busy(v_status.update.phase) || v_model.recording || voice_streaming || !vibe_input_idle() ||
        (v_status.audio_busy && !v_model.radio_active) || v_status.provisioning;
}
static void switch_event(const char *event) {
    char json[256];
    snprintf(json,sizeof(json),"{\"event\":\"%s\",\"request\":\"%s\",\"target\":\"%s\",\"owner\":%lu,\"boot\":%lu}",
        event,computer_switch.request,computer_switch.client,(unsigned long)computer_switch.owner,(unsigned long)boot_nonce);
    vibe_send_json_owned(json,computer_switch.owner,V_DELIVERY_CRITICAL);
}
static void switch_abort(const char *reason) {
    if (!computer_switch.active) return;
    switch_event("connection.resume");
    connection_reply(&computer_switch.target,computer_switch.ble,computer_switch.request,reason);
    if (computer_switch.mirrored) connection_reply(&computer_switch.alternate,!computer_switch.ble,computer_switch.request,reason);
    memset(&computer_switch,0,sizeof(computer_switch));
    xSemaphoreTake(v_mutex,portMAX_DELAY);v_status.switching=false;vibe_input_switching(false);xSemaphoreGive(v_mutex);
}
static void switch_commit(void) {
    struct sockaddr_in old_wifi={0},old_ble={0};bool had_ble=false;
    struct sockaddr_in wifi=computer_switch.ble?computer_switch.alternate:computer_switch.target;
    struct sockaddr_in ble=computer_switch.ble?computer_switch.target:computer_switch.alternate;
    bool has_ble=ble.sin_port && ble_endpoint_current(&ble);
    xSemaphoreTake(v_mutex,portMAX_DELAY);xSemaphoreTake(peer_mutex,portMAX_DELAY);
    bool allowed=(wifi.sin_port || has_ble) &&computer_switch.active && computer_switch.owner==owner_generation && !release_after_send &&
        !switch_input_busy() && vibe_trusted_matches(&v_computers,computer_switch.client,computer_switch.token);
    if (allowed) {
        old_wifi=peer;old_ble=ble_peer;had_ble=ble_owner;
        select_owner_locked(computer_switch.client,computer_switch.token);
        if (has_ble) {ble_owner=true;ble_peer=ble;ble_seen=vibe_now();}
        if (wifi.sin_port) {peer=wifi;wifi_seen=vibe_now();}
        v_status.peer_seen_ms=vibe_now();v_status.ble_peer=has_ble;
        v_status.switching=false;
        vibe_input_switching(false);
        snprintf(v_status.notice,sizeof(v_status.notice),"%.24s",computer_switch.name);
    }
    xSemaphoreGive(peer_mutex);xSemaphoreGive(v_mutex);
    if (!allowed) {switch_abort("busy");return;}
    if (wifi.sin_port) {connection_reply(&wifi,false,computer_switch.request,"switched");hello_to(&wifi,false,true,true,true);}
    if (has_ble) {connection_reply(&ble,true,computer_switch.request,"switched");hello_to(&ble,true,true,true,true);}
    if (old_wifi.sin_port) hello_to(&old_wifi,false,false,true,true);
    if (had_ble) hello_to(&old_ble,true,false,true,true);
    memset(&computer_switch,0,sizeof(computer_switch));
}
static void switch_tick(uint64_t now) {
    if (!computer_switch.active) return;
    xSemaphoreTake(v_mutex,portMAX_DELAY);xSemaphoreTake(peer_mutex,portMAX_DELAY);
    bool current=computer_switch.owner==owner_generation && !release_after_send && !v_status.provisioning && !update_busy(v_status.update.phase);
    xSemaphoreGive(peer_mutex);xSemaphoreGive(v_mutex);
    if (!current || now>=computer_switch.until) {switch_abort("unavailable");return;}
    if (!computer_switch.sent || now-computer_switch.sent>=400) {
        computer_switch.sent=now;switch_event("connection.yield");
    }
}
static bool switch_receive(cJSON *o,const struct sockaddr_in *from,bool ble,uint64_t now) {
    const char *type=link_string(o,"type");
    if (!type || (strcmp(type,"connection.switch") && strcmp(type,"connection.yield"))) return false;
    const char *client=link_string(o,"client"),*token=link_string(o,"token"),*request=link_string(o,"request");
    uint32_t boot,owner;
    if (!vibe_connect_identity(client) || !vibe_connect_identity(request) || !switch_uint(o,"boot",&boot) ||
        !switch_uint(o,"owner",&owner) || boot!=boot_nonce) return true;
    if (!strcmp(type,"connection.yield")) {
        xSemaphoreTake(v_mutex,portMAX_DELAY);xSemaphoreTake(peer_mutex,portMAX_DELAY);
        bool endpoint=ble ? ble_owner && vibe_peer_matches(ble_peer.sin_addr.s_addr,ble_peer.sin_port,from->sin_addr.s_addr,from->sin_port):
            vibe_peer_matches(peer.sin_addr.s_addr,peer.sin_port,from->sin_addr.s_addr,from->sin_port);
        bool valid=computer_switch.active && owner==computer_switch.owner && owner==owner_generation &&
            !strcmp(request,computer_switch.request) && !strcmp(client,owner_client) && endpoint &&
            token && !strcmp(token,v_status.token) && !release_after_send;
        xSemaphoreGive(peer_mutex);xSemaphoreGive(v_mutex);
        if (valid) {
            if (cJSON_IsTrue(cJSON_GetObjectItemCaseSensitive(o,"ready"))) switch_commit();
            else switch_abort("busy");
        }
        return true;
    }
    const char *name=link_string(o,"name");
    if (!vibe_connect_name(name)) return true;
    xSemaphoreTake(v_mutex,portMAX_DELAY);xSemaphoreTake(peer_mutex,portMAX_DELAY);
    vibe_connect_tick(&v_status.connection_request,now);
    bool trusted=vibe_trusted_matches(&v_computers,client,token);
    bool same=trusted && !strcmp(client,owner_client);
    bool occupied=owner_seen && now-owner_seen<vibe_peer_timeout(v_status.heartbeat_ms);
    bool busy=switch_input_busy() || v_status.connection_request.phase==V_CONNECT_PENDING ||
        v_status.connection_request.phase==V_CONNECT_ACCEPTED || release_after_send;
    bool supported=v_status.computer_switch;
    uint32_t current=owner_generation;
    xSemaphoreGive(peer_mutex);xSemaphoreGive(v_mutex);
    if (!trusted) {connection_reply(from,ble,request,"untrusted");return true;}
    if (same) {connection_reply(from,ble,request,"switched");hello_to(from,ble,true,true,true);return true;}
    if (owner!=current) {connection_reply(from,ble,request,"stale");return true;}
    if (computer_switch.active) {
        bool duplicate=!strcmp(computer_switch.request,request) && !strcmp(computer_switch.client,client);
        if (duplicate && ble!=computer_switch.ble && !strcmp(token,computer_switch.token)) {
            computer_switch.alternate=*from;computer_switch.mirrored=true;
        }
        connection_reply(from,ble,request,duplicate?"preparing":"busy");return true;
    }
    if (busy) {connection_reply(from,ble,request,"busy");return true;}
    if (occupied && !supported) {connection_reply(from,ble,request,"approvalRequired");return true;}
    computer_switch.active=true;computer_switch.ble=ble;computer_switch.target=*from;
    computer_switch.owner=current;computer_switch.until=now+2500;
    strcpy(computer_switch.client,client);strcpy(computer_switch.token,token);
    strcpy(computer_switch.request,request);strcpy(computer_switch.name,name);
    xSemaphoreTake(v_mutex,portMAX_DELAY);xSemaphoreTake(peer_mutex,portMAX_DELAY);
    bool reserved=current==owner_generation && !release_after_send && !switch_input_busy();
    if (reserved) {v_status.switching=true;vibe_input_switching(true);}
    xSemaphoreGive(peer_mutex);xSemaphoreGive(v_mutex);
    if (!reserved) {memset(&computer_switch,0,sizeof(computer_switch));connection_reply(from,ble,request,"busy");return true;}
    /* Close input admission atomically with the same lock used by the controller.
     * Raw held keys are checked again at commit; a held gesture never transfers. */
    connection_reply(from,ble,request,"preparing");connection_changed();
    if (!occupied) switch_commit(); else switch_tick(now);
    return true;
}
