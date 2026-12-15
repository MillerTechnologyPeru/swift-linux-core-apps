//
//  SoundClient.swift
//  CoreApps
//

#if Native || Apple

import CSound
import SettingsCore

/// The sound server, followed and changed on its client library's own
/// thread.
final class SoundClient {

    /// What the library is given to call back, since it isn't the main
    /// actor that it calls on.
    private final class Handler: Sendable {

        let changed: @MainActor @Sendable (SoundState) -> Void

        let level: @MainActor @Sendable (Double) -> Void

        init(changed: @escaping @MainActor @Sendable (SoundState) -> Void, level: @escaping @MainActor @Sendable (Double) -> Void) {
            self.changed = changed
            self.level = level
        }
    }

    private let client: OpaquePointer

    private let handler: Handler

    /// `nil` where there's no client library.
    init?(changed: @escaping @MainActor @Sendable (SoundState) -> Void, level: @escaping @MainActor @Sendable (Double) -> Void) {
        let handler = Handler(changed: changed, level: level)
        var callbacks = CSNCallbacks()
        callbacks.context = Unmanaged.passUnretained(handler).toOpaque()
        callbacks.changed = { context, state in
            guard let context, let state else { return }
            let handler = Unmanaged<Handler>.fromOpaque(context).takeUnretainedValue()
            let read = SoundState(state.pointee)
            Task { @MainActor in handler.changed(read) }
        }
        callbacks.level = { context, level in
            guard let context else { return }
            let handler = Unmanaged<Handler>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in handler.level(level) }
        }
        guard let client = csn_client_connect(callbacks) else { return nil }
        self.client = client
        self.handler = handler
    }

    // The app keeps one as long as it runs, and the library's thread ends
    // with the process.

    func use(_ place: SoundPlace, input: Bool) {
        csn_set_default(client, input, place.device)
        if let port = place.port {
            csn_set_port(client, input, place.device, port)
        }
    }

    func use(profile: String, of card: String) {
        csn_set_profile(client, card, profile)
    }

    func setVolume(_ volume: Double, of device: String, input: Bool) {
        csn_set_volume(client, input, device, volume)
    }

    func setMuted(_ isMuted: Bool, of device: String, input: Bool) {
        csn_set_muted(client, input, device, isMuted)
    }

    func setBalance(_ balance: Double, of device: String) {
        csn_set_balance(client, device, balance)
    }

    func setFade(_ fade: Double, of device: String) {
        csn_set_fade(client, device, fade)
    }

    func setSubwoofer(_ level: Double, of device: String) {
        csn_set_subwoofer(client, device, level)
    }

    func setVolume(_ volume: Double, of stream: SoundStream) {
        csn_set_stream_volume(client, stream.index, volume)
    }

    func setMuted(_ isMuted: Bool, of stream: SoundStream) {
        csn_set_stream_muted(client, stream.index, isMuted)
    }

    func setAlerts(_ level: SoundLevel) {
        csn_set_alerts(client, level.volume, level.isMuted)
    }

    func test(channel: Int, of device: String) {
        csn_test(client, device, UInt32(channel))
    }

    /// Reports how loud an input is, or none.
    func meter(_ device: String?) {
        csn_meter(client, device)
    }
}

// MARK: - Reading

nonisolated extension SoundState {

    init(_ state: CSNState) {
        self.init()
        isAvailable = state.available
        defaultOutput = String(cString: state.default_output)
        defaultInput = String(cString: state.default_input)
        outputs = UnsafeBufferPointer(start: state.outputs, count: Int(state.output_count)).map(SoundDevice.init)
        inputs = UnsafeBufferPointer(start: state.inputs, count: Int(state.input_count)).map(SoundDevice.init)
        streams = UnsafeBufferPointer(start: state.streams, count: Int(state.stream_count)).map {
            SoundStream(
                index: $0.index,
                appName: String(cString: $0.app_name),
                appID: String(cString: $0.app_id),
                level: SoundLevel(volume: $0.volume, isMuted: $0.muted)
            )
        }
        alerts = state.has_alerts ? SoundLevel(volume: state.alerts_volume, isMuted: state.alerts_muted) : nil
    }
}

nonisolated extension SoundDevice {

    init(_ device: CSNDevice) {
        self.init(
            name: String(cString: device.name),
            title: String(cString: device.title),
            icon: String(cString: device.icon),
            level: SoundLevel(volume: device.volume, isMuted: device.muted),
            balance: device.can_balance ? device.balance : nil,
            fade: device.can_fade ? device.fade : nil,
            subwoofer: device.has_subwoofer ? device.subwoofer : nil,
            channels: UnsafeBufferPointer(start: device.channels, count: Int(device.channel_count)).map {
                $0.map { String(cString: $0) } ?? ""
            },
            ports: UnsafeBufferPointer(start: device.ports, count: Int(device.port_count)).map(Choice.init),
            port: String(cString: device.port),
            card: String(cString: device.card),
            profiles: UnsafeBufferPointer(start: device.profiles, count: Int(device.profile_count)).map(Choice.init),
            profile: String(cString: device.profile)
        )
    }
}

nonisolated extension SoundDevice.Choice {

    init(_ choice: CSNChoice) {
        self.init(name: String(cString: choice.name), title: String(cString: choice.title), isAvailable: choice.available)
    }
}

#endif
