// SPDX-License-Identifier: GPL-3.0-or-later

//! The listing as text for a person to read.

use std::fmt::Write;
use std::path::Path;

use crate::Listing;
use crate::drives::{Drive, Encryption, Volume};
use crate::mount_points::{MARKERS, MountPoint, State};

/// The whole listing, ending in a line break.
pub fn listing(listing: &Listing) -> String {
    let mut text = String::from("Drives\n");
    let mut lines = table(listing.drives.iter().flat_map(|drive| &drive.volumes).map(volume)).into_iter();
    for drive in &listing.drives {
        let _ = writeln!(text, "\n  {}", heading(drive));
        text.extend(lines.by_ref().take(drive.volumes.len()));
    }
    if listing.drives.is_empty() {
        text += "\n  None found.\n";
    }
    text += "\nMount points\n\n";
    text.extend(table(listing.mount_points.iter().map(mount_point)));
    if listing.mount_points.is_empty() {
        text += "  None.\n";
    }
    text
}

/// A number of bytes in the units drives are sold by, such as `2.0 TB`.
pub fn size(bytes: u64) -> String {
    let mut value = bytes as f64;
    let mut units = ["bytes", "kB", "MB", "GB", "TB"].iter();
    let mut unit = units.next().unwrap_or(&"");
    // From 999.95 on, one digit after the point would round to 1000.0.
    while value >= 999.95
        && let Some(next) = units.next()
    {
        value /= 1000.0;
        unit = next;
    }
    if bytes < 1000 {
        format!("{bytes} bytes")
    } else {
        format!("{value:.1} {unit}")
    }
}

fn heading(drive: &Drive) -> String {
    let name = if drive.name.is_empty() {
        "Without a name"
    } else {
        &drive.name
    };
    let mut words = vec![clean(name), size(drive.size)];
    if drive.spinning {
        words.push("hard disk".into());
    }
    if drive.removable {
        words.push("removable".into());
    }
    words.join(", ")
}

fn volume(volume: &Volume) -> [String; 5] {
    let content = match (volume.encryption, volume.content.as_str()) {
        (Encryption::Locked, _) => "encrypted".into(),
        (Encryption::Unlocked, "") => "encrypted, unlocked".into(),
        (Encryption::Unlocked, content) => format!("{content}, encrypted"),
        (Encryption::None, "") => "nothing recognised".into(),
        (Encryption::None, content) => content.into(),
    };
    let places: Vec<String> = volume.mounted_at.iter().map(|path| shown(path)).collect();
    let state = match (volume.system, volume.encryption, places.is_empty()) {
        (true, ..) => "this system".into(),
        (_, _, false) => format!("mounted on {}", places.join(", ")),
        (_, Encryption::Locked, _) => "locked".into(),
        _ => "not mounted".into(),
    };
    [
        shown(&volume.device),
        size(volume.size),
        clean(&content),
        clean(&volume.label),
        state,
    ]
}

fn mount_point(point: &MountPoint) -> [String; 3] {
    let state = match point.state {
        State::Mounted => "mounted",
        State::Unused => "not in use",
        State::Missing => "expected, but missing",
    };
    let note = if point.state != State::Mounted && !point.marker {
        format!("no {} file", MARKERS[0])
    } else {
        String::new()
    };
    [shown(&point.path), state.into(), note]
}

fn shown(path: &Path) -> String {
    clean(&path.to_string_lossy())
}

/// Text from a drive, without characters that could steer the terminal.
fn clean(text: &str) -> String {
    text.chars()
        .map(|c| if c.is_control() { '\u{fffd}' } else { c })
        .collect()
}

/// Lines with their columns lined up, indented by four. Columns without any text are left out.
fn table<const COLUMNS: usize>(rows: impl Iterator<Item = [String; COLUMNS]>) -> Vec<String> {
    let rows: Vec<_> = rows.collect();
    let width = |column: usize| {
        rows.iter()
            .map(|row| row[column].chars().count())
            .max()
            .unwrap_or_default()
    };
    let widths: Vec<usize> = (0..COLUMNS).map(width).collect();
    let line = |row: &[String; COLUMNS]| {
        let cells = row.iter().zip(&widths).filter(|(_, width)| **width > 0);
        let line = cells.fold(String::from("  "), |line, (cell, width)| {
            format!("{line}  {cell:<width$}")
        });
        format!("{}\n", line.trim_end())
    };
    rows.iter().map(line).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn example() -> Listing {
        let locked = Volume {
            device: "/dev/sdb".into(),
            uuid: "1".into(),
            label: String::new(),
            size: 2_000_398_934_016,
            content: String::new(),
            encryption: Encryption::Locked,
            mounted_at: Vec::new(),
            system: false,
        };
        let drive = Drive {
            name: "Disk 500".into(),
            size: locked.size,
            spinning: true,
            removable: false,
            volumes: vec![locked],
        };
        let point = MountPoint {
            path: "/mnt/films".into(),
            state: State::Missing,
            in_fstab: true,
            marker: false,
        };
        Listing {
            format: 0,
            drives: vec![drive],
            mount_points: vec![point],
        }
    }

    #[test]
    fn the_listing_reads_as_a_page() {
        let page = "Drives\n\n  Disk 500, 2.0 TB, hard disk\n    /dev/sdb  2.0 TB  encrypted  locked\n\n\
                    Mount points\n\n    /mnt/films  expected, but missing  no .no_mount file\n";
        assert_eq!(listing(&example()), page);
    }

    #[test]
    fn columns_line_up_across_drives() {
        let mut example = example();
        let mut second = self::example().drives.remove(0);
        second.volumes[0].device = "/dev/nvme0n1p1".into();
        example.drives.push(second);
        let page = listing(&example);
        let columns: Vec<_> = page.lines().filter_map(|line| line.find("encrypted")).collect();
        assert_eq!((columns.len(), columns[0]), (2, columns[1]));
    }

    #[test]
    fn a_label_cannot_steer_the_terminal() {
        let mut example = example();
        example.drives[0].volumes[0].label = "a\u{1b}]0;b\u{7}".into();
        assert!(!listing(&example).contains(['\u{1b}', '\u{7}']));
    }

    #[test]
    fn sizes_are_in_the_units_on_the_box() {
        let sizes = [
            (0, "0 bytes"),
            (999, "999 bytes"),
            (1500, "1.5 kB"),
            (999_960_000, "1.0 GB"),
            (4_000_787_030_016, "4.0 TB"),
        ];
        for (bytes, text) in sizes {
            assert_eq!(size(bytes), text);
        }
    }
}
