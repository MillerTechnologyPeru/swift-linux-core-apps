//
//  BackgroundWork.swift
//  CoreApps
//

import Foundation

/// Runs changes to files that may take long on threads of their own, away
/// from the one that draws.
public enum BackgroundWork {

    private static let running = DispatchGroup()

    /// Has the program end only once the work is done: closing the last
    /// window ends it, and a copy asked for goes on without it.
    private static let endsFirst: Void = {
        atexit { BackgroundWork.running.wait() }
    }()

    /// Does something on a thread of its own, and gives what came of it.
    public static func run<Value: Sendable>(_ body: @escaping @Sendable () throws -> Value) async throws -> Value {
        _ = endsFirst
        running.enter()
        return try await withCheckedThrowingContinuation { continuation in
            let thread = Thread {
                let result = Result(catching: body)
                running.leave()
                continuation.resume(with: result)
            }
            // Folders may be deep, and each takes some of it.
            thread.stackSize = 8 << 20
            thread.name = "FilesCoreWork"
            thread.start()
        }
    }
}
