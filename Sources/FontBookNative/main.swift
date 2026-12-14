//
//  main.swift
//  CoreApps
//

// The font book as a program, on Cacao or on Apple's SwiftUI:
//
//     swift run --traits Native font-book [font files to open]
//     swift run --traits Apple font-book [font files to open]

#if Native || Apple

import FontBook

FontBookApp.main()

#else

print("font-book is a program: build it with --traits Native, or --traits Apple.")

#endif
