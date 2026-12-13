//
//  AboutTests.swift
//  CoreApps
//
//  The computer's name, and what About works out from the files Linux
//  keeps.
//

import Foundation
import Testing
@testable import SettingsCore

// MARK: - Name

@Test func takesNamesTheSystemTakes() {
    #expect(ComputerNameClient.problem(with: "IdeaPad 1 14IAU7") == nil)
    #expect(ComputerNameClient.problem(with: "Someone’s Laptop") == nil)
    #expect(ComputerNameClient.problem(with: "Café ☕️") == nil)
    #expect(ComputerNameClient.problem(with: String(repeating: "a", count: 63)) == nil)
}

@Test func refusesNamesTheSystemRefuses() {
    #expect(ComputerNameClient.problem(with: "") == .empty)
    #expect(ComputerNameClient.problem(with: String(repeating: "a", count: 64)) == .tooLong)
    #expect(ComputerNameClient.problem(with: "Two\nLines") == .controlCharacter)
    #expect(ComputerNameClient.problem(with: "Tab\there") == .controlCharacter)
    #expect(ComputerNameClient.problem(with: "Bell\u{7}") == .controlCharacter)
    #expect(ComputerNameClient.problem(with: "Delete\u{7F}") == .controlCharacter)
}

@Test func readsTheNameFile() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("computer-name-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("computer-name")

    try Data("IdeaPad 1 14IAU7\n".utf8).write(to: file)
    #expect(ComputerNameClient.read(file) == "IdeaPad 1 14IAU7")
    try Data("  Someone’s Laptop  \nignored\n".utf8).write(to: file)
    #expect(ComputerNameClient(nameFile: file).read() == "Someone’s Laptop")
    try Data("\n".utf8).write(to: file)
    #expect(ComputerNameClient.read(file) == nil)

    // Without the file, it's the hostname.
    let missing = folder.appendingPathComponent("missing")
    #expect(ComputerNameClient.read(missing) == nil)
    let hostname = try #require(ComputerNameClient.hostname())
    #expect(ComputerNameClient(nameFile: missing).read() == hostname)
}

#if os(Linux) || os(macOS)

/// A stand-in for the helper: a script that keeps its arguments, or
/// refuses.
private func helper(_ body: String, in folder: URL) throws -> URL {
    let script = folder.appendingPathComponent("helper")
    try Data("#!/bin/sh\n\(body)\n".utf8).write(to: script)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    return script
}

@Test func renamesThroughTheHelper() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("computer-name-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let kept = folder.appendingPathComponent("arguments")
    let script = try helper("printf '%s|' \"$#\" \"$@\" > '\(kept.path)'", in: folder)
    let client = ComputerNameClient(renamer: HelperRenamer(command: [script.path]))
    #expect(client.canRename)

    // One argument, as typed: no shell splits or expands it.
    try await client.rename(to: "It's \"mine\" $HOME; *")
    #expect(try String(contentsOf: kept, encoding: .utf8) == "1|It's \"mine\" $HOME; *|")

    // A name the system wouldn't take isn't sent.
    try FileManager.default.removeItem(at: kept)
    await #expect(throws: ComputerNameProblem.empty) {
        try await client.rename(to: "")
    }
    #expect(!FileManager.default.fileExists(atPath: kept.path))
}

@Test func tellsWhyTheHelperRefused() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("computer-name-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let script = try helper("echo 'set-computer-name: no' >&2; exit 2", in: folder)
    let client = ComputerNameClient(renamer: HelperRenamer(command: [script.path]))
    await #expect(throws: HelperRenamer.Failure.refused(status: 2, message: "set-computer-name: no")) {
        try await client.rename(to: "Laptop")
    }

    let missing = ComputerNameClient(renamer: HelperRenamer(command: [folder.appendingPathComponent("missing").path]))
    #expect(!missing.canRename)
    await #expect(throws: HelperRenamer.Failure.notRun) {
        try await missing.rename(to: "Laptop")
    }
}

#endif

// MARK: - System

@Test func readsOSRelease() {
    let release = ComputerDescription.osRelease("""
    # A comment
    NAME="swift-linux"
    VERSION='2026.12 (Swifty)'
    VERSION_ID=2026.12
    PRETTY_NAME="swift-linux \\"2026.12\\""
    BUILD_ID=abc123
    EMPTY=
    """)
    #expect(release["NAME"] == "swift-linux")
    #expect(release["VERSION"] == "2026.12 (Swifty)")
    #expect(release["VERSION_ID"] == "2026.12")
    #expect(release["PRETTY_NAME"] == "swift-linux \"2026.12\"")
    #expect(release["BUILD_ID"] == "abc123")
    #expect(release["EMPTY"] == "")
    #expect(ComputerDescription.system(release) == "swift-linux \"2026.12\"")
    #expect(ComputerDescription.system(["NAME": "Buildroot", "VERSION_ID": "2025.02"]) == "Buildroot 2025.02")
    #expect(ComputerDescription.system(["NAME": "Buildroot", "VERSION": "2025.02 LTS", "VERSION_ID": "2025.02"]) == "Buildroot 2025.02 LTS")
    #expect(ComputerDescription.system(["NAME": "Buildroot"]) == "Buildroot")
    #expect(ComputerDescription.system([:]) == nil)
}

// MARK: - Model

@Test func readsLenovosModelFromItsVersion() {
    let model = ComputerDescription.model(deviceTree: nil, vendor: "LENOVO\n", productName: "82V6\n", productVersion: "IdeaPad 1 14IAU7\n")
    #expect(model == "IdeaPad 1 14IAU7")
    // A Lenovo without a version has its machine type.
    #expect(ComputerDescription.model(deviceTree: nil, vendor: "LENOVO\n", productName: "82V6\n", productVersion: "None\n") == "82V6")
}

@Test func readsOtherModelsFromTheirName() {
    #expect(ComputerDescription.model(deviceTree: nil, vendor: "Dell Inc.\n", productName: "OptiPlex 7020\n", productVersion: "Not Specified\n") == "OptiPlex 7020")
}

@Test func prefersTheDeviceTreesModel() {
    #expect(ComputerDescription.model(deviceTree: "PowerBook6,7\0", vendor: nil, productName: nil, productVersion: nil) == "PowerBook6,7")
    #expect(ComputerDescription.model(deviceTree: "Anbernic RG35XX H\0", vendor: "LENOVO", productName: "82V6", productVersion: "IdeaPad") == "Anbernic RG35XX H")
}

@Test func leavesOutFirmwarePlaceholders() {
    for placeholder in ["To be filled by O.E.M.", "System Product Name", "Default string", "Not Applicable", "None", "  \n", ""] {
        #expect(ComputerDescription.model(deviceTree: nil, vendor: "ASUS", productName: placeholder + "\n", productVersion: nil) == nil)
    }
    #expect(ComputerDescription.model(deviceTree: nil, vendor: nil, productName: nil, productVersion: nil) == nil)
}

// MARK: - Processor

@Test func readsAnIntelProcessor() {
    let cpuinfo = (0..<8).map { """
    processor\t: \($0)
    vendor_id\t: GenuineIntel
    model name\t: 12th Gen Intel(R) Core(TM) i3-1215U
    cpu MHz\t\t: 1200.000

    """ }.joined()
    let processor = ComputerDescription.processor(cpuinfo: cpuinfo, compatible: nil)
    #expect(processor == ComputerDescription.Processor(name: "12th Gen Intel Core i3-1215U", cores: 8))
    #expect(processor?.description == "12th Gen Intel Core i3-1215U, 8 cores")
}

@Test func readsAPowerPCProcessor() {
    let cpuinfo = """
    processor\t: 0
    cpu\t\t: 7447A, altivec supported
    clock\t\t: 1499.999998MHz

    timebase\t: 18432000
    platform\t: PowerMac
    model\t\t: PowerBook6,7
    """
    #expect(ComputerDescription.processor(cpuinfo: cpuinfo, compatible: nil)?.description == "7447A, 1 core")
}

@Test func namesAnARMProcessorByItsChip() {
    let cpuinfo = (0..<4).map { """
    processor\t: \($0)
    BogoMIPS\t: 48.00
    CPU implementer\t: 0x41

    """ }.joined()
    let processor = ComputerDescription.processor(cpuinfo: cpuinfo, compatible: "anbernic,rg35xx-h\0allwinner,sun50i-h700\0")
    #expect(processor?.description == "Allwinner sun50i-h700, 4 cores")
    #expect(ComputerDescription.processor(cpuinfo: cpuinfo, compatible: nil)?.description == "4 cores")
    #expect(ComputerDescription.processor(cpuinfo: "", compatible: nil) == nil)
}

// MARK: - Memory and storage

@Test func readsMemory() {
    let meminfo = """
    MemTotal:        7986420 kB
    MemFree:         1234567 kB
    """
    #expect(ComputerDescription.memory(meminfo: meminfo) == 7986420 * 1024)
    #expect(ComputerDescription.memory(meminfo: "MemFree: 1 kB") == nil)
}

@Test func roundsMemoryAsItsSold() {
    let gibibyte: UInt64 = 1 << 30, mebibyte: UInt64 = 1 << 20
    #expect(ComputerDescription.format(memory: 7986420 * 1024) == "8 GB")
    #expect(ComputerDescription.format(memory: 15 * gibibyte + gibibyte / 3) == "16 GB")
    #expect(ComputerDescription.format(memory: 11 * gibibyte + gibibyte / 2) == "12 GB")
    #expect(ComputerDescription.format(memory: 2 * gibibyte + gibibyte * 9 / 10) == "3 GB")
    #expect(ComputerDescription.format(memory: 3 * gibibyte + gibibyte * 7 / 10) == "4 GB")
    #expect(ComputerDescription.format(memory: 500 * mebibyte) == "512 MB")
    #expect(ComputerDescription.format(memory: 990 * mebibyte) == "1 GB")
}

@Test func formatsStorage() {
    #expect(ComputerDescription.format(bytes: 58_000_000_000) == "58 GB")
    #expect(ComputerDescription.format(bytes: 12_340_000_000) == "12.3 GB")
    #expect(ComputerDescription.format(bytes: 999) == "999 bytes")
    #expect(ComputerDescription.format(bytes: 1_500_000_000_000) == "1.5 TB")
    let volume = ComputerDescription.Volume(title: "Data", path: "/data", total: 58_000_000_000, free: 12_340_000_000)
    #expect(volume.description == "12.3 GB free of 58 GB")
}

@Test func readsThisComputer() {
    let computer = ComputerDescription.read()
    #expect(computer.kernel?.isEmpty == false)
    #expect(computer.volumes.first?.total ?? 0 > 0)
    #if os(Linux)
    #expect(computer.memory ?? 0 > 0)
    #expect(computer.processor?.cores ?? 0 > 0)
    #endif
}
