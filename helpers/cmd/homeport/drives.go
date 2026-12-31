// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"cmp"
	"maps"
	"slices"
	"strconv"
	"strings"
)

// The drives of a computer and what is on them.

// drive is a drive, as one would hold it in the hand.
type drive struct {
	// Name is maker and model, or the serial number where neither is known. It is empty for
	// volumes made from several drives.
	Name string `json:"name"`
	// Removable is set where it is plugged in from outside, or its medium can be taken out.
	Removable bool `json:"removable"`
	// Size is in bytes.
	Size uint64 `json:"size"`
	// Spinning is set where it has turning disks.
	Spinning bool `json:"spinning"`
	// Volumes are the parts of it that can hold files, in the order of their device names.
	Volumes []volume `json:"volumes"`
}

// volume is a partition, or a whole drive without partitions.
type volume struct {
	// Content is the file system or other content, such as btrfs or swap. It is empty if
	// unknown, as while a volume is locked.
	Content string `json:"content"`
	// Device is a device file, such as /dev/sdb1. It can change at the next start; the UUID
	// does not.
	Device     string     `json:"device"`
	Encryption encryption `json:"encryption"`
	// Label is the name given to the file system. It is unknown while a volume is locked.
	Label string `json:"label"`
	// MountedAt are the places it is mounted now.
	MountedAt []string `json:"mounted_at"`
	// Size is in bytes.
	Size uint64 `json:"size"`
	// System is set where the running system is on it.
	System bool `json:"system"`
	// UUID of the volume. For an encrypted one it is that of the encryption.
	UUID string `json:"uuid"`
}

// encryption is the state of a volume's encryption.
type encryption string

const (
	notEncrypted encryption = "none"
	// locked is encrypted, and its passphrase has not been given.
	locked   encryption = "locked"
	unlocked encryption = "unlocked"
)

// drivesFrom builds the list of drives from the objects of UDisks.
func drivesFrom(all objects) []drive {
	paths := slices.Sorted(maps.Keys(all))
	// What is open inside an encrypted volume, by the path of that volume.
	inside := map[string]string{}
	for _, path := range paths {
		if backing := all[path]["Block"].object("CryptoBackingDevice"); backing != "" && inside[backing] == "" {
			inside[backing] = path
		}
	}
	// The volumes of each drive, by the path of the drive.
	volumes := map[string][]volume{}
	for _, path := range paths {
		if isListed(all, path) {
			of := all[path]["Block"].object("Drive")
			volumes[of] = append(volumes[of], volumeAt(all, path, inside[path]))
		}
	}
	drives := []drive{}
	for _, path := range slices.Sorted(maps.Keys(volumes)) {
		found := drive{Volumes: volumes[path]}
		slices.SortStableFunc(found.Volumes, func(a, b volume) int { return natural(a.Device, b.Device) })
		if properties, ok := all[path]["Drive"]; ok {
			text := func(name string) string { return strings.TrimSpace(properties.text(name)) }
			found.Name = strings.TrimSpace(text("Vendor") + " " + text("Model"))
			if found.Name == "" {
				found.Name = text("Serial")
			}
			found.Size = properties.count("Size")
			// UDisks says -1 for a disk that turns at a speed it does not know, but also for sticks and
			// cards. Those have the kind of their medium, as floppies do.
			rate, _ := properties["RotationRate"].(int32)
			found.Spinning = rate > 0 || rate != 0 && text("Media") == ""
			found.Removable = properties.flag("Removable") || properties.flag("MediaRemovable")
		} else {
			for _, one := range found.Volumes {
				found.Size += one.Size
			}
		}
		drives = append(drives, found)
	}
	slices.SortStableFunc(drives, func(a, b drive) int { return natural(a.Volumes[0].Device, b.Volumes[0].Device) })
	return drives
}

// isListed reports whether an object is a volume of its own that a person would look for.
func isListed(all objects, path string) bool {
	block, ok := all[path]["Block"]
	if _, loop := all[path]["Loop"]; !ok || loop || block.count("Size") == 0 || block.flag("HintIgnore") {
		return false
	}
	device := block.path("Device")
	for _, prefix := range []string{"/dev/zram", "/dev/ram", "/dev/sr"} {
		if strings.HasPrefix(device, prefix) {
			return false
		}
	}
	// What is inside an unlocked volume is shown with that volume.
	if block.object("CryptoBackingDevice") != "" {
		return false
	}
	// FAT and exFAT begin with a block that can be read as a partition table. A drive formatted
	// whole with one of them then seems to have a partition as well. The file system is what
	// counts.
	if table := all[path]["Partition"].object("Table"); table != "" {
		return all[table]["Block"].text("IdUsage") == ""
	}
	_, table := all[path]["PartitionTable"]
	return block.text("IdUsage") != "" || !table
}

// volumeAt describes the volume at a path. Where it is encrypted and open, inside is the path
// of what is in it.
func volumeAt(all objects, path, inside string) volume {
	block := all[path]["Block"]
	found := volume{
		Device:     block.path("Device"),
		Encryption: notEncrypted,
		Size:       block.count("Size"),
		UUID:       block.text("IdUUID"),
	}
	content := path
	switch {
	case inside != "":
		found.Encryption, content = unlocked, inside
	case block.text("IdUsage") == "crypto":
		found.Encryption = locked
	}
	if found.Encryption != locked {
		found.Label = all[content]["Block"].text("IdLabel")
		found.Content = all[content]["Block"].text("IdType")
	}
	found.MountedAt = all[content]["Filesystem"].paths("MountPoints")
	slices.SortFunc(found.MountedAt, comparePaths)
	found.System = slices.ContainsFunc(found.MountedAt, isSystem)
	return found
}

// natural orders sda2 before sda10, and sdz before sdaa.
func natural(a, b string) int {
	split := func(name string) (string, uint64) {
		stem := strings.TrimRight(name, "0123456789")
		number, err := strconv.ParseUint(name[len(stem):], 10, 64)
		if err != nil {
			number = 0
		}
		return stem, number
	}
	stemA, numberA := split(a)
	stemB, numberB := split(b)
	return cmp.Or(cmp.Compare(len(stemA), len(stemB)), cmp.Compare(stemA, stemB), cmp.Compare(numberA, numberB))
}
