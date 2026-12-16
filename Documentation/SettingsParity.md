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
| Wi-Fi | Join, leave, forget, hidden networks, hotspot, sharing by QR code, addresses and name servers, limited data | Enterprise networks, a private hardware address, the list of every saved network | NetworkManager |
| Network | Wired, with its addresses; VPNs from WireGuard's and OpenVPN's files; the proxy, by hand | Several profiles for a port, its security, writing a VPN by hand, a VPN that asks for a code as it connects, a proxy found by a script | NetworkManager; a secret agent in the shell |
| Mobile Network | – | SIM, access points, mode, roaming | ModemManager |
| Bluetooth | Switch, pair, connect, forget | – | – |
| Displays | Arranging, mirroring, the main one, turning one off, resolution, refresh rate, variable refresh, scale, rotation, Night Light | HDR | Window server |
| Sound | All of it | – | – |
| Power | Battery, its health, its limit and its percentage in the menu bar, brightness of the screen and the keyboard, mode and automatic saver, dimming, screens off, sleep, the power button | Brightness by the light in the room | A light sensor's service |
| Multitasking | Hot corner, tiling at the edges, hiding the dock, spaces and their number, which apps Command-Tab has | Spaces on the first screen only, reopening windows at login | Window server |
| Appearance | Style, accent, contrast, fonts, icons, cursor, window buttons, effects and blur, wallpaper | A picture of one's own each for light and dark; the pane sets two only where they come as a pair | – |
| Apps | Default apps, file and link types, each app's permissions and storage, removable media | Audio CDs and programs on a disk, which nothing here plays or runs | – |
| Notifications | All of it | – | – |
| Search | – | Where it looks, and which apps answer | A search for the desktop, which there isn't |
| Online Accounts | – | All of it | GNOME Online Accounts' daemon |
| Sharing | – | Files, media, the name on the network | WebDAV and DLNA servers |
| Wellbeing | – | Screen time, breaks | A service of the shell's |
| Mouse & Touchpad | All of it | – | – |
| Keyboard | Layouts, one for all windows or one each, compose key, alternate characters key, shortcuts and the user's own | – | – |
| Color | – | Profiles, calibration | colord, window server |
| Printers | – | Adding, options, jobs | CUPS |
| Accessibility | Contrast, cursor size and key repeat, in other panes | Text size, less motion, sticky, slow, bounce and mouse keys, zoom, visual alerts, a screen reader, an on-screen keyboard | Window server, Cacao |
| Privacy & Security | – | Location, camera, microphone, Thunderbolt, file history, the device's security, problem reports | Portals, GeoClue, bolt, fwupd, Files |
| Graphics Tablet | – | All of it | Window server |
| System | Date and time, the clock in the menu bar, language and formats, your name, phone number and password, other users and pictures with the accounts service, Secure Shell, About, updates through Software | The time zone by where the computer is, week numbers, logging in by itself, remote desktop; Cacao's own apps writing dates as the region does | GeoClue, the login screen, Cacao |

## Order

By what's used every day, and by how much is there already.

1. **Input.** Written.
2. **Sound.** Written.
3. **The rest of Displays.** Written.
4. **Apps and Notifications.** Written.
5. **Wallpaper, the rest of Power, and Multitasking.** Written.
6. **System.** Written. Your own account needs only polkit, with
   `core-apps-account`, and an `/etc` that can be written. Other users need
   AccountsService, which swift-linux's image leaves out: it has one user.
   Secure Shell's switch needs systemd, which it doesn't have either.
7. **Network, and the rest of Wi-Fi.** Written. OpenVPN's files need
   NetworkManager's `nmcli` and its plugin, and the hotspot `dnsmasq`.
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
