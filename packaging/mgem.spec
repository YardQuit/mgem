# Built by packaging/build-rpm.sh, which sets snapshot for a build between
# releases, and the number, commit and date of what is built.
%global release_version 0.0.1
Name:           mgem
Version:        %{release_version}%{?snapshot}
Release:        1%{?dist}
Summary:        Desktop for Hyprland with the character of GEM
License:        GPL-3.0-or-later
Source0:        mgem.tar.gz
BuildArch:      noarch

Requires:       bubblewrap
Requires:       cascadia-mono-nf-fonts
Requires:       dbus-tools
Requires:       gdk-pixbuf2
Requires:       glib2
Requires:       glycin-libs
Requires:       glycin-loaders
Requires:       gnupg2 >= 2.4
Requires:       gsettings-desktop-schemas
Requires:       gvfs
# Its folder holds the icons that Adwaita lacks.
Requires:       hicolor-icon-theme
Requires:       iproute
Requires:       libseccomp
# What Super+Return opens, and what programs without a window run in.
Requires:       (mgem-terminal or kitty)
# Asks for the passwords that polkit wants; without it all that needs an administrator is refused.
# It also pairs with Bluetooth devices, takes the notices of programs, lists what starts at login,
# draws the prompt in terminals and puts back usual settings. Of the same commit.
Requires:       mgem-helpers >= 0.1%{?snapshot}
# A Hyprland in a folder of its own, beside any other. bin/mgem-session names the folder.
Requires:       mgem-hyprland >= 0.57
# ssh-keygen and ssh-add, for one's own keys and those that may log in.
Requires:       openssh-clients
Requires:       openssl
Requires:       pam
Requires:       pango
# Names the graphics card in About.
Requires:       pciutils
# Asks for the passwords of keys in a window. That of pinentry-gnome3 is shown by GNOME Shell alone.
Requires:       pinentry-qt
Requires:       polkit
Requires:       poppler-glib
Requires:       python3-cairo
Requires:       python3-gobject
Requires:       qpdf
Requires:       qt6-qtsvg
Requires:       qt6-qtwayland
Requires:       quickshell >= 0.3.2
Requires:       shadow-utils
Requires:       systemd
Requires:       tzdata
Requires:       udisks2
Requires:       util-linux
Requires:       wl-clipboard
Requires:       xdg-desktop-portal-gtk
# Starts the terminal that is chosen, for GIO too.
Requires:       xdg-terminal-exec
Requires:       xkeyboard-config
# hyprland/mgem.lua sets what this plugin of the same commit knows.
Conflicts:      mgem-frame < 0.1%{?snapshot}
# Two stores for passwords would both answer for org.freedesktop.secrets, so
# Plasma's is left to do it where it is installed.
Recommends:     (gnome-keyring or kf6-kwallet)
Recommends:     accountsservice
Recommends:     bash-completion
Recommends:     bluez
Recommends:     brightnessctl
Recommends:     firewalld
Recommends:     (fprintd and fprintd-pam)
Recommends:     NetworkManager
Recommends:     NetworkManager-openvpn
# Languages and formats other than English in the Control Panel.
Recommends:     glibc-all-langpacks
Recommends:     gliff
# Unlocks the store for passwords at login.
Recommends:     (gnome-keyring-pam if gnome-keyring)
Recommends:     (pam-kwallet if kf6-kwallet)
Recommends:     homeport
Recommends:     mgem-frame
Recommends:     mgem-terminal
Recommends:     kf6-syntax-highlighting
Recommends:     openssh-server
# Sound for the programs that speak to PulseAudio.
Recommends:     pipewire-pulseaudio
# The clipboard and the size of the screen in a virtual machine.
Recommends:     spice-vdagent
Recommends:     (tuned-ppd or power-profiles-daemon)
Recommends:     tailscale
Recommends:     tailscale-applet
Recommends:     upower
Recommends:     wireplumber
# Programs that know X11 only.
Recommends:     xorg-x11-server-Xwayland

%description
MGEM (Modern Graphics Environment Manager) is a desktop for Hyprland that takes
its character from GEM, the desktop of the Atari ST. Windows float, stand in a
strip or share the screen. It has a menu bar, a desktop with icons, a file
window, a Control Panel, and small programs for text, pictures, PDF files, keys,
users, drives and networks.

%package -n mgem-greeter
Summary:        A login screen for MGEM
Requires:       mgem = %{version}-%{release}
# Asks PAM and starts the session.
Requires:       greetd
Requires:       (greetd-selinux if selinux-policy-targeted)
Requires:       glibc-common
Requires:       systemd
Requires:       util-linux

%description -n mgem-greeter
The window of MGEM's lock screen as the login screen of the computer. It starts any desktop for
Wayland. Installing it changes nothing: "sudo mgem-greeter on" puts it in the place of the login
screen in use from the next start on, and "sudo mgem-greeter off" goes back.

%prep
%autosetup -c

%build

%install
install -d %{buildroot}%{_datadir}/mgem/qml
cp -r qml/Mgem %{buildroot}%{_datadir}/mgem/qml/
install -Dpm 0644 -t %{buildroot}%{_datadir}/mgem/hypr hyprland/*.lua
install -Dpm 0644 -t %{buildroot}%{_sysconfdir}/pam.d packaging/pam/*
install -Dpm 0644 -t %{buildroot}%{_datadir}/polkit-1/actions packaging/polkit/*.policy
install -Dpm 0755 -t %{buildroot}%{_libexecdir} libexec/mgem-service libexec/mgem-login-programs
install -Dpm 0644 -t %{buildroot}%{_datadir}/applications applications/*.desktop applications/mgem-mimeapps.list
install -Dpm 0644 -t %{buildroot}%{_datadir}/icons/hicolor/scalable/apps applications/icons/*.svg
install -Dpm 0644 session/mgem.desktop %{buildroot}%{_datadir}/wayland-sessions/mgem.desktop
install -Dpm 0644 session/mgem-portals.conf %{buildroot}%{_datadir}/xdg-desktop-portal/mgem-portals.conf
install -Dpm 0644 -t %{buildroot}%{_datadir}/xdg-terminal-exec session/mgem-xdg-terminals.list
# AccountsService reads only what is a link to that folder, and when it starts.
install -Dpm 0644 -t %{buildroot}%{_datadir}/dbus-1/interfaces session/org.mgem.LoginScreen.xml
install -d %{buildroot}%{_datadir}/accountsservice/interfaces
ln -s ../../dbus-1/interfaces/org.mgem.LoginScreen.xml %{buildroot}%{_datadir}/accountsservice/interfaces/
install -Dpm 0644 -t %{buildroot}%{_prefix}/lib/systemd/user session/mgem-session.target session/mgem-login-programs.*
install -Dpm 0755 -t %{buildroot}%{_bindir} bin/mgem bin/mgem-*
# bash-completion loads the file that has the name of the command.
install -Dpm 0644 -t %{buildroot}%{bash_completions_dir} completions/mgem
for name in mgem-control mgem-greeter mgem-lock mgem-open-terminal mgem-reload mgem-terminal; do
    ln -s mgem %{buildroot}%{bash_completions_dir}/$name
done
install -Dpm 0644 -t %{buildroot}%{_datadir}/mgem/apps apps/*.qml
install -Dpm 0644 -t %{buildroot}%{_datadir}/mgem/themes themes/*.json
install -Dpm 0755 -t %{buildroot}%{_datadir}/mgem/greeter greeter/start greeter/window
install -Dpm 0644 -t %{buildroot}%{_datadir}/mgem/greeter greeter/greeter.lua greeter/greetd.toml greeter/home.tmpfiles
install -Dpm 0644 -t %{buildroot}%{_prefix}/lib/systemd/system greeter/mgem-greeter.service
install -Dpm 0644 greeter/mgem-greeter.pam %{buildroot}%{_prefix}/lib/pam.d/mgem-greeter
# What About and --version read.
printf '%%s\n' '# Written by packaging/mgem.spec.' 'version=%{release_version}' 'build=%{?build_number}' \
    'commit=%{?build_commit}' 'date=%{?build_date}' > %{buildroot}%{_datadir}/mgem/release

# No preset and no restart: only its command switches it on, and a login screen must not end under somebody's session.
%preun -n mgem-greeter
if [ "$1" = 0 ]; then
    %{_bindir}/mgem-greeter off > /dev/null || :
fi

%files -n mgem-greeter
%license LICENSE
%{_bindir}/mgem-greeter
%{_datadir}/mgem/apps/greeter.qml
%{_datadir}/mgem/greeter/
%{_datadir}/mgem/qml/Mgem/Login/
%{_prefix}/lib/systemd/system/mgem-greeter.service
%{_prefix}/lib/pam.d/mgem-greeter

%files
%license LICENSE
%exclude %{_datadir}/mgem/apps/greeter.qml
%exclude %{_datadir}/mgem/greeter
%exclude %{_datadir}/mgem/qml/Mgem/Login
%doc README.md
%{_bindir}/mgem
%{_bindir}/mgem-bluetooth
%{_bindir}/mgem-control
%{_bindir}/mgem-drives
%{_bindir}/mgem-files
%{_bindir}/mgem-firewall
%{_bindir}/mgem-keys
%{_bindir}/mgem-layout
%{_bindir}/mgem-lock
%{_bindir}/mgem-network
%{_bindir}/mgem-notices
%{_bindir}/mgem-open-terminal
%{_bindir}/mgem-pdf
%{_bindir}/mgem-picker
%{_bindir}/mgem-pictures
%{_bindir}/mgem-programs
%{_bindir}/mgem-reload
%{_bindir}/mgem-screenshot
%{_bindir}/mgem-session
%{_bindir}/mgem-shell
%{_bindir}/mgem-shortcuts
%{_bindir}/mgem-ssh
%{_bindir}/mgem-text
%{_bindir}/mgem-users
%{_bindir}/mgem-vpn
%config(noreplace) %{_sysconfdir}/pam.d/mgem-lock
%config(noreplace) %{_sysconfdir}/pam.d/mgem-lock-finger
%{_libexecdir}/mgem-login-programs
%{_libexecdir}/mgem-service
%{_datadir}/polkit-1/actions/org.mgem.service.policy
%{bash_completions_dir}/mgem
%{bash_completions_dir}/mgem-*
%{_datadir}/applications/mgem-*.desktop
%{_datadir}/applications/mgem-mimeapps.list
%{_datadir}/icons/hicolor/scalable/apps/mgem-*.svg
%{_datadir}/mgem/
%{_datadir}/wayland-sessions/mgem.desktop
%{_datadir}/xdg-desktop-portal/mgem-portals.conf
%{_datadir}/xdg-terminal-exec/mgem-xdg-terminals.list
%{_datadir}/dbus-1/interfaces/org.mgem.LoginScreen.xml
# The package accountsservice has these folders too, where it is installed.
%dir %{_datadir}/accountsservice
%dir %{_datadir}/accountsservice/interfaces
%{_datadir}/accountsservice/interfaces/org.mgem.LoginScreen.xml
%{_prefix}/lib/systemd/user/mgem-session.target
%{_prefix}/lib/systemd/user/mgem-login-programs.service
