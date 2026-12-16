//
//  main.swift
//  CoreApps
//

// The system monitor as a program, on Cacao or on Apple's SwiftUI:
//
//     swift run --traits Native system-monitor
//     swift run --traits Apple system-monitor

#if Native || Apple

import SystemMonitor

SystemMonitorApp.main()

#else

print("system-monitor is a program: build it with --traits Native, or --traits Apple.")

#endif
