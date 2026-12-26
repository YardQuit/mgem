# MGEM

MGEM (Modern Graphics Environment Manager) is a desktop for Hyprland that takes
its character from GEM, the desktop of the Atari ST: flat black on white, a menu
bar, icons on the desktop and small accessories. It adds what a desktop has
learned since: windows can float, scroll in a strip or tile in a grid.

It is at an early stage. There is a file window that shows folders and opens
files, `mgem-files`, but no menu bar and no desktop icons. In a session,
`mgem-demo frame`, `mgem-demo icons` and `mgem-demo controls` show the parts it
is made of.
[uri](https://github.com/YardQuit/uri) is a Fedora image with MGEM installed, for
testing. `packaging/build-rpm.sh` builds the package.

## Settings

The Control Panel, Super+C or `mgem-control`, sets the theme, light or dark mode,
font, corners, shadow and gap. Programs that follow the system's light or dark mode
change with it. In a terminal, `mgem theme` lists the themes, `mgem theme clay`
changes to one, and `mgem dark` and `mgem light` switch the mode.

All of it is kept in `~/.config/mgem/settings.json`, which can also be edited by hand
and is followed while the session runs:

```json
{ "theme": "clay", "dark": true, "fontSize": 15, "corners": 6, "gap": 4 }
```

A theme is a small file; `themes/` has the ones that come with MGEM. Your own go in
`~/.local/share/mgem/themes`.

## License

MGEM is free software under the [GNU General Public License](LICENSE), version 3
or any later version.
