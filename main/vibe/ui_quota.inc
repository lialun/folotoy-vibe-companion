/* Generic data layouts, independent of Agent names and provider endpoints. */
static unsigned quota_rows;
static lv_obj_t *quota_counter,*quota_bar,*quota_fill;

static int quota_text_width(const char *text,const lv_font_t *font,int spacing) {
    lv_point_t size;
    lv_text_get_size(&size,text,font,spacing,0,LV_COORD_MAX,LV_TEXT_FLAG_NONE);
    return size.x;
}

static const char *quota_fit(const char *source,char *out,unsigned capacity,int width,const lv_font_t *font) {
    if(quota_text_width(source,font,-1)<=width)return source;
    size_t length=strlen(source);
    while(length) {
        do {length--;} while(length && ((unsigned char)source[length]&0xc0)==0x80);
        snprintf(out,capacity,"%.*s...",(int)length,source);
        if(quota_text_width(out,font,-1)<=width)return out;
    }
    snprintf(out,capacity,"...");return out;
}

static int quota_row_y(unsigned index) {
    const int step=quota_rows==4?50:quota_rows==3?62:76;
    return (quota_rows==4?110:124)+(int)index*step;
}

/* Draw separators behind the text without allocating more LVGL objects. */
static void quota_separators(lv_event_t *event) {
    lv_obj_t *object=lv_event_get_current_target(event);
    lv_area_t parent;
    lv_obj_get_coords(object,&parent);
    lv_draw_rect_dsc_t line;
    lv_draw_rect_dsc_init(&line);
    line.bg_opa=LV_OPA_COVER;line.bg_color=lv_color_hex(EDGE);
    lv_layer_t *layer=lv_event_get_layer(event);
    for(unsigned i=1;i<quota_rows;i++) {
        const int y=parent.y1+quota_row_y(i)-HOME_TOP-2;
        const lv_area_t area={parent.x1+8,y,parent.x1+211,y};
        lv_draw_rect(layer,&line,&area);
    }
}

static void quota_create(void) {
    quota_counter=label(module_root,168,64,44,&lv_font_montserrat_14,MUTED);
    lv_obj_set_style_text_align(quota_counter,LV_TEXT_ALIGN_RIGHT,0);
    if(quota_rows==1) {
        quota_bar=box(module_root,8,240-HOME_TOP,204,4,PANEL,0);
        quota_fill=box(quota_bar,0,0,204,4,graphic_color(ACCENT),0);
    } else {
        lv_obj_add_event_cb(module_root,quota_separators,LV_EVENT_DRAW_MAIN_END,NULL);
        for(unsigned i=0;i<quota_rows;i++) {
            lv_label_set_long_mode(module_text[1+i*3],LV_LABEL_LONG_CLIP);
            lv_obj_set_style_text_align(module_text[2+i*3],LV_TEXT_ALIGN_RIGHT,0);
        }
    }
}

static void quota_line(unsigned index,int x,int y,int width,const lv_font_t *font,uint32_t color,const char *text,unsigned lines) {
    home_line(index,x,y,width,font,color,text);
    lv_obj_t *object=module_text[index];
    int height=font->line_height*(int)lines;
    if(lv_obj_get_height(object)!=height)lv_obj_set_height(object,height);
}

/* Protocol labels are printable ASCII. Use a full line first, then wrap long
 * labels at a space when both resulting lines fit, or split a long word. */
static unsigned quota_metric_title(const char *name,char *out,unsigned capacity,const lv_font_t **font) {
    *font=&small;
    snprintf(out,capacity,"%s",name);
    if(quota_text_width(name,*font,-1)<=204)return 1;
    *font=&lv_font_montserrat_14;
    if(quota_text_width(name,*font,0)<=204)return 1;
    size_t split=0,word=0,length=strlen(name);
    for(size_t i=1;i<length;i++) {
        snprintf(out,capacity,"%.*s",(int)i,name);
        if(quota_text_width(out,*font,0)>204)break;
        if(quota_text_width(name+i,*font,0)<=204) {
            split=i;
            if(name[i]==' ')word=i;
        }
    }
    if(word)split=word;
    if(!split){quota_fit(name,out,capacity,204,*font);return 1;}
    const char *tail=name+split;
    while(*tail==' ')tail++;
    snprintf(out,capacity,"%.*s\n%s",(int)split,name,tail);
    return 2;
}

static void quota_reset_short(uint64_t deadline,uint64_t now,char *out,unsigned capacity) {
    if(deadline<=now){out[0]=0;return;}
    unsigned minutes=(unsigned)((deadline-now+59999)/60000);
    if(minutes>=1440) {
        unsigned days=minutes/1440,hours=minutes%1440/60;
        if(hours)snprintf(out,capacity,"重置 %u天%u时",days,hours);
        else snprintf(out,capacity,"重置 %u天",days);
    } else if(minutes>=60) {
        if(minutes%60)snprintf(out,capacity,"重置 %u时%u分",minutes/60,minutes%60);
        else snprintf(out,capacity,"重置 %u小时",minutes/60);
    } else snprintf(out,capacity,"重置 %u分钟",minutes);
}

static void quota_metric_value(const vibe_quota_metric_t *m,char *out,unsigned capacity) {
    if(m->kind!=1) {
        char compact[24];
        snprintf(out,capacity,"%s",vibe_quota_amount(m->amount,compact,sizeof(compact)));
    } else if(m->remaining && m->remaining<10)snprintf(out,capacity,"<0.1%%");
    else if(m->remaining%100)snprintf(out,capacity,"%.1f%%",m->remaining/100.0);
    else snprintf(out,capacity,"%u%%",(unsigned)m->remaining/100);
}

static void quota_update(const vibe_quota_card_t *card,unsigned part,unsigned parts,uint64_t now) {
    char text[96],label_buffer[40],fitted[96];
    int heading_width=parts>1?156:204;
    const lv_font_t *heading_font=quota_text_width(card->name,&body,-1)>heading_width?&small:&body;
    if(lv_obj_get_style_text_font(module_heading,0)!=heading_font)lv_obj_set_style_text_font(module_heading,heading_font,0);
    if(lv_obj_get_width(module_heading)!=heading_width)lv_obj_set_width(module_heading,heading_width);
    put(module_heading,quota_fit(card->name,fitted,sizeof(fitted),heading_width,heading_font));
    show(quota_counter,parts>1);
    if(parts>1){snprintf(text,sizeof(text),"%u/%u",part,parts);put(quota_counter,text);}
    bool single=card->count==1;
    show(module_value,single);
    for(unsigned i=0;i<card->count;i++) {
        const vibe_quota_metric_t *m=&card->metrics[i];
        const char *label_text=m->kind==1?vibe_quota_label(m,label_buffer,sizeof(label_buffer)):
            !strcmp(m->currency,"CNY")?"人民币":!strcmp(m->currency,"USD")?"美元":m->currency;
        quota_metric_value(m,text,sizeof(text));
        if(single) {
            bool balance=m->kind==2;
            quota_line(0,8,112,204,&small,MUTED,balance?"账户余额":"剩余额度",1);
            quota_line(1,8,balance?212:146,204,&small,balance?MUTED:INK,label_text,1);
            const int value_y=balance?148:174;
            if(lv_obj_get_y(module_value)!=value_y-HOME_TOP)lv_obj_set_y(module_value,value_y-HOME_TOP);
            const lv_font_t *value_font=&lv_font_montserrat_48;
            if(quota_text_width(text,value_font,0)>204)value_font=&lv_font_montserrat_36;
            if(quota_text_width(text,value_font,0)>204)value_font=&lv_font_montserrat_28;
            if(lv_obj_get_style_text_font(module_value,0)!=value_font)lv_obj_set_style_text_font(module_value,value_font,0);
            text_color(module_value,INK);put(module_value,text);
            show(quota_bar,!balance);
            if(!balance) {
                unsigned width=(204U*m->remaining+5000)/10000;
                show(quota_fill,width>0);
                if(width && lv_obj_get_width(quota_fill)!=(int)width)lv_obj_set_width(quota_fill,width);
                tint(quota_fill,graphic_color(m->remaining<=1000?FOCUS_COLOR:ACCENT));
            }
            vibe_quota_reset_text(m->reset_ms,now,text,sizeof(text));
            if(text[0])quota_line(3,8,259,204,&small,MUTED,text,1);
        } else {
            const int y=quota_row_y(i);
            const lv_font_t *title_font;
            unsigned lines=quota_metric_title(label_text,fitted,sizeof(fitted),&title_font);
            quota_line(1+i*3,8,y,204,title_font,INK,fitted,lines);
            const int detail_y=y+(lines==1?21:lines*title_font->line_height);
            const lv_font_t *value_font=lines==1?&numbers20:&lv_font_montserrat_14;
            if(quota_text_width(text,value_font,0)>84)value_font=&lv_font_montserrat_14;
            uint32_t value_color=m->kind==1 && m->remaining<=1000?FOCUS_COLOR:palette==&light_palette?INK:ACCENT;
            quota_line(2+i*3,128,detail_y,84,value_font,value_color,text,1);
            quota_reset_short(m->reset_ms,now,text,sizeof(text));
            if(text[0]) {
                const int reset_y=detail_y+(value_font->line_height>small.line_height?2:0);
                quota_line(3+i*3,8,reset_y,116,&small,MUTED,text,1);
            }
        }
    }
    for(unsigned i=0;i<module_count;i++)show(module_text[i],(home_lines&(1U<<i))!=0);
}
