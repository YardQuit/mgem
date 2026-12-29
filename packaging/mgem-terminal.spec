# Built by packaging/build-terminal-rpm.sh, which sets snapshot for a build between releases.
#
# The library is not in Fedora, and Fedora's Zig is older than the one it asks for. Both are sources
# here, with their checksums in terminal/library/pin, which the build checks. It needs no network.
Name:           mgem-terminal
Version:        0.1%{?snapshot}
Release:        1%{?dist}
Summary:        MGEM's terminal
# The library is MIT, as are most parts it is made of. Highway is BSD, and uucode has Unicode's data.
License:        GPL-3.0-or-later AND MIT AND BSD-3-Clause AND Unicode-3.0
Source0:        mgem-terminal.tar.gz
Source1:        https://release.files.ghostty.org/libghostty-vt/1.1.0/libghostty-vt-1.1.0.tar.gz
Source2:        https://release.files.ghostty.org/libghostty-vt/1.1.0/libghostty-vt-1.1.0-deps.tar.gz
Source3:        https://ziglang.org/download/0.17.1/zig-x86_64-linux-0.17.1.tar.xz
Source4:        https://ziglang.org/download/0.17.1/zig-aarch64-linux-0.17.1.tar.xz
ExclusiveArch:  x86_64 aarch64

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  git-core
BuildRequires:  ninja-build
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtdeclarative-devel
BuildRequires:  qt6-qtshadertools
Requires:       cascadia-mono-nf-fonts
Requires:       mgem
Requires:       quickshell >= 0.3.2
Provides:       bundled(libghostty-vt) = 1.1.0

%description
A terminal with the windows, colours and settings of MGEM. libghostty-vt, from
the terminal Ghostty, keeps its screen and reads what programs print.

%prep
%autosetup -c

%build
terminal/library/build.sh %{_sourcedir} "$PWD/library"
%cmake -G Ninja -S terminal -DCMAKE_PREFIX_PATH="$PWD/library"
%cmake_build

%check
%ctest

%install
%cmake_install
cp -r library/licenses licenses

%files
%license LICENSE licenses
%{_bindir}/mgem-terminal
%{_datadir}/applications/mgem-terminal.desktop
%{_datadir}/mgem-terminal/
%{_libdir}/qt6/qml/Mgem/
