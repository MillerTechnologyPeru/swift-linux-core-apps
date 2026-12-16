//
//  DesktopOptionTests.swift
//  CoreApps
//
//  Wallpapers, spaces, sleep and brightness.
//

import Foundation
import Testing
@testable import SettingsCore

private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("options-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

@Test func aWallpaperIsAFileOrNone() {
    #expect(Wallpapers.file(nil) == nil)
    #expect(Wallpapers.file("") == nil)
    #expect(Wallpapers.file("https://example.com/sky.png") == nil)
    #expect(Wallpapers.file("file:///home/me/A%20sky.jpg")?.path == "/home/me/A sky.jpg")
    #expect(Wallpapers.file("/home/me/sky.jpg")?.path == "/home/me/sky.jpg")
}

@Test func theDarkWallpaperIsForTheDark() {
    var values = DesktopValues()
    values[.wallpaper] = "file:///day.png"
    #expect(Wallpapers.file(in: values, isDark: true)?.path == "/day.png")
    values[.darkWallpaper] = "file:///night.png"
    #expect(Wallpapers.file(in: values, isDark: true)?.path == "/night.png")
    #expect(Wallpapers.file(in: values, isDark: false)?.path == "/day.png")
}

@Test func readsTheWallpapersColorAndPlacement() {
    let color = Wallpapers.color("#023c88")
    #expect(color?.red == Double(0x02) / 255 && color?.green == Double(0x3C) / 255 && color?.blue == Double(0x88) / 255)
    #expect(Wallpapers.color("023c88") == nil)
    #expect(Wallpapers.color("#zzzzzz") == nil)
    #expect(Wallpapers.color(nil) == nil)
    #expect(WallpaperPlacement(settingValue: .string("scaled")) == .fit)
    #expect(WallpaperPlacement(settingValue: .string("spanned")) == .fill)
    #expect(WallpaperPlacement(settingValue: .bool(true)) == nil)
}

@Test func findsWallpapers() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let inner = folder.appendingPathComponent("gnome/deeper", isDirectory: true)
    try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
    for name in ["b.png", "a.JPG", "notes.txt", "gnome/c.jpeg", "gnome/deeper/d.png"] {
        try Data([1]).write(to: folder.appendingPathComponent(name))
    }
    let gone = folder.appendingPathComponent("gone")
    #expect(Wallpapers.list(in: [gone, folder]).map(\.lastPathComponent) == ["a.JPG", "b.png", "c.jpeg"])
    #expect(Wallpapers.list(in: [folder], limit: 1).map(\.lastPathComponent) == ["a.JPG"])
    // One from elsewhere is first; one among them is where it was.
    #expect(Wallpapers.list(in: [folder], chosen: URL(fileURLWithPath: "/x.png")).first?.path == "/x.png")
    #expect(Wallpapers.list(in: [folder], chosen: folder.appendingPathComponent("b.png")).count == 3)
}

@Test func lightAndDarkPicturesAreOneWallpaper() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("gnome"), withIntermediateDirectories: true)
    let names = [
        "gnome/lcd-rainbow-l.jpg", "gnome/lcd-rainbow-d.jpg", "gnome/lone-d.jpg", "gnome/only-l.jpg",
        "Hill-Day.png", "Hill-Night.jpg", "wallpaper-10.jpg", "wallpaper-2.jpg", "only-d.jpg",
    ]
    for name in names {
        try Data([1]).write(to: folder.appendingPathComponent(name))
    }
    let choices = Wallpapers.choices(in: [folder])
    // Two in different folders aren't a pair, and neither is one alone.
    #expect(choices.map(\.title) == ["Hill", "Lcd Rainbow", "lone-d", "only-l", "only-d", "wallpaper-2", "wallpaper-10"])
    #expect(choices.map { $0.dark?.lastPathComponent } == ["Hill-Night.jpg", "lcd-rainbow-d.jpg", nil, nil, nil, nil, nil])
    // Either of two is that wallpaper, and one from elsewhere is first.
    let night = folder.appendingPathComponent("Hill-Night.jpg")
    #expect(Wallpapers.choices(in: [folder], chosen: night).count == 7)
    #expect(choices.filter { $0.contains(night) }.map(\.title) == ["Hill"])
    #expect(!choices[0].contains(nil))
    #expect(Wallpapers.choices(in: [folder], chosen: URL(fileURLWithPath: "/x.png"), limit: 3).map(\.title) == ["x", "Hill", "Lcd Rainbow"])
}

@Test func sleepsOnlyWhenItsToldTo() {
    var values = DesktopValues()
    #expect(values.sleepDelay(isOnBattery: true) == 0)
    values[.sleepDelayOnBattery] = 900
    values[.idleActionOnBattery] = .suspend
    values[.sleepDelayOnPower] = 1800
    values[.idleActionOnPower] = .nothing
    #expect(values.sleepDelay(isOnBattery: true) == 900)
    #expect(values.sleepDelay(isOnBattery: false) == 0)
    values[.sleepDelayOnBattery] = -5
    #expect(values.sleepDelay(isOnBattery: true) == 0)
}

@Test func spacesKeepAnUnusualCount() {
    #expect(SpaceCount.choices(current: 4) == Array(1...9))
    #expect(SpaceCount.choices(current: 12).last == 12)
    #expect(SpaceCount.choices(current: 0) == Array(1...9))
}

@Test func saysHowChargingIsLimited() {
    #expect(ChargeLimit(battery: "/b", isOn: true, start: 75, end: 80).detail.hasPrefix("Charging stops at 80% and starts again below 75%,"))
    #expect(ChargeLimit(battery: "/b", isOn: true).detail.hasPrefix("Charging stops before the battery is full,"))
}

@Test func readsLights() throws {
    let root = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(Backlight.screen(in: root.path) == nil)
    #expect(Backlight.keyboard(in: root.path) == nil)
    func add(_ light: String, _ files: [String: String]) throws {
        let folder = root.appendingPathComponent(light)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, text) in files {
            try Data((text + "\n").utf8).write(to: folder.appendingPathComponent(name))
        }
    }
    try add("backlight/a_raw", ["type": "raw", "brightness": "10", "max_brightness": "20"])
    try add("backlight/b_firmware", ["type": "firmware", "brightness": "50", "max_brightness": "200"])
    try add("leds/input3::capslock", ["brightness": "0", "max_brightness": "1"])
    try add("leds/tpacpi::kbd_backlight", ["brightness": "1", "max_brightness": "2"])
    var screen = try #require(Backlight.screen(in: root.path))
    #expect(screen.name == "b_firmware")
    #expect(screen.level == 0.25)
    screen.level = 0
    #expect(screen.brightness == 2)
    screen.level = 3
    #expect(screen.brightness == 200)
    var keyboard = try #require(Backlight.keyboard(in: root.path))
    #expect(keyboard.subsystem == "leds" && keyboard.level == 0.5)
    keyboard.level = 0
    #expect(keyboard.brightness == 0)
}

@Test func theDockAndBlurAreTheDesktopsOwn() {
    var values = DesktopValues()
    #expect(!values.has(DesktopValues.dockNamespace) && !values.has(DesktopValues.effectsNamespace))
    let takesDock = values.apply(namespace: "org.pureswift.cacao.dock", key: "autohide", value: .bool(true))
    let takesBlur = values.apply(namespace: "org.pureswift.cacao.effects", key: "blur", value: .bool(false))
    #expect(takesDock && takesBlur)
    #expect(values[.hidesDock] == true)
    #expect(values[.blursBackground] == false)
}
