//
//  ScreenAwake.swift
//  CoreApps
//

#if Native
import CSDL3
#endif

/// Keeps the screen from dimming and turning off while a video plays, with
/// nobody touching anything. AVFoundation's player does it by itself, and
/// for a guest it's the host's. Views call it, on the main thread.
enum ScreenAwake {

    static func set(_ isAwake: Bool) {
        #if Native
        _ = isAwake ? SDL_DisableScreenSaver() : SDL_EnableScreenSaver()
        #else
        _ = isAwake
        #endif
    }
}
