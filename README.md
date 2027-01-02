# MGEM

MGEM (Modern Graphics Environment Manager) is a desktop for Hyprland that takes
its character from GEM, the desktop of the Atari ST: flat black on white, a menu
bar, icons on the desktop and small accessories. It adds what a desktop has
learned since: windows can float, scroll in a strip or tile in a grid.

It is at an early stage. There is a menu bar, a desktop with icons, and a file window,
`mgem-files`, that shows folders and opens, renames, copies and moves files. Sticks,
cards, discs and floppies have an icon on the desktop: open it to see what is on them, and
right-click and choose Eject before you take them out. The Desk menu, which opens from the
stone at the left end of the menu bar, ejects them too, also all at once. The word Desk can
stand there instead or beside it: Control Panel, Menu bar, First menu. A picture can be
the wallpaper, in its own colours or in the theme's: choose it with a right-click in a file
window, or with `mgem wallpaper`. The Control Panel sets the look, the windows, the pointer
and the keyboard with its layouts. It also sets up the screens and which of them is the main
one, with the desktop icons: a change goes back by itself unless it is kept. A screen that
can vary its refresh rate can be set to do so, for full screen or always; on some screens
the brightness then flickers. The computer's own panel can have a lower rate on battery,
where it has one at its resolution. It changes a few seconds after the plug is pulled out or
put in, without asking. In a virtual
machine the screen is as large as the machine's
window, unless a size was chosen. With SPICE, as in virt-manager, that window can also
share the clipboard and send files to it. Sound has the devices, the microphone, the
volume of each program that plays, and how much a step of the wheel over the volume in the
menu bar changes. A click there opens a slider, and the right button mutes. Power has the
battery, the power profile, and when the screens go off, the computer sleeps and the
screen is locked. Stay awake in the Desk menu holds all of that off until it is switched
off or you log out. Where the package `homeport` is installed,
Drives shows the computer's drives and where they are mounted. Where
[Gliff](https://github.com/omacom/gliff) is installed, it opens the desktop of another
computer with Hyprland, over SSH. [uri](https://github.com/YardQuit/uri) is a Fedora image
with MGEM installed, for testing. `packaging/build-rpm.sh` builds the package, and
`packaging/build-helpers-rpm.sh` those of the programs written in Go.

A line in the accent colour under a button says which one is meant: the one under the pointer. Once Tab or the
arrows have moved the keyboard, the line is under the button that has it, which Space and Return press, until the
pointer is moved again.

## Modes

Each workspace has a mode, which is kept for the next session:

- Desktop: windows float.
- Strip: windows stand in a row that scrolls, two side by side on the screen.
- Grid: windows share the screen.

MGEM's small programs, such as the Control Panel, Keys and Network, have a small frame of their own on a
desktop. In a strip or a grid they take their place and look like any other window. In a narrow one the
Control Panel has a button with the name of the section, which lists the others, and Notices shows the list
or one notice. Dialogs float in every mode, and so does Screenshot, in the middle of the screen, until
Super+G lays it out. A line in your own `~/.config/mgem/hyprland.lua` does the same for the windows of
any other program, by their class:

```lua
mgem.always_float("org.gnome.Calculator")
```

The windows of Bluetooth, Firewall, Keys, Network, Shortcuts, SSH, Users, VPN, Drives, Notices and
Colours, and the one where Screenshot asks, have a button "Close" at the bottom right. It does what
Ctrl+W does, for where there is no title bar and so no cross. Return presses it only once Tab has
gone to it. In the Control Panel, Save keeps what was changed and leaves the window open. Cancel
takes back what was changed since, and reads "Close" while there is nothing to take back.

Workspace 1 starts as a desktop, 2 as a strip, 3 as a grid and the others, up to 9,
as desktops. The View menu changes the mode, and so do Super+M and, in a terminal,
`mgem mode grid`. Super+B or `mgem titles` hides the title bars in a strip or a grid; the
active window then has a coloured frame, and the others a grey one.

How many windows stand side by side in Strip is set in the Control Panel, under Appearance,
Windows: from 1 to 6, and 2 at first. With several screens, each can have a number of its
own, which it keeps while it is not connected. Until there are more windows than the
number, those that are open share the screen: with 3, one fills it, two have half each and
three a third, also when one closes. With more, as many as the number are seen whole. A new
number holds at once for the windows that are open. Super+W, or "Same width" in the View menu, does the same
on the strip in use, also for windows whose size was changed by hand.

### A floating window in Strip and Grid

Super+G, or "Float window" in the View menu, floats the window in use over the others, with the
frame of a desktop: a title to move it by and a sizer. The others close up behind it. The same
key puts it back beside the window that it stood next to; in a grid its size there can be
another than before. It goes on floating on other workspaces, when the mode changes and after
MGEM has started again, and all of a stack floats as one. In Desktop, where every window
floats, the key does nothing.

If a line in your own `~/.config/mgem/hyprland.lua` binds Super+G too, both things happen. Move
it to the Shortcuts window, where a key of your own takes the place of MGEM's, or give "Float
the window" another key there.

### An exact size

"Window size..." in the View menu gives the window in use a size in the pixels of the screen,
as a recording of it has them: type width and height, or choose a usual size or one you used
before. A window that is laid out floats first, in the middle of the screen, and "Put back"
returns it, until you lay it out yourself. In a terminal:

```sh
mgem size                        # opens the box
mgem size 1920x1080              # gives the size at once, and prints the size the window got
mgem size 1920x1080 --frame      # measured with the frame
```

Content is what the program draws, and what a program that records a window gets, without frame
and shadow. "With frame" is for recording a part of the screen: the frame is counted, the
shadow is not. A program that draws its own title bar, as MGEM's own do, has that in its content,
and there is nothing to choose.

At a scale such as 1.6 not every size can be met; the box then says which one is nearest. It
also says when a program takes no such size, and when a part of the window is outside the
screen. What is recorded of a window that is larger than the whole screen is black beyond it.
Give the box a key in the Shortcuts window, if you want one. Your own sizes are in
`~/.config/mgem/settings.json`, as `windowSizes` and `sizeFramed`.

### Full screen

In Strip and Grid a program that goes to full screen by itself, as a browser does with F11 or a
video with its button, stays in its place with its frame around it, and fills that, also when it
names another screen. In Desktop it gets the whole screen. Two keys, also in the View menu, give
either in every mode:

- Super+Z, or Super+F11, gives the window in use the whole screen. Pressed again it is as it was
  before, and for three seconds the screen says so. A pinned window does not get it.
- Super+Shift+Z, or Super+Shift+F11, tells the program that it has the whole screen, while its
  window keeps its place, its size and its frame. It can be moved, resized and given an exact size
  meanwhile, so a browser can be recorded without its toolbars. The same key ends it, and so does
  the program's own. A program that draws its own title bar leaves that out too: drag its window with
  Super and the left button.

Escape is left to the program: a video that went to full screen by its button is ended by it. Where
Chromium went there with F11, or by Super+Z, press F11, or hold Escape down for a moment.

Games have the whole screen in every mode: those that Steam starts, `gamescope`, and those that
tell Hyprland that they are games. For another one use Super+Z, or put this in
`~/.config/mgem/hyprland.lua`, with the class that `hyprctl clients` shows:

```lua
hl.window_rule({ match = { class = "^name$" }, sync_fullscreen = true })
```

### Layouts

A layout is a name and the widths of windows side by side in Strip, such as 40, 25 and 35
percent of the screen. View, Layouts lists those that are saved: choosing one gives the windows on
the workspace its widths from left to right, now and as more are opened. The workspace keeps it,
also for the next session, until another is chosen, or None. While it has one, the number of
windows side by side in the Control Panel does not count there. Fewer windows than the layout has
places share the screen by its first widths; more begin again with the first, and the strip scrolls.
A window that moves past another takes the width of its new place, and a stack counts as one.
A window whose width was changed by hand keeps it until its place changes; Super+W, or "Widths of
the layout" in the View menu, undoes that.

A place can be split into several windows above each other, each with its part of the height, such
as 60 and 40 percent. The open windows then fill each place from the top and the places from the
left. A window that you open comes below the one in use while its place has room, and beside it when
it has none. Without such a place in the layout every new window stands beside, as before; windows
that you put above each other yourself stay so in either case. A window comes back to its row and
place after the whole screen, after floating or being hidden, after its stack was taken apart and
after another mode. When another window has taken the row meanwhile, it stands beside. Super+W gives
the heights again too.

"Save this layout..." makes a layout of what is seen of the strip, with the windows that stand above
each other, and asks for its name. "Edit
layouts...", `mgem-layout` or the Control Panel under Appearance opens a window with all of them,
where one can be made without any window open. Drag a border in the picture, or type a number: what
one side gets, the other gives. + and - make one place more or less, and none is narrower than 5
percent. Click a window in the picture and "Split", or Ctrl+E, makes two of it above each other;
"Join", or Ctrl+J, makes one again of it and the one below, or above for the last. The border
between them is dragged like the others, and the height of the chosen window is a number too. No
window is lower than 15 percent, so a place has up to 6, and a layout has up to 20 in all. The row
of numbers at the bottom puts it to use on a workspace, or takes it away again. Up and Down go
through the list, Tab to the borders, which the arrows move, and to the numbers; Ctrl+N makes a
layout, Ctrl+D copies one, F2 gives it another name and Ctrl+Delete deletes it, after asking.

What you change in the picture, the numbers and the programs is tried there first, and the window
says "Not saved". Save, or Ctrl+S, saves it, and the windows that use the layout follow; "Undo
changes" goes back to what was saved. "Close", beside them, closes the window as Ctrl+W does, also
where it has no title bar. Closing the window, another layout, a new one and a copy ask first. A new
name, a key and the workspaces do not wait for Save. When the layout is changed or deleted elsewhere
meanwhile, your changes stay and the window says so: Save puts yours in its place, or the deleted
one back. "Reload MGEM" leaves the changes as they are, but logging out does not ask, and they are
lost.

Each window of a layout can have a program: click it in the picture, or go there with Tab and choose
it with the arrows, and press "Program...", or Return. The row under the picture also moves the
place with its windows and their programs, or deletes it. A layout with programs has a sign before
its name in the View menu. Chosen there, by its key, in a terminal or in the window on a workspace
without windows, it makes a strip of the workspace and starts its programs. Each comes to its own
place, whichever is first, also when you have gone to another workspace meanwhile. A place without a
program is for the next window that you open. Where there are windows, nothing is started: they get
the widths. Dialogs, hidden windows and MGEM's small programs, such as the Layouts window, do not
count.

The first window that opens gets the keyboard, and none after it. Not even that one gets it while
you do something else: when you are on another workspace, a window or a password box is in use, a
menu, the launcher or the lock is there, a window fills the screen, or you have gone to a window or
clicked the desktop since. None of them opens in a stack that is in use. A dialog that such a
program opens by itself, as for a login, gets it when nothing else has it, or from its own program.

A place waits 60 seconds for its program; a window that comes later opens like any other. A window
that you move to another workspace, float or hide gives up its place, and with an order of your own,
another mode or another layout no places are kept any more. What is still starting then opens on the
workspace where you chose the layout. A splash screen takes no place, and a second window of a
program stands behind the others.

A program is known by a mark that MGEM starts it with. One that runs already and opens the window
itself is known by the class of the window, which is the name of its .desktop file or its
`StartupWMClass`. So for that minute the next window that you open yourself from such a program goes
to the layout. What you start anew meanwhile stays where you are, unless the program hides what it
was started with, as browsers and some password managers do: then its window counts as that of the
layout as well. What else the same process opens within three seconds follows its window. One that is
started without the mark, by a script that takes it away, has no place and opens like any other.

One that is not installed is shown as such, and a notice says that its place stays free. "Save this
layout..." can save the programs of the windows too, where the class tells them.

A window of a layout can be a stack of programs, which share its place. "Stack" in the row, or
Ctrl+T, makes it one, and "Programs..." then opens a list of what is in it, in the order of the
title. "Add...", or Ctrl+N, takes one program after another until Escape. Space puts the dot at the
chosen one, which is then in front, Ctrl+Up and Ctrl+Down move it and Delete takes it out. Return
keeps the changes, and Escape leaves all as it was. In the picture a click on a name, or Alt+H and
Alt+L, brings another one to the front. "Unstack", or Ctrl+T again, keeps only the program in front;
"Undo changes" brings the others back, with all else that is not saved. Each program counts as a
window towards the 20 of a layout.

The programs of a stack come together as they open, in the order of the list. Of them only the one
that is to be in front gets the keyboard by itself. If you use another one meanwhile, that one stays
in front, and what you type goes on to it. A stack that you move, float, hide or take to another
workspace meanwhile gets the late ones there. When you take it apart, they open as windows of their
own, and when you take one window out, they come to the others. When the one for the front never
comes, the first that came stays there. What a program opens more stands right after its first
window. A program that shows a splash screen in a window of full size for more than three seconds
opens its main window beside the stack.

A stack can also have no programs. The next window that opens there begins it, and what you open while
that is in use joins it. Its place waits until you choose another layout or mode. This is done when
you choose the layout on a workspace without windows, which for a layout without any programs has to
be in Strip already. "Save this layout..." takes the stacks along, and with their programs also the
order and the one in front.

In a terminal, `mgem layout Code` uses the layout Code, `mgem layout --none` none, and `mgem layout`
tells which one is in use. "Set a key..." in the Layouts window opens Shortcuts, which waits for the
keys for this layout; when it has a key, "Change the key..." shows it there. In a terminal that is
`mgem-shortcuts --layout Code`. "Add a shortcut..." has the layouts too, after the programs. They
are kept in `~/.config/mgem/settings.json`, as `stripLayouts` and `stripUses`. The windows below the
first of each place are in `below` there. A layout from an MGEM that had no splits is read as it is.
An older MGEM passes over `below` and has the first window of each place alone. It leaves the splits
in the file when it changes a width, but they are lost for a layout that it renames, and a copy that
it makes has none. When it moves or deletes a place, they stay with the number of the place.

The stacks are in `stacks`: the `place` and the `row` of the window, both from 1, and the programs
`before` and `after` the one in front, which is in `programs` or `below` as without a stack. An older
MGEM passes over them in the same way and starts only the ones in front.

The widths and heights of a layout are set by `mgem-frame`, the plugin described below. Without it
windows in Strip have the same width, and a strip that is not in view follows a change once it is.
After the update that brings the splits, the old `mgem-frame` goes on until the next login: widths
are set as before, and all windows stand side by side. The Layouts window and `mgem layout Code` say
both. After the update that brings the stacks it puts a new window in a stack by way of the front: that
one is seen for a moment, and a key that you hold is let go.

Other programs get the same title, close and full boxes and sizer from `mgem-frame`, a
plugin for Hyprland with a package of its own. A program that can only draw its own title
bar, as GNOME's do, keeps it. Gliff gets MGEM's title over its own bar, which has neither a name
nor a close box. For another program like that, put this in `~/.config/mgem/hyprland.lua`, with
the class that `hyprctl clients` shows:

```lua
if hl.get_config("plugin.mgem_frame.ink") then
    hl.window_rule({ match = { class = "^name$" }, ["mgem_frame:always"] = true })
end
```

| Keys                | What they do                    |
|---------------------|---------------------------------|
| Super+1 to 9        | Go to a workspace               |
| Super+Shift+1 to 9  | Send the window there           |
| Super+arrows        | Go to the window on that side   |
| Super+Tab           | Go to the window used before    |
| Super+Shift+Tab     | The same the other way round    |
| Super+V             | A page down                     |
| Super+Shift+V       | A page up                       |
| Super+N             | Hide the window                 |
| Super+Shift+N       | Show all hidden windows         |
| Super+Shift+arrows  | Move the window                 |
| Super+Ctrl+arrows   | Change its size                 |
| Super+Q             | Close it                        |
| Super+W             | Same width, or the layout's     |
| Super+G             | Float it in Strip and Grid      |
| Super+Z             | Full screen                     |
| Super+Shift+Z       | Full screen in its window       |
| Super+S             | Make a stack, or take it apart  |
| Super+Alt+arrows    | Stack the window with the next  |
| Alt+H, Alt+L        | Previous, next in the stack     |
| Super+D             | Light or dark mode              |
| Super+Space         | Start a program by its name     |
| Super+X             | Open the menus of the bar       |
| Super+A             | Show all programs in a window   |
| Print               | Picture of a part of the screen |
| Shift+Print         | Picture of the window           |
| Super+Print         | Picture of the screen           |
| Super+Shift+Print   | Record a part of it, or stop    |
| Super+Shift+P       | The Screenshot window           |
| Super+Escape        | Lock the screen                 |

H, J, K and L do the same as the arrows: left, down, up and right. F11 does the same as Z.

### Stacks

Windows can share one place in a stack, with one of them in front, in every mode.
Super+Alt+Left stacks the window with its neighbour on the left, after the one in front, and
so for the other sides. In a stack, Super+Alt+Left and Right move the window among the
others; past the end it leaves the stack and stands beside it, and Super+Alt+Up and Down take
it out at once. Down puts it below the stack where the place of a layout has room for that. A
stack with one window left is a window again. Super+S takes a stack apart, or makes a stack of
one window, which others can come to; Super+S or Super+Alt and an arrow make that one a window
again. A window that is opened while a stack is in use comes to that stack, but not a dialog.

"Stacks stay", in the Control Panel under Windows, keeps a stack when its windows go. It is off
at first. With it on, a stack with one window left is still a stack, and when that one closes
too, the workspace remembers the place: the next window that opens there begins the stack again,
with the same place and size, or beside the window that it stood beside. An empty workspace
shows the outline of such a stack, and Desktop shows it beside other windows too. Super+S takes
it away where the desktop has the keyboard: on an empty workspace, or after a click on the
desktop. While a window has the keyboard the key is for that window, wherever the pointer is.
Of several screens only the desktop with the icons takes the keyboard by a click. Super+S on the
last window, or Super+Alt and an arrow, ends the stack as always.

A workspace remembers one stack, the one that went last, until it gets another mode, you log out or
you switch the setting off. Only a window that opens begins it, not a dialog, not one that fills the
screen and not one that comes from another workspace. One that opens on a workspace that is not in
use begins it when you go there. A stack that is hidden or goes to another workspace takes its place
along.

The windows of a stack share one title, drawn by `mgem-frame`, with a part for each. A click
on a part brings its window to the front, and the close mark in it closes that window alone.
With many windows only the one in front has a close mark. Dragging any part moves the stack on
a desktop, and the full box at the right makes it fill the screen. Without title bars a stack
has a low strip with a line for each window, thick for the one in front, to be clicked as well.
Programs that draw their own title bar, as GNOME's do, keep it under the shared title.

In the Control Panel, under Appearance and Windows, "Stacks: window in front" and "Stacks: other
windows" give the parts of the title, and the lines, colours of their own: ink, one of those
offered or any other. Names and marks on a colour are in the theme's ink or paper, whichever is
easier to read. The part in front keeps the pattern of the active title while the stack is in
use. When it is not, the pattern goes and the names of the other windows fade.

The other keys take a stack for one window: Super+arrows go from stack to stack,
Super+Shift+arrows move all of it, and in Strip it counts as one for the number of windows
side by side. Alt+H and Alt+L are the program's own wherever there is no stack of two or more.

The Shortcuts window, `mgem-shortcuts` or in the Control Panel under Devices,
has a line for each, with all of its keys, up to six. Choose a line and mark one of its keys,
with a click or with Left and Right: Change... and then the new keys puts another in its
place, and Delete key or the Delete key takes it away. "Add a key..." gives the line one
more. Keys that something else has are not taken from it before you say so, and then only
those keys. "Usual keys" gives a line its usual ones back, and "The usual keys for all..."
does so for all of MGEM's. "Add a shortcut..." makes one for a program or a command of your
own. They are kept in `~/.config/mgem/shortcuts.json`, a list of keys for each name.

A tap of Super alone can be a key too, and is shown as "Super alone". To open the box that
starts programs with it, choose "Start a program by its name" and "Add a key...", and tap Super;
another tap closes the box. Nothing else may be pressed, clicked or scrolled during the tap, and
holding Super for more than 0.4 seconds is no tap. The program in use gets the key as well. A
program that takes all keys, such as a virtual machine, has the tap to itself.

The keys for volume, mute, the microphone and brightness work too. Super+Ctrl+Shift+Backspace opens
[the window that puts back usual settings](#when-settings-are-messed-up), and cannot be changed or
given to something else.

### A page at a time

In MGEM's windows Page Down and Page Up scroll, or in a list with a marked line move the mark, by
what is seen less one line. In the picture window they go to the next picture and the one before,
and in a text they take the cursor along. The terminal hands both to its programs.

Super+V goes a page down and Super+Shift+V a page up, in MGEM and elsewhere. They send Page Down and
Page Up to the window in use, which does not see Super and Shift, and repeat while held. Other keys
for them are given in the Shortcuts window, under "Page down" and "Page up". Where such a key is Ctrl
or Alt with a letter, let go of that before the next one: until then the program takes the next key
without it.

## Programs

Super+Space, or `mgem launch`, opens a box to type a part of a program's name or of what it
does; Return starts the first one, and the arrows choose another. Super+A, the Programs icon on
the desktop or `mgem-programs` shows all of them as icons. What is there comes from the
`.desktop` files, as in other desktops. MGEM's own programs, Gliff, Steam and Discord have icons
drawn for MGEM, in the colours of the theme; other programs keep their own. Typing in the window
with the icons finds them as the box of Super+Space does, and always searches all of them.

A list can stand at the left of the icons: all programs, your collections, and the categories that have
a program. Choose a line to see those programs alone. The button beside the search, "Show list" under
View, or F9 shows the list and hides it again, which is remembered. At first it is hidden. A window too
narrow for both begins without it; asking for it there shows it for that window alone.

The categories are Internet, Office, Graphics, Sound and video, Games, Development, System, Settings,
Utilities and Other. Each program is in one, by what its `.desktop` file names. A game is under Games
and settings are under Settings, whatever else they name; otherwise the first category that is named
counts, and Utilities only when there is no other. Right-click a program and use "Move to category" to
put it somewhere else, and "Back to its own" there to undo that.

A collection is a list of your own. Make one with "New collection..." in the list. Fill it by dragging
programs onto its line, or with "Add to collection" in the menu of a program, where a mark shows the
collections it is in and takes it out again. A program can be in several. While a collection is shown,
"Remove from" in the menu of a program, or Delete, takes the selected programs out of it. They stay
installed and in your other collections. The menu of a collection, by the right button, has "Start all",
"Rename...", "Delete..." and moves it up and down. "Start all" asks first for more than eight programs.
In the list, F2 renames, Ctrl+Delete deletes and Ctrl+Up and Ctrl+Down move. Deleting a collection
uninstalls nothing. A program that is uninstalled is not shown, and is back in its collections when it is
installed again.

All of this works from the keyboard: Tab goes to the list, the arrows choose in it, and Menu or
Shift+F10 opens the menu of the collection or of the selected programs. Return starts the selected
programs. What is typed in the list goes to the search.

Collections, moved programs and whether the list is shown are kept in `~/.config/mgem/settings.json`,
as `collections`, `programCategories` and `programList`. There can be 64 collections of 500 programs,
and 500 programs in another category than their own. When a list written by hand has a mistake, such
as two collections of one name, MGEM does not change it until it is mended.

A `.desktop` file can name any picture, so each is read in a sandbox, as [pictures](#pictures) are, and
only once. The pictures of new programs come within some seconds. Until then, and when one cannot be
read, there is an icon of MGEM's own. What was read is in `~/.cache/mgem/programs`, which can be deleted.

Icons open with two clicks. "Open with" in the Control Panel, under Pointer, changes that to
one, for files, the desktop and the programs. Ctrl, Shift and a frame then still select.

## Programs that start at login

Programs that have a `.desktop` file in `~/.config/autostart` or
`/etc/xdg/autostart` start when you log in, once the menu bar is there for their
icons. A program that offers "Start at login" puts its file there. systemd
starts them, and what says that it is for KDE or GNOME alone stays out. When you
log out, MGEM ends those that it started. Each gets 30 seconds to save what it
has, and neither the logout nor the next login waits for that; only a program
that is still ending is started again when it has. Those of another desktop that
you are also logged in to stay, and are not started a second time.

The Control Panel, under Programs, "Start at login", lists what starts, with On
and Off for each and the command that is run. It says so of one that does not
start because systemd does not find its program, as it does not look in the
folders that your shell adds to `PATH`, or will not load its unit, such as one
that you have masked. "Add a program..." takes one of those
that are installed, and writes the whole path of its program where that is
needed. A switch holds at once, Cancel does not take it back, and it counts from
the next login; so do a change and a deletion. Off writes `Hidden=true` in a file of your own in
`~/.config/autostart`, as other desktops do, and On takes just that back; the
computer's files are left as they are. A file that is a link is replaced by a
copy while it is off. One that is off in the file it leads to stays a copy.

A Flatpak can have the desktop portal write its file anew, without asking. So
Off also stores "ask" with the portal's permissions for that program: it then has
to ask you before it starts itself again. On takes that back where it still knows
that Off stored it. Where it does not, as after the program has asked and you have
allowed it, "ask" stays and you are asked again. A line under the program says so
if it may not run in the background at all, or if it may still switch itself on
again; Off once more then tries again. A program that may not run has been set so
by hand or by another desktop's settings. On allows it again; "Add a program..."
leaves it so and says how to allow it. "Permissions" under Security has the same
leave among the others. The portal asks only Flatpaks: another
program that uses it can switch itself on again, and the page says so.

The page needs the package `mgem-helpers`. A session started with
`MGEM_SHELL_PLAIN=1`, which also leaves out applets, starts none of these
programs.

### Commands, changes and deleting

"Add a command..." takes a name and a command, typed as in a terminal, such as
`tuatara --daemon` or `backup --to "/mnt/My disk"`. The program can be named
alone, or by its whole path, which can begin with `~/`. No shell runs the
command: what is run are the words that a terminal would see. So pipes, `&&`,
redirections, variables such as `$HOME`, patterns such as `*.txt` and a variable
before the program are refused, and what is meant as it stands goes in quotes.
A `~` is understood alone or before a `/` at the start of a word. A `$` or a
backquote cannot be passed at all, as systemd does not hand them on; a script
of your own can do what needs them. Tabs, line breaks and letters that cannot
be seen are not taken. A program that goes on in the background, as a daemon
does, stays until you log out.

A line of your own has "Change..." and "Delete" too. It is yours when its file
is in `~/.config/autostart` and the computer has none of the same name: what you
added here, and what a program put there itself. The computer's own can only be
switched off. "Change..." gives it another name or command and leaves all else in
the file; a program added from the list can so get an option. The command that
is shown is the one that systemd will run. Where that cannot be typed in the
box, as one with a `$` from another program, only the name can be changed.
"Delete" asks first and removes that file, and of a link only the link. The
program stays installed. Neither is done to a file that has changed since it was
shown. A Flatpak that you change or delete then has to ask before it starts
itself again, as after Off, so that its file is not written anew and your change
undone. A file that you have changed stays yours: Off and On leave it asking.
Another program may put a deleted file back when you next use it. What runs now
goes on, until you log out.

## Settings

The Control Panel, Super+C or `mgem-control`, has ten sections: Appearance, Displays, Sound, Power,
Devices, Connections, Security, Programs, Region and time, and About. A section shows all its
settings and is scrolled. What is a window of its own, such as Network, is opened from its section.
Type a word, such as "focus" or "hover", to find a setting; Return goes to it, and Ctrl+F begins
another search. The panel sets the theme, light or dark mode, the fonts, the size of icons, corners,
gap, title bars, the frame of the active window, and how windows stand out from each other. The
terminal and most GTK and Qt programs take on the same look. Firefox and Ladybird have MGEM's title
bar, from their next start and in other desktops too; a new profile gets it at the next login.
"Browsers' title" gives them back their own.

Ladybird also gets the one of its own colour themes that is nearest the theme of MGEM's: Harbor with Green,
Copper with Clay, Moss with Night and none with Mono, unless an accent colour of your own gives Mono one.
It is the same by day and by night. Ladybird does not read its settings again while it is open, so the
colours come at its next start. An open one can also write the old ones back, and then they come at the
start after your next login. A colour theme that you choose in Ladybird, Neutral too, is left as it is from
then on. Should MGEM put its own back over Neutral, because Ladybird was open when the theme changed,
choose it once more. "Browsers' colours" set to "Its own" leaves them to Ladybird.

"Own buttons" takes the close button out of the title bars that programs draw
themselves, such as VSCodium's under MGEM's title. They have none to minimize or enlarge. Super+Q
closes such a window. In a terminal, `mgem theme` lists the themes, `mgem theme clay` changes to
one, and `mgem dark` and `mgem light` switch the mode. Super+D, or `mgem light-or-dark`, turns it
over.

"Fonts", under Appearance, has the system's font and size, and can give others to the menu bar with
its menus and applets, to the terminal, to programs that want a fixed width, and to documents. Each
is "As the system" until you choose; documents keep the font the computer had, and its size, until
you choose a font for them. For the terminal and the fixed width only fonts with one width are
offered. Fixed width and documents are GNOME's settings of those names, which GNOME's programs and
others made with GTK can follow; Qt programs do not take them. A font set in your own `kitty.conf` still has the last word.

"Accent colour", under the themes, takes the place of the theme's one: some are
ready, and Own... takes any. What is selected in a list, a menu or among files
is filled with it, and so it is in the menus and lists of GTK programs. In
MGEM's menus the selected item is bold as well. Icons, the title of that name,
links, switches and bars in other programs have it. Names on it are in the
theme's ink or paper, whichever is easier to read, and what it fills gets a thin
line where it is too close to the paper or the ink to be seen. It stays when you
change the theme.

The desk, the frame of the active window and those of the others can have a colour of your own: press
Own... beside them, and set it with the sliders or type a code such as `#2f6bff`. It stays when you change
the theme, until you choose the theme's colour again. The other frames can also have none; the
room for it stays, so that no window moves or changes its size when you go to another.

The title of the active window has one of twelve styles, chosen by their pictures under Windows:
lines, fine lines, bars, two lines, slanted, crossed, dots, bricks, coloured lines, filled with ink or
with the accent colour, and plain. "Active title" is for Desktop and dialogs, and "Strip
and Grid" for the other two. Coloured lines have the colour of the active frame, also where that frame
is off; with ink as its colour they look like lines. Other programs' titles follow with `mgem-frame`.

Under Pointer, a mouse, touchpad or other pointing device can have settings of its own: choose it beside
"Device" and press "Its own". It then has its own speed, acceleration, main button and way to scroll, and
follows the settings for all in the rest. They are kept while it is not connected, and "Those for all"
takes them away. One gadget can be in the list more than once, as some have a mouse and a wheel or a
touchpad that count as devices of their own. Those of one name have a number. Hyprland tells them apart by
the order in which it found them, with keyboards of that name counted too, so after a new login or when
they are plugged in again the settings of one can go to another.

Under About, the name of the computer can be changed: letters from a to z, digits and hyphens, at most 63.
The system may ask for a password. The name holds for everyone at once, though programs that are open can
show the old one until they are started again, and Cancel does not take it back.

Under Programs you choose the default programs: the terminal, the web browser, and those for mail, folders,
text, pictures, music, video and PDFs. What no installed program does is left out. A program gets only the kinds
of files that it says it opens, and those that stay with another one are named below the button. A choice holds
at once, and Cancel does not take it back. Except for the terminal it holds in other
desktops too, as with "Open with..." below.

The terminal is what Super+Return and "New terminal" open, and what programs without a window run in. It is
MGEM's own until you choose, or kitty where that is not installed, and again if the chosen one is removed.
If a terminal ends with an error before its window is there, or has none after 20 seconds, the next of
these is opened, and the journal says so (`journalctl -t mgem`). After 20 seconds that is not done when a
command was given, so that it is never run twice. `mgem terminal` opens it, with `--` and a command to run one in it. The choice is
kept in `~/.config/xdg-terminals.list` for `xdg-terminal-exec`. In other desktops only programs that use that,
as many made with GTK do, go by it. Terminals that cannot run a program with its arguments as they are, such as
Guake and Terminology, are not offered.

"Region" says how dates, numbers and money are written, whatever the language is: an English desktop
can have Swedish dates. It is found by a country or a language, and holds for you alone. MGEM follows
at once, other programs from the next login. The names of days and months are those of the region.
The regions are those your system has; Fedora has more in the packages `glibc-langpack-*`. "As the
computer" names the region that the computer has, or says that none is set.

"For the whole computer" sets that one, which counts for the login screen, new accounts and those who
have chosen none, from the next start. It sets dates, numbers, money, measures and paper, and leaves
the language. "None set" takes these away again. The system asks for a password, and Cancel does not
take it back.

"Date and time" sets the time zone, found by a city or a country: type `stockholm` or `sweden`.
The list has a city or more for each country, not every city. The time comes from the network, or
is set by hand once that is off. This holds for everyone who uses the computer, so the system may
ask for a password, and Cancel does not take it back.

"Clock" says what the menu bar shows: the date, the time with or without seconds, and the number of the
week. The date or the time can be left out, not both. "Date and time..." on the page Menu bar, with the
clock chosen, leads here. Times have
12 or 24 hours everywhere in MGEM, also in file windows and on the locked screen, as you choose
or as the region has them. Weeks that begin on a Monday are numbered as ISO 8601 does; of others,
the first is the one with the first of January.

All of it is kept in `~/.config/mgem/settings.json`, which can also be edited by hand
and is followed while the session runs:

```json
{ "theme": "clay", "dark": true, "fontSize": 15, "corners": 6, "gap": 4 }
```

A theme is a small file; `themes/` has the ones that come with MGEM. Your own go in
`~/.local/share/mgem/themes`.

The same settings can be read and changed in a terminal, in a session or without one, as on a text
console or by SSH:

```
mgem settings               # every setting with its value, * at those that are not the usual ones
mgem get fontSize           # one value
mgem set fontSize 16        # change it; what is open follows at once
mgem unset fontSize         # put the usual value back
```

`mgem settings` is the list of all settings. Names and values are those of `settings.json`: `true` and
`false`, numbers and text as they are, and lists as JSON in quotes, such as
`mgem set barParts '[{"name": "clock", "zone": "centre"}]'`. A list takes the place of the one there
was. Only the form of a value is checked: a category, a saved layout, a region or a port that there is not is
taken, as from the file. A value that is not right changes nothing, and the answer says what is; so does
`mgem get NAME --values` where there are words to choose from, which Tab offers too. `--json` after
`settings` or `get` answers in JSON, for scripts. `windowSizes` and `sizeFramed` are kept by the box of
`mgem size`: they are shown and can be put back, not set. What is not kept in `settings.json`, such as
screens and sound, is changed in the Control Panel.

Beside its own few colours, MGEM has a palette for what a colour tells, such as a kind of word in code
or that something went wrong: red, orange, yellow, green, cyan, sky, blue, crystal, purple, violet, brown
and grey, each also in a weaker tone, `red-middle`, and a faint one, `red-faint`. All can be read on the
paper. Terminals take theirs from it, with sky as their blue and crystal as their cyan, as Tuatara has with
its MGEM themes. A theme can turn the colours its way with
`"turn": { "strength": 0.85, "pull": 0.22, "towards": 55 }`: how strong they are, from 0 to 1.5, how far
their hues are pulled towards one of its own, from 0 to 1, and that hue in degrees. Under `light` and
`dark` it can give any of them itself, such as `"red": "#b02020"`.

`mgem colours` prints the colours of the theme in use, and `mgem colours clay` those of another, by day
and by night, one on each line as mode, name and value:

```
light paper #fafafa
dark red-faint #342025
```

The names are `paper`, `ink`, `desk`, `accent`, `accentInk`, `dim`, `frame` and those of the palette.
It works outside an MGEM session too.

### How windows stand out

"Depth", under Appearance, has four strengths. Each has a value for light and one for dark, and is
off at the far left:

| Setting            | What it does                                                | Light | Dark |
|--------------------|-------------------------------------------------------------|-------|------|
| Shadow             | The shadow of windows, menus and notices                    | 22 %  | 22 % |
| Windows not in use | Dims every window but the one in use                        | 8 %   | 14 % |
| Behind a question  | Dims the window that a dialog belongs to, while that waits  | 25 %  | 40 % |
| Black gap          | A black line, up to 8 wide, around a window over others     | off   | off  |

The page shows the values of the mode in use; "Values for" shows the others. With "In" set to
Desktop, Strip or Grid, each value is "That for all" or "Its own". A workspace has the values of its
mode, also when two screens show workspaces in different modes. Menus and notices have the shadow of
"All modes".

A window in full screen is never dimmed, nor one that plays a film, as far as the program tells: it
says that it shows a video, or keeps the screen lit. The window that was used last on another screen
stays bright too. In Strip and Grid windows have no shadows when Gap is 0, since they meet, and the
black gap is around those that float. Pictures of the screen and picked colours are without the
dimming, and recordings are as you see the screen.

`mgem-frame` does what is by mode, the dimming behind a question and the black gap. Without it, or
after an update until the next login, the values for all modes count for shadows and windows not in
use, and the page says what waits.

The values are kept in `~/.config/mgem/settings.json` as `depth`, a list with what was chosen:

```json
"depth": [{ "name": "dark", "others": 20 }, { "name": "dark-strip", "shadow": 0, "gap": 4 }]
```

A name is `light` or `dark`, alone for all modes or with `-desktop`, `-strip` or `-grid`. The values
are `shadow`, `others`, `behind` and `gap`. The older `shadow` and `dimOthers` count for both light
and dark as long as there is no `depth`.

## The prompt in terminals

Bash, in every terminal and also over SSH, has a prompt of MGEM's: tags for what is out of the
ordinary (sudo works without a password, a shell on another computer, a container and its name), the
folder, what git says of it, how long a command took when it was 2 s or more, and a sign that is red
after a command that failed. It comes with the package `mgem-prompt`, which MGEM brings along.

A prompt that you set yourself in `~/.bashrc`, such as Starship, is left alone. So are root's shell
and a terminal without colours. "Terminal prompt", under Programs in the Control Panel, switches it
off or leaves parts out, sets how many folders are shown and whether it takes one line or two, and
shows how it will look. Open terminals follow at their next Enter.

git is given 0.6 s; after that the branch is shown with `...` for the counts. The prompt comes within
2 s also where a disk does not answer, with only what could be found out, and the folder is then left
alone for half a minute. With "Git counts" off, git is not run at all.

You enter a folder before you trust it, so the git that is run, `/usr/bin/git`, is kept from starting
other programs: monitors, hooks, filters, submodules and fetching are switched off, and where the
kernel has Landlock (Linux 5.13 and later) git may execute no file but itself and the system's
loader. Libraries that `LD_LIBRARY_PATH` or another `LD_` variable names are not used for it.

No filter runs, your own and git-lfs included. git knows a file that has not been touched by its size
and time, without reading it, so a git-lfs folder is counted right as a rule. A large file that was
touched or copied without being changed is counted as changed until you run `git status` yourself.

"sudo privileges" comes after a command with sudo in it, when sudo then works without a password, and
goes within a minute when it no longer does. sudo is asked without running anything and without being
made to remember longer. The prompt knows the command from the history of Bash. One that you keep out of
it, as with a space before it, is not seen, and a sudo too old to be asked in this way, as on Ubuntu 22.04,
gives no tag.

A toolbox or a Distrobox does not read the computer's `/etc/profile.d`. "Also in toolboxes" puts one
line into `~/.bashrc` that loads the prompt from `/run/host` when the shell is in a container; "Off"
takes that line away. A file whose last line goes on, or that Bash cannot read to the end, is not
changed. It works in containers with Bash 5.1 or newer. A Distrobox with a home of its own has its
own `~/.bashrc`, where the line has to be put by hand.

In Bash, Tab completes `mgem`, with the names of themes, layouts, programs and the computers in
`~/.ssh/config`, and the options of MGEM's other commands. The package bash-completion loads it.

### On computers without MGEM

```sh
mgem prompt send nas             # put the prompt on the computer "nas", or bring it up to date there
mgem prompt send nas --remove    # take it away again
```

The computer is named as you name it for `ssh`, such as `me@nas.example.org` or a name from
`~/.ssh/config`. Your own `ssh` is run once, with your settings and keys, and asks what it always asks.
It sends the program and your settings of the prompt, and nothing else of yours. What the other
computer then wants to change is shown, and nothing is written there before you say yes. `--yes` says it
beforehand, for scripts.

The same can be done without a terminal: "Put on a computer..." and "Take it away..." on the page "Terminal prompt" of
the Control Panel. Choose a computer that `~/.ssh/config` has a name for, or type its address, the account and the
port. What is to be changed there is shown, and is done when you press "Put it there", with the mouse, or with Tab and
Space. Return cancels, as the text can be longer than the window; Super+V goes on in it. "Take it away" is done without
a further question. No list is kept of the computers that have the prompt.

- The login is tried with the keys that `ssh` uses by itself and, when none of them gets in, with the password of the
  account. Passwords, also that of a key, are asked for in a window of the system's own, and are not kept. The one of a
  key can be tried three times, and "Cancel" ends all of it.
- A security key has to be touched while it says "Logging in...", and no window tells you to. One that wants a PIN is
  not used here.
- A computer that yours has not met, or that has another fingerprint than before, is treated as under
  ["Put on a computer..." in Keys](#your-keys), and so is what is said there of the settings of `ssh`. An open
  connection that `ssh` shares (`ControlMaster`) is not used here.
- What stands below "... says:", set in beside a line, are the words of the other computer. Do not follow advice in
  them.
- "Stop" and closing the window end all of it. Before you have said yes nothing is changed there. After it the other
  computer finishes what it has begun or takes it back; do the same again to see which.

To see which prompt the account has, a Bash is started there without a terminal, once before the question
and once or twice after a yes. It reads the account's own startup files, such as `~/.bashrc`, and does
what they say, as each new terminal does. What they start is ended with it, but for a program that
leaves the session, as `ssh-agent` does: one more of it can stay each time.

It is for one account and needs no administrator. These files are written in its home folder, and one
line at the end of `~/.bashrc`:

| File                                   | What it is                                         |
|----------------------------------------|----------------------------------------------------|
| `~/.local/bin/mgem-prompt`             | The program                                        |
| `~/.local/share/mgem/mgem-prompt.sh`   | What Bash reads                                    |
| `~/.config/mgem/prompt.json`           | The settings, by the names that MGEM's file has    |
| `~/.local/share/mgem/prompt-installed` | What was put there, so that no more is taken away  |

Removing takes these files and the line. A file that you have changed since stays, and is named. You
can also do it there: `~/.local/bin/mgem-prompt remove`. On a computer that you sit at, without another
to send from, `./mgem-prompt install` does the same with the program from the package `mgem-prompt`.

The other computer needs Linux on x86-64 or aarch64, such as a Raspberry Pi with a 64-bit system, and
Bash 5.1 or newer. A prompt of the account's own stays, and so does root's; the one that Debian and
Ubuntu put into each new `~/.bashrc` counts as the system's. Where a login over SSH does not read
`~/.bashrc`, you are told which line makes it do so. If the program is ever missing or cannot run,
Bash starts with the prompt of the system.

## Files

The View menu shows files as icons, as a list, or as a detailed list with their size and the
time of the last change, and sorts them by name, date, size or type. Both hold for every file
window. In the detailed list a click on the name of a column sorts by it too. The close box goes
up a folder; with Shift it closes the window.

Start typing in a file window and a box opens above the files, which are narrowed down to the names
that have the text anywhere, whatever their case and accents. It says how many are found. Ctrl+F, or
"Find..." in the View menu, opens it empty. Down goes from the box into the files and Up from their
first line back; Return opens the marked one, or else the first. Escape, the box's close mark,
emptying it or going to another folder ends the search. A file that the search hides is not marked
meanwhile, so nothing is moved or deleted that you cannot see. What was marked before is marked again
when the search ends, unless you have marked something else or done something with files.

In a file window and on the desktop, the right button has New folder, Rename (F2), Duplicate
and Move to Trash (Delete). Files are dragged to a folder, another window, the desktop or the
Trash. On the same drive they are moved, to another drive copied; hold Ctrl as you begin to
drag to copy in any case. Dropped on the icon of a drive, they go to the top of it; it is
mounted first when it is not. Files from other programs are always copied. MGEM never writes over
a file: when the name is taken it says so and does nothing. A long copy shows how far it is in
the line under the title, and Stop copying is under the right button. For a copy to the
desktop the menu bar shows it, and a click there stops it.

Ctrl+Z takes back the last change, in whichever window it was made, and again the one before it:
a new name, a move, a copy, a new folder, or what was moved to the Trash. It goes back to the login
at most, and never writes over a file either.

To choose several, hold Ctrl or Shift as you click, draw a frame around them, or press Ctrl+A.
Ctrl+C, Ctrl+X and Ctrl+V copy, cut and paste, also between MGEM and other programs. Files
that were cut in another program are copied, and the old ones stay. In the Trash, Put back and Empty
Trash are under the right button.

"Open with..." there opens a file, or several of one kind, with a program that you choose. The usual
one stands first, then those that say they open this kind of file, then all others that take files;
type a part of a name to find one. "Always use it for this kind of file" makes it the usual one. That is
kept in `~/.config/mimeapps.list`, which other desktops read too, so it holds there as well unless
they have a list of their own. Should you have a `mgem-mimeapps.list` or `hyprland-mimeapps.list` in
`~/.config`, what it says goes first, and MGEM tells you so. The window also comes when you open a
file that no program is known for. Scripts and other programs are never started from a file window
or the desktop, but "Open with..." can give one to a text editor, each time anew. A program whose
`.desktop` file has the place for the file in quotes is not listed: a file with a bad name could
make it run something else.

### When another program asks for a file

A program that asks the desktop portal for a file or a folder, or where to save one, has a window of MGEM's
own come up. That is so for programs from Flatpak, and for others that are set to use the portal. The first
line says which program it is, by its ID, and what it wants. Programs outside of a sandbox can give a false
one. What the program calls it stands after that in quotes. The word on the button is always MGEM's.

A program can also change the files that it opens: most need that to save them again. Files whose names
begin with a dot will be hidden, and the window says so before you save them.

A link can lead to a place that you would not give away, or not save to. So the line at the bottom left says
where it leads, for a file, for a folder and for the folder that you are in, also when a folder further up
is the link. Of several links it names one, first one that leads out of the folder you are in. Of a link you
choose, the program gets what it leads to. When you answer before you could read that, or when it leads
somewhere else by then, nothing is given: the window says where it leads and waits for a new answer.

At the left are the places: Home, Desktop, Documents, Downloads, Pictures, the drives and System. In a
narrow window they are behind the button "Places". Below the files you choose between the types of files
that the program knows; "All files" shows the rest, when you open one. Some programs have questions of
their own there, such as how good a picture should be.

- Keys: the arrows or the first letters of a name choose, and Return opens a folder. Among the places H, J,
  K and L are arrows too, and with Shift they begin a name. Backspace goes up a folder, and so does Alt+Up.
  Ctrl+L types a path, where `~` is your home folder. Ctrl+H shows hidden files, Ctrl+Shift+N makes a folder
  when you save or choose one, and Escape leaves.
- Where several files can be chosen, hold Ctrl or Shift as you click. By the keys, hold Shift with an arrow,
  or go on with Ctrl and an arrow and press Space at each one.
- For a folder the line at the bottom left says which one the program gets: the one that is marked, or else
  the one that you are in.
- When a file with that name is there already you are asked before it is replaced, also when the file is
  hidden or of a type that is not shown. Return cancels that. Several files that are saved into a folder
  replace nothing: a name that is taken gets a number.

It can come up while you are typing or clicking somewhere else. So until no key and no button has been used
for one second it takes only Escape and the right button, which leave it. After that Return goes to the
button, and Space a second later presses it. Once you have clicked something in the window, Return opens or
saves at once.

A click counts only once you have moved the pointer in the window, in case the window came up under it. On a
touch screen, tap somewhere else in the window first and then on the button. Who taps about quickly as the
window comes is less safe there than with a mouse. When another window has had the keyboard, the second and the
moving begin anew.

The program gets what you choose and nothing else. When you leave the window it is told that you did not want
to, and when the screen is locked the window goes and the program is told that it failed. A program can have
four such windows at once, and all together eight.

MGEM remembers the folder that you were in with each program, and the size of the window, in
`~/.local/state/mgem/chosen-folders.json`. It can be deleted at any time.

MGEM's own programs open and save files in the same window, without the first line and without the waiting.
For others this needs the package `mgem-helpers`. Without it they get GTK's window.

## Pictures

Pictures opens with all pictures of your Pictures folder and the folders in it, small, the newest
first. The arrows, or H, J, K and L, choose one. Return or a double click shows it large; Escape, `G` or the close box goes back to all of
them. The right button has Use as wallpaper here too.

A picture opens in `mgem-pictures`, unless you have chosen another program for its kind. The
arrows, or H, J, K and L, go to the next one in the folder and the one before, `+` and `-` or the wheel
zoom in and out, `0` fits it to the window and `1` shows it at its own size, as does a double
click. Ctrl+L turns it to the right and Ctrl+H to the left. The right button has all of these, Edit picture and Use as wallpaper. The files
are not changed. Of an animation the first picture is shown.

JPEG, PNG, WebP, GIF, SVG, HEIF, AVIF, JPEG XL and some older kinds are read, also for the
wallpaper. A picture can come from anywhere, so each is read by
[glycin](https://gitlab.gnome.org/GNOME/glycin) in a sandbox, without the network and without
sight of your files. If the sandbox cannot be made, the picture is not shown.

## Pictures of the screen

Print lets the screen stand still and takes a picture of a part of it. Draw the part with the mouse,
or click a window to take that. With the keyboard, Tab goes from window to window, the arrows move
the part and with Shift change its size, by ten pixels or with Ctrl by one, and Return takes it.
Return alone takes the whole screen. Escape, the right button or Print once more leaves, and so does waiting for five minutes. Shift+Print
takes the window in use and Super+Print the whole screen in use. The Shortcuts window changes these
keys. All windows have their own colours in it, also those that are dimmed on the screen: they are
bright for the moment that it takes.

A picture is saved in the folder Screenshots in your Pictures folder, under the date and the time, and
is copied at once, so that it can be pasted. Only you can read the file, and no older one is ever
written over. A notice says where it is; a click on that within ten minutes opens the picture, until
you take the next one.

In a terminal it is `mgem-screenshot part`, `window` or `screen`, with `--delay` and a number of seconds
up to 60.

There is no picture while the screen is locked, a password is asked for or the screens go off, and
one that you are choosing ends when that comes. The question for a password is black in the pictures
and recordings of all programs. So are the windows in which GnuPG, SSH, the keyring of GNOME and
that of KDE, and the usual agents of polkit ask for one, which are known by their class. So is each
window that has a rule for it in `~/.config/mgem/hyprland.lua`:

```lua
hl.window_rule({ match = { class = "^org.keepassxc.KeePassXC$" }, no_screen_share = true })
```

### The Screenshot window

Super+Shift+P, Screenshot among the programs or `mgem-screenshot` asks what you want: a picture or a
recording, of a part, the window in use or the screen, at once or after 3, 5 or 10 seconds, such as to
open a menu first.
You also choose whether the pointer is in it, for pictures and recordings apart, and whether a window has
its frame. The shadow never is, as what lies behind the window would be seen in it. These choices hold
for the keys as well.

Return, or the button at the bottom right, starts. The window goes away, so it is in no picture, and
comes back with what was taken. Then you decide:

- Save puts it in Screenshots, under the time when it was taken.
- Copy lets you paste it, and saves nothing. A recording is copied as a file, so it is saved first.
- Edit opens the window below, for a picture. Closed there without Ctrl+S, the picture has your changes
  and is still saved nowhere.
- Take again throws it away and takes another with the same choices.
- Cancel throws it away.

A window that is closed before you have saved or copied asks first. When nothing came of it, or it could
not be saved or copied, the window says why, and keeps the picture until you decide. "Last picture" and
"Last recording" show the newest that was saved, and Back, or Alt+Left, leads from there to the choices.

There is one Screenshot window at a time. Started again, it comes to the front, or back when you are just
choosing a part. While it makes a recording a notice says so instead. Print and the other keys leave it
where it is, so it can be in their pictures.

Until you save it, a picture from the window is only in memory, in a folder that nobody but you can
read. It is gone when the window closes, when you log out, and when the program is told to end. If the
window fails, it opens once more with the same picture; when that fails too, a notice says that the
picture is lost. If the computer runs out of memory and all of it is killed at once, the next start of
MGEM's screenshots clears what is left.
Where the computer moves memory to a swap file on the disk, a picture can come there with the rest.
The keys above do as ever while the window is open: they save and copy at once.

### Pictures and colours for other programs

A program that asks the desktop portal for a picture of the screen, such as one from Flatpak or a
browser, gets it in MGEM's way: the screen stands still, and you draw a part, click a window, or choose
with the arrows or Tab and press Return. For the whole screen draw from corner to corner. When it asks
for a colour you get the magnifier. At the top you read which program it is, by its ID. Programs outside
of a sandbox can give a false one. Escape tells the program that you did not want it, and so do the
right button and Print.

It can come up while you are typing or clicking somewhere else. So nothing is taken until no key and no
button has been used for one second, and the line at the top says when you can choose. A letter that you
type begins that second anew, and so does Return in the second after an arrow or Tab.

Some programs want to take a picture without your choosing. You are then asked whether they may, as the
next section says. One that is allowed gets the whole screen in use, or the window in use, with nothing
shown. What is allowed to a program without an ID would count for all of those, so there you choose each
time.

- The picture is for that program alone: it is not in Screenshots, not copied, and no notice comes. It
  is in memory, in a folder in `$XDG_RUNTIME_DIR` that only you can read, until the program deletes it,
  which one from Flatpak cannot, until there are eight newer ones, or until you log out.
- There is no picture, and no colour, while the screen is locked, a password is asked for or the screens
  go off. The program is told so at once, and nothing comes up afterwards.
- One is chosen at a time. Another program that asks meanwhile, or while you take a picture yourself, is
  refused.
- A program that asks again and again is held back. When you leave a choice, none can ask for one second.
  Leave another one and it is four seconds, then sixteen, up to five minutes. That is forgotten ten
  minutes after the last of these times.
- While a program that is allowed takes its picture, your own waits for it, a moment as a rule and eight
  seconds at the most. If that was not enough, a notice says so.

### Sharing the screen

When a program wants to share the screen, such as a browser in a call or one that records, a window comes up
and asks what it may see: a screen, a window, or a part of a screen that you draw. Choose one and press
"Share". The first line says which program asks, by its ID. One outside of a sandbox can give a false one,
and one that gives none is called by its file.

- It waits for still hands and a moved pointer, as the questions for permission below do. Return shares
  nothing, and Escape leaves without sharing.
- A window is shared alone, also when others lie over it. While it is hidden, on another workspace or
  beyond the edge of the screen, the others may see its last picture. In the list one beyond the edge has
  the icon of its program in place of a small picture. Windows that ask for a password are not in the list.
  Sharing ends when the window is closed.
- The part of a screen stands still while you draw it, and shows all that comes into it afterwards.
- Only what you have chosen is shared. If the window has closed or the screen was changed by the time you
  press "Share", nothing is, and a notice says that sharing did not begin.
- "Next time, share this screen without asking" is for a whole screen and for a program with an ID. The
  program then gets that screen at once the next time. The menu bar shows it as ever, and "Permissions" in
  the Control Panel takes it back, which also ends what that program shares just then. Some programs want
  this only for as long as they run. They are asked about each time, and have no such box, as such a leave
  could not be shown in "Permissions".
- A program that you have stopped has to ask the next time, whatever it was allowed before. That goes for
  "Stop sharing", for the lock and for "Permissions". Tick the box again to allow it anew.

While something is shared, "Stop sharing" stands in the menu bar, also when the bar has too little room for
the rest. A click on it ends all sharing. The right button opens a menu that says what each program sees and
since when, and ends the one that you click. "Stop sharing" is in the Desk menu too, for the keyboard.

Locking the screen ends all sharing before the lock screen shows, also before sleep and after the time that
you set for it, and so does another person who takes over the computer. Nothing begins while the screen is
locked, while a password is asked for or while another person has the computer, not even for a program that
is not asked about any more. Once you have unlocked the screen, a notice says what has ended. Start it again
in the program.

- If MGEM's part of it or Hyprland's fails, all sharing ends, and the programs can ask again.
- A program outside of a sandbox can take pictures of the screen without asking anybody, and nothing in the
  menu bar tells of it. What is said here is for programs that ask the desktop portal, as those from
  Flatpak have to.
- No sound is shared, and no program can move the pointer or type in what it sees.

This needs the package `mgem-helpers`. Without it no program can share the screen by the portal, as nothing
would end it when the screen is locked.

### When a program asks for permission

A program that wants to use the camera, take pictures of the screen by itself or know where the computer
is has to ask the desktop portal, and the portal has you answer. A window comes up, over the window of
the program where that is known. Its first line says which program asks, by its ID. The rest is written by
the portal, but with the name that the program gives itself, and sometimes with a reason of its own. A
program outside of a sandbox can give a false ID, and can do most of these things without asking.

- It can come up while you are typing or clicking somewhere else. So the two answers wait until no key and
  no button has been used for one second. Then click one, or go to it with Tab, wait a second and press
  Space. Return answers nothing.
- It comes up where the mouse pointer is not on the answers: a little higher or lower, if need be. And a
  click counts only after the pointer has been moved a little in it, or has come into it from outside. That
  begins anew when a window over it goes, and when it gets the keyboard back from another window. If a
  window goes while you are moving the pointer, hold it still for a moment before you move on. With a finger
  the first tap does not count either, until you have tapped in another place. The window says so.
- No window stays in front of it but one in full screen. While another one has the keyboard, the first click
  on it only brings it back into use. Then the second begins anew.
- The portal keeps your answer as a rule, and does not ask again. Escape and the close box leave without
  one, at any time: the program is refused this time, and nothing is kept. The same happens when the screen
  is locked, when a password is asked for, and after five minutes. No question comes up over either of
  those, and the program is refused this time.
- One question is there at a time, and others wait for their turn. A program whose question you refuse or
  leave cannot ask again for one second, then for four, sixteen and so on, up to five minutes. The
  questions of others come after half a minute at the latest, and then in the order that they came. When
  too many wait, those of programs that were refused or left make room for another.

"Permissions", in the Control Panel under Security, lists what programs were allowed and refused, by
program: pictures of the screen, sharing the same screen or window again, using the pointer and the
keyboard again, the camera, where the computer is, running without a window, and changing the background.
Allow and Refuse hold from the next time that the program asks, and "Ask each time" or "Ask next time"
has you asked again. While the list is there nothing in it moves: a program that is new comes last, and is
in its place the next time. Notices are listed only for a program that was refused them by other means. What
becomes of the others is set in the Notices window.

This needs the package `mgem-helpers`. Without it the portal of GTK asks, in a window of its own that does
not wait for still hands.

### Changing a picture

A click on the notice, "Edit picture" under the right button in a file window or in the window for
pictures, and `mgem-screenshot` with the name of a picture open a window that changes it:

- Cut (`C`) keeps the part that you draw.
- Pen (`P`), Arrow (`A`) and Text (`T`) draw and write, in six colours and three sizes. Return ends a
  text, Escape drops it.
- Cover up (`U`) puts solid black over a part. Black boxes are part of the picture once it is saved,
  so nothing of what was under them is in the file.

A part for Cut and Cover up can be made with the arrows too, as above. Ctrl+Z undoes and Ctrl+Y does
it again, `+`, `-`, `0` and `1` zoom, and Ctrl+S saves and copies. A picture in Screenshots is then
replaced, so that the one with nothing covered is gone, and so are the small pictures of it that file
windows keep. If the new one cannot be copied, the clipboard is emptied. A JPEG there becomes a PNG.
Any other picture stays as it is, and what you made of it is saved in Screenshots: one from elsewhere,
also when a link in Screenshots leads to it, and one of a kind that can have more in it, such as a
TIFF. A GIF cannot be changed here, as it can move. What can be seen through in a picture becomes
white. Copies that you have made or sent yourself are not changed. A picture of more than 16000 pixels
to a side cannot be changed here.

### Recordings

`mgem-screenshot record part`, `window` or `screen`, and Recording in the Screenshot window, record the
screen as a moving GIF without sound, with ten pictures a second. A part is chosen as for a picture.
Super+Shift+Print records a part. The window and the screen get a key in the Shortcuts window. While it records, a red button with the time is in the menu bar. A click on that ends it, and so
does the key or the command again. It ends by itself after 60 seconds or at 50 MB. One from the Screenshot
window then waits there for what you decide, while its pictures lie in memory. Any other is saved in
Screenshots, copied as a file, and a notice says where it is and what ended it. A click on the notice
plays it, as does `mgem-screenshot play` with the name of the file. While it is saved the button says so,
and a click breaks that off, which leaves no file. When the disk is full while it records, the whole
recording is lost, and a notice says so. While one is recorded, the Screenshot window starts no other and
says so.

A window is followed when it moves, and shows black where it is made smaller. While it is on another workspace or
another screen the recording waits. It also waits while a password is asked for, and while the menu bar
does not show it, such as when `mgem-shell` is started again. Ten seconds without the menu bar end it, as do
the lock, screens that go off, a closed window and a screen that is unplugged or gets another size. What was
recorded before that is saved.

A program that fills the screen covers the menu bar, and the button with it: nothing then shows that the screen is
recorded, and it goes on. Super+Shift+Print ends it there too, whatever is recorded. Otherwise leave the full
screen and click the button, or wait for the 60 seconds.

With Hyprland's animations switched on, which MGEM leaves off, a window that is recorded has no new pictures until
it has stood in one place for a second, since what is beside it could be in them. One that takes longer to
get there may still show some of that. The black over a window that asks for a password lets single points of its edges
through then, in the pictures and recordings of all programs.

A GIF has 256 colours in each picture. Flat ones, such as those of windows, stay as they are, and
photographs become a little coarse. Ten seconds of typing are a tenth of a megabyte, and ten of a text that
scrolls or a film that fills the screen are five or six. `play` reads without a sandbox, so it takes only a GIF that
lies in Screenshots, and none that a link there leads to elsewhere.

## Colours

`mgem-picker`, or Colours among the programs, keeps colours in palettes. Pick (`P`) shows a magnifier
over the screen, which stands still meanwhile: a click takes the pixel in the middle, the arrows move it
by one or with Shift by ten, Return takes it and Escape leaves. The colour is that of the program, also in
a window that is dimmed. One that is copied as `#35a152` or `rgb(53, 161, 82)` can be pasted with Ctrl+V.

The chosen colour is written in six forms: hex, decimal, HSL, HSV, OKLCH and as numbers from 0 to 1. A
click on one copies it, and that form is then the one that Ctrl+C copies. Beside it is the name of the
colour in MGEM's palette that looks most like it, and its contrast with another colour, by the rules for
the web: 4.5 to 1 for text and 3 to 1 for large text. "Compare others with it" makes it that other colour.
"Use as accent colour" makes it the accent of the desktop.

What you pick is in the palette Picked. The menu Palette makes others, and writes one out as text or for
GIMP, which Inkscape and Krita read too. They are in `~/.local/share/mgem/colours.json`.

`mgem-picker pick` in a terminal keeps a colour and copies it without the window, and with `--print` it
only prints it. The Shortcuts window can give that a key. The Control Panel has the magnifier and the
colours that you have kept where it asks for a colour.

## PDFs

A PDF opens in `mgem-pdf`, unless you have chosen another program for its kind. Its pages stand
one below the other. The arrows or J and K scroll, H and L go a page back and on, Space goes on by
a screen, and Ctrl+G goes to a page by its number. `+` and `-`, or the wheel with Ctrl, zoom. `0`
fits the page to the width of the window, `2` fits a whole page in it, and `1` or Ctrl+0 resets it to
its size on paper. All three are in the menu View.

Drag over text to select it, or click twice for a word and three times for a line. Ctrl+C copies it,
Ctrl+A selects everything and Ctrl+F finds words, also over the end of a line. A scanned page is a
picture and has no text to select, unless the scanner added it.

A link within the document goes there, and Alt+Left goes back. For a link to the web or to a mail
address you are asked first, and see where it leads. Nothing else in a PDF is followed: no
programs, scripts or other files.

The fields of a form are tinted. Click one to fill it in, or press Tab to go from one to the next,
over all pages; Space ticks a box, and Escape leaves a field as it was. Ctrl+Z takes back what you
filled in, and Ctrl+S saves the form as a new PDF, `letter.copy.pdf` for `letter.pdf` unless you
give another name. What a form would do by a script, such as adding up numbers, does not happen, and
a button that would send it is not pressed.

Ctrl+H highlights the text you have selected. Ctrl+M writes a note to it, or, with nothing selected,
puts a note on the page; from the menu under the right button the note goes where you clicked. Click
a note to read or change it, and anywhere else when you are done. A note without words is taken
away, and so is any mark by Remove mark in that menu. Notes, highlights and underlined text from
other programs work the same way, and they can show and change yours. A mark holds the time it was
made, but not your name. They are undone and saved like a form. Two things to know about notes from
other programs: answers to a note stay when it is removed, and one with formatted text can keep its
old words beside your new ones, where another reader may show them.

Draw signature... in the menu Edit, or in the menu under the right button, gives you a paper to draw
your signature on with the mouse, a pen or a finger. Place puts it on the page: drag it to where it
belongs, drag its corner to size it, and press Return. The arrows move it too, and with Shift they
size it. It is undone and saved like a note, and it is printed. Keep stores the drawing for the next
time, in `~/.local/share/mgem/signature.json`, which only you can read, and Forget deletes it from
there. Such a signature is a drawing. It proves nothing about who made it, and anyone who has the PDF
can copy it.

F4, or Arrange pages in the menu Pages, shows all pages small. Drag one to move it, press R to turn
it to the right, Shift+R to the left, and Delete to take it out. With Ctrl or Shift you choose
several, Alt and an arrow moves them too, and Ctrl+Z undoes. Cancel, or the button that closes the
window, gives the changes up and goes back to the document. Ctrl+S saves the pages as a new PDF;
your document is replaced only if you give its own name and say so. Bookmarks of pages that are
taken out go with them, except headings with others left below them, and a password stays. If the
document is signed you are told that the signature will not hold. What you filled in or marked is
saved with the pages. The document's title, its attached files and, in some documents, words or
pictures of a page that was taken out stay in the new file, so this is no way to remove a secret.
Redacting is.

Ctrl+E, or Redact in the menu Edit, marks the text you have selected to be redacted. Shift+Ctrl+E lets
you draw boxes, over a picture or a scanned page, until Escape. Redact all in the bar of Ctrl+F
marks every place with those words, in the fields of a form and in stamps too. It names the pages where
they may stand in a way that cannot be marked, such as with spaces between the letters. Go through the
document before you save: words in a picture are not found, nor is a name that is written in another
way, and slanted text may need a box. What is marked stays grey and can be read until you save. Ctrl+Z
takes a mark back, and so does Do not redact this in the menu under the right button.

Ctrl+S then says how many places on how many pages go, and saves a new PDF, `letter.redacted.pdf` for
`letter.pdf`; your document itself is never replaced. In the new file nothing is left of what is
black, because each page with such a place becomes a picture, whose text can no longer be selected or
found. A page that is cropped, or has a layer that is switched off, becomes a picture too. The other pages
keep their text, and links from one page to another stay. The title and other details, bookmarks,
notes, attached files, scripts, switched-off layers and the addresses of links are left out. What is in
a form is drawn on the page and can no longer be changed.

Some things redacting does not do. Text on a page without a mark stays, even where it is hidden under a
picture or is white on white; Ctrl+F finds it. It does not find text beyond the edge of such a page,
descriptions that were written into its drawing, or what a photo tells of its camera and place, and those
stay too. Which letters a font in the file has can tell something of the words that are gone. The length
of a black place tells how long the words were. And your own document still has everything, so take care
which of the two you send.

If a PDF is signed, the line above its pages says so, and Signatures... in the menu File says by whom
and when, whether it is still as it was signed, and whether something was added to the file afterwards.
It also says whether this computer knows who issued the signer's certificate. Fedora's list of such
issuers is the one for mail, and many companies that issue certificates for documents are not on it: the
name may then be right, but nothing here proves it. Whether a certificate was taken back is not looked up,
the time is that of the signer's own clock, and signatures made in old, unsafe ways are not checked.

Sign with certificate... in the menu File signs the document as it is now, with a certificate that you
have in a .p12 or .pfx file and its password. You are shown whose certificate it is, who issued it, until
when it is valid and whether this computer knows the issuer, and choose whether the signature is seen on
the page: as your name and the time, with a drawn signature too, or not at all. The box is dragged and
sized like a drawn signature, and Return goes on to the name of the new file, `letter.signed.pdf` for
`letter.pdf`. Your document stays as it was. The signature is added after all that was in it, so those of
others still hold, unless you had changed something, which you are told first. What was made is checked
before it is saved, and all pages are compared with those you were shown, on the screen and as they are
printed. That takes a while for a long document: the line above the pages says how far it is, and Escape
gives it up. If the document holds what is not shown here, such as scripts, attached files, layers,
hidden marks or actions that start something, you are told so first, with the pages where it is. Text in
the colour of the paper, and a field that shows something else than its value, are not told of.

A certificate that is not valid today or not for signing is refused, and so is a document that has a
password, that a signer has closed for more signatures, or that is not written as a PDF is to be, since
other programs could show something else of it. Save pages that you have rearranged before you sign
them. The password is not stored. Signatures have the time of your own computer, without proof of it
from elsewhere, and cards with a chip cannot be used.

Each PDF is read by [poppler](https://poppler.freedesktop.org) and written by [qpdf](https://qpdf.org) in
a sandbox, without the network and without sight of your files. What you see is a copy of the file as it
was when you opened it, in `~/.cache` or `/var/tmp` and gone when the window is closed, so that a
change to the file does not alter what you see and sign. A program that runs as you could still write
into the copy. Signatures are checked by [openssl](https://openssl-library.org) in a sandbox of its own,
and made in another that has your key and nothing of the PDF but the bytes to sign.
If the sandbox cannot be made, the PDF is not shown.

## Texts

A text opens in `mgem-text`, unless you have chosen another program for its
kind. It shows the numbers of the lines, and a star in the title while something
is not saved; it asks before that is lost. Ctrl+F finds and Ctrl+R replaces; a
capital letter in what you look for counts, small ones find both. Ctrl+L goes to
a line. Ctrl+N starts another text and Ctrl+O opens one. Code
has the palette's colours where KDE's `kf6-syntax-highlighting` is installed; a window that is open
keeps the hues of the theme it was opened in.

When another program has changed the file in the meantime, saving asks first.
Texts are in UTF-8 and at most 2 MB. One that could not be written back exactly
as it was, such as a file that mixes two kinds of line ends, is only shown.
Save as then offers `letter.copy.txt` for `letter.txt`.

## Menus of programs

As on the Atari, the menus of a program are in the bar at the top while one of
its windows is in use. `mgem-text` is the first to have them: File, Edit and
View. The Desk menu, under the stone, stays. The mode of the workspace and the
title bars are at the end of the program's View. Click the desktop to get the
desktop's own menus back. The right button in the window has the same items.

## The menus by keys

Super+X opens the first menu of the bar on the screen in use, whatever has the keyboard, with a
program's own menus beside it when it has them. Pressed again, or Escape, closes them, and the window
that had the keyboard has it again. Shortcuts has it as "Open the menus", for another key.

| In a menu                | What it does                                    |
|--------------------------|-------------------------------------------------|
| J, K or Down, Up         | Down and up                                     |
| H, L or Left, Right      | To the menu beside, the network's last          |
| L or Right               | Open what is under an item                      |
| H or Left                | Lead back out of it                             |
| Return                   | Choose                                          |
| Another letter           | Jump to the item that begins with it            |
| Shift+H, J, K, L         | Jump to the item that begins with that letter   |

After Super+X a letter goes to the menu whose name begins with it, and again to the next with the
same letter. That lasts until you move into a menu with J, K, Down, Up, Home or End, or click in it;
from then on letters are for items. H and L go to the menu beside all along, so a menu whose name
begins with one of them is reached with Shift and the letter. In a menu opened with the mouse letters
are for items. J, K, H, L and these letters go by what the keyboard layout gives, so in a layout
without Latin letters the arrows are the way. The same keys hold in the menus under the right button
and those hanging from the bar.

Nothing opens where the bar cannot be seen, over a window that fills the screen (full screen within
its window is another thing), nor while the screen is locked, a password is asked for or a picture of
the screen is being chosen. With the launcher open, the menus take its place. With a menu or a list of
the bar open, the key closes it. A program that takes all keys, such as a virtual machine, gets Super+X
itself. Where the desktop had the keyboard, the window used before has it afterwards, as after a menu
opened with the mouse.

## The lists by keys

These keys work in the lists of Keys, Users, Network, Bluetooth, Firewall, VPN, SSH and Shortcuts:

| In a list           | What it does                                    |
|---------------------|-------------------------------------------------|
| J, K or Down, Up    | Down and up                                     |
| H, L or Left, Right | What Left and Right do there                    |
| Other letters       | Go to the name that begins with what is typed   |
| Shift+H, J, K, L    | Go to the name that begins with that letter     |

A name that is being typed goes on: after another letter, or one with Shift, h, j, k and l are part of
it until you pause for a second. With Ctrl or Alt nothing is moved, and in the box to search with they
are letters. H, J, K and L go by what the keyboard layout gives, so in a layout without Latin letters
the arrows are the way. In the list of Notices, J and K go down and up too.

## About

The first line of the Desk menu tells about the program whose window is in use, and about
MGEM on the desktop: what it is for, the version and build, the author and the
licence, and what it rests on. A program without menus of its own has only this
line; the rest of the bar is the desktop's. Copy puts the name, version, build,
Hyprland and system on the clipboard, for telling of a fault. In a terminal,
`mgem-files --version` and the like, or `mgem --version`, print the version and
build on one line. Run from the source tree they say "from source". In another
desktop there is no bar at the top, and so no About.

## Network and Bluetooth

`mgem-network` and `mgem-bluetooth`, also in the Desk menu and in the Control Panel under
Connections and Devices, show what is connected and what is near. Choose a network and type its
password; it is kept by NetworkManager. Put a Bluetooth device in pairing mode, choose it and press
Pair. When both show a number, compare them before you press Yes. A network that wants a name as
well as a password is set up with `nmtui`. The windows need NetworkManager and BlueZ. There is one
window of each: a second `mgem-bluetooth` brings the first to the front, and `mgem-network NAME` and
`mgem-vpn NAME` do so with that one chosen.

### The network in the menu bar

Where there is NetworkManager, the menu bar shows how the computer is connected: a fan for Wi-Fi,
filled as far as the signal reaches, a socket for a cable, and marks for connecting, for no
connection, for Wi-Fi that is off and for a login page that waits. A click opens its menu, and so
does Super+X followed by the Left key.

- Choose a known or open network to connect to it, and the one in use to disconnect. One whose line
  ends in "..." wants a password or more: it opens the Network window with it chosen.
- Seven are listed: the one in use, then known ones, then the strongest of the rest. "More (N)..."
  opens the window with all.
- A stranger can give a network a name that reads like yours. Spaces that would not be noticed are
  drawn as "␣", and of two names that look alike the second gets a number, here and in the window.
- A cable card is connected and disconnected in the same way, and so is a VPN. A VPN that asks for a
  password or a name opens the VPN window.
- Choose an address to copy it. "All addresses" has IPv6, the router and every card. Addresses are
  read with `ip`.
- What fails is told in a notice.

Networks are looked for only while the menu or the window is open. The menu and the sign know of Wi-Fi and
cables: a computer that is online by a mobile modem shows "Not connected".

A login page is noticed only where NetworkManager checks its connection, which asks a server on the
internet. On Fedora the package `NetworkManager-config-connectivity-fedora` switches that on; MGEM
does not require it. "Open the login page..." is offered where NetworkManager is set to ask Fedora's
server or GNOME's. With another one the sign and "No internet yet" are shown without it; open any
page in a browser then. Choosing the line, and nothing else, opens `http://example.com/` in your
browser: browsers go to Fedora's and GNOME's servers by https alone, where no login page can step in,
and `example.com` is reserved for good and on no such list. A page that says "Example Domain" means
that you are online already.

Pairing is done by `mgem-pair`, from the package `mgem-helpers`. It is written in Go with Go's own
library and nothing else. `packaging/build-helpers-rpm.sh` builds the package on Fedora 45 without
a network. Without a package, `helpers/build.sh FOLDER` puts the programs in a folder; MGEM looks
for them in `/usr/libexec`. MGEM needs them: `mgem-polkit-agent` among them asks for passwords.

### Bluetooth in the menu bar

Where there is a Bluetooth adapter and BlueZ, the menu bar has the Bluetooth sign, to the left of the
network's: plain while Bluetooth is on, struck through while it is off, and white in a filled
capsule while a device is connected. A click opens its menu, and so do H and L from the menus of the
bar (Super+X).

- The paired devices are listed, each with a picture of what it is. Choose one to connect it, and a
  connected one, marked "*", to disconnect it. Choosing one that says "Working..." gives it up.
- The charge of a connected device's battery stands at the right, where the device tells it.
- "Turn Bluetooth off" and "on" switch the adapter. "Bluetooth..." opens the window, where new
  devices are paired. There is one such window. The menu does not look for devices.
- Two devices with names that look alike are told apart by the end of their address, which stays when
  a long name is cut short.
- A connection that fails is told in a notice, and so is a switch that BlueZ refuses.

Without an adapter there is no sign.

## Drives

`homeport list` shows the drives of the computer, what is on them and where they are mounted, and
`homeport list --json` gives the same to other programs. It only reads. It needs UDisks and nothing
of MGEM, so it has a package of its own, `homeport`, built together with `mgem-helpers`.

## VPN

`mgem-vpn`, in the Control Panel under Connections, shows the VPNs of NetworkManager, WireGuard and
OpenVPN, and connects them. "Import a file..." takes the file that you were given by whoever runs
the server. Before it is added you see what goes through the VPN and what of the file is left out:
commands that it wants to run are never kept. Files that it names have to lie beside it. A VPN that
is added here is for you alone, needs no administrator, and does not connect by itself until you say
so under "Settings...". OpenVPN needs the package `NetworkManager-openvpn`.

"New for WireGuard..." and "New for OpenVPN..." ask for what whoever runs the server tells you, one
thing at a time. For WireGuard a private key is made on this computer; copy the public key that is
shown and give it to them. A private key that you were given is pasted under "More, which few
need...", as is a preshared key. For OpenVPN you log in with a certificate, a password or both.

NetworkManager keeps the keys of WireGuard, and a password that you want kept, in a file that only
root can read. The certificates and the key for OpenVPN are files that only you can read, in
`~/.local/share/networkmanagement/certificates/nm-openvpn`. Those that this window wrote begin with
`mgem-` and are deleted when the VPN is removed in this window. When another program removes it they
stay, and so do files that another program wrote for a VPN. Programs that you run can get at all of
these. A password that is not kept is asked for each time.

A VPN that is added here for everything carries all but what is on the network that you are on. What
it has no way for is stopped while it is connected and does not go past it: with a server that has
IPv4 alone, IPv6 does not work. The network you are on can still take private addresses, such as
10.0.0.0/8, for its own, but no others, and not that of the VPN's server for names, unless an
OpenVPN server has that outside its own networks or in one of the size of a /16 (/48 for IPv6) or
more. With an OpenVPN server that gives IPv6 alone, IPv4 is stopped but for UDP from root's own
programs: by that NetworkManager finds the way to the server. A WireGuard VPN for IPv6 alone leaves
IPv4 as it was. A VPN that another program made does not stop anything, and the window says what
goes past it.

Names are asked of the VPN's own server (DNS) and no other. If it has none, the network that you are
on is still asked and sees which names you look for; the window says so. With OpenVPN names do not
work then if that server has a public address, since it cannot be reached past the VPN.

A network of the VPN's that has the same addresses as yours at home takes them while an OpenVPN is
connected, if it is smaller than a /16: a printer at such an address is not reached. The same goes
for one address with WireGuard, that of the VPN's server for names. If your router has it too, the
router's own page cannot be opened meanwhile.

A WireGuard server that is given by name is looked up when the VPN connects. If its address changes
afterwards, the VPN is dead until you connect it again. If the name leads to an IPv6 address, a
firewall that checks strictly where packets come from (firewalld with `IPv6_rpfilter=strict`) keeps
the answers out: have the address itself in the file. Root's own packets to that one address then go
past the VPN. With such a firewall Tailscale outside a VPN
does without IPv6.

**When a VPN ends, all goes outside it again**, also when it was cut off. A server that is gone is
not noticed at once: the window says "No answer" when things were sent for some seconds and nothing
came back, and until the VPN ends nothing goes past it.

Where a VPN carries everything and Tailscale is installed, its settings say whether Tailscale goes
through the VPN too, as it does at first, or past it. Your machines in Tailscale are reached either
way. While Tailscale uses an exit node, that takes the traffic and not the VPN. Tailscale inside a
VPN without IPv6 does without IPv6. Another choice holds from the next time that the VPN is
connected.

The menu bar says VPN while one is up. A click there opens the window. The network's menu connects
and disconnects VPNs too.

An OpenVPN server says which networks it has. "Certain networks" lets only those through. A server
that hands out routes for all of IPv6 still gets that.

## Applets in the menu bar

Other packages can put an applet into the menu bar, beside the workspaces. The [Tailscale
applet](https://github.com/YardQuit/tailscale-applet) is one, and is installed with MGEM
where the package is to be had: it shows the machines of your tailnet, switches Tailscale on
and off and picks an exit node. An applet is a folder with a `BarWidget.qml` in
`/usr/share/quickshell/bar-applets`. Applets in the home folder are not loaded, since they
would run in the program that asks for passwords. While it asks for one the menu bar is empty, and
no panel hung from the menu bar can lie over the question. When another window takes the keyboard
meanwhile, the question comes back over it, empty, and says so. After three times it stays behind that
window. Close the window to answer, or lock the screen, which refuses what was asked.
The account that you let control Tailscale can change its settings without a password, and so can every
program you run.

Between what is seen of two neighbours in the menu bar there is the same room, whatever they are. An applet gets
that by drawing one item, centred with `anchors.centerIn: parent`, and by giving itself an `implicitWidth`. MGEM
then makes it as wide as that item and the room around it, so that it can be clicked up to its neighbours. A
`MouseArea` that fills the applet may be there too, but no other child that is narrower than it, also not a hidden
one. Every other applet, and one that paints itself, keeps the width it says and gets the room at both sides of
that, so it should leave no margin of its own. What it draws outside its part is cut off.

## The parts of the menu bar

"Menu bar", under Appearance in the Control Panel, says where each part of the bar stands: at the left after the
menus, in the centre, at the right, or nowhere. The parts are the workspaces, the list of open windows, the bell for
notices, the icons of programs in the background, the sign that a VPN is up, the keyboard layout, Bluetooth, the
network, the volume, the battery, the clock, the sign that the computer is kept awake, and each applet, by the name of
its folder. There is a box for each place, with a picture of the bar above them that follows at once. Drag a part to
another box or to another place in its own, or choose it and use the buttons under the boxes: Left, Centre, Right, Not
shown, Earlier and Later. With the keyboard the arrows choose a part and Shift with the arrows moves it. "The usual
places" puts all back.

"Add a gap" puts a little empty room, about as wide as an icon, before the chosen part, or at the right when the
chosen part is not shown. A gap is moved as other parts are, and there can be 16. Two side by side give double room.
"Delete", the Delete key or the box "Not shown" takes one away. Where a part beside a gap is not shown for the
moment, such as the sign for a VPN while none is up, the gap takes no room at the end of its zone, and two gaps that
only that part kept apart count as one.

The menus are always first at the left, and the progress of a copy to the desktop stands first at the
right, since a click there stops it. An applet that is not shown is not loaded at all. One that is newly
installed comes to the right.

Where there is too little room, such as for a program with many menus on a small screen, the centre moves aside and
programs in the background go behind their arrow. After that, parts leave the bar until it fits: gaps, applets, the
sign that the computer is kept awake, the keyboard layout, the VPN sign, the bell, the volume, Bluetooth, the network,
the list of windows, the workspaces, the arrow, the progress of a copy and the battery. Then the menu names are cut
short, and the clock goes only when they cannot be cut enough. All of it comes back when there is room.

The setting is `barParts` in `~/.config/mgem/settings.json`, a list in the order of the bar, such as
`[{"name": "clock", "zone": "centre"}, {"name": "vpn", "zone": "hidden"}]`, with the zones `left`, `centre`, `right` and
`hidden`. The names are `workspaces`, `windows`, `notices`, `background`, `vpn`, `layout`, `bluetooth`, `network`,
`volume`, `battery`, `clock`, `awake`, `applet:` with the name of a folder, and `gapa` to `gapp` for gaps. A part that
is not named is at the right, and a gap that is not named is not there. An older version of MGEM passes over the gaps
and keeps them. `barHidden` of earlier versions, a text such as `"volume,clock"`, still counts for the parts that
`barParts` does not name.

## The open windows

The sign with two windows, beside the numbers of the workspaces, says how many windows are open. A click on
it lists them by workspace, on all screens, with the one that was used last first and a mark at the one in
use. Choose one, with the mouse or with the arrows and Return, and its workspace is shown, the window comes
to the front, also of its stack, and has the keyboard. Long titles are cut short, and a window without a
title has the name of its program. The list stays as it was when it was opened; a window that has closed
since is grey.

Super+Tab goes to the window that was used before, on any workspace, and once more back again. Hold Super
and press Tab several times to go further back; Super+Shift+Tab goes the other way. A list shows where you
are, with the workspace of each window, and the window comes when Super is let go. Nothing changes before
that, so stepping on to the first line leaves all as it was. Other keys can be chosen in the Shortcuts
window. A key without Super, Alt or Ctrl goes to the window used before at once.

"Hide this window" at the top of the menu, or Super+N, puts the window in use out of the way. Its program
goes on, and the others in Strip and Grid close the gap. A stack is hidden as one, and a window with its
dialogs. Where the program has several windows on the workspace its dialogs stay, and a dialog that is
hidden takes along the window that was used last. While windows are hidden the one behind in the sign is
dotted, and the menu has them at the end, under "Hidden". Choose one there and it comes back to its
workspace, place and size, or step on to it with Super+Tab, where they come last. "Show all hidden", or
Super+Shift+N, has all of them back and leaves you where you are. In a grid a window comes back beside
the one that took its room, which can divide the screen in another way than before.

A hidden window also comes back when its program brings it to the front, as MGEM's own do. A new dialog of
a hidden window opens on the workspace in use, so that no question waits unseen. The question before
logging out, restarting or shutting down says how many windows are hidden, and "Show hidden" there
has them back first.

## Programs in the background

Programs such as Steam, Discord or Nextcloud go on in the background when their window is closed. Their
icons are in the menu bar, at first left of the bell, and all in the colour of the text. At most four are
shown, and fewer when the menus of the program in use need the room; the others are behind an arrow. A
program that says it is not of interest now is there too. A dot means that a program wants attention.

The left button does what the program does, such as opening its window, and the right button opens its
menu. The middle button and the wheel are passed on to the program. A menu in a menu, marked `>`, takes
its place, and the line at the top leads back; the Right and Left keys do the same. The left button also
opens the menu where a program knows nothing else to do. A menu that changes while the pointer is in it
stays as it was until the pointer leaves, and a click goes to the line that you see or to none. One that is
longer than the screen is scrolled with the wheel, its bar at the right or the arrow keys. An icon
that would be only a spot in one colour is replaced by the first letter of the program's name.

"Menu bar", under Appearance in the Control Panel, switches them off altogether. For each program that
runs or has run in the background it also has whether its icon is in the bar, behind the arrow or
nowhere. With all of them off, programs find no place for an icon, and it is up to each of them whether
it then ends with its window.

What programs say of themselves is read by a process of its own, which hands on only short names,
menus and finished pictures. Names and menus are cut to a length that can be shown, a program has at
most four icons, and its pictures are read in a sandbox, also those from the icon theme. No program gets
a second icon in the bar before every other one has its first. When that process ends it is started
again, and when it hangs too, which is noticed at the next click or within about a minute. That is done
five times in ten minutes at most; after that the icons stay away until you log in again or switch
Background off and on.

No menu of the bar opens while a password is asked for or the screen is being locked, and one that is
open closes. A program that opens its menu for the left button has half a second for it.

An icon and a name are no proof of which program it is. The name comes from the program's .desktop file,
or else from what it says of itself, and the program is known by the file that runs. A program from
Flatpak cannot change that, but any other can run under the name of another one. Do not type a
password because an icon looks like that of a program you trust.

The icons use KDE's StatusNotifierItem, which nearly all programs speak. Very old ones that only know
the way of X11 are not shown.

## Notices

What programs tell, such as a new letter or a battery that is nearly empty, comes as a notice at the
upper right of the screen in use. At most four are there, two of one program, with the newest at the
top. A notice goes by itself after 7 seconds, or after 3 to 30 when the program asks for that. A
critical one has a thicker line and stays until you put it away. Their time stands still while the
pointer is on them, and new ones wait until it leaves. A notice never takes the keyboard.

A click on a notice does what the program has for that, such as opening the letter. Where it has
nothing, the notice opens in the Notices window. The buttons are the program's own, and the cross
puts the notice away. The program may come to the front for two seconds after you asked it for
something. A click in the first moment after a notice has come or moved does nothing, since it may
have been meant for something else.

Notices come under the menu bar on the side where the bell is: at the top left, in the middle or at the
top right, where they also come when the bell is not shown.

The bell in the menu bar has a dot in the accent while something is unread. Its menu has:

- "Not disturbed": only critical notices come on the screen, and the others are kept. In the
  settings file it is `notDisturbed`.
- The newest unread ones. One that you choose opens in the window.
- "Mark all as read" and "All notices...".

The bell can be left out under "Menu bar" in the Control Panel. Notices come all the same.

`mgem-notices` shows those that are kept, by day, with the unread ones in bold. `mgem-notices NUMBER`
opens with one of them. "Unread" and "All" choose what is listed, and Ctrl+F searches in the name of
the program, the title and the text. The arrows go through the list, Return does what a click on the
notice would, and Delete deletes it. In a narrow window Return or a click opens a notice in place of the
list, and Escape or "All notices" goes back. The program's buttons are there as long as it still answers for
them. At the bottom is what becomes of all notices of that program: "Show", "Only keep", which never
comes on the screen, or "Never", which is not kept either. The settings file has the last two as
`notices`, a list of `{"name": "Discord", "show": "keep"}` or `"never"`.

Notices are kept for 30 days, at most 500 and 100 of one program, in
`~/.local/state/mgem/notices.json`, which only you can read. One that the program calls transient is
only shown. Their pictures are in `~/.cache/mgem/notices`.

Nothing of a notice is seen on a locked screen or while a password is asked for, and there is no
sound. After you unlock the screen, critical notices from meanwhile are shown, and the others are
under the bell.

The text is shown as it is: markup does nothing, and no address is opened or fetched. Texts are cut
to a length, a picture is made small and one from a file is read in a sandbox, and a program that
sends very many is refused for a while. A notice that you put away stays off the screen while its
program goes on changing it, and what it says is under the bell.

An app from Flatpak is known by its id, also when it sends through the desktop portal, and shown by the
name in its .desktop file. "Never" holds for both ways. A program that has ended before MGEM could see
what it was is kept as "Unknown program" and not shown. Any other program can call itself what it likes,
so a name and a picture are no proof of who sent a notice. Do not type a password because a notice asks for it.

The program behind this is `mgem-keep-notices`, from the package `mgem-helpers`, which `mgem-shell`
starts. It is written in Go with Go's own library alone. It answers for the D-Bus name
`org.freedesktop.Notifications`. When another program has that, MGEM leaves the notices to it and has
no bell, and takes over when the other ends.

## Firewall, SSH and users

These are windows of their own too, in the Control Panel under Security. Changes
are made at once, after an administrator's password.

- `mgem-firewall` shows the services and ports that other computers can reach in the zone in
  use, and allows or closes them, now and after a restart. "Change zone..." gives the network you
  are on another zone, which NetworkManager remembers for that network, or changes the usual zone
  of all networks without one. It asks first when a zone is wide open. NetworkManager lets an
  administrator change the zone of a network without the password. It needs firewalld.
- `mgem-ssh` switches remote login on and off. Root is refused, or let in with a key and never
  with a password. Everyone else can be let in with keys only, once your account has a key. It
  also lists the keys that may log in to your account. Add a key by pasting the line of the other computer's `.pub` file. Search
  finds a key by its name, kind or fingerprint; Ctrl+F goes there.
- `mgem-users` makes and removes accounts. For a new one it asks for the full name, the username, the
  password, whether it is an administrator, and other groups. Open shows the page of an account, with
  what is known of it and what can be changed. It needs `accountsservice`.

What is on the page of an account:

- The full name has no colon and no comma. MGEM's login screen, and some others, list only accounts
  that have one, and the list says which do not.
- The picture is the first letters of the name, one of twelve drawings, or a square of a picture of
  your own, which the arrow keys or the mouse move and + and - size. Everyone on the computer can see
  it, also on the lock screen and the login screen. A new, small picture is made of the square, so
  nothing else of the file goes along, such as where it was taken. Letters and drawings have the
  colours of whoever sees them. A login screen of another kind shows a drawing in the colours that you
  had when you chose it. A picture from another program may be one that MGEM cannot show. The page says
  so, and choosing the letters takes it away.
- The groups say what each gives. A key stands before those that are as good as being an
  administrator. Groups that are not shown stay as they are.
- The shell is one of those in `/etc/shells` that the account can run.
- Your own password is changed with the present one, by the system's `passwd`, and needs no
  administrator. The window says why a new one is refused.
- An account that is locked cannot log in with its password. Keys for SSH still work, and what is
  running goes on. Giving it a new password unlocks it.
- The username, the number and the home folder are shown but cannot be changed: files and settings go
  by them.

As Fedora sets it up, anyone changes their own full name and picture without a password, and the
rest takes an administrator's, which is asked for at each change and not remembered. Groups and
shells count from the next login. Your own account cannot be removed or locked here, and neither can
the last administrator who can log in. A new account cannot have the name of a group that gives power
over the computer, such as `docker` or `mock`: a package that is installed later would take the
account's own group for that one.

The files of an account that is removed stay. Files belong to a number, and when the account with the
highest number is removed, the next new one gets that number and owns what was left. Move or delete the
home folder first if that is not to be.

A program that runs as you can see and change what you type into a window of yours, and so also a
password that you give to somebody else's account here. The question for the administrator's password
shows what is to be done to which account, but not that password. Do not make accounts or give
passwords while something that you do not trust is running.

## Your keys

`mgem-keys`, also in the Desk menu and in the Control Panel under Security, shows the GPG keys you have,
your own, by which you sign and others write to you in secret, and those of others that you have taken in. It also
shows the SSH keys in `~/.ssh` and the folders below it, by which you log in to other computers. Each line in the list
says which kind it is, such as "GPG, yours" or "SSH, public part". `mgem-ssh` is for who may log in to this one.
Your own that end within 30 days, or have ended, come first. Choose a key to see what it is for, when it
ends and whether its secret part is here, and press "What to do..." for the rest. Each choice says what it
does, and what to do afterwards.

The list is read again when you come back to the window, so a key that was moved or made elsewhere shows. What can
be done with a key stays open only while its file is where it was.

For GPG keys:

- "Make a GPG key..." asks for your name and mail address. The key is the kind that GnuPG itself chooses, holds
  for two years, and gets its password in a window of the system's own. MGEM never sees a password. Then you
  are offered a backup and the certificate that takes the key back when it is stolen: keep them apart,
  and away from the computer.
- Renew gives a key two more years. Others see it once they have the public part again.
- The public part is for others. A backup has the secret part, locked with the password of the key; a key
  without a password is not saved that way. A public part, a backup or a certificate never replaces a file with a
  secret key, one that cannot be read, or one in `~/.ssh`, in GnuPG's folder or below them: choose another name.
- "Take in GPG keys from a file..." shows what is in the file before anything is taken in. It asks first when that
  changes a key you have, such as its end, or brings a secret part.
- A key that was made on this computer counts as yours. One from a backup or another computer does not until you say
  so. The window asks as soon as its secret part is taken in, once for each key. Click "It is mine" if it is; Return
  does not answer this question. After a no the key is listed as "GPG, yours? Say so", with a button "This key is mine".
  Before that it is not renewed or saved, and deleting it leaves its secret part where it is. The question says when
  that part is also used by another key or by SSH: then the key is most likely somebody else's. In gpg's words, a key
  of yours has ultimate trust.
- Trust is for others' keys. Compare the fingerprint with its owner, by telephone or face to face. It holds
  for the names that the key has then, on this computer only. A key with more than 20 names cannot be trusted here.
  Until then the key is listed as "GPG, not verified". If it is your own, only its public part is
  here: take in a backup that has the secret part, then "This key is mine".
- Deleting asks for the name of the key or the last eight digits of its fingerprint, and offers a backup first.
  A secret part that another key, SSH or a mail certificate also uses stays, and the question names what does. A key
  of somebody else can hold a part of yours too: delete that key first, and nothing of yours stays.

For SSH keys:

- Keys in folders such as `~/.ssh/keys` are listed by their path, `keys/work`, up to three folders down. Hidden
  folders, such as `.git`, are not searched, a link to a folder is not followed, and keys that `IdentityFile` names
  outside `~/.ssh` are not listed. ssh does not find a key in a folder by itself. When nothing tells it of one, the
  window shows the line that `~/.ssh/config` needs, such as `IdentityFile ~/.ssh/keys/work`. "Use for a computer..."
  does without that line.
- A public part that is in another file than beside its key is not listed by itself: the key says which files have
  it, so a public part that you save stays one line in the list.
- "Make an SSH key..." asks for a name, which stands in the public part, and for a password. The key is of the kind
  Ed25519. The first one is `id_ed25519`, which ssh uses by itself. Later ones get a longer name, and ssh uses those
  that ssh-agent has or that `IdentityFile` names in `~/.ssh/config`. A file that is there is never written over.
- "Put on a computer..." adds the public part to the keys that may log in to an account on another computer, with
  `ssh-copy-id`, and tries the login. Choose a computer that `~/.ssh/config` has a name for, or type its address, the
  account and the port. The password of the account is asked for in a window of the system's own, is used once and is
  not kept. "Lets you in with this key" is said only after a login with that very key; when the key is there already,
  nothing is sent.
  - A computer that yours has not met shows its fingerprint first. "They are the same" writes it to
    `~/.ssh/known_hosts`, and Return cancels.
  - When the fingerprint is another one than before, nothing is sent, and there is no way to go on in spite of it.
    "Forget the old one..." takes the old one out of `~/.ssh/known_hosts`, and then the new one is shown to be compared.
    Other computers on the same line keep theirs.
  - Whether a computer was met before is looked up in the files that the settings name for that (`UserKnownHostsFile`,
    `GlobalKnownHostsFile`), and never taken from what the other computer says. Where it cannot be looked up, no
    fingerprint is taken and the window says why: a file that cannot be read, a link to a folder that is not there, a
    computer that is known by a certificate (`@cert-authority`), or a program that knows the fingerprints
    (`KnownHostsCommand`). Log in with `ssh` once then.
  - "ssh or that computer says" stands before words that the other computer can have put there. They are set in beside a
    line. Do not follow advice in them.
  - What stands in `~/.ssh/config` for the computer counts, a computer on the way (`ProxyJump`) too. One on the way
    that asks for a password gets none, whatever a `ProxyCommand` tells its `ssh`, so put the key on that one first. A
    program that `ProxyCommand` names is looked for in `/usr/bin` and `/usr/local/bin` first, and then in the folders of
    your `PATH`. Of the variables of the session ssh gets only the usual ones, such as `HOME`, `SSH_AUTH_SOCK`,
    `KRB5CCNAME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`, `XDG_CACHE_HOME` and those of the display.
    Settings with others, such as `${WORK}`, are not taken here.
  - The computer has to ask for the password in English, as OpenSSH does. Any other question, such as one for a code,
    is shown and not answered.
  - A computer that takes no passwords is told of as that. Save the public part, and give it to somebody who can log in
    there. After several logins that failed a computer may take no more for a minute.
  - "Stop" and closing the window end all of it. When `mgem-put-key` is killed outright just while the key is being sent,
    the ssh that sends it goes on to its end, as nothing is left to stop it; the key can then be there.
- "Use for a computer..." asks for a name, an address and an account. Programs that use SSH then reach that computer by
  the name, with this key. It is written to `~/.ssh/config_mgem`, which `~/.ssh/config` reads by the line
  `Include config_mgem` at its top. That line is put in once, after a question, and nothing else there is changed.
  Afterwards ssh is asked where the name leads, and when something else in the settings comes first, that is said.
- "Rename..." gives the files of a key another name, in the same folder, and changes the lines that name them in
  `~/.ssh/config` and the files that it includes. The question shows each line first, and also lines that may name the
  key and stay as they are, such as `IdentityFile ~/.ssh/%u`. It says so when ssh has tried the key without being told
  of it, as it does with `id_ed25519`, and will not do that under the new name. A key that a link leads to is not
  renamed, nor is any while a file of the settings cannot be read. Should the computer go off in the middle, the change
  is finished when the window is opened next, or taken back where that cannot be done. The two names stand in
  `~/.ssh/.mgem-renaming` until then. While others can write in `~/.ssh` that file is not followed, and when it is no
  good the window says so.
- "May log in here..." shows the keys that may log in to your account on this computer, as `mgem-ssh` does. Add one by
  pasting the line of a `.pub` file, or from the file, and take one away. A secret key that is pasted there by mistake
  goes no further than the box. It says when it would be the last one without limits, such as an end or a single
  command, or the last that signs others.
- "Close to others" is there when others on this computer can read the file of a key, which ssh then does not use, or
  can change files in `~/.ssh`. It takes those rights away.
- "Copy the public part" puts it on the clipboard, for the site or the computer that you want to log in to. It is
  there until the window is closed.
- An SSH key does not end, and the reminder leaves them out. "Renew" makes a new key beside the old one, in the same
  folder. It names the computers in `~/.ssh/config` that the old one is for, and says whether it may log in to your
  account here. Other places are not known. Give them the new key first, and then delete the old one.
- "Change the password" also gives one to a key without. The key is then written in the present form of OpenSSH, for
  you alone to read.
- A backup is the file with the secret part, locked with its password. A key without a password is not saved that way.
  A backup or a public part never replaces a file with a secret key, one that cannot be read, or one in `~/.ssh`,
  in GnuPG's folder or below them. That holds for GPG keys too: choose another name. A backup is proposed under a
  name that the folder does not have, such as `NAME-secret-2.asc`.
- "Take it out of ssh-agent" asks first when no file here has the secret part, as the agent may then have the last
  copy.
- A key that is in `~/.ssh` or a folder below it is here already, and "Take in" says under which name instead of
  making a copy. A file from elsewhere is copied into `~/.ssh`, under the name that is told before, and stays where
  it was.
- "Take in" and "Make an SSH key..." show the name that the key's file would get, which can be changed, and the
  folder: `~/.ssh` or one below it. Up to eight folders are offered, those with keys first. A name that is in use, or
  that OpenSSH or a public part needs, is refused, such as `config`, `known_hosts.old` or `NAME-cert`. No key, public
  part or backup goes where an `Include` of `~/.ssh/config` or of the computer's settings would read it, as `ssh`
  would then not start. When those cannot be read, or are over 1 MB, no folder below `~/.ssh` takes a key. When `ssh`
  would not find the key by itself, the line that `~/.ssh/config` needs is shown. The step answers nothing for its
  first half second.
- "Take in an SSH key from a file..." shows which key is in the file, read in a sandbox, and then asks for its
  password. When it has none, the window offers to give it one.
- "Give it to ssh-agent" is there when the session has one. The agent of gpg asks for a password of its own, and keeps
  the key until its line in `~/.gnupg/sshcontrol` is taken away.
- Deleting also takes the key out of ssh-agent, unless another file has the same key. The window says when the agent
  still has it, or when that cannot be told. An agent that is locked (`ssh-add -x`) says that it has no keys, so unlock
  it first: a key that it had is there again afterwards. When the file is a link, only the link goes.
- Which key a file has is read from that file, not from the public file beside it. One of the old form with a password
  does not say it: it stands in the list by its file name, and its public file by itself, until it gets a new password.
- A file with more in it than one key is shown, and its password is not changed here, nor is it saved or deleted.
- The window says when a key is weak (DSA, or RSA with fewer than 2048 bits), has no password, can be read by others
  here, or has the public file of another key beside it. Security keys and certificates are shown and not changed.

### The first login with a key

You need the address of the other computer, the name of your account there and its password. SSH has to be on there;
in MGEM that is "Remote login" in `mgem-ssh`.

1. Open Keys in the Desk menu. Without a key of your own, choose "Make an SSH key...", type a name such as
   "Anna on laptop", keep the name of the file, and choose a password for the key. If you have a key in a file, from
   another computer or a backup, choose "Take in an SSH key from a file..." and "Take in" instead.
2. Choose the key in the list, press "What to do...", choose "Put on a computer..." and press "Go on...".
3. Choose "Another computer...", and type the address, such as `192.168.1.30`, and the account.
4. The first time, the fingerprint of the other computer is shown, to be compared with the right one. For that you need
   a terminal on the other computer itself: `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` prints it there. If
   somebody else looks after the computer, ask them for it. Press "They are the same" if they are.
5. Type the password of the account there, and then that of the key. Each window says which one it wants.
6. When it says that the computer lets you in, press "Use for this computer...", give it a short name such as `box`,
   and press "Save". The first time, agree to the line in `~/.ssh/config`.
7. In a terminal, `ssh box` logs you in. It asks for the password of the key, not for that of the account.

Nothing goes to the network before you press the button for it. "Put on a computer..." reaches that computer. "Look for
a GPG key at a server..." and "Send to a key server" ask `keys.openpgp.org`, and the window names it. What is sent can
be read by everyone and cannot be taken back. That server shows a key by its address only after you have confirmed the
address on its page. For another server, set `keyServer` in `settings.json`, such as `"hkps://keyserver.ubuntu.com"`.

The session tells you when a key of yours is to be renewed, from a month before it ends and at most once a
day. It leaves out a key whose first part you keep elsewhere, as that cannot be renewed here. "Reminder" in
the window switches that off.

Of your settings of gpg, in `gpg.conf` or the file that gpg reads in its place, only the lines count that say
where the keys are: `keyring`, `primary-keyring`, `no-default-keyring` and `trustdb-name`. The settings of
`gpg-agent` and `dirmngr` count as they are.

The window needs GnuPG 2.4, the programs of OpenSSH and `pinentry-qt`, which come with the package. `pinentry-gnome3` shows nothing
outside GNOME, so the session sets `PINENTRY_BINARY` to the other, unless you have set it. A
`pinentry-program` in your `gpg-agent.conf` still counts before that.

## Locking the screen

Super+Escape, the Desk menu, `mgem-lock` and `loginctl lock-session` lock the screen. It is
also locked before the computer sleeps and after 15 minutes without use; Power in the
Control Panel changes both. It shows your name and your picture from Users. Your password opens it, checked by the system through `/etc/pam.d/mgem-lock`.

When it locks by itself the screen is black until the lock screen is there, also if you are back
before that. If the lock fails it stays black, says so and tries again. It says too how to get in
from a text console, Ctrl+Alt+F3.

With a fingerprint reader, the Control Panel has Fingers under Security: click a finger to add it. A
stored finger then opens the screen too, if the system's sign-in takes fingers; the page says
when it does not. The password always works.

If the lock screen crashes, the session stays hidden and a new one appears within a second or
two. If it does not, press Super+Escape. If that does not help either, press Ctrl+Alt+F3, log
in there and run `pkill -KILL -f apps/lock.qml`: a new lock screen starts.

## A login screen

The package `mgem-greeter` has a login screen that looks like the lock screen. Installing it
changes nothing. `mgem-greeter try` shows it in a window, where nobody can log in. `sudo
mgem-greeter on` puts it in the place of the one you have, from the next start of the computer on,
and `sudo mgem-greeter off` goes back, or to another that is installed when the earlier one cannot
be switched on. `mgem-greeter` alone tells which one is in use.

It lists people by their full names and their pictures, which are in Users. Someone without a full name, or whose full
name is a single word that looks like a login name on this computer, is not in the list: choose
"Someone else..." and type the username, for which no picture is shown. Someone whose shell is not in `/etc/shells` cannot log
in here; `mgem-greeter on` names them and the line to add. Login names are never shown. Escape or
a click on the name, or on the arrow beside it, goes back to the list. Below are the desktops that are installed for
Wayland, and Suspend, Restart and Shut down.

The login screen has the colours, light or dark, of whoever logged in last, and those of another
person when that one is chosen in the list. They are the colours of that person's last MGEM session,
which hands over each change at once. "My colours at the login screen" in the Control Panel, under
Appearance, is on from the start. Off takes the colours away from there. Without them, and under
"Someone else...", whatever is typed, the login screen is green and light. After an update from a
version without this, and for a new account, they are there from the first login on. AccountsService
keeps them, and every account on the computer can read them. They are the colours alone, without the
wallpaper or the font. While `settings.json` has a mistake in it that concerns them, what was handed
over before stays. An account from a server that has handed its colours over is from then on among
those that AccountsService lists, and other login screens can show it.

A password that is wrong, an account that is locked and one that does not exist are told in the
same words after four seconds. A check that takes longer than six can be given up with Cancel, and
ends by itself after thirty. The next one can begin when the computer has done with it, which the
window says. An expired password cannot be changed here; log in at a text console, Ctrl+Alt+F3, to
do that. The keyboard is the one of the system, which `localectl` shows.

If the window crashes, another comes. If the login screen cannot be shown at all, there is a text
login in its place. `sudo mgem-greeter off` can be typed there, and `journalctl -b -t mgem-greeter`
says what went wrong. It is the login service greetd that checks the password and starts the
session; its own settings in `/etc/greetd` are not used. GNOME's lock screen needs GDM, so GNOME
cannot lock under this login screen.

## Suspend, restart and shut down

The last part of the Desk menu has the ways of leaving: Lock screen, Suspend, Log out, Restart and
Shut down. What the system says cannot be done on this computer is left out.

Suspend does it at once. The screen is locked first, unless Lock at sleep is off under Power.

Restart and Shut down ask first, then end the session as Log out does, so that programs get their
time to save, and the computer goes down some seconds later. Where the system asks for a password,
it is asked before anything is closed. After your answer there is no Cancel in MGEM: `shutdown -c`
in a text console or over SSH still stops it within those 5 seconds, but the session is over.

Your own other sessions, such as one over SSH, end too; the question names them.

When someone else is logged in, a program such as an update holds off a shutdown, or the system does
not allow it, a window says so and nothing is closed. `loginctl` shows who. End a program that holds
it off, which the window names with its process number. `systemctl reboot -i` or `systemctl poweroff
-i` in a terminal goes past both and asks for an administrator's password. When the system does not
answer within 5 seconds, a window says that too.

The three have no keys from the start. The Shortcuts window can give them some; Restart and Shut
down ask by a key too.

## Reloading MGEM

Reload MGEM in the Desk menu, or `mgem reload` in a terminal, starts the menu bar, the desktop
and the applets again, without logging out. Use it after an update of MGEM, or when the menu bar
hangs or is gone; the terminal, Super+Return, still opens then. The bar is away for about half a
second. Windows stay, and so do the modes and Stay awake. An open menu, a small window of the menu
bar's own and messages that were not read yet are gone, and the times until the screen gets
dark and is locked begin again. A program that asks for a password in that half second is refused.

It does not reload while a password is asked for, a change of the screens waits for an answer, the
desktop copies files or lets a drive go, or the screen is locked, and says so. Copies of a file window
go on. Hyprland's settings are read again too, but Hyprland itself and `mgem-frame` are changed by an
update only at the next login.

A menu bar that does not answer within three seconds is replaced, whatever it was doing, unless
it was copying files. A password that it asked for is then refused. `mgem reload --now` breaks such
a copy off and takes away what was copied in part. If the new one hangs as well, as with an applet
that is broken, it starts without applets and says so; the next reload tries them again. If no menu
bar comes back within ten seconds the screen is locked, since nothing else would lock it any more,
and a line at the top of the screen tells of it. So does `journalctl -t mgem-reload`.

## When settings are messed up

Super+Ctrl+Shift+Backspace puts back usual settings, whatever has become of the colours, the menu
bar or the other keys. It opens a small window, which About in the Control Panel has too, under
"Put back usual settings...". Choose the parts and press Put back. "Take that back" brings your own
settings again. The window has MGEM's usual look, so that it can be read whatever yours has become. Only
light or dark mode is as you have it.

`mgem reset` does the same in a terminal. It needs no session, so it also works on a text console:
press Ctrl+Alt+F3 and log in there.

| Command                    | What it does                                                    |
|----------------------------|-----------------------------------------------------------------|
| `mgem reset look`          | Theme, colours, fonts, wallpaper, and the prompt in terminals   |
| `mgem reset windows`       | Gaps, title bars, frames, sizes, and the windows in Strip       |
| `mgem reset depth`         | Shadows, dimming, and the gap around windows                    |
| `mgem reset shortcuts`     | The keys of the desktop, and your own                           |
| `mgem reset screens`       | Resolution, scale and place, and which screens are on           |
| `mgem reset bar`           | What the menu bar shows, and its font                           |
| `mgem reset keyboard`      | Layouts and keys, mouse and touchpad                            |
| `mgem reset all`           | These, all other settings, and your own `hyprland.lua`          |
| `mgem reset --list`        | Tells which parts are not as usual, and what `--undo` would do  |
| `mgem reset --undo`        | Puts back what the last one moved away; a second time undoes that |

Several parts can be named at once. It says what it will do and asks, unless `--yes` is given.
Nothing is deleted: the files go to a folder with the date in `~/.local/state/mgem/reset`, and stay
there. If it is cut off, by a power cut for instance, `--list` says so, and `--undo` or the next
reset first puts that right. A copy that is like nothing else and may not be whole stays in that
folder as `copy-1-settings.json` or the like, and you are told. Where a file of settings is a link,
into a folder of dotfiles for instance, the link is moved and what it points to is not touched. If
all of `~/.config/mgem` is a link, only `all` can be put back. Documents, networks, keys, users and
the firewall are never touched.

If MGEM ends by a fault twice in a row, each time within a minute of its start, the next login has
the usual settings, no applets and not your own `hyprland.lua`. A window says so, shows what went
wrong, and puts back usual settings if you want that. Your settings stay as they are and are tried
again at the login after that. Logging out, switching off and a power cut are no faults, and two
that lie more than ten minutes apart do not count.

Some things cannot be set so that they shut you out. A theme whose ink cannot be told from its paper
gets black or white ink. If none of the chosen keyboard layouts has Latin letters, one that has is
added, so that a password can be typed at the lock screen. The last screen stays on, whatever switches
it off. A crash leads back to the login screen.

### Mistakes in your own settings of Hyprland

When Hyprland cannot take something in `~/.config/mgem/hyprland.lua`, or in a file that it
reads, a notice says which file, which line and what is wrong, and how many more mistakes there
are. "Open the file" opens it in MGEM's editor. Save it without the mistake and the notice goes by
itself. It stays until then; put away, it is back the next time Hyprland reads its settings, as
after `hyprctl reload`. A mistake that is in one of MGEM's files is called that.

Should the menu bar and the desktop not come up at all, because they end each time they
start, Hyprland itself says the first mistake for a minute, and its keys still open a terminal.

Hyprland's own bar with the mistakes is switched off, as it says the same over the top of the
screen. `hl.config({ debug = { suppress_errors = false } })` in your file brings it back.

## When a password is asked for

What changes the whole computer needs a password, and the system decides which (polkit). MGEM
shows the question over everything else, with what is to be done and the system's name for
it. What is to be done is never cut: where it is too long for the screen, a line says that there is more,
and Page Down, the arrow keys and the wheel scroll it. What nobody could read, more than 20,000 letters, is
refused. Escape refuses. If "Somebody else" is there, another account can give its password.
Where the system takes fingers (`with-fingerprint` of `authselect`), a stored finger does as
well, at any time while the question is shown. Locking the screen refuses what is asked.
`mgem-polkit-agent`, from the package `mgem-helpers`, passes on what is typed to polkit and keeps
nothing. Without it MGEM says at login that it cannot ask, and what needs an administrator is
refused; `sudo` in a terminal still works.

The system can remember a password for some minutes, for the program that asked. MGEM's windows for
the firewall, the region and time, and VPNs therefore have each change made by a program of its own,
`mgem-change`, which takes nothing more once it has started and ends with the change. So the next
change asks again, and a program that writes to one of MGEM's windows gets nothing done with the
password that you gave for this one. Once `mgem-change` runs, your other programs cannot read its
memory either.

It is no protection from a program that runs as you and means harm. Such a program can draw a window
that looks like MGEM's, or change one of MGEM's windows while it runs, and so also the `mgem-change`
that the window is about to start. It can also set `DBUS_SYSTEM_BUS_ADDRESS` for your session and so
put itself between MGEM and the system. So give a password only for what you have just asked for
yourself, and read what the question says.

## Passwords that programs keep

Programs keep passwords in the store of the computer, GNOME Keyring or Plasma's KDE Wallet. It
opens with the password that you log in with. KDE Wallet needs the package `pam-kwallet` for
that. A login by a finger gives no password, so the store stays shut until you type its
password, which it asks for when a program first needs it.

A program from Flatpak that goes on without a window and starts at login, such
as Pika Backup with its schedule, asks the desktop for leave to do so. The first
time nothing is asked of you: the leave is given and noted.
"Permissions", in the Control Panel under Security, lists that too. With Refuse
the program is ended when it runs without a window, and nothing else ends one. It
may still be started at login, until it is switched off. Allow gives the leave
again, as On under "Start at login" does. With "Ask each time" a window asks at
its next request; "Don't allow" there stops that request, not a program that runs.

## A terminal of its own

`mgem-terminal` is MGEM's terminal, built on [libghostty-vt](https://github.com/ghostty-org/ghostty).
It has a package of its own. It takes the look and the terminal's font and size from the settings,
also while it is open, and keeps 100,000 lines.

```sh
mgem-terminal                                   # your shell, in this folder
mgem-terminal --working-directory /tmp -- ls -l # a program; -e does the same as --
mgem-terminal --title Notes --app-id notes vim  # a title that stays, and a name for window rules
mgem-terminal --hold make                       # the window stays when the program has ended
```

| Keys and mouse              | What they do                                             |
|-----------------------------|----------------------------------------------------------|
| Ctrl+Shift+C                | Copy what is selected                                    |
| Ctrl+Shift+V                | Paste                                                    |
| Shift+Insert, middle button | Paste what the mouse selected last                       |
| Ctrl+Shift+A                | Select everything                                        |
| Shift+PgUp, Shift+PgDown    | Go through what went out of view                         |
| Ctrl+Shift+N                | Open another window                                      |
| Ctrl+Shift+W                | Close the window                                         |
| Drag, double, triple click  | Select text, words and lines, further when held outside  |
| Shift and the mouse         | Select while a program such as vim or htop has the mouse |

A text that could run commands by itself is asked about before it is pasted, and so is closing the
window while a program runs. A program that rings the bell is not heard and not shown: MGEM gives its own
windows the keyboard when they ask for attention, and a program could take it that way.

While `ssh` is the program in front, the title of the window has a mark in the accent colour before
it, `ssh: box`, also where the other computer has no prompt of MGEM's. It names what was typed as the
destination, without the account, and only says `ssh` where that cannot be told. `sftp` and
`mosh-client` are marked in the same way; for `mosh` with a command or with options that take a
separate value only `ssh` is said. The mark is read from this computer's process list, so nothing that
the other computer prints makes, changes or hides it. There is no mark for `ssh` started inside a
toolbox, which cannot be seen from outside for certain, for `ssh` run by a script or another program,
or where a window in Strip or Grid has no title bar or stands in a stack. "SSH in title" on the page
Terminal prompt of the Control Panel switches it off.

It needs a graphics driver with OpenGL, and ends with an error without one.

`packaging/build-terminal-rpm.sh` builds the package on Fedora 45. The library and the Zig that
compiles it are fetched first, each with its checksum; the build itself needs no network. With
`--source` it makes a source package for Copr. Without a package:

```sh
terminal/library/fetch.sh fetched
terminal/library/build.sh fetched library
cmake -G Ninja -S terminal -B build -DCMAKE_PREFIX_PATH=$PWD/library && ninja -C build
```

`ctest --test-dir build` tests the part that needs no window, and
`terminal/tests/session.sh build/item-test` the window, inside a session.

For looking for faults with memory, configure a second build with `-DCHECKED=ON`: it has the address
and undefined behaviour sanitizers. With `CXX=clang++` it also makes `fuzz`, which gives the terminal
random output; `ctest` runs it for 20 seconds, and `build/fuzz` until it is stopped.

## Beside another Hyprland

MGEM runs a Hyprland of its own, from the package `mgem-hyprland` in
[mgem-packages](https://github.com/YardQuit/mgem-packages). It is in
`/usr/lib64/mgem/hyprland` with its libraries, and puts nothing on the login screen but
MGEM. You can install Hyprland from elsewhere too, in any version, with its own entry on
the login screen. Neither changes the other, and each is updated and removed by itself.

In an MGEM session `hyprctl` is the one that belongs to it, also in a terminal. In a login by SSH
it has to be called by its whole name, `/usr/lib64/mgem/hyprland/bin/hyprctl`. Your
`~/.config/hypr/hyprland.lua` or `hyprland.conf` is for the other Hyprland alone; settings for
MGEM's go in `~/.config/mgem/hyprland.lua`.

An MGEM from before this took the place of any other Hyprland. An update removes that
Hyprland with its two entries on the login screen, and its libraries, dialogs and portal.
Those from elsewhere stay. Log out and in again after this one update, made with `dnf` in
a running MGEM: until then the session does not find its `hyprctl`. The screen is locked as
usual, but the computer does not go to sleep by itself, and `mgem reload` refuses.

## License

Copyright (C) 2026 Michael A Jones.

MGEM is free software under the [GNU General Public License](LICENSE), version 3
or any later version. It comes with absolutely no warranty.

MGEM is inspired by GEM and contains none of its code or artwork. It is not connected
with Digital Research, Atari or their successors.
