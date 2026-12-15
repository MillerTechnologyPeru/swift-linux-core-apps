//
//  CSound.h
//  CoreApps
//
//  Settings' client of the sound server, over PulseAudio's protocol, which
//  PipeWire speaks too: the devices, the apps making sound, and how loud
//  each is.
//

#ifndef CSOUND_H
#define CSOUND_H

#include <stdbool.h>
#include <stdint.h>

typedef struct CSNClient CSNClient;

/// A place on a device where sound goes out or comes in, such as its
/// speakers or its headphone jack; or one of a card's profiles.
typedef struct CSNChoice {
    const char *name;
    const char *title;
    /// False for a jack with nothing plugged in.
    bool available;
} CSNChoice;

typedef struct CSNDevice {
    uint32_t index;
    const char *name;
    const char *title;
    /// The device's symbol, by its icon's name, or an empty string.
    const char *icon;
    /// 1 is full, and an output can go above.
    double volume;
    bool muted;
    /// From -1 to 1: left to right, back to front, and no subwoofer to
    /// nothing but. Each is only there with the speakers for it.
    double balance, fade, subwoofer;
    bool can_balance, can_fade, has_subwoofer;
    /// What each of its channels is called, such as `Front Left`.
    const char *const *channels;
    uint32_t channel_count;
    const CSNChoice *ports;
    uint32_t port_count;
    /// The port in use, or an empty string.
    const char *port;
    /// The card it's on, with more than one way to be used, or an empty
    /// string.
    const char *card;
    const CSNChoice *profiles;
    uint32_t profile_count;
    const char *profile;
} CSNDevice;

/// Sound an app is playing.
typedef struct CSNStream {
    uint32_t index;
    /// The app's name, its ID when it gives one, and its icon's name.
    const char *app_name;
    const char *app_id;
    const char *icon;
    double volume;
    bool muted;
} CSNStream;

typedef struct CSNState {
    /// False while no server runs; the rest is empty then.
    bool available;
    const char *default_output;
    const char *default_input;
    const CSNDevice *outputs;
    uint32_t output_count;
    const CSNDevice *inputs;
    uint32_t input_count;
    const CSNStream *streams;
    uint32_t stream_count;
    /// How loud alerts are, when the server keeps that.
    bool has_alerts;
    double alerts_volume;
    bool alerts_muted;
} CSNState;

typedef struct CSNCallbacks {
    void *context;
    /// Anything changed. What `state` points to lasts until this returns.
    void (*changed)(void *context, const CSNState *state);
    /// How loud the metered input is now, from 0 to 1.
    void (*level)(void *context, double level);
} CSNCallbacks;

// Every callback is on the client's own thread.

/// Starts following the sound server, waiting for one when none runs.
/// Returns NULL where there's no client library, as off Linux.
CSNClient *csn_client_connect(CSNCallbacks callbacks);

/// Stops following. No callback comes after this returns.
void csn_client_disconnect(CSNClient *client);

/// Plays sound through a device, or records with it, from now on.
void csn_set_default(CSNClient *client, bool input, const char *name);
void csn_set_port(CSNClient *client, bool input, const char *name, const char *port);
void csn_set_profile(CSNClient *client, const char *card, const char *profile);

/// Keeps the balance.
void csn_set_volume(CSNClient *client, bool input, const char *name, double volume);
void csn_set_muted(CSNClient *client, bool input, const char *name, bool muted);

/// Keeps the volume.
void csn_set_balance(CSNClient *client, const char *name, double balance);
void csn_set_fade(CSNClient *client, const char *name, double fade);
void csn_set_subwoofer(CSNClient *client, const char *name, double level);

void csn_set_stream_volume(CSNClient *client, uint32_t index, double volume);
void csn_set_stream_muted(CSNClient *client, uint32_t index, bool muted);

void csn_set_alerts(CSNClient *client, double volume, bool muted);

/// Plays a short tone from one of an output's channels, for testing it.
void csn_test(CSNClient *client, const char *name, uint32_t channel);

/// Reports how loud an input is, or with NULL none.
void csn_meter(CSNClient *client, const char *name);

#endif
