//
//  sound.c
//  CoreApps
//
//  PulseAudio's client library on its own thread. The whole of what's
//  there is read again each time the server says something changed, and
//  handed over at once, so no part is ever older than another. When the
//  server goes, a new connection waits for the next one.
//

#include "CSound.h"

#if defined(__linux__) && __has_include(<pulse/pulseaudio.h>)

#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <pulse/pulseaudio.h>
#include <pulse/ext-stream-restore.h>

/// A device as it's kept between readings, to change one part of it.
struct device {
    CSNDevice shown;
    pa_cvolume levels;
    pa_channel_map channels;
    /// The library's own strings.
    const char *channel_titles[PA_CHANNELS_MAX];
    uint32_t card_index;
};

struct devices {
    struct device *items;
    uint32_t count;
};

struct snapshot {
    char *default_output;
    char *default_input;
    struct devices outputs;
    struct devices inputs;
    CSNStream *streams;
    uint32_t stream_count;
    bool has_alerts;
    double alerts_volume;
    bool alerts_muted;
};

struct CSNClient {
    CSNCallbacks callbacks;
    pa_threaded_mainloop *loop;
    pa_context *context;
    pa_time_event *reconnect;
    /// What was read last, and what's being read.
    struct snapshot current;
    struct snapshot next;
    bool reading;
    /// Something changed while reading, so it's read again after.
    bool stale;
    /// The input metered, and the one asked for.
    pa_stream *meter;
    char *metered;
};

static const pa_usec_t reconnect_delay = 1000 * 1000;

/// The name alerts' volume is kept under, as GNOME and others keep it.
static const char *alerts_role = "sink-input-by-media-role:event";

static const char *app_id = "org.pureswift.settings";

static char *copy(const char *string) {
    return strdup(string ? string : "");
}

// MARK: What was read

static void free_choices(const CSNChoice *choices, uint32_t count) {
    for (uint32_t i = 0; i < count; i++) {
        free((char *)choices[i].name);
        free((char *)choices[i].title);
    }
    free((CSNChoice *)choices);
}

static void free_devices(struct devices *devices) {
    for (uint32_t i = 0; i < devices->count; i++) {
        CSNDevice *shown = &devices->items[i].shown;
        free((char *)shown->name);
        free((char *)shown->title);
        free((char *)shown->icon);
        free((char *)shown->port);
        free((char *)shown->card);
        free((char *)shown->profile);
        free_choices(shown->ports, shown->port_count);
        free_choices(shown->profiles, shown->profile_count);
    }
    free(devices->items);
}

static void free_snapshot(struct snapshot *snapshot) {
    free(snapshot->default_output);
    free(snapshot->default_input);
    free_devices(&snapshot->outputs);
    free_devices(&snapshot->inputs);
    for (uint32_t i = 0; i < snapshot->stream_count; i++) {
        free((char *)snapshot->streams[i].app_name);
        free((char *)snapshot->streams[i].app_id);
        free((char *)snapshot->streams[i].icon);
    }
    free(snapshot->streams);
    memset(snapshot, 0, sizeof(*snapshot));
}

static struct device *find_device(struct devices *devices, const char *name) {
    for (uint32_t i = 0; name && i < devices->count; i++) {
        if (strcmp(devices->items[i].shown.name, name) == 0) {
            return &devices->items[i];
        }
    }
    return NULL;
}

static void report(CSNClient *client, bool available) {
    if (!client->callbacks.changed) {
        return;
    }
    struct snapshot *snapshot = &client->current;
    // The devices handed over are only their shown part.
    CSNDevice *outputs = calloc(snapshot->outputs.count + 1, sizeof(*outputs));
    CSNDevice *inputs = calloc(snapshot->inputs.count + 1, sizeof(*inputs));
    for (uint32_t i = 0; i < snapshot->outputs.count; i++) {
        outputs[i] = snapshot->outputs.items[i].shown;
        outputs[i].channels = snapshot->outputs.items[i].channel_titles;
    }
    for (uint32_t i = 0; i < snapshot->inputs.count; i++) {
        inputs[i] = snapshot->inputs.items[i].shown;
        inputs[i].channels = snapshot->inputs.items[i].channel_titles;
    }
    CSNState state = {
        .available = available,
        .default_output = snapshot->default_output ? snapshot->default_output : "",
        .default_input = snapshot->default_input ? snapshot->default_input : "",
        .outputs = outputs,
        .output_count = snapshot->outputs.count,
        .inputs = inputs,
        .input_count = snapshot->inputs.count,
        .streams = snapshot->streams,
        .stream_count = snapshot->stream_count,
        .has_alerts = snapshot->has_alerts,
        .alerts_volume = snapshot->alerts_volume,
        .alerts_muted = snapshot->alerts_muted,
    };
    client->callbacks.changed(client->callbacks.context, &state);
    free(outputs);
    free(inputs);
}

// MARK: Reading

static void read_all(CSNClient *client);
static void restart_meter(CSNClient *client);

/// Goes on to the next reading, or with none, gives up on this round.
static void started(CSNClient *client, pa_operation *operation) {
    if (operation) {
        pa_operation_unref(operation);
    } else {
        client->reading = false;
        free_snapshot(&client->next);
    }
}

static void finish_reading(CSNClient *client) {
    client->reading = false;
    free_snapshot(&client->current);
    client->current = client->next;
    memset(&client->next, 0, sizeof(client->next));
    report(client, true);
    if (client->metered && !client->meter) {
        restart_meter(client);
    }
    if (client->stale) {
        read_all(client);
    }
}

static void alerts_read(pa_context *context, const pa_ext_stream_restore_info *info, int end, void *data) {
    CSNClient *client = data;
    if (end != 0 || !info) {
        // Nothing kept yet is as loud as can be.
        if (end > 0) {
            if (!client->next.has_alerts) {
                client->next.has_alerts = true;
                client->next.alerts_volume = 1;
            }
        }
        finish_reading(client);
        return;
    }
    if (strcmp(info->name, alerts_role) == 0) {
        client->next.has_alerts = true;
        client->next.alerts_volume = info->volume.channels > 0 ? (double)pa_cvolume_max(&info->volume) / PA_VOLUME_NORM : 1;
        client->next.alerts_muted = info->mute != 0;
    }
}

static void stream_read(pa_context *context, const pa_sink_input_info *info, int end, void *data) {
    CSNClient *client = data;
    if (end != 0 || !info) {
        pa_operation *operation = pa_ext_stream_restore_read(context, alerts_read, client);
        if (operation) {
            pa_operation_unref(operation);
        } else {
            finish_reading(client);
        }
        return;
    }
    const char *role = pa_proplist_gets(info->proplist, PA_PROP_MEDIA_ROLE);
    const char *id = pa_proplist_gets(info->proplist, PA_PROP_APPLICATION_ID);
    // Alerts have their own volume, the server's own streams are no app's,
    // and neither is this one's test.
    if ((role && strcmp(role, "event") == 0) || info->client == PA_INVALID_INDEX || (id && strcmp(id, app_id) == 0)) {
        return;
    }
    const char *name = pa_proplist_gets(info->proplist, PA_PROP_APPLICATION_NAME);
    if (!name) {
        name = pa_proplist_gets(info->proplist, PA_PROP_APPLICATION_PROCESS_BINARY);
    }
    struct snapshot *next = &client->next;
    CSNStream *streams = realloc(next->streams, (next->stream_count + 1) * sizeof(*streams));
    if (!streams) {
        return;
    }
    next->streams = streams;
    streams[next->stream_count++] = (CSNStream){
        .index = info->index,
        .app_name = copy(name ? name : info->name),
        .app_id = copy(id),
        .icon = copy(pa_proplist_gets(info->proplist, PA_PROP_APPLICATION_ICON_NAME)),
        .volume = info->has_volume ? (double)pa_cvolume_max(&info->volume) / PA_VOLUME_NORM : 1,
        .muted = info->mute != 0,
    };
}

static void attach_card(struct devices *devices, const pa_card_info *info) {
    for (uint32_t i = 0; i < devices->count; i++) {
        struct device *device = &devices->items[i];
        if (device->card_index != info->index || device->shown.card[0]) {
            continue;
        }
        free((char *)device->shown.card);
        device->shown.card = copy(info->name);
        free((char *)device->shown.profile);
        device->shown.profile = copy(info->active_profile2 ? info->active_profile2->name : NULL);
        CSNChoice *profiles = calloc(info->n_profiles + 1, sizeof(*profiles));
        for (uint32_t j = 0; j < info->n_profiles; j++) {
            profiles[j].name = copy(info->profiles2[j]->name);
            profiles[j].title = copy(info->profiles2[j]->description);
            profiles[j].available = info->profiles2[j]->available != 0;
        }
        device->shown.profiles = profiles;
        device->shown.profile_count = info->n_profiles;
    }
}

static void card_read(pa_context *context, const pa_card_info *info, int end, void *data) {
    CSNClient *client = data;
    if (end != 0 || !info) {
        started(client, pa_context_get_sink_input_info_list(context, stream_read, client));
        return;
    }
    attach_card(&client->next.outputs, info);
    attach_card(&client->next.inputs, info);
}

/// Adds a device with what an output and an input have alike.
static struct device *add_device(struct devices *devices, uint32_t index, const char *name, const char *title,
                                 const pa_cvolume *volume, const pa_channel_map *map, bool muted, uint32_t card,
                                 pa_proplist *properties) {
    struct device *items = realloc(devices->items, (devices->count + 1) * sizeof(*items));
    if (!items) {
        return NULL;
    }
    devices->items = items;
    struct device *device = &items[devices->count++];
    memset(device, 0, sizeof(*device));
    device->levels = *volume;
    device->channels = *map;
    device->card_index = card;
    CSNDevice *shown = &device->shown;
    shown->index = index;
    shown->name = copy(name);
    shown->title = copy(title);
    shown->icon = copy(pa_proplist_gets(properties, PA_PROP_DEVICE_ICON_NAME));
    shown->volume = (double)pa_cvolume_max(volume) / PA_VOLUME_NORM;
    shown->muted = muted;
    for (uint8_t i = 0; i < map->channels; i++) {
        device->channel_titles[i] = pa_channel_position_to_pretty_string(map->map[i]);
    }
    shown->channel_count = map->channels;
    shown->can_balance = pa_channel_map_can_balance(map) != 0;
    shown->can_fade = pa_channel_map_can_fade(map) != 0;
    shown->has_subwoofer = pa_channel_map_can_lfe_balance(map) != 0;
    shown->balance = shown->can_balance ? pa_cvolume_get_balance(volume, map) : 0;
    shown->fade = shown->can_fade ? pa_cvolume_get_fade(volume, map) : 0;
    shown->subwoofer = shown->has_subwoofer ? pa_cvolume_get_lfe_balance(volume, map) : 0;
    shown->card = copy(NULL);
    shown->profile = copy(NULL);
    return device;
}

static void source_read(pa_context *context, const pa_source_info *info, int end, void *data) {
    CSNClient *client = data;
    if (end != 0 || !info) {
        started(client, pa_context_get_card_info_list(context, card_read, client));
        return;
    }
    // What an output plays isn't an input.
    if (info->monitor_of_sink != PA_INVALID_INDEX) {
        return;
    }
    struct device *device = add_device(&client->next.inputs, info->index, info->name, info->description, &info->volume,
                                       &info->channel_map, info->mute != 0, info->card, info->proplist);
    if (!device) {
        return;
    }
    CSNChoice *ports = calloc(info->n_ports + 1, sizeof(*ports));
    for (uint32_t i = 0; i < info->n_ports; i++) {
        ports[i].name = copy(info->ports[i]->name);
        ports[i].title = copy(info->ports[i]->description);
        ports[i].available = info->ports[i]->available != PA_PORT_AVAILABLE_NO;
    }
    device->shown.ports = ports;
    device->shown.port_count = info->n_ports;
    device->shown.port = copy(info->active_port ? info->active_port->name : NULL);
}

static void sink_read(pa_context *context, const pa_sink_info *info, int end, void *data) {
    CSNClient *client = data;
    if (end != 0 || !info) {
        started(client, pa_context_get_source_info_list(context, source_read, client));
        return;
    }
    struct device *device = add_device(&client->next.outputs, info->index, info->name, info->description, &info->volume,
                                       &info->channel_map, info->mute != 0, info->card, info->proplist);
    if (!device) {
        return;
    }
    CSNChoice *ports = calloc(info->n_ports + 1, sizeof(*ports));
    for (uint32_t i = 0; i < info->n_ports; i++) {
        ports[i].name = copy(info->ports[i]->name);
        ports[i].title = copy(info->ports[i]->description);
        ports[i].available = info->ports[i]->available != PA_PORT_AVAILABLE_NO;
    }
    device->shown.ports = ports;
    device->shown.port_count = info->n_ports;
    device->shown.port = copy(info->active_port ? info->active_port->name : NULL);
}

static void server_read(pa_context *context, const pa_server_info *info, void *data) {
    CSNClient *client = data;
    if (!info) {
        client->reading = false;
        return;
    }
    client->next.default_output = copy(info->default_sink_name);
    client->next.default_input = copy(info->default_source_name);
    started(client, pa_context_get_sink_info_list(context, sink_read, client));
}

static void read_all(CSNClient *client) {
    if (client->reading) {
        client->stale = true;
        return;
    }
    client->stale = false;
    client->reading = true;
    free_snapshot(&client->next);
    started(client, pa_context_get_server_info(client->context, server_read, client));
}

static void server_changed(pa_context *context, pa_subscription_event_type_t type, uint32_t index, void *data) {
    read_all(data);
}

static void alerts_changed(pa_context *context, void *data) {
    read_all(data);
}

// MARK: The connection

static void context_state(pa_context *context, void *data);

static void drop_meter(CSNClient *client) {
    if (client->meter) {
        pa_stream_set_read_callback(client->meter, NULL, NULL);
        pa_stream_set_state_callback(client->meter, NULL, NULL);
        pa_stream_disconnect(client->meter);
        pa_stream_unref(client->meter);
        client->meter = NULL;
    }
}

static void drop_context(CSNClient *client) {
    drop_meter(client);
    if (client->context) {
        pa_context_set_state_callback(client->context, NULL, NULL);
        pa_context_set_subscribe_callback(client->context, NULL, NULL);
        pa_ext_stream_restore_set_subscribe_cb(client->context, NULL, NULL);
        pa_context_disconnect(client->context);
        pa_context_unref(client->context);
        client->context = NULL;
    }
    client->reading = false;
    free_snapshot(&client->next);
}

static bool connect_context(CSNClient *client) {
    pa_proplist *properties = pa_proplist_new();
    pa_proplist_sets(properties, PA_PROP_APPLICATION_NAME, "Settings");
    pa_proplist_sets(properties, PA_PROP_APPLICATION_ID, app_id);
    client->context = pa_context_new_with_proplist(pa_threaded_mainloop_get_api(client->loop), NULL, properties);
    pa_proplist_free(properties);
    if (!client->context) {
        return false;
    }
    pa_context_set_state_callback(client->context, context_state, client);
    return pa_context_connect(client->context, NULL, PA_CONTEXT_NOFAIL | PA_CONTEXT_NOAUTOSPAWN, NULL) >= 0;
}

static void reconnect_later(CSNClient *client);

static void reconnect(pa_mainloop_api *api, pa_time_event *event, const struct timeval *time, void *data) {
    CSNClient *client = data;
    api->time_free(event);
    client->reconnect = NULL;
    drop_context(client);
    if (!connect_context(client)) {
        reconnect_later(client);
    }
}

static void reconnect_later(CSNClient *client) {
    if (client->reconnect) {
        return;
    }
    pa_mainloop_api *api = pa_threaded_mainloop_get_api(client->loop);
    struct timeval when;
    pa_timeval_add(pa_gettimeofday(&when), reconnect_delay);
    client->reconnect = api->time_new(api, &when, reconnect, client);
}

static void finished(pa_operation *operation) {
    if (operation) {
        pa_operation_unref(operation);
    }
}

static void context_state(pa_context *context, void *data) {
    CSNClient *client = data;
    switch (pa_context_get_state(context)) {
    case PA_CONTEXT_READY:
        pa_context_set_subscribe_callback(context, server_changed, client);
        finished(pa_context_subscribe(context,
                                      PA_SUBSCRIPTION_MASK_SINK | PA_SUBSCRIPTION_MASK_SOURCE | PA_SUBSCRIPTION_MASK_SERVER |
                                          PA_SUBSCRIPTION_MASK_CARD | PA_SUBSCRIPTION_MASK_SINK_INPUT,
                                      NULL, NULL));
        pa_ext_stream_restore_set_subscribe_cb(context, alerts_changed, client);
        finished(pa_ext_stream_restore_subscribe(context, 1, NULL, NULL));
        read_all(client);
        break;
    case PA_CONTEXT_FAILED:
    case PA_CONTEXT_TERMINATED:
        free_snapshot(&client->current);
        report(client, false);
        // Not from inside the connection's own callback.
        reconnect_later(client);
        break;
    default:
        break;
    }
}

CSNClient *csn_client_connect(CSNCallbacks callbacks) {
    CSNClient *client = calloc(1, sizeof(*client));
    if (!client) {
        return NULL;
    }
    client->callbacks = callbacks;
    client->loop = pa_threaded_mainloop_new();
    if (!client->loop) {
        free(client);
        return NULL;
    }
    if (!connect_context(client) || pa_threaded_mainloop_start(client->loop) < 0) {
        client->callbacks.changed = NULL;
        drop_context(client);
        pa_threaded_mainloop_free(client->loop);
        free(client);
        return NULL;
    }
    return client;
}

void csn_client_disconnect(CSNClient *client) {
    if (!client) {
        return;
    }
    pa_threaded_mainloop_lock(client->loop);
    client->callbacks.changed = NULL;
    client->callbacks.level = NULL;
    if (client->reconnect) {
        pa_threaded_mainloop_get_api(client->loop)->time_free(client->reconnect);
        client->reconnect = NULL;
    }
    drop_context(client);
    pa_threaded_mainloop_unlock(client->loop);
    pa_threaded_mainloop_stop(client->loop);
    pa_threaded_mainloop_free(client->loop);
    free_snapshot(&client->current);
    free(client->metered);
    free(client);
}

// MARK: Changing

/// Holds the client's thread for a change. Returns false with no server.
static bool begin(CSNClient *client) {
    if (!client) {
        return false;
    }
    pa_threaded_mainloop_lock(client->loop);
    if (client->context && pa_context_get_state(client->context) == PA_CONTEXT_READY) {
        return true;
    }
    pa_threaded_mainloop_unlock(client->loop);
    return false;
}

static void end(CSNClient *client, pa_operation *operation) {
    finished(operation);
    pa_threaded_mainloop_unlock(client->loop);
}

void csn_set_default(CSNClient *client, bool input, const char *name) {
    if (begin(client)) {
        end(client, input ? pa_context_set_default_source(client->context, name, NULL, NULL)
                          : pa_context_set_default_sink(client->context, name, NULL, NULL));
    }
}

void csn_set_port(CSNClient *client, bool input, const char *name, const char *port) {
    if (begin(client)) {
        end(client, input ? pa_context_set_source_port_by_name(client->context, name, port, NULL, NULL)
                          : pa_context_set_sink_port_by_name(client->context, name, port, NULL, NULL));
    }
}

void csn_set_profile(CSNClient *client, const char *card, const char *profile) {
    if (begin(client)) {
        end(client, pa_context_set_card_profile_by_name(client->context, card, profile, NULL, NULL));
    }
}

static pa_volume_t level(double volume) {
    return (pa_volume_t)(fmin(fmax(volume, 0), 1.5) * PA_VOLUME_NORM + 0.5);
}

void csn_set_volume(CSNClient *client, bool input, const char *name, double volume) {
    if (!begin(client)) {
        return;
    }
    pa_operation *operation = NULL;
    struct device *device = find_device(input ? &client->current.inputs : &client->current.outputs, name);
    if (device) {
        pa_cvolume levels = device->levels;
        // Silence has no balance to scale back up from, so the one it had
        // is put back.
        double balance = device->shown.balance, fade = device->shown.fade;
        if (pa_cvolume_max(&levels) == PA_VOLUME_MUTED) {
            pa_cvolume_set(&levels, levels.channels, level(volume));
            if (device->shown.can_balance) {
                pa_cvolume_set_balance(&levels, &device->channels, (float)balance);
            }
            if (device->shown.can_fade) {
                pa_cvolume_set_fade(&levels, &device->channels, (float)fade);
            }
        } else {
            pa_cvolume_scale(&levels, level(volume));
        }
        // A slider sends the next before the server tells of this one.
        if (pa_cvolume_max(&levels) != PA_VOLUME_MUTED) {
            device->levels = levels;
        }
        operation = input ? pa_context_set_source_volume_by_name(client->context, name, &levels, NULL, NULL)
                          : pa_context_set_sink_volume_by_name(client->context, name, &levels, NULL, NULL);
    }
    end(client, operation);
}

void csn_set_muted(CSNClient *client, bool input, const char *name, bool muted) {
    if (begin(client)) {
        end(client, input ? pa_context_set_source_mute_by_name(client->context, name, muted, NULL, NULL)
                          : pa_context_set_sink_mute_by_name(client->context, name, muted, NULL, NULL));
    }
}

typedef pa_cvolume *(*set_part)(pa_cvolume *, const pa_channel_map *, float);

static void set_output_part(CSNClient *client, const char *name, set_part set, double value) {
    if (!begin(client)) {
        return;
    }
    pa_operation *operation = NULL;
    struct device *device = find_device(&client->current.outputs, name);
    if (device && set(&device->levels, &device->channels, (float)fmin(fmax(value, -1), 1))) {
        operation = pa_context_set_sink_volume_by_name(client->context, name, &device->levels, NULL, NULL);
    }
    end(client, operation);
}

void csn_set_balance(CSNClient *client, const char *name, double balance) {
    set_output_part(client, name, pa_cvolume_set_balance, balance);
}

void csn_set_fade(CSNClient *client, const char *name, double fade) {
    set_output_part(client, name, pa_cvolume_set_fade, fade);
}

void csn_set_subwoofer(CSNClient *client, const char *name, double value) {
    set_output_part(client, name, pa_cvolume_set_lfe_balance, value);
}

/// Sets a stream's channels once it's known how many it has.
struct stream_change {
    double volume;
};

static void stream_found(pa_context *context, const pa_sink_input_info *info, int end, void *data) {
    struct stream_change *change = data;
    if (end != 0 || !info) {
        free(change);
        return;
    }
    if (!info->has_volume || !info->volume_writable) {
        return;
    }
    pa_cvolume levels = info->volume;
    if (pa_cvolume_max(&levels) == PA_VOLUME_MUTED) {
        pa_cvolume_set(&levels, levels.channels, level(change->volume));
    } else {
        pa_cvolume_scale(&levels, level(change->volume));
    }
    finished(pa_context_set_sink_input_volume(context, info->index, &levels, NULL, NULL));
}

void csn_set_stream_volume(CSNClient *client, uint32_t index, double volume) {
    if (!begin(client)) {
        return;
    }
    struct stream_change *change = malloc(sizeof(*change));
    pa_operation *operation = NULL;
    if (change) {
        change->volume = volume;
        operation = pa_context_get_sink_input_info(client->context, index, stream_found, change);
        if (!operation) {
            free(change);
        }
    }
    end(client, operation);
}

void csn_set_stream_muted(CSNClient *client, uint32_t index, bool muted) {
    if (begin(client)) {
        end(client, pa_context_set_sink_input_mute(client->context, index, muted, NULL, NULL));
    }
}

void csn_set_alerts(CSNClient *client, double volume, bool muted) {
    if (!begin(client)) {
        return;
    }
    pa_ext_stream_restore_info info = { .name = alerts_role, .mute = muted };
    info.channel_map.channels = 1;
    info.channel_map.map[0] = PA_CHANNEL_POSITION_MONO;
    pa_cvolume_set(&info.volume, 1, level(volume));
    end(client, pa_ext_stream_restore_write(client->context, PA_UPDATE_REPLACE, &info, 1, 1, NULL, NULL));
}

// MARK: Testing

struct test {
    uint32_t channel;
    uint32_t position;
    bool ended;
};

#define TEST_RATE 44100
#define TEST_LENGTH (TEST_RATE * 7 / 10)

static void test_over(pa_stream *stream, int success, void *data) {
    pa_stream_disconnect(stream);
}

static void test_write(pa_stream *stream, size_t size, void *data) {
    struct test *test = data;
    const pa_sample_spec *format = pa_stream_get_sample_spec(stream);
    void *buffer;
    if (test->ended || pa_stream_begin_write(stream, &buffer, &size) < 0 || !buffer) {
        return;
    }
    size_t frames = size / pa_frame_size(format);
    if (frames > TEST_LENGTH - test->position) {
        frames = TEST_LENGTH - test->position;
    }
    float *samples = buffer;
    for (size_t i = 0; i < frames; i++, test->position++) {
        double time = (double)test->position / TEST_RATE;
        // A bell: two tones that fade, the second a fifth above.
        double value = 0.35 * exp(-5 * time) * (sin(2 * M_PI * 660 * time) + 0.5 * sin(2 * M_PI * 990 * time));
        for (uint32_t channel = 0; channel < format->channels; channel++) {
            *samples++ = channel == test->channel ? (float)value : 0;
        }
    }
    pa_stream_write(stream, buffer, frames * pa_frame_size(format), NULL, 0, PA_SEEK_RELATIVE);
    if (test->position >= TEST_LENGTH) {
        test->ended = true;
        finished(pa_stream_drain(stream, test_over, test));
    }
}

static void test_state(pa_stream *stream, void *data) {
    pa_stream_state_t state = pa_stream_get_state(stream);
    if (state == PA_STREAM_TERMINATED || state == PA_STREAM_FAILED) {
        pa_stream_set_state_callback(stream, NULL, NULL);
        pa_stream_set_write_callback(stream, NULL, NULL);
        free(data);
        pa_stream_unref(stream);
    }
}

void csn_test(CSNClient *client, const char *name, uint32_t channel) {
    if (!begin(client)) {
        return;
    }
    struct device *device = find_device(&client->current.outputs, name);
    if (device && channel < device->channels.channels) {
        pa_sample_spec format = { .format = PA_SAMPLE_FLOAT32NE, .rate = TEST_RATE, .channels = device->channels.channels };
        pa_stream *stream = pa_stream_new(client->context, "Test", &format, &device->channels);
        struct test *test = calloc(1, sizeof(*test));
        if (stream && test) {
            test->channel = channel;
            pa_stream_set_state_callback(stream, test_state, test);
            pa_stream_set_write_callback(stream, test_write, test);
            if (pa_stream_connect_playback(stream, name, NULL, PA_STREAM_NO_REMIX_CHANNELS, NULL, NULL) < 0) {
                pa_stream_set_state_callback(stream, NULL, NULL);
                pa_stream_unref(stream);
                free(test);
            }
        } else {
            free(test);
            if (stream) {
                pa_stream_unref(stream);
            }
        }
    }
    end(client, NULL);
}

// MARK: The input's level

static void meter_read(pa_stream *stream, size_t size, void *data) {
    CSNClient *client = data;
    const void *buffer;
    while (pa_stream_readable_size(stream) > 0) {
        if (pa_stream_peek(stream, &buffer, &size) < 0 || size == 0) {
            return;
        }
        if (buffer && size >= sizeof(float) && client->callbacks.level) {
            // The server sends the loudest of each stretch.
            float peak = ((const float *)buffer)[size / sizeof(float) - 1];
            client->callbacks.level(client->callbacks.context, fmin(fabs(peak), 1));
        }
        pa_stream_drop(stream);
    }
}

static void restart_meter(CSNClient *client) {
    drop_meter(client);
    if (!client->metered || !find_device(&client->current.inputs, client->metered)) {
        return;
    }
    pa_sample_spec format = { .format = PA_SAMPLE_FLOAT32NE, .rate = 25, .channels = 1 };
    pa_stream *stream = pa_stream_new(client->context, "Level", &format, NULL);
    if (!stream) {
        return;
    }
    pa_buffer_attr buffer = { .maxlength = (uint32_t)-1, .fragsize = sizeof(float) };
    pa_stream_set_read_callback(stream, meter_read, client);
    if (pa_stream_connect_record(stream, client->metered, &buffer,
                                 PA_STREAM_PEAK_DETECT | PA_STREAM_ADJUST_LATENCY | PA_STREAM_DONT_MOVE) < 0) {
        pa_stream_unref(stream);
        return;
    }
    client->meter = stream;
}

void csn_meter(CSNClient *client, const char *name) {
    if (!client) {
        return;
    }
    pa_threaded_mainloop_lock(client->loop);
    bool same = client->metered && name && strcmp(client->metered, name) == 0;
    if (!same) {
        free(client->metered);
        client->metered = name ? strdup(name) : NULL;
        if (client->context && pa_context_get_state(client->context) == PA_CONTEXT_READY) {
            restart_meter(client);
        }
    }
    pa_threaded_mainloop_unlock(client->loop);
}

#else

CSNClient *csn_client_connect(CSNCallbacks callbacks) { return 0; }
void csn_client_disconnect(CSNClient *client) {}
void csn_set_default(CSNClient *client, bool input, const char *name) {}
void csn_set_port(CSNClient *client, bool input, const char *name, const char *port) {}
void csn_set_profile(CSNClient *client, const char *card, const char *profile) {}
void csn_set_volume(CSNClient *client, bool input, const char *name, double volume) {}
void csn_set_muted(CSNClient *client, bool input, const char *name, bool muted) {}
void csn_set_balance(CSNClient *client, const char *name, double balance) {}
void csn_set_fade(CSNClient *client, const char *name, double fade) {}
void csn_set_subwoofer(CSNClient *client, const char *name, double level) {}
void csn_set_stream_volume(CSNClient *client, uint32_t index, double volume) {}
void csn_set_stream_muted(CSNClient *client, uint32_t index, bool muted) {}
void csn_set_alerts(CSNClient *client, double volume, bool muted) {}
void csn_test(CSNClient *client, const char *name, uint32_t channel) {}
void csn_meter(CSNClient *client, const char *name) {}

#endif
