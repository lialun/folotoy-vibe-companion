static lv_obj_t *update_card,*update_detail,*update_hint,*update_bar,*update_fill,*update_action;
static void create_update(void) {
    update_card=box(page,10,78,200,98,PANEL,10);
    update_detail=label(update_card,12,10,180,&small,MUTED);
    lv_obj_set_parent(page_value,update_card);
    lv_obj_set_pos(page_value,12,37);
    lv_obj_set_width(page_value,176);
    update_bar=box(update_card,12,81,176,5,EDGE,2);
    update_fill=box(update_bar,0,0,1,5,ACCENT,2);
    update_hint=label(page,12,190,202,&small,MUTED);
    update_action=label(page,12,235,200,&body,ACCENT);
}
static const char *update_failure_hint(vibe_update_error_t error) {
    switch (error) {
    case UPDATE_OFFLINE: return "Wi-Fi 已断开";
    case UPDATE_CLOCK: return "等待系统时间同步";
    case UPDATE_BLE: return "蓝牙暂停失败";
    case UPDATE_MEMORY: return "内存不足，请重试";
    case UPDATE_LAYOUT: return "分区不符，需 USB 更新";
    case UPDATE_CONNECT: return "安全连接失败";
    case UPDATE_DNS: return "DNS 连接失败";
    case UPDATE_RELAY_LOST: return "请连接电脑后重试";
    case UPDATE_RELAY_FETCH: return "电脑下载失败，请重试";
    case UPDATE_RELAY_STALE: return "请重新检查更新";
    case UPDATE_HTTP: return "下载服务异常";
    case UPDATE_SIZE: return "文件大小不符";
    case UPDATE_TIMEOUT: return "下载超时，请重试";
    case UPDATE_SHORT: return "下载中断，请重试";
    case UPDATE_RANGE: return "续传位置不符";
    case UPDATE_VERSION_MISMATCH: return "固件版本不符";
    case UPDATE_FLASH: return "写入失败，请重试";
    case UPDATE_HASH: return "文件校验失败";
    case UPDATE_SIGNATURE: return "固件或签名无效";
    case UPDATE_SELECTOR: return "启动分区切换失败";
    case UPDATE_BATTERY: return "请检查电量";
    default: return "设备忙，请稍后重试";
    }
}
static void render_update(const vibe_model_t *m,const vibe_status_t *s) {
    const vibe_update_view_t *u=&s->update;
    bool busy=update_busy(u->phase), checking=u->phase==UPDATE_CHECKING;
    bool confirm=u->phase==UPDATE_CONFIRM;
    bool offered=u->latest[0]!=0 && !checking && u->phase!=UPDATE_CHECK_FAILED;
    const char *state=offered?"发现新版本":"等待检查";
    const char *hint="每 12 小时自动检查",*action="";
    char line[48],reason[64];
    put(page_title,"系统更新");
    snprintf(line,sizeof(line),"当前版本  v%s",u->current);
    put(page_subtitle,line);
    if (busy) {
        state=u->phase==UPDATE_REBOOT?"即将重启":"正在安装";
        hint=u->relay?"请保持电脑连接":"请保持开机";
        if (u->relay && !u->percent && u->phase==UPDATE_INSTALLING) state="正在获取固件";
        if (u->phase==UPDATE_INSTALLING && u->retries) {
            snprintf(reason,sizeof(reason),"网络重连 %u · 请保持开机",u->retries);
            hint=reason;
        }
        snprintf(line,sizeof(line),"%u%%",u->percent);
    } else {
        if (checking) state="正在检查";
        else if (confirm) state="确认安装？";
        else if (u->phase==UPDATE_INCOMPATIBLE) state="需要 USB 更新";
        else if (u->phase==UPDATE_CURRENT) state="已是最新版本";
        else if (u->phase==UPDATE_CHECK_FAILED) state="检查失败";
        else if (u->phase==UPDATE_FAILED) {
            snprintf(reason,sizeof(reason),"更新失败 · %u%%",u->percent);
            state=reason;
        }
        else if (u->phase==UPDATE_ROLLBACK) state="已回退上个版本";
        if (checking) hint="等待 Mac 返回结果";
        else if (u->phase==UPDATE_CHECK_FAILED) hint="请连接 Mac 后重试";
        else if (!offered) hint="上键让 Mac 检查更新";
        else if (u->relay && !s->peer) hint="请先连接电脑";
        else if (!u->relay && !s->wifi) hint="请先连接 Wi-Fi";
        else if (m->radio_requested) hint="请先退出收音机";
        else if (m->timer==V_TIMER_RUNNING && offered) hint="请先暂停专注";
        else if (!checking && offered) {
            if (!update_power_ok(s->battery)) hint=s->battery<0?"电量不可用":"电量需超过 50%";
            else {
                hint=confirm?"安装后自动重启":"电量需超过 50%";
                action=confirm?"再次按下确认":"安装更新";
            }
        }
        if (u->phase==UPDATE_FAILED) {
            hint=update_failure_hint(u->error);
            if (*action && !confirm) action="重新安装";
        }
        if (u->phase==UPDATE_LOW) hint=update_power_ok(s->battery)?"电量已恢复，请重试":
            s->battery<0?"电量不可用":"电量需超过 50%";
        snprintf(line,sizeof(line),"v%s",offered?u->latest:u->current);
    }
    put(update_detail,state);put(page_value,line);put(update_hint,hint);put(update_action,action);
    text_color(update_action,confirm?FOCUS_COLOR:ACCENT);
    show(update_bar,busy);
    if (busy) {
        int width=u->percent*176/100;
        if (width<1) width=1;
        if (lv_obj_get_width(update_fill)!=width) lv_obj_set_width(update_fill,width);
    }
    put(page_keys[0],busy||checking?"":"检\n查");
    put(page_keys[1],busy?"":confirm?"取\n消":"返\n回");
    put(page_keys[2],!*action?"":confirm?"确\n认":"安\n装");
    show(page_back,!busy);
    for (int i=0;i<3;i++) show(page_marks[i],!busy && (i==0?!checking:i==1 || *action));
}
