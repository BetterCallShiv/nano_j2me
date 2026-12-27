#define LR_RGB565(c) ((uint16_t)((((c) >> 8) & 0xF800u) | \
                                 (((c) >> 5) & 0x07E0u) | (((c) >> 3) & 0x001Fu)))
#define LR_STRIP_PAD       2
#define LR_STRIP_MARGIN    4
#define LR_STRIP_TEXT      64
#define LR_STRIP_LINGER    120u
#define LR_STRIP_BG        0xFF000000u
#define LR_STRIP_FG        0xFFE6E6E6u
#define LR_MENU_BG         0xFF242424u
#define LR_MENU_LINE       0xFF6A6A6Au
#define LR_MENU_SELECTED   0xFF505050u

static void lr_strip_text(nj_gfx *g, const nj_font *font, nj_soft_label label,
                          int x, int y, int width, int anchor)
{
    nj_u2 line[LR_STRIP_TEXT];
    int length = label.length;
    int fit;

    if (!label.text || length <= 0) return;
    if (length > LR_STRIP_TEXT) length = LR_STRIP_TEXT;
    memcpy(line, label.text, (size_t)length * sizeof line[0]);
    if (nj_font_string_width(font, line, length) > width) {
        fit = nj_font_chars_that_fit(font, line, length,
                                     width - 2 * nj_font_char_width(font, '.'));
        length = fit < 1 ? 1 : fit;
        if (length + 2 <= LR_STRIP_TEXT) {
            line[length++] = '.';
            line[length++] = '.';
        }
    }
    nj_gfx_draw_text(g, line, length, x, y, anchor | NJ_ANCHOR_TOP);
}

static nj_u4 *lr_strip_canvas(nj_lr *s, lr_strip_paint *p, int width, int height,
                              const nj_font *font)
{
    const int scale = s->hd_scale > 1 ? s->hd_scale : 1;
    const size_t size = (size_t)width * (size_t)height;

    memset(p, 0, sizeof *p);
    p->logical = (nj_u4 *)calloc(size, sizeof(nj_u4));
    p->pixels = scale > 1
        ? (nj_u4 *)calloc(size * (size_t)(scale * scale), sizeof(nj_u4))
        : p->logical;
    if (!p->logical || !p->pixels) {
        if (p->pixels != p->logical) free(p->pixels);
        free(p->logical);
        return NULL;
    }
    p->surface.pixels = (void *)p->logical;
    p->surface.width = width;
    p->surface.height = height;
    p->surface.format = NJ_PIXFMT_ARGB8888;
    p->surface.bpp = 4;
    p->surface.stride = width * 4;
    nj_gfx_init(&p->g, &p->surface);
    if (scale > 1) {
        p->target = p->surface;
        p->target.pixels = (void *)p->pixels;
        p->target.width = width * scale;
        p->target.height = height * scale;
        p->target.stride = p->target.width * 4;
        p->mirror.target = &p->target;
        p->mirror.scale = scale;
        p->g.mirror = &p->mirror;
    }
    nj_gfx_set_font(&p->g, font);
    return p->pixels;
}

static nj_u4 *lr_strip_draw(nj_lr *s, const nj_soft_keys *keys, int height)
{
    const int both = keys->left.length > 0 && keys->right.length > 0;
    const int width = both ? (s->out_w - 3 * LR_STRIP_MARGIN) / 2
                           : s->out_w - 2 * LR_STRIP_MARGIN;
    lr_strip_paint p;

    if (!lr_strip_canvas(s, &p, s->out_w, height, keys->font)) return NULL;
    nj_gfx_set_color(&p.g, LR_STRIP_BG);
    nj_gfx_fill_rect(&p.g, 0, 0, s->out_w, height);
    nj_gfx_set_color(&p.g, LR_STRIP_FG);
    lr_strip_text(&p.g, keys->font, keys->left, LR_STRIP_MARGIN, LR_STRIP_PAD,
                  width, NJ_ANCHOR_LEFT);
    lr_strip_text(&p.g, keys->font, keys->right, s->out_w - LR_STRIP_MARGIN,
                  LR_STRIP_PAD, width, NJ_ANCHOR_RIGHT);
    if (p.pixels != p.logical) free(p.logical);
    return p.pixels;
}

static nj_u4 *lr_menu_draw(nj_lr *s, const nj_soft_keys *keys, lr_soft_menu *m)
{
    lr_strip_paint p;
    int i, rows;

    memset(m, 0, sizeof *m);
    m->row = keys->font->height + 2 * LR_STRIP_PAD;
    m->count = keys->menu_count;
    m->selected = keys->menu_selected;
    rows = (s->out_h - 2 * LR_STRIP_MARGIN) / m->row;
    if (rows < 1) return NULL;
    if (rows > m->count) rows = m->count;
    m->first = m->selected < rows ? 0 : m->selected - rows + 1;
    for (i = 0; i < m->count; i++) {
        int w = nj_font_string_width(keys->font, keys->menu[i].text,
                                     keys->menu[i].length);
        if (w > m->width) m->width = w;
    }
    m->width += 4 * LR_STRIP_MARGIN;
    if (m->width < s->out_w / 3) m->width = s->out_w / 3;
    if (m->width > s->out_w - 2 * LR_STRIP_MARGIN) {
        m->width = s->out_w - 2 * LR_STRIP_MARGIN;
    }
    m->height = rows * m->row + 2;
    if (m->height > s->out_h) return NULL;
    m->x = LR_STRIP_MARGIN;
    m->y = s->out_h - m->height - (s->out_h - m->height < LR_STRIP_MARGIN
                                   ? 0 : LR_STRIP_MARGIN);
    if (!lr_strip_canvas(s, &p, m->width, m->height, keys->font)) return NULL;
    nj_gfx_set_color(&p.g, LR_MENU_LINE);
    nj_gfx_fill_rect(&p.g, 0, 0, m->width, m->height);
    nj_gfx_set_color(&p.g, LR_MENU_BG);
    nj_gfx_fill_rect(&p.g, 1, 1, m->width - 2, m->height - 2);
    for (i = 0; i < rows; i++) {
        int y = 1 + i * m->row;
        if (m->first + i == m->selected) {
            nj_gfx_set_color(&p.g, LR_MENU_SELECTED);
            nj_gfx_fill_rect(&p.g, 1, y, m->width - 2, m->row);
        }
        nj_gfx_set_color(&p.g, LR_STRIP_FG);
        lr_strip_text(&p.g, keys->font, keys->menu[m->first + i],
                      2 * LR_STRIP_MARGIN, y + LR_STRIP_PAD,
                      m->width - 4 * LR_STRIP_MARGIN, NJ_ANCHOR_LEFT);
    }
    if (p.pixels != p.logical) free(p.logical);
    return p.pixels;
}

static nj_u4 lr_label_crc(nj_soft_label label, nj_u4 crc)
{
    return nj_crc32(label.text, (nj_u4)label.length * 2u,
                    crc * 31u + (nj_u4)label.length + 1u);
}

static void lr_soft_keys(void *ud, const nj_soft_keys *keys)
{
    nj_lr *s = (nj_lr *)ud;
    lr_strip *strip = &s->strip;
    nj_u4 *pixels = NULL, *menu_pixels = NULL, *old, *old_menu;
    lr_soft_menu menu;
    nj_u4 crc = 0;
    int height = 0, i;

    memset(&menu, 0, sizeof menu);
    if (keys && keys->font) {
        if (keys->left.length > 0 || keys->right.length > 0) {
            height = keys->font->height + 2 * LR_STRIP_PAD;
            if (height > LR_STRIP_MAX) height = LR_STRIP_MAX;
        }
        crc = lr_label_crc(keys->right, lr_label_crc(keys->left, 1u));
        for (i = 0; i < keys->menu_count; i++) {
            crc = lr_label_crc(keys->menu[i], crc);
        }
        crc = crc * 31u + (nj_u4)(keys->menu_count * 64 + keys->menu_selected);
    }
    if (strip->known && strip->crc == crc && strip->height == height) return;
    if (height) {
        pixels = lr_strip_draw(s, keys, height);
        if (!pixels) return;
    }
    if (keys && keys->menu_count > 0) menu_pixels = lr_menu_draw(s, keys, &menu);
    strip->known = 1;
    strip->crc = crc;
    lr_mutex_lock(&s->lock);
    old = strip->pixels;
    old_menu = strip->menu.pixels;
    strip->pixels = pixels;
    strip->height = height;
    strip->menu = menu;
    strip->menu.pixels = menu_pixels;
    strip->fresh = 1;
    lr_mutex_unlock(&s->lock);
    free(old);
    free(old_menu);
}

static void lr_strip_take(nj_lr *s)
{
    lr_strip *strip = &s->strip;

    if (!strip->fresh) return;
    free(strip->view);
    strip->view = strip->pixels;
    strip->pixels = NULL;
    free(strip->menu_view.pixels);
    strip->menu_view = strip->menu;
    strip->menu.pixels = NULL;
    strip->view_height = strip->height;
    strip->fresh = 0;
    strip->changed = 1;
}

static void lr_strip_update(nj_lr *s)
{
    lr_strip *strip = &s->strip;

    if (strip->view) {
        strip->idle = 0;
        if (strip->shown != strip->view_height) {
            strip->shown = strip->view_height;
            strip->resized = 1;
        }
    } else if (strip->shown && ++strip->idle >= LR_STRIP_LINGER) {
        strip->shown = 0;
        strip->resized = 1;
    }
    if (strip->resized) {
        struct retro_system_av_info av;
        strip->resized = 0;
        strip->changed = 1;
        retro_get_system_av_info(&av);
        if (s->environ_cb) {
            (void)s->environ_cb(RETRO_ENVIRONMENT_SET_GEOMETRY, &av.geometry);
        }
    }
}

static void lr_menu_blit(const lr_soft_menu *m, unsigned char *frame,
                         unsigned w, unsigned scale, unsigned bytes)
{
    const size_t mw = (size_t)m->width * scale, mh = (size_t)m->height * scale;
    size_t x, y;

    for (y = 0; y < mh; y++) {
        const nj_u4 *in = m->pixels + y * mw;
        unsigned char *row = frame + (((size_t)m->y * scale + y) * w +
                                      (size_t)m->x * scale) * bytes;
        if (bytes == 4u) {
            memcpy(row, in, mw * 4u);
        } else {
            uint16_t *out = (uint16_t *)(void *)row;
            for (x = 0; x < mw; x++) out[x] = LR_RGB565(in[x]);
        }
    }
}

static void lr_send_frame(nj_lr *s, const unsigned char *frame, int fresh,
                          unsigned w, unsigned h, unsigned bytes)
{
    lr_strip *strip = &s->strip;
    const unsigned scale = s->hd_scale > 1 ? (unsigned)s->hd_scale : 1u;
    const unsigned extra = (unsigned)strip->shown * scale;
    const size_t pitch = (size_t)w * bytes;
    const size_t top = pitch * h;
    const size_t size = top + pitch * extra;
    size_t i, count = (size_t)w * extra;

    if (!extra && !strip->menu_view.pixels) {
        s->video_cb(fresh || strip->changed ? frame : NULL, w, h, pitch);
        strip->changed = 0;
        return;
    }
    if (strip->frame_size < size) {
        unsigned char *grown = (unsigned char *)realloc(strip->frame, size);
        if (!grown) {
            s->video_cb(fresh ? frame : NULL, w, h, pitch);
            return;
        }
        strip->frame = grown;
        strip->frame_size = size;
        strip->changed = 1;
    }
    if (!fresh && !strip->changed) {
        s->video_cb(NULL, w, h + extra, pitch);
        return;
    }
    memcpy(strip->frame, frame, top);
    if (strip->menu_view.pixels) {
        lr_menu_blit(&strip->menu_view, strip->frame, w, scale, bytes);
    }
    if (strip->changed) {
        if (!strip->view) {
            memset(strip->frame + top, 0, size - top);
        } else if (bytes == 4u) {
            memcpy(strip->frame + top, strip->view, size - top);
        } else {
            uint16_t *out = (uint16_t *)(void *)(strip->frame + top);
            for (i = 0; i < count; i++) {
                out[i] = LR_RGB565(strip->view[i]);
            }
        }
        strip->changed = 0;
    }
    s->video_cb(strip->frame, w, h + extra, pitch);
}

static void lr_strip_release(nj_lr *s)
{
    lr_strip *strip = &s->strip;
    const int shown = strip->shown;

    free(strip->pixels);
    free(strip->view);
    free(strip->frame);
    free(strip->menu.pixels);
    free(strip->menu_view.pixels);
    memset(strip, 0, sizeof *strip);
    strip->resized = shown != 0;
}

static void lr_menu_press(nj_lr *s, int key)
{
    (void)lr_push_event(s, NJ_EV_KEY_DOWN, (nj_u1)key, 0, 0);
    (void)lr_push_event(s, NJ_EV_KEY_UP, (nj_u1)key, 0, 0);
}

static int lr_menu_touch(nj_lr *s, int px, int py)
{
    lr_soft_menu *m = &s->strip.menu_view;
    const int x = (int)(((long)(px + 0x8000) * s->out_w) >> 16) - m->x;
    const int y = (int)(((long)(py + 0x8000) *
                         (s->out_h + s->strip.shown)) >> 16) - m->y - 1;
    int item, step, key = NJ_KEY_SOFT_RIGHT;

    if (m->tapped) return LR_POINTER_IGNORED;
    m->tapped = 1;
    if (x >= 0 && x < m->width && y >= 0 && y < m->height - 2) {
        item = m->first + y / m->row;
        for (step = item - m->selected; step != 0; step += step < 0 ? 1 : -1) {
            lr_menu_press(s, step < 0 ? NJ_KEY_UP : NJ_KEY_DOWN);
        }
        key = NJ_KEY_FIRE;
    }
    lr_menu_press(s, key);
    return LR_POINTER_IGNORED;
}
