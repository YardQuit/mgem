// SPDX-License-Identifier: GPL-3.0-or-later

//! Lists the drives of a computer and the places they are mounted.
//!
//! Everything here only reads. [`Listing::read`] asks the running system, and the modules below it work on plain
//! values, so that they can be tested without drives.

pub mod drives;
pub mod mount_points;
pub mod show;
pub mod udisks;

use std::path::Path;

use serde::Serialize;

use drives::Drive;
use mount_points::MountPoint;

/// The drives and mount points of a computer at one moment.
#[derive(Debug, Serialize)]
pub struct Listing {
    /// Version of the JSON form. It is 0, and may change, until the first stable release.
    pub format: u32,
    /// The drives, in the order of their device names.
    pub drives: Vec<Drive>,
    /// The mount points, in the order of their paths.
    pub mount_points: Vec<MountPoint>,
}

impl Listing {
    /// Read the state of this computer.
    pub fn read() -> Result<Self, udisks::Error> {
        Ok(Self {
            format: 0,
            drives: drives::from_objects(&udisks::Objects::read()?),
            mount_points: mount_points::read(),
        })
    }
}

/// Whether a mount point is a part of the running system itself, not a place for drives a person adds.
fn is_system(path: &Path) -> bool {
    ["/", "/boot", "/boot/efi", "/efi", "/etc", "/sysroot", "/usr", "/var"]
        .iter()
        .any(|part| path.as_os_str() == *part)
}
