#define LR_ENVIRONMENT_SET_TEXT_REQUEST (0x4A54 | RETRO_ENVIRONMENT_PRIVATE)

typedef struct lr_text_request {
    uint32_t id;
    uint32_t constraints;
    int32_t  max_length;
    int32_t  multiline;
    int32_t  length;
    const uint16_t *text;
} lr_text_request;

static void lr_text_input(void *ud, const nj_text_input_state *state)
{
    nj_lr *s = (nj_lr *)ud;
    lr_text *t = &s->text;
    size_t bytes = state->length > 0 ? (size_t)state->length * sizeof(nj_u2) : 0u;
    int fresh;

    lr_mutex_lock(&s->lock);
    if (!state->active) {
        t->id = 0;
        lr_mutex_unlock(&s->lock);
        return;
    }
    fresh = t->id == 0 || t->session != state->session;
    if (fresh || t->bytes != bytes || (bytes && memcmp(t->value, state->text, bytes))) {
        nj_u2 *value = (nj_u2 *)malloc(bytes + sizeof(nj_u2));
        if (!value) {
            lr_mutex_unlock(&s->lock);
            return;
        }
        if (bytes) memcpy(value, state->text, bytes);
        free(t->value);
        t->value = value;
        t->bytes = bytes;
        t->revision++;
    }
    if (fresh) {
        if (++t->last_id == 0) ++t->last_id;
        t->id = t->last_id;
    }
    t->session = state->session;
    t->sequence = state->sequence;
    t->constraints = state->constraints;
    t->max_length = state->max_length;
    t->multiline = state->multiline;
    lr_mutex_unlock(&s->lock);
}

static int lr_text_poll(nj_lr *s, nj_event *ev)
{
    lr_text *t = &s->text;
    int wanted;

    if (!t->reply) return 0;
    free(t->reply_read);
    t->reply_read = t->reply;
    t->reply = NULL;
    wanted = t->id != 0 && t->reply_id == t->id;
    if (!wanted) return 0;
    memset(ev, 0, sizeof *ev);
    ev->type = NJ_EV_TEXT_REPLACE;
    ev->text_session = t->session;
    ev->text_sequence = t->sequence + 1u;
    ev->text_utf16 = t->reply_read;
    ev->text_length = t->reply_length;
    ev->text_cursor = t->reply_length;
    return 1;
}

static void lr_text_send(nj_lr *s)
{
    lr_text *t = &s->text;
    lr_text_request request;
    nj_u2 *value = NULL;
    nj_u4 previous;
    int shown = 0;

    memset(&request, 0, sizeof request);
    lr_mutex_lock(&s->lock);
    if (t->id == t->sent_id && (t->id == 0 || t->revision == t->sent_revision)) {
        lr_mutex_unlock(&s->lock);
        return;
    }
    if (t->id != 0) {
        value = (nj_u2 *)malloc(t->bytes + sizeof(nj_u2));
        if (!value) {
            lr_mutex_unlock(&s->lock);
            return;
        }
        if (t->bytes) memcpy(value, t->value, t->bytes);
        request.id = t->id;
        request.constraints = t->constraints;
        request.max_length = t->max_length;
        request.multiline = t->multiline;
        request.length = (int32_t)(t->bytes / sizeof(nj_u2));
        request.text = value;
    }
    previous = t->sent_id;
    t->sent_id = t->id;
    t->sent_revision = t->revision;
    lr_mutex_unlock(&s->lock);
    if (s->environ_cb) shown = s->environ_cb(LR_ENVIRONMENT_SET_TEXT_REQUEST, &request);
    free(value);
    if (previous != request.id && previous != 0) {
        lr_log(s, RETRO_LOG_INFO, "text field %u left", (unsigned)previous);
    }
    if (previous != request.id && request.id != 0) {
        lr_log(s, RETRO_LOG_INFO, "text field %u: constraints 0x%x, up to %d characters, %s",
               (unsigned)request.id, (unsigned)request.constraints, (int)request.max_length,
               shown ? "keyboard requested" : "the frontend has no text input");
    }
}

static void lr_text_release(nj_lr *s)
{
    lr_text *t = &s->text;

    free(t->value);
    free(t->reply);
    free(t->reply_read);
    t->value = t->reply = t->reply_read = NULL;
    t->bytes = 0;
    t->id = 0;
}

RETRO_API bool nano_j2me_set_text(uint32_t id, const uint16_t *text, int32_t length)
{
    nj_lr *s = core();
    lr_text *t = &s->text;
    nj_u2 *reply;

    if (!s->loaded || id == 0 || length < 0 || (length > 0 && !text)) return false;
    reply = (nj_u2 *)malloc(((size_t)length + 1u) * sizeof(nj_u2));
    if (!reply) return false;
    if (length > 0) memcpy(reply, text, (size_t)length * sizeof(nj_u2));
    lr_mutex_lock(&s->lock);
    if (id != t->id) {
        lr_mutex_unlock(&s->lock);
        free(reply);
        lr_log(s, RETRO_LOG_INFO, "text for field %u came too late", (unsigned)id);
        return false;
    }
    free(t->reply);
    t->reply = reply;
    t->reply_length = length;
    t->reply_id = id;
    lr_mutex_unlock(&s->lock);
    return true;
}
