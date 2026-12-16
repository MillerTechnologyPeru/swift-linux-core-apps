//
//  main.swift
//  CoreApps
//

// Screenshot as a program on Cacao:
//
//     screenshot                     the app
//     screenshot --screen [...]      a screenshot, with CacaoScreenshot's
//                                    options, and no window
//     swift run --traits Native screenshot

#if Native

import Foundation
import Screenshot
import ScreenshotCore

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.isEmpty {
    ScreenshotApp.main()
} else if let tool = ScreenshotTool.locate() {
    // The command: the tool takes it, with the options given.
    let process = Process()
    process.executableURL = tool
    process.arguments = arguments
    do {
        try process.run()
        process.waitUntilExit()
        exit(process.terminationStatus)
    } catch {
        FileHandle.standardError.write(Data("screenshot: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
} else {
    FileHandle.standardError.write(Data("screenshot: \(ScreenshotTool.program) isn't installed\n".utf8))
    exit(1)
}

#else

print("screenshot is a program on Cacao: build it with --traits Native.")

#endif
