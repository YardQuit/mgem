# Built by packaging/build-helpers-rpm.sh, which sets snapshot for a build between releases.
#
# The programs use Go's own library and nothing else, so the build needs no network and no
# module from anywhere. One that did would have to be vendored into the source.
# gdb writes its index of the debug data in another order each time, which changes the program's
# checksum of that file and so the program itself.
%undefine _include_gdb_index
%global _debugsource_template %{nil}

Name:           mgem-helpers
Version:        0.1%{?snapshot}
Release:        1%{?dist}
Summary:        The programs behind MGEM's windows
# Go's library, which is linked into each program, is BSD.
License:        GPL-3.0-or-later AND BSD-3-Clause
Source0:        mgem-helpers.tar.gz
ExclusiveArch:  x86_64 aarch64

BuildRequires:  golang >= 1.25
# For the tests. Those of what starts at login also need systemd, and are skipped without it.
BuildRequires:  dbus-daemon
BuildRequires:  git-core

# The programs whose names end in -portal answer the desktop portal, which from 1.20 writes the autostart files itself.
Requires:       xdg-desktop-portal >= 1.20
Requires:       mgem-prompt%{?_isa} = %{version}-%{release}

%description
The programs that MGEM's windows start to speak with the system. mgem-pair pairs with a
Bluetooth device, mgem-keep-notices takes the notices of programs, mgem-keep-picture saves
pictures and recordings of the screen, mgem-screenshot-portal has them taken for other programs,
mgem-background-portal lets programs go on without a window, mgem-files-portal has files chosen for them,
mgem-share-portal lets them share the screen, mgem-access-portal asks whether a program may do something,
mgem-permissions shows and changes what was answered, mgem-autostart says which programs start at login and
switches them off and on,
mgem-polkit-agent asks for a password or a finger when polkit wants one, mgem-greeter-login
logs a person in for the login screen, mgem-password changes one's own password by the
system's passwd, mgem-change makes one change through the services of the system, mgem-faces
checks the pictures of accounts, mgem-put-key puts an SSH key on another computer and tries
the login, or takes the prompt there, and mgem-reset puts back the usual settings of MGEM,
also without a session.

# A package of its own, so that it can be had without MGEM.
%package -n homeport
Summary:        Lists the drives of a computer and where they are mounted
Requires:       udisks2

%description -n homeport
homeport shows the drives of a computer, what is on them and the places they are mounted,
as text or as JSON for other programs. It only reads.

# Another: the prompt is for computers without MGEM too.
%package -n mgem-prompt
Summary:        A prompt for Bash that tells what is out of the ordinary
Requires:       bash >= 5.1
Recommends:     git-core
# Only "mgem-prompt send" needs it.
Recommends:     openssh-clients
# The files were in that package before.
Conflicts:      mgem-helpers < %{version}-%{release}

%description -n mgem-prompt
mgem-prompt draws the prompt of Bash, which every interactive shell then has unless it sets one
of its own: the folder, what git says of it, how long a command took, and tags for a shell on
another computer, in a container or with sudo open. "mgem-prompt send COMPUTER" puts it on
another computer over SSH, for one account.

%prep
%autosetup -c

%build
helpers/build.sh "$PWD/built"

%check
cd helpers
CGO_ENABLED=0 GOTOOLCHAIN=local GOPROXY=off GOFLAGS=-mod=readonly go test ./...

%install
install -Dpm 0755 -t %{buildroot}%{_libexecdir} built/mgem-*
# For a computer with the other processor, and so nothing to be run, stripped or looked into here.
chmod 0644 %{buildroot}%{_libexecdir}/mgem-prompt.*
mkdir -p %{buildroot}%{_bindir}
ln -s ../libexec/mgem-prompt %{buildroot}%{_bindir}/mgem-prompt
install -Dpm 0755 -t %{buildroot}%{_bindir} built/homeport
# MGEM's parts of the desktop portal, which D-Bus starts and session/mgem-portals.conf names.
install -Dpm 0644 -t %{buildroot}%{_datadir}/xdg-desktop-portal/portals helpers/cmd/*-portal/*.portal
install -Dpm 0644 -t %{buildroot}%{_datadir}/dbus-1/services helpers/cmd/*-portal/*.service
# What begins and ends the one for sharing together with Hyprland's portal, and the settings of that.
install -Dpm 0644 -t %{buildroot}%{_prefix}/lib/systemd/user helpers/cmd/mgem-share-portal/units/mgem-share-portal.service
install -Dpm 0644 -t %{buildroot}%{_prefix}/lib/systemd/user/mgem-portal.service.d helpers/cmd/mgem-share-portal/units/mgem-share.conf
install -Dpm 0644 -t %{buildroot}%{_datadir}/mgem/portal/hypr helpers/cmd/mgem-share-portal/units/xdph.conf
# After the other files there, which set the system's prompt.
install -Dpm 0644 helpers/cmd/mgem-prompt/mgem-prompt.sh %{buildroot}%{_sysconfdir}/profile.d/zz-mgem-prompt.sh

%files
%license LICENSE
%{_libexecdir}/mgem-access-portal
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.mgem.access.service
%{_datadir}/xdg-desktop-portal/portals/mgem-access.portal
%{_libexecdir}/mgem-autostart
%{_libexecdir}/mgem-background-portal
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.mgem.background.service
%{_datadir}/xdg-desktop-portal/portals/mgem-background.portal
%{_libexecdir}/mgem-faces
%{_libexecdir}/mgem-files-portal
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.mgem.files.service
%{_datadir}/xdg-desktop-portal/portals/mgem-files.portal
%{_libexecdir}/mgem-keep-notices
%{_libexecdir}/mgem-keep-picture
%{_libexecdir}/mgem-pair
%{_libexecdir}/mgem-permissions
%{_libexecdir}/mgem-screenshot-portal
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.mgem.screenshot.service
%{_datadir}/xdg-desktop-portal/portals/mgem-screenshot.portal
%{_libexecdir}/mgem-share-portal
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.mgem.share.service
%{_datadir}/xdg-desktop-portal/portals/mgem-share.portal
%{_prefix}/lib/systemd/user/mgem-share-portal.service
%dir %{_prefix}/lib/systemd/user/mgem-portal.service.d
%{_prefix}/lib/systemd/user/mgem-portal.service.d/mgem-share.conf
%dir %{_datadir}/mgem
%{_datadir}/mgem/portal
# Those that are not readable have a password in their memory, or an administrator's leave to change something. The
# kernel then keeps the person's other programs out of them.
%attr(0711, root, root) %{_libexecdir}/mgem-change
%attr(0711, root, root) %{_libexecdir}/mgem-polkit-agent
%attr(0711, root, root) %{_libexecdir}/mgem-greeter-login
%attr(0711, root, root) %{_libexecdir}/mgem-password
%{_libexecdir}/mgem-put-key
%{_libexecdir}/mgem-reset

%files -n mgem-prompt
%license LICENSE
%{_bindir}/mgem-prompt
%{_libexecdir}/mgem-prompt
%{_libexecdir}/mgem-prompt.*
# Not noreplace: it has to match the program.
%config %{_sysconfdir}/profile.d/zz-mgem-prompt.sh

%files -n homeport
%license LICENSE
%{_bindir}/homeport
