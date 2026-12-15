//
//  SystemPaneTests.swift
//  CoreApps
//
//  The date and time, the language, who can log in, and Secure Shell.
//

@testable import FilesCore
import Foundation
import Testing
@testable import SettingsCore

#if canImport(DBus)
import DBus
#endif

// MARK: - Time zones

@Test func timeZonesArePlaces() {
    let choices = TimeZoneChoice.choices(["Europe/Paris", "EST5EDT", "US/Pacific", "America/Argentina/Buenos_Aires", "UTC", "Etc/GMT+3", "Asia/Kolkata"])
    #expect(choices.map(\.city) == ["Buenos Aires", "Kolkata", "Paris", "UTC"])
    #expect(choices[0].area == "America, Argentina")
    #expect(choices[1].offset() == "GMT+5:30")
    #expect(choices[0].offset() == "GMT−3")
    #expect(choices[3].offset() == "GMT")
    #expect(choices.filter { $0.matches("paris eur") }.map(\.id) == ["Europe/Paris"])
    #expect(choices.filter { $0.matches("gmt+5:30") }.map(\.id) == ["Asia/Kolkata"])
}

// MARK: - Locales

@Test func localesAreALanguageInACountry() {
    let locales = SystemLocales.choices(["C.utf8", "de_DE.utf8", "de_DE.UTF-8", "de_DE", "en_US.iso88591", "sr_RS.utf8@latin", "POSIX", "eo.utf8"])
    #expect(Set(locales.map(\.id)) == ["de_DE.UTF-8", "sr_RS.UTF-8@latin"])
    let german = SystemLocale(id: "de_DE.UTF-8")
    #expect(german.identifier == "de_DE")
    #expect(german.title == "Deutsch (Deutschland)")
    #expect(german.englishTitle == "German (Germany)")
    #expect(german.matches("german") && german.matches("deutsch") && !german.matches("french"))
}

@Test func aRegionWritesDatesItsOwnWay() throws {
    let date = Date(timeIntervalSince1970: 1_797_339_909)
    let utc = try #require(TimeZone(identifier: "UTC"))
    let german = SystemLocale(id: "de_DE.UTF-8").example(date, timeZone: utc)
    #expect(german.date == "Dienstag, 15. Dezember 2026")
    #expect(german.time == "13:05")
    #expect(german.number.contains("1.234,56"))
}

@Test func readsGlibcsArchive() {
    func word(_ value: UInt32) -> [UInt8] { withUnsafeBytes(of: value.littleEndian) { Array($0) } }
    let names = Array("en_US.utf8\0fr_FR.utf8\0".utf8)
    // A header, a table of three entries of which one's empty, the names.
    let table: UInt32 = 56, start = table + 36
    var bytes = word(0xDE02_0109) + word(1) + word(table) + word(2) + word(3)
    bytes += [UInt8](repeating: 0, count: Int(table) - bytes.count)
    bytes += word(7) + word(start) + word(900) + word(0) + word(0) + word(0) + word(9) + word(start + 11) + word(901)
    bytes += names
    #expect(SystemLocales.names(inArchive: Data(bytes)) == ["en_US.utf8", "fr_FR.utf8"])
    #expect(SystemLocales.names(inArchive: Data(bytes.prefix(70))).isEmpty)
    #expect(SystemLocales.names(inArchive: Data([1, 2, 3])).isEmpty)
}

@Test func theSystemsLanguageLeavesItsFormats() {
    let variables = SystemLocaleClient.variables(["LANG=en_US.UTF-8", "LC_TIME=de_DE.UTF-8", "LANGUAGE=en"], language: "fr_FR.UTF-8")
    #expect(variables == ["LANG=fr_FR.UTF-8", "LC_TIME=de_DE.UTF-8"])
    #expect(SystemLocaleClient.language(in: variables) == "fr_FR.UTF-8")
    #expect(SystemLocaleClient.language(in: []) == nil)
}

// MARK: - Users

@Test func makesLoginNames() {
    #expect(UserAccount.suggestedName(for: "Zoë van Dyk") == "zoe")
    #expect(UserAccount.suggestedName(for: "  42nd Street") == "nd")
    #expect(UserAccount.suggestedName(for: "Ana", taken: ["ana", "ana2"]) == "ana3")
    #expect(UserAccount.suggestedName(for: "山田") == "")
    #expect(UserAccount.problem(withName: "zoe-2") == nil)
    #expect(UserAccount.problem(withName: "") != nil)
    #expect(UserAccount.problem(withName: "Zoe") != nil)
    #expect(UserAccount.problem(withName: "zoe:x") != nil)
    #expect(UserAccount.problem(withName: String(repeating: "a", count: 33)) != nil)
    #expect(UserAccount.problem(withName: "root", taken: UserAccount.names(passwd: "root:x:0:0::/root:/bin/sh\n")) != nil)
}

@Test func checksPasswords() {
    #expect(UserAccount.problem(withPassword: "short", again: "short") != nil)
    #expect(UserAccount.problem(withPassword: "long enough", again: "long enougj") != nil)
    #expect(UserAccount.problem(withPassword: "long enough", again: "long enough") == nil)
}

@Test func checksNamesAndNumbers() {
    #expect(UserAccount.problem(withFullName: "Zoë van Dyk") == nil)
    #expect(UserAccount.problem(withFullName: "") == nil)
    #expect(UserAccount.problem(withFullName: "Dyk, Zoë") != nil)
    #expect(UserAccount.problem(withFullName: "a:b") != nil)
    #expect(UserAccount.problem(withPhoneNumber: "") == nil)
    #expect(UserAccount.problem(withPhoneNumber: "+51 (1) 555-0100") == nil)
    #expect(UserAccount.problem(withPhoneNumber: "555,0100") != nil)
    #expect(UserAccount.problem(withPhoneNumber: "call me") != nil)
    #expect(UserAccount.problem(withPhoneNumber: "--") != nil)
}

@Test func readsTheNameAndNumberOfAnAccount() {
    func details(_ comment: String) -> [String] {
        let details = UserAccount.details(comment: comment)
        return [details.fullName, details.phoneNumber]
    }
    #expect(details("Ana Ruiz") == ["Ana Ruiz", ""])
    #expect(details("Ana Ruiz,12,555 0199,555 0100") == ["Ana Ruiz", "555 0100"])
    #expect(details("Ana Ruiz,,,555 0100,other") == ["Ana Ruiz", "555 0100"])
    #expect(details("") == ["", ""])
}

#if os(Linux) || os(macOS)

@Test func changesYourAccountThroughTheHelper() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("account-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let heard = folder.appendingPathComponent("heard").path
    func client(_ ending: String) -> OwnAccountClient {
        OwnAccountClient(command: ["/bin/sh", "-c", "{ echo \"$0\"; cat; } > '\(heard)'; \(ending)"])
    }
    try await client("exit 0").setDetails(fullName: "Zoë", phoneNumber: "555 0100")
    #expect(try String(contentsOfFile: heard, encoding: .utf8) == "details\nZoë\n555 0100\n")
    try await client("exit 0").setPassword("new one", current: "old one")
    let lines = try String(contentsOfFile: heard, encoding: .utf8).split(separator: "\n")
    #expect(lines.count == 3 && lines[1] == "old one" && lines[2].hasPrefix("$6$"))

    await #expect(throws: SystemChangeFailure.refused(OwnAccountClient.wrongPassword)) {
        try await client("exit 3").setPassword("new one", current: "old one")
    }
    await #expect(throws: SystemChangeFailure.refused("No room.")) {
        try await client("echo 'No room.' >&2; exit 1").setDetails(fullName: "", phoneNumber: "")
    }
    await #expect(throws: SystemChangeFailure.notAllowed) {
        try await client("exit 127").setDetails(fullName: "", phoneNumber: "")
    }
    await #expect(throws: SystemChangeFailure.unavailable) {
        try await OwnAccountClient(command: ["/nowhere/at-all"]).setDetails(fullName: "", phoneNumber: "")
    }
}

#endif

@Test func knowsAdministratorsByTheirGroup() {
    let groups = "root:x:0:\nwheel:x:10:ana,ben\nvideo:x:28:carl\n"
    #expect(UserAccount.isAdministrator("ben", groups: groups))
    #expect(!UserAccount.isAdministrator("carl", groups: groups))
}

@Test func hashesWithSHA512() {
    func hex(_ text: String) -> String { SHA512.hash(Array(text.utf8)).map { String($0 >> 4, radix: 16) + String($0 & 15, radix: 16) }.joined() }
    #expect(hex("abc") == "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f")
    #expect(hex("").hasPrefix("cf83e1357eefb8bdf1542850d66d8007"))
    #expect(hex(String(repeating: "a", count: 112)).hasPrefix("c01d080efd492776"))
}

@Test func hashesPasswordsAsTheCLibraryDoes() {
    // The specification's own example.
    #expect(PasswordHash.crypt(Array("Hello world!".utf8), salt: Array("saltstring".utf8))
        == "$6$saltstring$svn8UoSVapNtMuq1ukKS4tPQd8iKwSMHWjl/O817G3uBnIFNjnQJuesI68u4OTLiBFdcbYEdFCoEOfaS35inz1")
    let one = PasswordHash.make("the same"), other = PasswordHash.make("the same")
    #expect(one != other)
    #expect(one.hasPrefix("$6$") && one.count == 3 + 16 + 1 + 86)
}

#if canImport(DBus)

@Test func readsAccounts() {
    let user = UsersClient.user([
        "Uid": .uint64(1000), "UserName": .string("ana"), "RealName": .string("Ana Ruiz"), "AccountType": .int32(1),
        "IconFile": .string("/nowhere/ana"), "PasswordMode": .int32(1),
    ])
    #expect(user == UserAccount(id: 1000, name: "ana", fullName: "Ana Ruiz", isAdministrator: true, password: .chosenAtLogin))
    #expect(user?.title == "Ana Ruiz")
    #expect(user?.detail == "ana · Administrator")
    #expect(UsersClient.user(["UserName": .string("ana")]) == nil)
}

@Test func tellsWhyTheSystemRefused() {
    func failure(_ name: String, _ message: String = "") -> SystemChangeFailure {
        SystemChangeFailure(DBusError(name: DBusError.Name(rawValue: name)!, message: message))
    }
    #expect(failure("org.freedesktop.PolicyKit1.Error.Cancelled") == .cancelled)
    #expect(failure("org.freedesktop.DBus.Error.AccessDenied") == .notAllowed)
    #expect(failure("org.freedesktop.DBus.Error.ServiceUnknown") == .unavailable)
    #expect(failure("org.freedesktop.timedate1.NoNTPSupport", "No.") == .refused("No."))
}

#endif
