# Font Book: plan

2026-12-14

## Summary

Font Book lists the fonts installed on the computer, previews them, shows what is in a font file, and installs and removes the user's fonts. It is one SwiftUI source that builds in two flavors:

- **Native**, a program on Cacao. Linux is the target; macOS is for development.
- **Apple**, a program on Apple's SwiftUI, for macOS.

It is a native app, never an AppRuntime guest, because it reads every font on the system and writes to the user's font folder. The plan's rule for future apps puts it there for the same reason as Files and Settings.

The work splits into five parts, in this order:

1. Listing and reading fonts in PureSwift/FontConfig.
2. Drawing a font from a file in Cacao.
3. FontBookCore, the model, with a fontconfig backend for Linux and a Core Text backend for macOS.
4. The app's views and programs.
5. Packaging for the image.

Two features that look small are not:

- **Previewing a font that isn't installed.** Cacao today finds fonts only by name.
- **Previews of complex scripts.** Cacao draws one glyph per character, with no shaping.

## What exists

| Piece | State |
| --- | --- |
| Cacao's `Font.custom(name, size:)` | Works. Silica finds the font through Core Text on macOS, and fontconfig and Cairo on Linux. Names that contain "-" can't be matched on Linux. |
| A font from a file | Silica's `CairoFontHandle(file:)` loads a face from a path, but only the first face of a file. Nothing in Cacao's `Font` reaches it. |
| Text shaping | One glyph per Unicode scalar, with no HarfBuzz. Arabic, Indic scripts and ligatures draw wrongly. HarfBuzz 15.2 is in the image but Cacao doesn't use it. |
| PureSwift/FontConfig | Has `Pattern`, `match` and `substitute`. Has nothing to list fonts (`FcFontList`), read a font file (`FcFreeTypeQueryAll`), add fonts, rescan, or read a font's languages and character set. |
| The image | fontconfig 2.17.1, the DejaVu and Liberation fonts, and `fonts.conf` reading `$XDG_DATA_HOME/fonts` and `~/.fonts`. |
| Opening a font from Files | Files opens files with `xdg-open`, so Font Book needs a desktop entry with font MIME types. |
| Icon | elementary 8.2 has `font-x-generic`, but no app icon for fonts. |

## Parts

### 1. PureSwift/FontConfig: listing and reading

Add to the Swift package, through a PR to PureSwift/FontConfig:

- `FontConfiguration.fonts(matching:keys:) -> [Pattern]`, using `FcFontList` with an `FcObjectSet`.
- `FontConfiguration.faces(inFile:) -> [Pattern]`, using `FcFreeTypeQueryAll`, which reads every face in a collection (`.ttc`).
- `FontConfiguration.bringUpToDate()`, using `FcInitBringUptoDate`, and `reload()`, using `FcInitReinitialize`, to see fonts installed after start-up. The first does nothing until fontconfig's rescan interval has passed.
- Reading values of more types:
  - every value of a key, for families and styles in several languages;
  - `Bool`, for `variable` and `outline`;
  - `Double`, for weight ranges;
  - languages, as `[String]` from the `FcLangSet`;
  - the number of characters a font covers, from `FcCharSetCount`.
- Tests on Linux against DejaVu, and against a temporary configuration that lists only a test folder.

### 2. Cacao: a font from a file

Through a PR to Cacao `develop`:

- `Font.custom(file: URL, index: Int = 0, size: CGFloat)`, a new `Provider` case.
- `SilicaTextEngine` resolves the new case:
  - on Linux, through `CairoFontHandle(file:)`, extended to take a face index;
  - on macOS, through a Quartz handle made with `CTFontManagerCreateFontDescriptorsFromURL`.
- A character the font lacks draws as that font's missing glyph, never in a fallback font, so a preview shows what the font itself has.
- Tests: a face from a file measures and draws, and the second face of a `.ttc` file is reachable.

This is also how Font Book previews faces whose names contain "-", and faces fontconfig would match to another font.

### 3. FontBookCore: the model

FontBookCore uses Foundation and has no UI. It contains:

- **`FontFace`**, one face, identified by its file and index:
  - family, style, full name and PostScript name;
  - weight, width and slant;
  - format, and whether it is variable;
  - its location: system, user, or a file that isn't installed.
- **`FontFamily`**, faces grouped by family and sorted by weight, width and slant.
- **`FontLibrary`**, the backend, with these calls: list the faces; read the faces in a file; install files; remove a face's file; and a stream of changes.
- **Two backends, chosen by platform rather than by flavor.** That way the Native flavor on macOS uses Core Text too.
  - **`FontConfigLibrary` (Linux):**
    - Lists faces with `FcFontList`.
    - Installs by copying into `$XDG_DATA_HOME/fonts`, then rescans.
    - Removes a user's font by moving it to the trash, as Files does.
    - System fonts are read-only.
  - **`CoreTextLibrary` (macOS):**
    - Lists faces with `CTFontManagerCopyAvailableFontURLs`.
    - Reads a file with `CTFontManagerCreateFontDescriptorsFromURL`.
    - Installs by copying into `~/Library/Fonts`; removes by moving to the trash.
- **`OpenTypeFile`, a small reader in pure Swift.** It is the same on both platforms and tested with fixture fonts. It reads:
  - the table directory, and the headers of collections;
  - `name`: copyright, designer, license and its URL, description, version, and the font's own sample text;
  - `OS/2`: vendor, weight class, what the font looks like, and whether the license lets the font be embedded;
  - `fvar`: the axes and named instances of a variable font.

  Neither fontconfig nor Core Text gives the copyright, designer or license, and the info pane needs them.
- **Validation before installing.** A file must be one that FreeType or Core Text can read. If it shares a PostScript name with an installed face, the app warns that it duplicates that face.
- **Search** by family, style, language and format.
- **Filter** by category and fixed width, for whole families, as their regular face is, or the nearest to it that has a category:
  - The category is sans serif, serif, script, display or symbols. It comes from `OS/2`: script, display and symbols from PANOSE, and the rest from the family class and then PANOSE. A name with a word such as "Symbols" or "Emoji" counts before that, and one with "Sans" or "Serif" after it. A font that says none of these is only listed under any category.
  - Fixed width comes from fontconfig's spacing or Core Text's monospace trait, or else from what the font says in `post` or PANOSE: fontconfig measures every character, and Noto Sans Mono has some that are wider. Fonts of symbols and emoji don't count.

The fontconfig backend is only in the Native flavor: the guest flavor is also built with the static SDK, which has no fontconfig. `OpenTypeFile` reads the `cmap` table too, for the characters a font covers, as the Characters view needs them on both platforms.

### 4. FontBook: the views and programs

FontBook takes Settings' arrangement: the views and model belong to the main actor. It is laid out for a phone-width window first, and its split view collapses to one column.

- **Scope:** All, My Fonts or System, picked above the list of families rather than in a sidebar of its own, so that a phone-width window has one screen fewer. Collections come in a later phase.
- **Filter:** a pop-up menu for the category and one for the width, under the scope.
- **List of families**, each with its number of faces, and a search field.
- **Preview** of the selected family or face. It has three views:
  - **Sample:** the font's own sample text, or a pangram. Each face appears on its own line. The text is editable and a slider sets the size.
  - **Characters:** a grid of the characters the font covers. Each cell is drawn as `Text` of one character, which needs no glyph-ID API.
  - **Info:** names, version, designer, copyright, license, file, format, languages, number of characters, and a variable font's axes.
- **Install:** opening a font file shows its faces and an Install button. A file can be opened from Files, from the command line (`font-book file.otf`), or with the Open command.
- **Remove:** for the user's own fonts only. It moves the file to the trash and confirms first.
- **`FontPreview.font(for:size:)`**, where the two flavors differ:
  - Native: Cacao's `Font.custom(file:index:size:)`, from part 2.
  - Apple: `Font(CTFont)`, made from the face's descriptor.

The programs:

- `FontBookNative/main.swift` runs `FontBookApp.main()` under Native or Apple. Under Guest it prints that the app is a program, as the other programs do.
- Commands:
  - `swift run --traits Native font-book`
  - `swift run --traits Apple font-book`

### 5. Packaging

**CMakeLists.txt:**
- `COREAPPS_BUILD_FONT_BOOK`, which needs the FontConfig module installed beside Cacao's;
- the app is `org.pureswift.fontbook`, run as `font-book`, with the icon theme's `font-x-generic`.

**`cmake/modules/CoreAppsSupport.cmake`:**
- `coreapps_add_app` names the program's Swift module from `MODULE`, since an app's name can have a space in it.
- `MIMETYPES` gives the types an app opens, written as `MimeType=` in the desktop entry, with `%F` on its command. Font Book's have `font/sfnt` among them: `xdg-mime` goes by a file's contents, and calls a TrueType font that.

**`Bundle/run.sh`** changes to the bundle's folder, so it first makes paths to existing files absolute: `font-book Some.ttf` works in the font's folder.

**Elsewhere:**
- buildroot-ports: `swift-fontconfig`, `cacao` and `core-apps` at commits with what Font Book uses, `swift-fontconfig` as a dependency, and an option for the app.
- swift-linux: the option in `image.config`, and the pin.

## Order and checks

| Step | Repo | Checked by |
| --- | --- | --- |
| 1. Listing and reading in FontConfig | PureSwift/FontConfig | Tests in the Debian VM |
| 2. A font from a file | Cacao | Tests on macOS and in the VM |
| 3. FontBookCore | core-apps | Tests on macOS (Core Text) and in the VM (fontconfig, with a temporary `XDG_DATA_HOME` and fonts configuration) |
| 4. Views and programs | core-apps | Native: the VM's headless Cacao session, with screenshots. Apple: run on this Mac. |
| 5. Packaging | core-apps, buildroot-ports, swift-linux | CMake build and install in a container, opening a `.ttf` with `xdg-open`; a CI image booted in QEMU; open a `.ttf` from Files and install it |

Steps 1 and 2 don't depend on each other and can run at the same time. Step 3 needs step 1. In step 4, the Native preview needs step 2, but the Apple flavor can start once step 3 is done.

## Later

- **Collections**, stored in `$XDG_CONFIG_HOME/fontbook/collections.json`, and in Application Support on macOS.
- **Turning fonts off and on.** On Linux, a `rejectfont` rule in `$XDG_CONFIG_HOME/fontconfig/conf.d/`. macOS has no public API for this, so the Apple flavor leaves it out.
- **Resolving duplicates:** keep one copy and send the others to the trash.
- **Variable fonts:** a slider per axis in the preview. This needs Cacao to pass axis values to Silica.

## Risks

- **No shaping in Cacao.** Until Cacao shapes text with HarfBuzz, previews of Arabic, Indic and other complex scripts are wrong on Linux. Font Book should say so beside those previews rather than hide them.
- **Running apps don't see new fonts.** On Linux, a program sees an installed font only after fontconfig rescans. Cacao never asks it to, so apps already open won't see the font until they restart. A later change in Cacao could call `FcInitBringUptoDate` when the font folder changes.
- **Fixture fonts.** The tests need fonts with known names and tables. Use small fonts under the OFL, or subsets of DejaVu, and keep their licenses with them.

## Decisions to make

- **Name:**
  - "Font Book", with the program `font-book`.
  - Or "Fonts", to match the generic names of the other core apps (Files, Images, Music).
- **Where fonts install:**
  - Recommended: the user's folder only.
  - System-wide (`/usr/local/share/fonts`) would need a privileged helper, which nothing in the core apps has yet.
- **Whether turning fonts off belongs in the first version:**
  - Recommended: no, since only Linux can do it.
