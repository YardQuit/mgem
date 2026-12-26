// SPDX-License-Identifier: GPL-3.0-or-later

//! The drives of a computer and what is on them.

use std::collections::BTreeMap;
use std::path::PathBuf;

use serde::Serialize;

use crate::is_system;
use crate::udisks::{Interface, Objects};

/// A drive, as one would hold it in the hand.
#[derive(Debug, PartialEq, Serialize)]
pub struct Drive {
    /// Maker and model, or the serial number where neither is known. Empty for volumes made from several drives.
    pub name: String,
    /// Size in bytes.
    pub size: u64,
    /// It has turning disks.
    pub spinning: bool,
    /// It is plugged in from outside, or its medium can be taken out.
    pub removable: bool,
    /// The parts of it that can hold files, in the order of their device names.
    pub volumes: Vec<Volume>,
}

/// A partition, or a whole drive without partitions.
#[derive(Debug, PartialEq, Serialize)]
pub struct Volume {
    /// Device file, such as `/dev/sdb1`. It can change at the next start; the UUID does not.
    pub device: PathBuf,
    /// UUID of the volume. For an encrypted one it is that of the encryption.
    pub uuid: String,
    /// Name given to the file system. Unknown while an encrypted volume is locked.
    pub label: String,
    /// Size in bytes.
    pub size: u64,
    /// File system or other content, such as `btrfs` or `swap`. Empty if unknown, as while a volume is locked.
    pub content: String,
    /// Whether it is encrypted, and if so whether it is unlocked.
    pub encryption: Encryption,
    /// The places it is mounted now.
    pub mounted_at: Vec<PathBuf>,
    /// The running system is on it.
    pub system: bool,
}

/// State of a volume's encryption.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Encryption {
    /// Not encrypted.
    None,
    /// Encrypted, and its passphrase has not been given.
    Locked,
    /// Encrypted, and open.
    Unlocked,
}

/// Build the list of drives from the objects of UDisks.
pub fn from_objects(objects: &Objects) -> Vec<Drive> {
    let mut drives: BTreeMap<&str, Vec<Volume>> = BTreeMap::new();
    for (path, block) in objects.with("Block") {
        if is_listed(objects, path, block) {
            drives
                .entry(block.object("Drive").unwrap_or_default())
                .or_default()
                .push(volume(objects, path, block));
        }
    }
    let mut drives: Vec<Drive> = drives
        .into_iter()
        .map(|(path, mut volumes)| {
            volumes.sort_by_cached_key(|volume| natural(&volume.device.to_string_lossy()));
            let drive = objects.interface(path, "Drive");
            let text = |name| drive.map(|drive| drive.text(name).trim()).unwrap_or_default();
            let name = [text("Vendor"), text("Model")].join(" ").trim().to_owned();
            Drive {
                name: if name.is_empty() {
                    text("Serial").to_owned()
                } else {
                    name
                },
                size: match drive {
                    Some(drive) => size(drive),
                    None => volumes.iter().map(|volume| volume.size).sum(),
                },
                spinning: drive.is_some_and(|drive| drive.number("RotationRate") != 0),
                removable: drive.is_some_and(|drive| drive.flag("Removable") || drive.flag("MediaRemovable")),
                volumes,
            }
        })
        .collect();
    drives.sort_by_cached_key(|drive| natural(&drive.volumes[0].device.to_string_lossy()));
    drives
}

/// Whether a block device is a volume of its own that a person would look for.
fn is_listed(objects: &Objects, path: &str, block: Interface<'_>) -> bool {
    let device = block.path("Device");
    let device = device.to_string_lossy();
    if size(block) == 0 || block.flag("HintIgnore") || objects.interface(path, "Loop").is_some() {
        return false;
    }
    if ["/dev/zram", "/dev/ram", "/dev/sr"]
        .iter()
        .any(|prefix| device.starts_with(prefix))
    {
        return false;
    }
    // What is inside an unlocked volume is shown with that volume.
    if block.object("CryptoBackingDevice").is_some() {
        return false;
    }
    // FAT and exFAT begin with a block that can be read as a partition table. A drive formatted whole with one of them
    // then seems to have a partition as well. The file system is what counts.
    let has_content = |block: Interface<'_>| !block.text("IdUsage").is_empty();
    if let Some(table) = objects
        .interface(path, "Partition")
        .and_then(|partition| partition.object("Table"))
    {
        return !objects.interface(table, "Block").is_some_and(has_content);
    }
    has_content(block) || objects.interface(path, "PartitionTable").is_none()
}

fn volume(objects: &Objects, path: &str, block: Interface<'_>) -> Volume {
    let inside = objects
        .with("Block")
        .find(|(_, inner)| inner.object("CryptoBackingDevice") == Some(path));
    let encryption = match (block.text("IdUsage"), &inside) {
        (_, Some(_)) => Encryption::Unlocked,
        ("crypto", None) => Encryption::Locked,
        _ => Encryption::None,
    };
    let (content_path, content) = inside.unwrap_or((path, block));
    let mut mounted_at = objects
        .interface(content_path, "Filesystem")
        .map(|file_system| file_system.paths("MountPoints"))
        .unwrap_or_default();
    mounted_at.sort();
    let locked = encryption == Encryption::Locked;
    Volume {
        device: block.path("Device"),
        uuid: block.text("IdUUID").to_owned(),
        label: if locked {
            String::new()
        } else {
            content.text("IdLabel").to_owned()
        },
        size: size(block),
        content: if locked {
            String::new()
        } else {
            content.text("IdType").to_owned()
        },
        encryption,
        system: mounted_at.iter().any(|path| is_system(path)),
        mounted_at,
    }
}

fn size(interface: Interface<'_>) -> u64 {
    interface.number("Size").try_into().unwrap_or_default()
}

/// A key that sorts `sda2` before `sda10`, and `sdz` before `sdaa`.
fn natural(name: &str) -> (usize, String, u64) {
    let stem = name.trim_end_matches(|c: char| c.is_ascii_digit());
    (
        stem.len(),
        stem.to_owned(),
        name[stem.len()..].parse().unwrap_or_default(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use zbus::Variant;

    /// Objects of UDisks, made up one interface at a time.
    #[derive(Default)]
    struct Made(Objects);

    impl Made {
        fn add(mut self, path: &str, interface: &str, properties: &[(&str, Variant<'_>)]) -> Self {
            let properties = properties
                .iter()
                .map(|(name, value)| (name.to_string(), value.try_to_owned().unwrap()));
            self.0
                .0
                .entry(path.into())
                .or_default()
                .insert(interface.into(), properties.collect());
            self
        }

        fn block(self, path: &str, drive: &str, usage: &str, content: &str) -> Self {
            let device = format!("/dev/{path}\0").into_bytes();
            self.add(
                path,
                "Block",
                &[
                    ("Device", Variant::from(device)),
                    ("Drive", Variant::from(drive)),
                    ("Size", Variant::from(2_000_000_000_u64)),
                    ("IdUsage", Variant::from(usage)),
                    ("IdType", Variant::from(content)),
                    ("IdUUID", Variant::from(format!("uuid-{path}"))),
                    ("CryptoBackingDevice", Variant::from("/")),
                ],
            )
        }

        fn drives(&self) -> Vec<Drive> {
            from_objects(&self.0)
        }
    }

    fn devices(drives: &[Drive]) -> Vec<String> {
        drives
            .iter()
            .flat_map(|drive| &drive.volumes)
            .map(|volume| volume.device.display().to_string())
            .collect()
    }

    #[test]
    fn a_locked_volume_does_not_show_what_is_inside() {
        let drives = Made::default().block("sdb", "d", "crypto", "crypto_LUKS").drives();
        let volume = &drives[0].volumes[0];
        assert_eq!((volume.encryption, volume.content.as_str()), (Encryption::Locked, ""));
        assert_eq!(volume.uuid, "uuid-sdb");
    }

    #[test]
    fn an_unlocked_volume_is_listed_once_with_its_content() {
        let mount_points = vec![b"/var/home\0".to_vec()];
        let mut made = Made::default()
            .block("sdb", "d", "crypto", "crypto_LUKS")
            .block("dm-0", "/", "filesystem", "btrfs")
            .add("dm-0", "Filesystem", &[("MountPoints", Variant::from(mount_points))]);
        let backing = Variant::from("sdb").try_to_owned().unwrap();
        made.0
            .0
            .get_mut("dm-0")
            .unwrap()
            .get_mut("Block")
            .unwrap()
            .insert("CryptoBackingDevice".into(), backing);
        let drives = made.drives();
        assert_eq!(devices(&drives), ["/dev/sdb"]);
        let volume = &drives[0].volumes[0];
        assert_eq!(
            (volume.encryption, volume.content.as_str()),
            (Encryption::Unlocked, "btrfs")
        );
        assert_eq!(volume.mounted_at, [PathBuf::from("/var/home")]);
        assert!(!volume.system);
    }

    #[test]
    fn a_whole_drive_with_fat_has_no_partition() {
        let drives = Made::default()
            .block("sdc", "d", "filesystem", "vfat")
            .add("sdc", "PartitionTable", &[("Type", Variant::from("dos"))])
            .block("sdc1", "d", "filesystem", "vfat")
            .add("sdc1", "Partition", &[("Table", Variant::from("sdc"))])
            .drives();
        assert_eq!(devices(&drives), ["/dev/sdc"]);
    }

    #[test]
    fn a_partitioned_drive_shows_its_partitions_in_order() {
        let mut made = Made::default()
            .block("sda", "d", "", "")
            .add("sda", "PartitionTable", &[]);
        for number in [10, 2, 1] {
            let path = format!("sda{number}");
            made = made.block(&path, "d", "filesystem", "ext4").add(
                &path,
                "Partition",
                &[("Table", Variant::from("sda"))],
            );
        }
        assert_eq!(devices(&made.drives()), ["/dev/sda1", "/dev/sda2", "/dev/sda10"]);
    }

    #[test]
    fn the_volume_of_the_running_system_is_marked() {
        let mount_points = vec![b"/var\0".to_vec(), b"/sysroot\0".to_vec()];
        let drives = Made::default()
            .block("sda", "d", "filesystem", "btrfs")
            .add("sda", "Filesystem", &[("MountPoints", Variant::from(mount_points))])
            .drives();
        assert!(drives[0].volumes[0].system);
    }

    #[test]
    fn memory_and_loop_devices_are_left_out() {
        let made = Made::default()
            .block("zram0", "/", "other", "swap")
            .block("loop0", "/", "filesystem", "squashfs");
        assert!(made.add("loop0", "Loop", &[]).drives().is_empty());
    }

    #[test]
    fn a_drive_is_named_by_maker_and_model() {
        let drives = Made::default()
            .add(
                "d",
                "Drive",
                &[("Vendor", Variant::from("")), ("Model", Variant::from("Disk 500"))],
            )
            .block("sdb", "d", "", "")
            .drives();
        assert_eq!(drives[0].name, "Disk 500");
        assert_eq!(devices(&drives), ["/dev/sdb"], "an empty drive is listed too");
    }
}
