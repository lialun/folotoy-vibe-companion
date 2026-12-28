/* Controller task only, under v_mutex. A reply retains the request's
 * generation, and both routes carry the very same serialized snapshot. */
static vibe_control_t controls;
static struct {
    vibe_control_entry_t *entry;
    uint32_t boot,owner;
    bool final;
} response;

static void control_send(char *wire,bool mirror) {
    if (!wire) return;
    if (response.final) {
        /* Dedicated slot: a full telemetry queue cannot displace this ACK. */
        vibe_network_release_reply_take(wire);
        return;
    }
    if (response.entry) vibe_control_remember(&controls,response.entry,wire);
    vibe_send_json_take(wire,mirror || response.owner);
}
static void send_object(cJSON *o) {
    if (!o) return;
    const cJSON *event=cJSON_GetObjectItemCaseSensitive(o,"event");
    bool both=cJSON_IsString(event) && (!strcmp(event->valuestring,"config.changed") ||
                                      !strcmp(event->valuestring,"config.reply"));
    if (response.owner && (!cJSON_AddNumberToObject(o,"ctrlBoot",response.boot) ||
                           !cJSON_AddNumberToObject(o,"ctrlOwner",response.owner))) {
        cJSON_Delete(o);return;
    }
    char *s=cJSON_PrintUnformatted(o);cJSON_Delete(o);
    control_send(s,both);
}
/* The network worker has checked the boot nonce, endpoint and owner. The
 * controller rechecks generation on dequeue; only it mutates this table. */
static bool control_begin(cJSON *o,const char *type,const char *id,uint32_t owner) {
    if (!cJSON_GetObjectItemCaseSensitive(o,"dualControl") || !strcmp(type,"pc.disconnect")) return true;
    const cJSON *boot=cJSON_GetObjectItemCaseSensitive(o,"ctrlBoot");
    const cJSON *generation=cJSON_GetObjectItemCaseSensitive(o,"ctrlOwner");
    vibe_control_op_t op=vibe_control_op(type);
    if (!op || !owner || !cJSON_IsNumber(generation) || generation->valuedouble!=owner ||
        !cJSON_IsNumber(boot) || !(boot->valuedouble>=1 && boot->valuedouble<=UINT32_MAX)) return false;
    response.boot=(uint32_t)boot->valuedouble;response.owner=owner;
    bool replay;
    vibe_control_entry_t *entry=vibe_control_begin(&controls,owner,(uint32_t)vibe_now(),op,id,&replay);
    if (entry && !replay) {response.entry=entry;return true;}
    if (entry && entry->reply) vibe_send_json_owned(entry->reply,owner,V_DELIVERY_BOTH);
    else {
        /* Under pressure return an explicit failure instead of reapplying
         * an old operation against newer state. */
        cJSON *r=cJSON_CreateObject();
        cJSON_AddStringToObject(r,"event",vibe_control_event(op));cJSON_AddStringToObject(r,"id",id);
        cJSON_AddBoolToObject(r,"ok",false);cJSON_AddStringToObject(r,"error","设备忙，请稍后再试");
        send_object(r);
    }
    return false;
}
static void control_maintenance(uint64_t loop_start) {
    static uint64_t next;
    if (!controls.bytes) return;
    if (v_model.recording || update_busy(v_status.update.phase)) {
        /* Yield retained response bodies to capture and confirmed installs.
         * Their UUIDs continue to guard destructive operations. */
        for (unsigned i=0;i<V_CONTROL_SLOTS;i++) vibe_control_free(&controls,&controls.slots[i]);
    } else if (loop_start>=next) {
        /* A command may have been stamped after loop_start. Sample again
         * for expiry so unsigned age cannot wrap and retire a fresh UUID. */
        next=loop_start+1000;
        vibe_control_expire(&controls,vibe_network_generation(),(uint32_t)vibe_now());
    }
}
