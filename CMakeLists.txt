# Builds the native apps, Calculator, Files, Software, Settings, Font Book and
# System Monitor, as programs on Cacao for a system image (Buildroot and the
# like), and installs each as an AppRuntime app bundle of format version 1:
#
#   <prefix>/lib/linux-app/<id>.app/{manifest.json, run.sh, bin/<arch>/<program>}
#
# with a launcher in <prefix>/bin that runs the bundle's run.sh, a desktop
# entry in <prefix>/share/applications that docks and app menus list, and, for
# Files, the registrations of the desktop portal's file chooser. Swift, Cacao,
# DBus, HardwareKit, FontConfig and SDL3 are the installed ones, found where the compiler finds its own
# modules, or in search paths given in CMAKE_Swift_FLAGS.
#
# SwiftPM (Package.swift) stays the way to develop and test the apps, and
# Scripts/native-bundle.sh the way to bundle a SwiftPM build.

cmake_minimum_required(VERSION 3.22...4.2)

if(POLICY CMP0157)
  cmake_policy(SET CMP0157 NEW)
endif()

project(CoreApps
  LANGUAGES C Swift)

option(COREAPPS_BUILD_CALCULATOR "Build Calculator" ON)
option(COREAPPS_BUILD_FILES "Build Files" ON)
option(COREAPPS_BUILD_SOFTWARE "Build Software" ON)
option(COREAPPS_BUILD_SETTINGS "Build Settings" ON)
option(COREAPPS_BUILD_FONT_BOOK "Build Font Book" ON)
option(COREAPPS_BUILD_SYSTEM_MONITOR "Build System Monitor" ON)
option(COREAPPS_BUILD_BROWSER "Build Browser, whose pages are WPE WebKit's" ON)
option(COREAPPS_BUILD_SCREENSHOT "Build Screenshot, which runs the shell's CacaoScreenshot" ON)
set(COREAPPS_VERSION "0.1" CACHE STRING "The apps' version, in their manifests")
set(COREAPPS_BUILD "1" CACHE STRING "The apps' build number, in their manifests")

set(CMAKE_Swift_LANGUAGE_VERSION 6)

set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_Swift_MODULE_DIRECTORY ${CMAKE_BINARY_DIR}/swift)

list(APPEND CMAKE_MODULE_PATH ${PROJECT_SOURCE_DIR}/cmake/modules)
include(CoreAppsSupport)

# The apps' modules are linked into their programs, as the programs are the
# only thing that uses them.
set(BUILD_SHARED_LIBS OFF)

# The Native trait: the flavor of apps that are programs on Cacao.
add_compile_options("$<$<COMPILE_LANGUAGE:Swift>:SHELL:-DNative>")

coreapps_add_module(AppUI)
target_link_libraries(AppUI PUBLIC Cacao CacaoSDL)

coreapps_add_module(CoreAppsUI)
target_link_libraries(CoreAppsUI PUBLIC AppUI)

if(COREAPPS_BUILD_CALCULATOR)
  coreapps_add_module(CalculatorCore)

  coreapps_add_module(Calculator)
  target_link_libraries(Calculator PUBLIC AppUI CoreAppsUI CalculatorCore)

  coreapps_add_app(
    ID org.pureswift.calculator
    NAME Calculator
    DESCRIPTION "Add, subtract, multiply and divide"
    ICON accessories-calculator
    EXECUTABLE calculator
    MODULE Calculator
    SOURCE Sources/CalculatorNative/main.swift
    CATEGORIES Utility Calculator)
endif()

# The file manager's model, whose trash Font Book moves fonts to, and which
# knows the installed apps for Settings. System Monitor writes sizes as it does.
if(COREAPPS_BUILD_FILES OR COREAPPS_BUILD_FONT_BOOK OR COREAPPS_BUILD_SETTINGS
    OR COREAPPS_BUILD_SCREENSHOT OR COREAPPS_BUILD_SYSTEM_MONITOR)
  coreapps_add_module(FilesCore)
endif()

# What the desktop's settings are, which Files follows for disks put in.
if(COREAPPS_BUILD_FILES OR COREAPPS_BUILD_SETTINGS)
  coreapps_add_module(SettingsCore)
  target_link_libraries(SettingsCore PUBLIC FilesCore DBus HardwareKit HardwareKitDBus)
endif()

if(COREAPPS_BUILD_FILES)
  coreapps_add_module(FilesPortal)
  target_link_libraries(FilesPortal PUBLIC FilesCore DBus)

  coreapps_add_module(FilesVolumes)
  target_link_libraries(FilesVolumes PUBLIC FilesCore DBus)

  coreapps_add_module(Files)
  target_link_libraries(Files PUBLIC
    AppUI CoreAppsUI FilesCore FilesPortal FilesVolumes SettingsCore CacaoHost CacaoIconTheme)

  coreapps_add_app(
    ID org.pureswift.files
    NAME Files
    DESCRIPTION "Browse, search and manage files and folders"
    ICON system-file-manager
    EXECUTABLE files
    MODULE Files
    SOURCE Sources/FilesNative/main.swift
    CATEGORIES System FileTools FileManager
    MIMETYPES inode/directory)

  # The desktop portal's file chooser: its registration with
  # xdg-desktop-portal, and the D-Bus activation that starts it for a request.
  configure_file(
    Data/org.freedesktop.impl.portal.desktop.cacao.files.service.in
    ${CMAKE_BINARY_DIR}/org.freedesktop.impl.portal.desktop.cacao.files.service
    @ONLY)
  install(FILES
      ${CMAKE_BINARY_DIR}/org.freedesktop.impl.portal.desktop.cacao.files.service
    DESTINATION share/dbus-1/services)
  install(FILES Data/cacao-files.portal
    DESTINATION share/xdg-desktop-portal/portals)
endif()

if(COREAPPS_BUILD_BROWSER)
  # Web pages through PureSwift/WebKit's CacaoWebKit, which opens WPE WebKit
  # when the program runs.
  coreapps_add_module(AppWeb)
  target_link_libraries(AppWeb PUBLIC AppUI CacaoWebKit)

  coreapps_add_module(BrowserCore)

  coreapps_add_module(Browser)
  # Browser's views and pages belong to the main actor, as SwiftPM builds
  # them.
  target_compile_options(Browser PRIVATE
    "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-default-isolation MainActor>")
  target_link_libraries(Browser PUBLIC AppUI CoreAppsUI AppWeb BrowserCore)

  coreapps_add_app(
    ID org.pureswift.browser
    NAME Browser
    DESCRIPTION "Browse the web"
    ICON web-browser
    EXECUTABLE browser
    MODULE Browser
    SOURCE Sources/BrowserNative/main.swift
    CATEGORIES Network WebBrowser
    MIMETYPES text/html x-scheme-handler/http x-scheme-handler/https)
endif()

if(COREAPPS_BUILD_SCREENSHOT)
  coreapps_add_module(ScreenshotCore)
  target_link_libraries(ScreenshotCore PUBLIC FilesCore)

  coreapps_add_module(Screenshot)
  # Screenshot's views and model belong to the main actor, as SwiftPM
  # builds them.
  target_compile_options(Screenshot PRIVATE
    "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-default-isolation MainActor>")
  target_link_libraries(Screenshot PUBLIC AppUI CoreAppsUI FilesCore ScreenshotCore)

  coreapps_add_app(
    ID org.pureswift.screenshot
    NAME Screenshot
    DESCRIPTION "Take pictures of the screen, a window or an area"
    ICON accessories-screenshot-tool
    EXECUTABLE screenshot
    MODULE Screenshot
    SOURCE Sources/ScreenshotNative/main.swift
    CATEGORIES Utility Graphics)
endif()

if(COREAPPS_BUILD_SOFTWARE)
  coreapps_add_module(SoftwareCore)

  coreapps_add_module(Software)
  # Software's views and model belong to the main actor, as SwiftPM builds
  # them.
  target_compile_options(Software PRIVATE
    "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-default-isolation MainActor>")
  target_link_libraries(Software PUBLIC AppUI CoreAppsUI SoftwareCore)

  coreapps_add_app(
    ID org.pureswift.software
    NAME Software
    DESCRIPTION "Find, install and update apps"
    ICON system-software-install
    EXECUTABLE software
    MODULE Software
    SOURCE Sources/SoftwareNative/main.swift
    CATEGORIES System PackageManager)
endif()

if(COREAPPS_BUILD_SETTINGS)
  # The sound server's client. Without libpulse it's made of stubs, and
  # the Sound pane says there's no sound server.
  find_package(PkgConfig REQUIRED)
  pkg_check_modules(PULSE libpulse)
  add_library(CSound STATIC Sources/CSound/sound.c)
  set_target_properties(CSound PROPERTIES POSITION_INDEPENDENT_CODE ON)
  target_include_directories(CSound
    PUBLIC ${PROJECT_SOURCE_DIR}/Sources/CSound/include
    PRIVATE ${PULSE_INCLUDE_DIRS})
  if(PULSE_FOUND)
    # The library alone: its pkg-config file also asks for -pthread, which
    # the Swift compiler, linking the program, doesn't take.
    target_link_libraries(CSound PRIVATE ${PULSE_LINK_LIBRARIES})
  else()
    message(WARNING "libpulse wasn't found, so Settings can't change the sound")
  endif()

  coreapps_add_module(Settings)
  # Settings' views belong to the main actor, as SwiftPM builds them.
  target_compile_options(Settings PRIVATE
    "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-default-isolation MainActor>")
  target_link_libraries(Settings PUBLIC AppUI CoreAppsUI FilesCore SettingsCore CSound)

  coreapps_add_app(
    ID org.pureswift.settings
    NAME Settings
    DESCRIPTION "Appearance, displays, Wi-Fi, Bluetooth and power"
    ICON preferences-system
    EXECUTABLE settings
    MODULE Settings
    SOURCE Sources/SettingsNative/main.swift
    CATEGORIES Settings)

  # What changes your password, name and number, run as root by pkexec, and
  # the policy that lets it.
  install(PROGRAMS Data/core-apps-account DESTINATION libexec)
  configure_file(
    Data/org.pureswift.coreapps.account.policy.in
    ${CMAKE_BINARY_DIR}/org.pureswift.coreapps.account.policy
    @ONLY)
  install(FILES
      ${CMAKE_BINARY_DIR}/org.pureswift.coreapps.account.policy
    DESTINATION share/polkit-1/actions)
endif()

if(COREAPPS_BUILD_FONT_BOOK)
  coreapps_add_module(FontBookCore)
  target_link_libraries(FontBookCore PUBLIC FilesCore FontConfig)

  coreapps_add_module(FontBook)
  # Font Book's views and model belong to the main actor, as SwiftPM builds
  # them.
  target_compile_options(FontBook PRIVATE
    "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-default-isolation MainActor>")
  target_link_libraries(FontBook PUBLIC AppUI CoreAppsUI FontBookCore)

  coreapps_add_app(
    ID org.pureswift.fontbook
    NAME "Font Book"
    DESCRIPTION "Look at fonts, install and remove them"
    ICON font-x-generic
    EXECUTABLE font-book
    MODULE FontBook
    SOURCE Sources/FontBookNative/main.swift
    CATEGORIES Utility
    # xdg-mime goes by a file's contents, which make a TrueType font font/sfnt.
    MIMETYPES
      font/sfnt font/ttf font/otf font/collection font/woff font/woff2
      application/x-font-ttf application/x-font-otf application/vnd.ms-opentype)
endif()

if(COREAPPS_BUILD_SYSTEM_MONITOR)
  coreapps_add_module(SystemMonitorCore)
  target_link_libraries(SystemMonitorCore PUBLIC FilesCore)

  coreapps_add_module(SystemMonitor)
  # System Monitor's views and model belong to the main actor, as SwiftPM
  # builds them.
  target_compile_options(SystemMonitor PRIVATE
    "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-default-isolation MainActor>")
  target_link_libraries(SystemMonitor PUBLIC AppUI CoreAppsUI FilesCore SystemMonitorCore)

  coreapps_add_app(
    ID org.pureswift.systemmonitor
    NAME "System Monitor"
    DESCRIPTION "See how busy the computer is, and end programs"
    ICON utilities-system-monitor
    EXECUTABLE system-monitor
    MODULE SystemMonitor
    SOURCE Sources/SystemMonitorNative/main.swift
    CATEGORIES System Monitor)
endif()
