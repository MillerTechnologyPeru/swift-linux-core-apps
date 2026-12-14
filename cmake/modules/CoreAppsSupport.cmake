# Where the apps install, and how their modules and bundles are added.
# GNUInstallDirs asks for the library directory of a language that isn't set.
set(CMAKE_INSTALL_LIBDIR lib CACHE PATH "Not used: no libraries are installed")
include(GNUInstallDirs)

# The bundle's architecture identifier (BundleFormat.md §3.1), from the
# target's processor.
if(NOT COREAPPS_BUNDLE_ARCH)
  set(processor "${SWIFT_SYSTEM_ARCH}")
  if(NOT processor)
    set(processor "${CMAKE_SYSTEM_PROCESSOR}")
  endif()
  if(processor MATCHES "^(aarch64|arm64)$")
    set(COREAPPS_BUNDLE_ARCH arm64)
  elseif(processor MATCHES "^(x86_64|amd64)$")
    set(COREAPPS_BUNDLE_ARCH x86_64)
  elseif(processor MATCHES "^i[3-6]86$")
    set(COREAPPS_BUNDLE_ARCH i386)
  elseif(processor MATCHES "^armv([5-7])")
    set(COREAPPS_BUNDLE_ARCH armv${CMAKE_MATCH_1})
  elseif(processor MATCHES "^(powerpc|ppc)$")
    set(COREAPPS_BUNDLE_ARCH ppc)
  else()
    message(FATAL_ERROR "No bundle architecture for ${processor}: set COREAPPS_BUNDLE_ARCH")
  endif()
endif()

set(COREAPPS_INSTALL_BUNDLEDIR "lib/linux-app" CACHE STRING
  "Where app bundles install, under the prefix")

# Adds one of the apps' Swift modules, named for it, from the sources in
# Sources/<name>.
#
#   coreapps_add_module(<name>)
function(coreapps_add_module name)
  file(GLOB_RECURSE sources CONFIGURE_DEPENDS
    ${PROJECT_SOURCE_DIR}/Sources/${name}/*.swift)
  add_library(${name} STATIC ${sources})
  set_target_properties(${name} PROPERTIES
    INTERFACE_INCLUDE_DIRECTORIES ${CMAKE_Swift_MODULE_DIRECTORY}
    POSITION_INDEPENDENT_CODE ON)
endfunction()

# Adds an app: its program, from the entry point's main.swift and linked with
# the app's module, and installs its bundle, a launcher in bin and a desktop
# entry, <id>.desktop, in share/applications, with the icon and categories
# given. The icon is a name looked up in the icon theme. An app with MIME types
# opens files of them, which it's given as arguments.
#
#   coreapps_add_app(ID <id> NAME <name> DESCRIPTION <text> ICON <icon>
#     EXECUTABLE <program> MODULE <module> SOURCE <main.swift>
#     CATEGORIES <category>...
#     [MIMETYPES <type>...])
function(coreapps_add_app)
  cmake_parse_arguments(APP "" "ID;NAME;DESCRIPTION;ICON;EXECUTABLE;MODULE;SOURCE" "CATEGORIES;MIMETYPES" ${ARGN})

  # The program's target is named apart from its module, which only differs
  # from the app's by case. Its own module is named for the app's, as the
  # app's name can have a space in it.
  add_executable(${APP_EXECUTABLE}-program ${PROJECT_SOURCE_DIR}/${APP_SOURCE})
  set_target_properties(${APP_EXECUTABLE}-program PROPERTIES
    OUTPUT_NAME ${APP_EXECUTABLE}
    Swift_MODULE_NAME ${APP_MODULE}Program
    BUILD_WITH_INSTALL_RPATH ON
    # <bundle>/bin/<arch>, up to the system's libraries.
    INSTALL_RPATH "\$ORIGIN/../../../..")
  target_link_libraries(${APP_EXECUTABLE}-program PRIVATE ${APP_MODULE})

  set(BUNDLE_ID ${APP_ID})
  set(BUNDLE_NAME ${APP_NAME})
  set(BUNDLE_DESCRIPTION ${APP_DESCRIPTION})
  set(BUNDLE_EXECUTABLE ${APP_EXECUTABLE})
  set(BUNDLE_ARCH ${COREAPPS_BUNDLE_ARCH})
  set(BUNDLE_VERSION ${COREAPPS_VERSION})
  set(BUNDLE_BUILD ${COREAPPS_BUILD})
  configure_file(${PROJECT_SOURCE_DIR}/Bundle/manifest.json.in
    ${CMAKE_BINARY_DIR}/bundles/${APP_ID}.manifest.json @ONLY)

  set(bundle ${COREAPPS_INSTALL_BUNDLEDIR}/${APP_ID}.app)
  install(TARGETS ${APP_EXECUTABLE}-program
    RUNTIME DESTINATION ${bundle}/bin/${COREAPPS_BUNDLE_ARCH})
  install(FILES ${CMAKE_BINARY_DIR}/bundles/${APP_ID}.manifest.json
    DESTINATION ${bundle}
    RENAME manifest.json)
  install(PROGRAMS ${PROJECT_SOURCE_DIR}/Bundle/run.sh
    DESTINATION ${bundle})

  # The desktop entry, which docks and app menus list. A window's Wayland
  # app ID is the program's name, which StartupWMClass gives.
  set(BUNDLE_COMMAND ${CMAKE_INSTALL_FULL_BINDIR}/${APP_EXECUTABLE})
  set(BUNDLE_MIMETYPES "")
  if(APP_MIMETYPES)
    string(APPEND BUNDLE_COMMAND " %F")
    list(JOIN APP_MIMETYPES ";" types)
    set(BUNDLE_MIMETYPES "MimeType=${types};\n")
  endif()
  set(BUNDLE_ICON ${APP_ICON})
  list(JOIN APP_CATEGORIES ";" BUNDLE_CATEGORIES)
  if(BUNDLE_CATEGORIES)
    string(APPEND BUNDLE_CATEGORIES ";")
  endif()
  configure_file(${PROJECT_SOURCE_DIR}/Bundle/app.desktop.in
    ${CMAKE_BINARY_DIR}/applications/${APP_ID}.desktop @ONLY)
  install(FILES ${CMAKE_BINARY_DIR}/applications/${APP_ID}.desktop
    DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)

  # `files` and `settings` on the path, which start the bundle.
  install(CODE "
    file(MAKE_DIRECTORY \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/bin\")
    file(CREATE_LINK \"../${bundle}/run.sh\"
      \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/bin/${APP_EXECUTABLE}\" SYMBOLIC)")
endfunction()
