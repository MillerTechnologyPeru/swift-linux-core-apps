//
//  SoundTests.swift
//  CoreApps
//

import Testing
@testable import SettingsCore

@Suite struct SoundTests {

    private let laptop = SoundDevice(
        name: "alsa.pci", title: "Built-in Audio",
        ports: [
            .init(name: "speaker", title: "Speakers"),
            .init(name: "headphones", title: "Headphones", isAvailable: false),
        ],
        port: "speaker",
        profiles: [
            .init(name: "duplex", title: "Analog"),
            .init(name: "hdmi", title: "HDMI", isAvailable: false),
            .init(name: "off", title: "Off"),
        ],
        profile: "duplex"
    )

    @Test func eachPortInUseIsAPlace() {
        let monitor = SoundDevice(name: "hdmi", title: "Monitor")
        #expect(SoundPlace.places(of: [laptop, monitor]).map(\.title) == ["Speakers – Built-in Audio", "Monitor"])
        #expect(SoundPlace.current(of: laptop)?.port == "speaker")
        #expect(SoundPlace.current(of: monitor)?.port == nil)

        var plugged = laptop
        plugged.ports[1].isAvailable = true
        plugged.port = "headphones"
        #expect(SoundPlace.places(of: [plugged]).count == 2)
        #expect(SoundPlace.current(of: plugged)?.title == "Headphones – Built-in Audio")
    }

    @Test func onlyProfilesThatCanBeUsed() {
        #expect(laptop.usableProfiles.map(\.name) == ["duplex", "off"])
    }

    @Test func anAppIsListedOnceWithAllItPlays() {
        var state = SoundState()
        state.streams = [
            SoundStream(index: 1, appName: "Music", level: SoundLevel(volume: 0.4)),
            SoundStream(index: 2, appName: "Browser", appID: "org.web", level: SoundLevel(volume: 1, isMuted: true)),
            SoundStream(index: 3, appName: "Browser tab", appID: "org.web", level: SoundLevel(volume: 0.5)),
        ]
        #expect(state.apps.map(\.name) == ["Browser", "Music"])
        #expect(state.apps[0].streams.map(\.index) == [2, 3])
        #expect(state.apps[0].level == SoundLevel(volume: 1, isMuted: false))
    }

    @Test func theDefaultDevices() {
        var state = SoundState()
        state.outputs = [laptop]
        #expect(state.output == nil)
        state.defaultOutput = "alsa.pci"
        #expect(state.output == laptop)
    }

    @Test func alertSoundsAreRead() {
        var values = DesktopValues()
        values.apply(namespace: "org.pureswift.cacao.sound", key: "alert", value: .string("drop"))
        #expect(values[.alertSound] == .drop)
        values.apply(namespace: "org.pureswift.cacao.sound", key: "alert", value: .string("bark"))
        #expect(values[.alertSound] == nil)
    }
}
