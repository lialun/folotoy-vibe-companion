/* A trusted sender may notify without acquiring the input session. Replies use
 * the exact ingress path; neither endpoint/lease nor readiness is changed. */
static bool notification_receive(cJSON *o,const struct sockaddr_in *from,bool ble,uint64_t now) {
    const char *type=link_string(o,"type");
    if(!type || (strcmp(type,"agent.notify") && strcmp(type,"notification.probe")))return false;
    const char *client=link_string(o,"client"),*token=link_string(o,"token"),*id=link_string(o,"id");
    char event_id[37];
    if(!vibe_connect_identity(client) || !vibe_agent_event_id(id,event_id))return true;
    const char *state="untrusted";bool allowed=false,wake=false;
    xSemaphoreTake(v_mutex,portMAX_DELAY);
    int index=vibe_trusted_index(&v_computers,client);
    bool trusted=index>=0 && vibe_trusted_matches(&v_computers,client,token);
    /* No new popup, sound, outbound ATT wait or queue storage while capture
     * owns its retained tail. Desktop retains the original event and retries
     * later, with its original expiry and ID. */
    bool busy=update_busy(v_status.update.phase) || v_model.recording || voice_streaming || v_status.provisioning || v_status.switching;
    if(busy){xSemaphoreGive(v_mutex);return true;}
    if(trusted) {
        const vibe_trusted_computer_t *computer=&v_computers.entries[index];
        state=computer->alerts_disabled?"disabled":"ready";
        if(!strcmp(type,"agent.notify") && !computer->alerts_disabled) {
            unsigned before=v_status.agent_alert.seen_next;
            allowed=vibe_agent_notification(&v_status.agent_alert,o,computer,now,(double)time(NULL));
            wake=allowed && before!=v_status.agent_alert.seen_next;
            state=allowed?"accepted":"invalid";
        } else allowed=!computer->alerts_disabled;
    }
    xSemaphoreGive(v_mutex);
    /* Do not wait for the next heartbeat to show a newly queued alert.
     * A full controller queue already guarantees a pending wake. */
    if (wake) {
        vibe_msg_t message={.type=V_MSG_AGENT_PENDING};
        (void)xQueueSend(v_queue,&message,0);
    }
    char json[160];int n=snprintf(json,sizeof(json),"{\"event\":\"%s\",\"id\":\"%s\",\"ok\":%s,\"state\":\"%s\"}",
        !strcmp(type,"agent.notify")?"agent.reply":"notification.reply",id,allowed?"true":"false",state);
    if(n>0 && (size_t)n<sizeof(json)) {
        if(ble) {if (ble_endpoint_current(from)) (void)vibe_ble_try_control(ntohs(from->sin_port)-1,json,n);}
        else {unsigned char packet[161];packet[0]=2;memcpy(packet+1,json,n);(void)sendto(udp,packet,n+1,MSG_DONTWAIT,(const struct sockaddr *)from,sizeof(*from));}
    }
    return true;
}
