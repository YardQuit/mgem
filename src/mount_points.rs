// SPDX-License-Identifier: GPL-3.0-or-later

//! The places drives are mounted, and whether they are in use.
//!
//! A mount point holds an empty file `.no_mount`. While that file can be seen, nothing is mounted there.

use std::collections::{BTreeMap, HashSet};
use std::ffi::OsString;
use std::fs;
use std::os::unix::ffi::OsStringExt;
use std::path::{Path, PathBuf};

use serde::Serialize;

use crate::is_system;

/// Names of the marker file. The second is an older one that still counts.
pub const MARKERS: [&str; 2] = [".no_mount", "no_mount"];

/// Links to follow in one path before it is taken for a circle.
const MOST_LINKS: usize = 40;

/// A place a drive is mounted or meant to be.
#[derive(Debug, Eq, PartialEq, Serialize)]
pub struct MountPoint {
    /// The folder, as written in `/etc/fstab` if it is there.
    pub path: PathBuf,
    /// Whether a drive is there.
    pub state: State,
    /// It has a line in `/etc/fstab`.
    pub in_fstab: bool,
    /// The marker file is there. Not looked for while a drive is mounted over it.
    pub marker: bool,
}

/// Whether a drive is at its mount point.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum State {
    /// A drive is mounted there.
    Mounted,
    /// Nothing is mounted there, and nothing is expected at boot.
    Unused,
    /// `/etc/fstab` says a drive belongs there, and it is not.
    Missing,
}

/// List the mount points of this computer.
pub fn read() -> Vec<MountPoint> {
    let table = fs::read("/etc/fstab").unwrap_or_default();
    let mounted = fs::read("/proc/self/mountinfo").unwrap_or_default();
    list(&table, &mounted, Path::new("/mnt"))
}

/// List the mount points named in `fstab`, and those with a marker or a drive directly below `folder`.
///
/// Folders with something mounted on them are not opened: a network drive that has gone away would hold the program.
pub fn list(fstab: &[u8], mountinfo: &[u8], folder: &Path) -> Vec<MountPoint> {
    let mounted: HashSet<PathBuf> = lines(mountinfo).filter_map(|line| field(line, 4)).collect();
    let mut found = BTreeMap::new();
    for line in lines(fstab).filter(|line| !line.starts_with(b"#")) {
        let Some(path) = field(line, 1).filter(|path| path.is_absolute()) else {
            continue;
        };
        if is_system(&path) {
            continue;
        }
        let place = resolve(&path, &mounted);
        let state = if mounted.contains(&place) {
            State::Mounted
        } else {
            State::Missing
        };
        let marker = state != State::Mounted && has_marker(&place);
        found.insert(
            place,
            MountPoint {
                path,
                state,
                in_fstab: true,
                marker,
            },
        );
    }
    for entry in fs::read_dir(resolve(folder, &mounted)).into_iter().flatten().flatten() {
        let place = entry.path();
        if found.contains_key(&place) {
            continue;
        }
        let state = if mounted.contains(&place) {
            State::Mounted
        } else {
            State::Unused
        };
        let marker = state != State::Mounted && has_marker(&place);
        if state == State::Mounted || marker {
            found.insert(
                place.clone(),
                MountPoint {
                    path: place,
                    state,
                    in_fstab: false,
                    marker,
                },
            );
        }
    }
    found.into_values().collect()
}

fn has_marker(folder: &Path) -> bool {
    MARKERS
        .iter()
        .any(|name| fs::symlink_metadata(folder.join(name)).is_ok_and(|data| data.is_file()))
}

/// Follow the links in a path, without touching anything that is mounted.
fn resolve(path: &Path, mounted: &HashSet<PathBuf>) -> PathBuf {
    let mut links = 0;
    let mut done = PathBuf::from("/");
    let mut rest: Vec<OsString> = path.iter().rev().map(OsString::from).collect();
    while let Some(part) = rest.pop() {
        if part == "/" {
            done = PathBuf::from("/");
        } else if part == ".." {
            done.pop();
        } else {
            let next = done.join(&part);
            if !mounted.contains(&next)
                && links < MOST_LINKS
                && let Ok(target) = fs::read_link(&next)
            {
                links += 1;
                rest.extend(target.iter().rev().map(OsString::from));
            } else {
                done = next;
            }
        }
    }
    done
}

fn lines(text: &[u8]) -> impl Iterator<Item = &[u8]> {
    text.split(|byte| *byte == b'\n')
        .map(<[u8]>::trim_ascii)
        .filter(|line| !line.is_empty())
}

/// A field of a line, counted from 0, with codes such as `\040` for a space turned back.
fn field(line: &[u8], number: usize) -> Option<PathBuf> {
    let raw = line
        .split(u8::is_ascii_whitespace)
        .filter(|field| !field.is_empty())
        .nth(number)?;
    let mut text = Vec::with_capacity(raw.len());
    let mut at = 0;
    while at < raw.len() {
        let code = raw.get(at + 1..at + 4).filter(|_| raw[at] == b'\\');
        let byte = code.and_then(|code| u8::from_str_radix(std::str::from_utf8(code).ok()?, 8).ok());
        text.push(byte.unwrap_or(raw[at]));
        at += if byte.is_some() { 4 } else { 1 };
    }
    Some(PathBuf::from(OsString::from_vec(text)))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::ffi::OsStrExt;
    use std::os::unix::fs::symlink;

    /// A folder of its own for one test, removed at the end.
    struct Folder(PathBuf);

    impl Folder {
        fn new(name: &str) -> Self {
            let path = std::env::temp_dir().join(format!("homeport-{}-{name}", std::process::id()));
            fs::create_dir(&path).unwrap();
            Self(path)
        }

        fn mount_point(&self, name: &str, marker: Option<&str>) -> PathBuf {
            let path = self.0.join(name);
            fs::create_dir(&path).unwrap();
            if let Some(marker) = marker {
                fs::write(path.join(marker), "").unwrap();
            }
            path
        }
    }

    impl Drop for Folder {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn mountinfo(path: &Path) -> Vec<u8> {
        format!("36 35 98:0 / {} rw,noatime - ext4 /dev/sdb rw\n", path.display()).into_bytes()
    }

    #[test]
    fn a_marker_means_nothing_is_mounted() {
        let folder = Folder::new("marker");
        let new = folder.mount_point("a", Some(".no_mount"));
        let old = folder.mount_point("b", Some("no_mount"));
        folder.mount_point("just_a_folder", None);
        let found = list(b"", b"", &folder.0);
        let unused = |path| MountPoint {
            path,
            state: State::Unused,
            in_fstab: false,
            marker: true,
        };
        assert_eq!(found, [unused(new), unused(old)]);
    }

    #[test]
    fn a_line_in_fstab_without_a_drive_is_missing() {
        let folder = Folder::new("missing");
        let path = folder.mount_point("data", Some(".no_mount"));
        let fstab = format!(
            "# comment\nUUID=1 / btrfs defaults 0 0\nUUID=2 none swap sw 0 0\nUUID=3 {} ext4",
            path.display()
        );
        let expected = MountPoint {
            path,
            state: State::Missing,
            in_fstab: true,
            marker: true,
        };
        assert_eq!(list(fstab.as_bytes(), b"", &folder.0), [expected]);
    }

    #[test]
    fn a_link_in_fstab_is_followed_to_the_mounted_folder() {
        let folder = Folder::new("link");
        let real = folder.mount_point("var_home", None);
        let link = folder.0.join("home");
        symlink("var_home", &link).unwrap();
        let found = list(
            format!("UUID=1 {} btrfs", link.display()).as_bytes(),
            &mountinfo(&real),
            &folder.0,
        );
        assert_eq!(
            found,
            [MountPoint {
                path: link,
                state: State::Mounted,
                in_fstab: true,
                marker: false
            }]
        );
    }

    #[test]
    fn links_in_a_circle_come_to_an_end() {
        let folder = Folder::new("circle");
        symlink("b", folder.0.join("a")).unwrap();
        symlink("a", folder.0.join("b")).unwrap();
        resolve(&folder.0.join("a"), &HashSet::new());
    }

    #[test]
    fn codes_in_a_path_are_turned_back() {
        assert_eq!(field(br"UUID=1 /mnt/my\040films ext4", 1), Some("/mnt/my films".into()));
        assert_eq!(field(br"UUID=1 /mnt/odd\9 ext4", 1), Some(r"/mnt/odd\9".into()));
        assert_eq!(field(b"UUID=1", 1), None);
        assert_eq!(
            field(b"UUID=1 /mnt/\xff ext4", 1).unwrap().as_os_str().as_bytes(),
            b"/mnt/\xff"
        );
    }
}
