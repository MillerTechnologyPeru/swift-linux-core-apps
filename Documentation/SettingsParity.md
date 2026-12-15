# Settings beside GNOME Settings

What GNOME Settings 51 (`gnome-control-center` 51.2.1) has, and what ours
does. The aim is all of it. Most of what's missing isn't in Settings: a pane
is done only when something in the system acts on what it sets, so the
service comes first, then the pane.

GNOME's code is GPL. Its behaviour and the names of its settings are
followed here, which GTK apps read too; its code isn't used.

## Panes

| GNOME's panel | Ours | Left | Where the work is |
|---|---|---|---|
| Wi-Fi | Join, leave, forget | Hidden networks, hotspot, sharing by QR code, addresses and DNS, enterprise networks | NetworkManager |
| Network | – | Wired, VPN, proxy | NetworkManager; the proxy through the portal |
| Mobile Network | – | SIM, access points, mode, roaming | ModemManager |
| Bluetooth | Switch, pair, connect, forget | – | – |
| Displays | Scale, rotation | Resolution, refresh rate, variable refresh, arranging, mirroring, the main screen, turning one off, Night Light, HDR | Window server |
| Sound | – | Devices, volumes, balance, each app's level, a test, the alert sound | PipeWire |
| Power | Battery, mode, screens off | Suspend, dimming, brightness, automatic saver, charge limit, the power button, the percentage in the menu bar | logind, UPower, window server |
| Multitasking | – | Hot corner, resizing at the edges, spaces, which apps Command-Tab has, reopening windows at login | Window server |
| Appearance | Style, accent, contrast, fonts, icons, cursor, window buttons, effects | Wallpaper | Files, which draws the desktop |
| Apps | – | Default apps, file and link types, each app's permissions and storage, removable media | `mimeapps.list`, the portals' permission store |
| Notifications | – | Do Not Disturb, the lock screen, each app's | swift-linux-shell's notification server |
| Search | – | Where it looks, and which apps answer | A search for the desktop, which there isn't |
| Online Accounts | – | All of it | GNOME Online Accounts' daemon |
| Sharing | – | Files, media, the name on the network | WebDAV and DLNA servers |
| Wellbeing | – | Screen time, breaks | A service of the shell's |
| Mouse & Touchpad | All but the test page | A page to test them on | – |
| Keyboard | Layouts, compose key, alternate characters key | A layout for each window; seeing and changing shortcuts | Window server |
| Color | – | Profiles, calibration | colord, window server |
| Printers | – | Adding, options, jobs | CUPS |
| Accessibility | Contrast, cursor size and key repeat, in other panes | Text size, less motion, sticky, slow, bounce and mouse keys, zoom, visual alerts, a screen reader, an on-screen keyboard | Window server, Cacao |
| Privacy & Security | – | Location, camera, microphone, Thunderbolt, file history, the device's security, problem reports | Portals, GeoClue, bolt, fwupd, Files |
| Graphics Tablet | – | All of it | Window server |
| System | About | Users, date and time, region and language, remote desktop, Secure Shell, updates | AccountsService, systemd's `timedate1` and `locale1` |

## Order

By what's used every day, and by how much is there already.

1. **Input.** Mouse & Touchpad and Keyboard are written. Shortcuts are left:
   the window server has them in its code.
2. **Sound.**
3. **The rest of Displays.**
4. **Apps and Notifications.**
5. **Wallpaper, the rest of Power, and Multitasking.**
6. **System.**
7. **Network, and the rest of Wi-Fi.**
8. **Accessibility.** Text size and less motion first. A screen reader needs
   Cacao to describe its views over AT-SPI, which is a project of its own.
9. **Privacy & Security, Printers and Sharing**, as their daemons come into
   the image.
10. **Color, graphics tablets, mobile networks, Online Accounts, Wellbeing,
    Search, HDR and remote desktop**, each when there's hardware or a
    service for it.

## A pane

- What it talks to is in `SettingsCore`: a client over D-Bus, a value for
  what it reads, and tests with a stand-in service on a bus of their own.
- Its view and its model are in `Settings`. The model follows the service's
  signals, and the pane says so when the service isn't there.
- A setting with no daemon behind it is the desktop's: swift-linux-shell's
  settings service keeps it under GNOME's name for it, and the window server
  follows it through the settings portal.
- What needs hardware that isn't there isn't shown.
