//
//  main.swift
//  CoreApps
//

// The file manager as a program, on Cacao or on Apple's SwiftUI:
//
//     swift run --traits Native files [folder]
//     swift run --traits Apple files [folder]
//
// With `--trash`, or `trash:///` in the folder's place, it opens at the
// trash, which is how the dock shows it:
//
//     files --trash
//
// On Cacao it also draws the desktop, as the session starts it: the
// wallpaper and the Desktop folder's icons, in the background layer of the
// screen. A picture named with `--wallpaper` is drawn instead of the one chosen
// from the desktop's menu.
//
//     files --desktop [--wallpaper image.jpg]
//
// It is also the desktop portal's file chooser, which D-Bus starts with
// `--file-chooser` for an app's request (`--desktop` serves it too):
//
//     files --file-chooser

#if Native || Apple

import Files

#if Native
if FilesApp.isFileChooser {
    FilesApp.runFileChooser()
} else {
    FilesApp.main()
}
#else
FilesApp.main()
#endif

#else

print("files is a program: build it with --traits Native, or --traits Apple.")

#endif
