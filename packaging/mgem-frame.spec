# Built by packaging/build-frame-rpm.sh, which sets snapshot for a build between releases.
#
# The plugin reads Hyprland's memory by the layout of the headers it is built with, so the
# package asks for exactly that Hyprland. With another one it refuses to load.
%global hyprland %(rpm -q --qf '%%{VERSION}-%%{RELEASE}' hyprland-devel)
%global debug_package %{nil}
# As Hyprland itself is built, for the sake of its plugins.
%global _lto_cflags %{nil}

Name:           mgem-frame
Version:        0.1%{?snapshot}
Release:        1%{?dist}
Summary:        MGEM's window frame on other programs, a plugin for Hyprland
License:        GPL-3.0-or-later AND BSD-3-Clause
Source0:        mgem-frame.tar.gz

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  glslang-devel
BuildRequires:  hyprland-devel
BuildRequires:  libeis-devel
BuildRequires:  lua-devel
BuildRequires:  ninja-build
BuildRequires:  pango-devel
Requires:       hyprland%{?_isa} = %{hyprland}

%description
Puts the title, the close and full boxes and the sizer of MGEM on the windows of
other programs that leave their frame to the desktop.

%prep
%autosetup -c

%build
%cmake -G Ninja -S frame
%cmake_build

%check
%ctest

%install
%cmake_install

%files
%license LICENSE frame/LICENSE.hyprbars
%dir %{_libdir}/mgem
%{_libdir}/mgem/mgem-frame.so
