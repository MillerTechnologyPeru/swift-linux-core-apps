# Files: parity with GNOME Files

2026-11-20, updated 2026-12-15

What the file manager does beside what GNOME Files does, feature by feature. The list of GNOME's features comes from its user help; the app was written from that behaviour, not from GNOME's source. Network folders are left out on purpose.

"Tried" says where a feature was last used by hand. Everything under `FilesCore` also has tests, which run on Linux.

## Summary

| Area | Done | Partly | Missing |
| --- | --- | --- | --- |
| Navigation and sidebar | 7 | 1 | 4 |
| Views and sorting | 6 | 1 | 4 |
| Search | 6 | 0 | 2 |
| Selection | 4 | 0 | 2 |
| File operations | 13 | 2 | 5 |
| Trash | 5 | 1 | 1 |
| Properties and permissions | 8 | 1 | 1 |
| Drives and volumes | 5 | 0 | 0 |
| Preferences | 4 | 0 | 2 |
| **All** | **58** | **6** | **20** |

## Navigation and sidebar

| GNOME Files | Here | Tried |
| --- | --- | --- |
| Open folders in place | Done | Cacao, iOS |
| Sidebar of places | Done: Home and the `xdg-user-dirs` folders, Computer, Starred, Trash, beside the folder in a split view, and a screen of its own at a phone's width. The place shown is marked in it | Cacao, under the desktop's compositor, at a desktop's width; at a phone's width only that the folder shows with a way back to the places |
| Path bar, each folder a way up | Done; it doesn't scroll to its end in a deep folder | Cacao, iOS |
| Bookmarks: add, remove, rename | Done, in the file GTK's file choosers read | Read on Debian; adding not tried by hand |
| Starred | Done, in a file of the app's own; GNOME keeps its stars in Tracker, so the two don't share | Not by hand |
| Open with the default program | Done: the app `mimeapps.list` has for the file's type, which Settings chooses; `xdg-open` where there's none | The session's container |
| Open in a terminal | Done, with whichever terminal is installed | Not by hand |
| Back and forward | Partly: back only, as a phone has it | |
| Recent | Missing: needs `recently-used.xbel` read and written | |
| Type a path (Ctrl+L) | Missing | |
| Tabs and new windows | Missing | |
| Drag a folder to the sidebar | Missing: Cacao's drag and drop is within a window, and only the desktop uses it yet | |

## Views and sorting

| GNOME Files | Here | Tried |
| --- | --- | --- |
| List and grid | Done | List on Cacao and iOS; grid not by hand |
| Sort by name, modified, size, type | Done | iOS menu |
| Reverse the order | Done | Not by hand |
| Folders before files, or mixed | Done | Not by hand |
| Show hidden files | Done | iOS |
| Follow changes other apps make | Done on Linux, with inotify: the folder is read again once it's been quiet for a moment | Tests on Linux |
| Thumbnails | Partly: a picture file shows its picture, read from the file when it is one Cacao decodes (PNG, under 8 MB) and otherwise from the desktop's thumbnail cache (`~/.cache/thumbnails`, by the freedesktop naming) when another program has left one there. Files writes no thumbnails of its own, so a JPEG or a video nothing has thumbnailed keeps its symbol | Cacao, under the desktop's compositor |
| List columns to choose | Missing: rows show size and date only | |
| Grid captions and zoom | Missing | |
| Expandable folders in the list | Missing | |
| Type-ahead | Missing; the search field does the same job | |

## Search

| GNOME Files | Here | Tried |
| --- | --- | --- |
| Search this folder and below | Done; stops at 200 results | Not by hand |
| Whatever the case | Done | |
| Filter by kind | Done | |
| Filter by date | Done | |
| File names or full text | Done for text files up to 2 MB; no index, so it reads each file | |
| Results act like a folder | Done, with "Open Item Location" | |
| Indexed search locations | Missing: there is no index | |
| Search from the shell's overview | Missing: needs the shell | |

## Selection

| GNOME Files | Here | Tried |
| --- | --- | --- |
| Select several | Done, in a selection mode as phones have | iOS |
| Select all, invert | Done | Not by hand |
| Select items matching a pattern | Done, `*` and `?` | Not by hand |
| Act on the selection | Done: cut, copy, trash, rename, duplicate, link, compress, delete | Trash on iOS |
| Ctrl-click, Shift-click | Missing | |
| Rubber band | Missing | |

## File operations

| GNOME Files | Here | Tried |
| --- | --- | --- |
| New folder | Done | iOS |
| New document, from Templates | Done | Empty document on iOS |
| Rename | Done | Tests only |
| Rename several: template with numbers | Done | Tests only |
| Rename several: find and replace | Done | Tests only |
| Cut, copy, paste | Done, within the app | Copy and paste on iOS |
| Duplicate | Done | Linux |
| Make a link | Done | Not by hand |
| Compress | Done, to `.tar.gz` with the system's `tar` | Tests on Linux |
| Extract | Done for tar archives and zip, with `tar` and `unzip` | Tests on Linux |
| Undo and redo | Done for create, rename, move, trash and restore | Copies, on Linux |
| Delete for good, after asking | Done | Not by hand |
| Name conflicts when copying | Done: before anything is pasted, each item whose name is taken is asked about, or all at once: keep both, skip or replace. A folder is replaced whole; merging two is missing | Linux, in a virtual X11 screen |
| Progress, pause and cancel | Done but for pausing: see [Changes in the background](#changes-in-the-background) | Linux, in a virtual X11 screen |
| Clipboard shared with other apps | Missing: Cacao's clipboard carries text | |
| Drag and drop | Missing: Cacao's is within a window | |
| Open with another program | Done on Linux: the apps whose desktop entries have the file's type, and Always Use It to make one the usual | Not by hand |
| Rename music from its tags | Missing | |
| Scripts | Missing | |
| Preview with Space | Missing: needs the viewers | |

### Keys

| Keys | What they do |
| --- | --- |
| Ctrl+A, Escape | Select everything; stop selecting |
| Ctrl+C, Ctrl+X, Ctrl+V | Copy or cut what's selected; paste into the folder |
| Delete or Backspace | Move what's selected to the trash |
| Return | Rename what's selected |
| Ctrl+Shift+N | New folder |
| Ctrl+Z, Ctrl+Shift+Z | Undo and redo |
| Ctrl+H | Show hidden files, or hide them |

Cacao doesn't pass on the function keys yet, so F2 doesn't rename.

### Changes in the background

Copying, moving, duplicating, compressing, extracting, trashing, restoring, deleting and undoing run on threads of their own (`FilesCore/BackgroundWork.swift`), and one that takes longer than a moment shows at the bottom of the window, with how much is copied and a Stop button.

- **Whole or not at all.** A copy, an archive or an unpacked folder has a hidden name, `.….partial`, until it's whole. Stopped or failed, it's deleted, and what it was to replace is still there. Items finished before that stay, and can be undone.
- **To another disk**, a move is a copy, and the original is deleted only once that is whole.
- **What a copy keeps**: permissions, dates, extended attributes and links. Contents are shared with the original where the disk does that, as Btrfs, XFS and APFS do.
- **Stopping** happens inside a file being copied, but between two items being deleted. An undo that's stopped leaves the rest to undo.
- **Closing the window** doesn't stop a change: the program ends once it's done. Ending the session does, and may leave a `.partial` behind.
- **No progress to tell**: archives show only that they're being worked on.

## Trash

| GNOME Files | Here | Tried |
| --- | --- | --- |
| Move to trash | Done, to freedesktop.org's layout | iOS |
| See the trash | Done | iOS |
| Restore | Done, remaking the folder if it's gone | Tests only |
| Delete one item for good | Done | Tests only |
| Empty, after asking | Done | Not by hand |
| Trash on other volumes | Partly: such items are copied to the home trash rather than a trash on their own volume | |
| Clear the trash by age | Missing | |

## Properties and permissions

| GNOME Files | Here | Tried |
| --- | --- | --- |
| Name, type, size, parent folder | Done | Not by hand |
| Folder's contents and their size | Done; counts up to 20,000 items | |
| Free space | Done | |
| Accessed, modified, created | Done | |
| Owner, group, access for each | Done: the same four levels for folders and three for files | |
| Executable as program | Done | |
| Apply to enclosed files | Done; files keep their own execute bits | Tests only |
| Change the group | Partly: shown, not changed | |
| Image and video details | Missing: needs decoders | |
| Default program for a kind | Done, with Always Use It in Open With, and in Settings | |

## Drives and volumes

| GNOME Files | Here | Tried |
| --- | --- | --- |
| Volumes in the sidebar | Done, from UDisks2 on the system bus, mounted or not, without the system's own; they follow disks coming and going. Without UDisks, the mounted ones from `/proc/self/mounts` | A disk image as a loop device, under sway |
| Free space of each | Done | Sway |
| Mount, unmount and eject | Done through UDisks2: a tap mounts and opens, the eject button unmounts and then ejects the media, powers the drive off or detaches the disk image; Unmount in the menu | Sway, with polkit allowing it |
| Not allowed | Done: polkit's refusal is said plainly, naming the missing authentication agent | Sway, with no agent |
| "Volume is busy" | Done, as UDisks reports it | Tests only |
| What to do when media is inserted | Done by the desktop, as Settings has it | |

## Desktop

`files --desktop` draws the desktop as well as opening Files windows: a window in the background layer of the screen (a layer-shell surface on sway, anchored to every edge, under the menu bar and dock), which takes the keyboard only when clicked. It replaces swift-linux-shell's stand-in `CacaoDesktop`.

| GNOME (Desktop Icons) | Here | Tried |
| --- | --- | --- |
| Wallpaper | Done: a PNG or a JPEG, chosen in Settings or from the desktop's menu and kept in the desktop's settings as GNOME's is, one for light and one for dark, or named with `--wallpaper`; else the accent gradient | Sway |
| The Desktop folder's items as icons | Done, read again every two seconds; no Desktop folder shows none | Sway |
| Open with a double click | Done: folders in a Files window of the same program, files in their app | Sway |
| Select | Done, one at a time | Sway |
| Drag to rearrange | Done, snapping to a grid; places are kept in `~/.config/files/desktop.json` | Sway |
| New folder, move to trash | Done, from the menus | Sway |
| Paste | Missing: Files has no clipboard shared between windows | |
| Rename on the desktop, rubber band, several selected | Missing | |
| Drop files onto the desktop | Missing: Cacao's drag and drop is within a window | |

## File chooser

Files is the desktop portal's file chooser: xdg-desktop-portal hands it every app's Open and Save dialog (`org.freedesktop.impl.portal.FileChooser`), so a Cacao app, a Mac app on Perry (both through SDL's file dialogs) and a Flatpak GNOME app show the same one.

- Bus name `org.freedesktop.impl.portal.desktop.cacao.files`, registered by `Data/cacao-files.portal` (`UseIn=Cacao`). The desktop's `portals.conf` routes to it with `org.freedesktop.impl.portal.FileChooser=cacao-files`.
- D-Bus starts `files --file-chooser` for a request (`Data/org.freedesktop.impl.portal.desktop.cacao.files.service.in`). It opens a window per request and quits a minute after its last dialog closes. `files --desktop` serves the chooser too, when it gets the name first.
- `cmake -S Data -B build && cmake --install build` installs both files, and the program with `-DFILES_EXECUTABLE=…`.
- Each request has an `org.freedesktop.impl.portal.Request` object at its handle while it lasts; `Close` closes the dialog and ends the request with response 2.

| Portal option | Here |
| --- | --- |
| `OpenFile`, `SaveFile`, `SaveFiles` | Done |
| `multiple`, `directory` | Done: several files picked by clicking, or folders chosen instead of files |
| `filters`, `current_filter` | Done: globs (with `[…]`) and MIME types guessed from the name extension, as a popup; folders always show |
| `choices` | Done: popups, and checkboxes for choices without options |
| `current_name`, `current_folder`, `current_file` | Done |
| `accept_label` | Done, without its mnemonic's underscore |
| `files` (`SaveFiles`) | Done: each name in the folder chosen |
| Replacing an existing file | Asks first |
| `modal`, `parent_window` | Not yet: the dialog is a window of its own, not attached to the app's |
| Window title | The app's title shows in the dialog's header; the window is titled “Choose Files”, as Cacao has no per-window title |
| Recent files, previews | Missing |

## Preferences

| GNOME Files | Here | Tried |
| --- | --- | --- |
| Folders before files | Done, in the folder's menu | |
| Show hidden files | Done | |
| List or grid | Done | |
| Remembered between launches | Done, in `~/.local/share/files/settings.json` | |
| Single or double click | Missing; a tap opens, as on a phone | |
| Captions, thumbnails, columns | Missing | |

## Applications

Planned on 2026-12-13, alongside the shell's app grid (swift-linux-shell, `Documentation/Plan.md`, "All apps"). GNOME Files has no such place; this is the Finder's Applications folder, made from desktop entries.

- **`FilesCore/Applications.swift`.** A small desktop-entry reader, since core-apps doesn't depend on the shell: the same folders as the shell's `AppCatalog` (`XDG_DATA_HOME`, then `XDG_DATA_DIRS`, the first entry of an ID winning), the same rules for what's shown (`NoDisplay`, `Hidden`, `OnlyShowIn`/`NotShowIn` against `Cacao`, `TryExec`), and the same `Exec` splitting. Each app says where it came from: the system (`/usr/share`), the user (`~/.local/share`), Flatpak (its exports) or an AppRuntime bundle (`/var/lib/linux-app/.exports/share`). Launching follows the shell: a `Terminal=true` entry runs in the first of `FileOpener.terminals`.
- **`FilesCore/FolderWatcher.swift`.** inotify, as the shell's catalog watches: a folder not there yet through its nearest parent, and a reload 300 ms after the last change. It keeps Applications current, and the folder views, which watch one folder without those below it.
- **The place.** `Place.applications`, "Applications" (`square.grid.2x2`) in the sidebar after the home folders and before Starred. `LaunchTarget` takes `--applications` and `applications:///`, as it takes the trash, so `files --applications` opens it. Not in the Open and Save dialogs.
- **`ApplicationsView`.** The folder's grid and list, with icons from the icon theme, and Files' search field. Double-click or Return opens the app. Its menu: Open, Show in Enclosing Folder (the entry's file), and Get Info (name, command, source, file). Move to Trash only for an entry in `~/.local/share/applications`; the system's aren't removed here, and Flatpak apps are removed with `flatpak` or a store.
- **`/data/apps`** stays a folder, where Files shows each bundle by its app's name and starts it when opened. Applications is the complete list; the folder has no sidebar row of its own.
- **Tests (FilesCoreTests).** The reader, the order of folders and duplicate IDs, the launch target, and the watcher, a folder reached through a symlink included.

State on 2026-12-13: written, and tried in a headless Cacao session with `files --applications`.

- **Written.** `Applications`, `FolderWatcher` and the place, as planned. Icons come from the desktop's icon theme through Cacao's `CacaoIconTheme`, as the shell finds them: the theme named in the shell's settings, then Adwaita, each with what it inherits and hicolor. A PNG anywhere in them, `pixmaps` included, comes before an SVG, which is drawn through gdk-pixbuf (`RenderedIcons`) where it has an SVG loader; Swift Linux's image has none. An app with neither shows the grid symbol.
- **Different from the plan.** An app opens with a click, as a file does in Files' folders, rather than a double click. Get Info is its own sheet, not the file's properties.


## What it would take to close the gaps

1. **Cacao work**: drag and drop between windows, a file clipboard, the function keys, and decoding more kinds of pictures, for thumbnails Files can make itself.
2. **Recent files**: small, with no dependencies.
