import Foundation
import Testing
@testable import FilesCore

@Suite struct LaunchTargetTests {

    /// Every path is a folder but one.
    private func target(_ arguments: [String]) -> LaunchTarget? {
        LaunchTarget(arguments: arguments) { $0.path != "/missing" }
    }

    @Test func nothingIsAskedForWithoutArguments() {
        #expect(target([]) == nil)
        #expect(target(["--desktop", "--wallpaper"]) == nil)
    }

    @Test func aFolderIsOpened() {
        #expect(target(["/home/user/Music"]) == .folder(URL(fileURLWithPath: "/home/user/Music", isDirectory: true)))
        #expect(target(["--desktop", "/tmp/../srv"]) == .folder(URL(fileURLWithPath: "/srv", isDirectory: true)))
    }

    @Test func aFileURLIsAFolder() {
        #expect(target(["file:///home/user/My%20Music"]) == .folder(URL(fileURLWithPath: "/home/user/My Music", isDirectory: true)))
    }

    @Test func whatIsNotAFolderIsNotOpened() {
        #expect(target(["/missing"]) == nil)
    }

    @Test func theTrashIsOpened() {
        #expect(target(["--trash"]) == .trash)
        #expect(target(["trash:"]) == .trash)
        #expect(target(["trash:///"]) == .trash)
        // The option wins over a folder named with it.
        #expect(target(["/home/user", "--trash"]) == .trash)
    }

    @Test func somethingInTheTrashIsNotTheTrash() {
        #expect(target(["trash:///report.txt"]) == nil)
    }

    @Test func theAppsAreOpened() {
        #expect(target(["--applications"]) == .applications)
        #expect(target(["applications:///"]) == .applications)
        #expect(target(["applications:///org.gnome.Calculator.desktop"]) == nil)
    }
}
