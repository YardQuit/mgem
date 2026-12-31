// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"mgem/helpers/internal/dbus"
)

// made is UDisks' objects, made up one interface at a time.
type made objects

func (m made) add(path, name string, values properties) made {
	if m[path] == nil {
		m[path] = map[string]properties{}
	}
	m[path][name] = values
	return m
}

func (m made) block(path, drive, usage, content string) made {
	return m.add(path, "Block", properties{
		"Device":              []byte("/dev/" + path + "\x00"),
		"Drive":               dbus.ObjectPath(drive),
		"Size":                uint64(2_000_000_000),
		"IdUsage":             usage,
		"IdType":              content,
		"IdUUID":              "uuid-" + path,
		"CryptoBackingDevice": dbus.ObjectPath("/"),
	})
}

func (m made) mounted(path string, at ...string) made {
	var names [][]byte
	for _, one := range at {
		names = append(names, []byte(one+"\x00"))
	}
	return m.add(path, "Filesystem", properties{"MountPoints": names})
}

func (m made) drives() []drive { return drivesFrom(objects(m)) }

func devices(drives []drive) []string {
	var found []string
	for _, drive := range drives {
		for _, volume := range drive.Volumes {
			found = append(found, volume.Device)
		}
	}
	return found
}

func TestALockedVolumeDoesNotShowWhatIsInside(t *testing.T) {
	got := made{}.block("sdb", "d", "crypto", "crypto_LUKS").drives()[0].Volumes[0]
	if got.Encryption != locked || got.Content != "" || got.UUID != "uuid-sdb" {
		t.Errorf("got %+v", got)
	}
}

func TestAnUnlockedVolumeIsListedOnceWithItsContent(t *testing.T) {
	m := made{}.block("sdb", "d", "crypto", "crypto_LUKS").block("dm-0", "/", "filesystem", "btrfs").
		mounted("dm-0", "/var/home")
	m["dm-0"]["Block"]["CryptoBackingDevice"] = dbus.ObjectPath("sdb")
	drives := m.drives()
	got := drives[0].Volumes[0]
	if !slices.Equal(devices(drives), []string{"/dev/sdb"}) || got.Encryption != unlocked || got.Content != "btrfs" ||
		!slices.Equal(got.MountedAt, []string{"/var/home"}) || got.System {
		t.Errorf("got %+v", drives)
	}
}

func TestAWholeDriveWithFATHasNoPartition(t *testing.T) {
	m := made{}.block("sdc", "d", "filesystem", "vfat").add("sdc", "PartitionTable", properties{"Type": "dos"}).
		block("sdc1", "d", "filesystem", "vfat").add("sdc1", "Partition", properties{"Table": dbus.ObjectPath("sdc")})
	if got := devices(m.drives()); !slices.Equal(got, []string{"/dev/sdc"}) {
		t.Errorf("got %q", got)
	}
}

func TestAPartitionedDriveShowsItsPartitionsInOrder(t *testing.T) {
	m := made{}.block("sda", "d", "", "").add("sda", "PartitionTable", properties{})
	for _, path := range []string{"sda10", "sda2", "sda1"} {
		m.block(path, "d", "filesystem", "ext4").add(path, "Partition", properties{"Table": dbus.ObjectPath("sda")})
	}
	if got := devices(m.drives()); !slices.Equal(got, []string{"/dev/sda1", "/dev/sda2", "/dev/sda10"}) {
		t.Errorf("got %q", got)
	}
}

func TestDrivesStandInTheOrderOfTheirDevices(t *testing.T) {
	m := made{}.block("sdaa", "a", "", "").block("sdz", "z", "", "").block("sdb", "y", "", "")
	if got := devices(m.drives()); !slices.Equal(got, []string{"/dev/sdb", "/dev/sdz", "/dev/sdaa"}) {
		t.Errorf("got %q", got)
	}
}

func TestTheVolumeOfTheRunningSystemIsMarked(t *testing.T) {
	m := made{}.block("sda", "d", "filesystem", "btrfs").mounted("sda", "/var", "/sysroot", "/a-b", "/a/c")
	got := m.drives()[0].Volumes[0]
	if !got.System || !slices.Equal(got.MountedAt, []string{"/a/c", "/a-b", "/sysroot", "/var"}) {
		t.Errorf("got %+v", got)
	}
}

func TestWhatIsLeftOut(t *testing.T) {
	m := made{}.block("zram0", "/", "other", "swap").block("loop0", "/", "filesystem", "squashfs").
		add("loop0", "Loop", properties{}).block("sr0", "d", "filesystem", "iso9660").
		block("sda", "d", "filesystem", "ext4").block("sdb", "d", "filesystem", "ext4")
	m["sda"]["Block"]["HintIgnore"] = true
	m["sdb"]["Block"]["Size"] = uint64(0)
	if got := m.drives(); len(got) != 0 {
		t.Errorf("got %+v", got)
	}
}

func TestADriveIsNamedByMakerAndModel(t *testing.T) {
	for want, values := range map[string]properties{
		"Disk 500":      {"Vendor": "", "Model": "Disk 500", "Serial": "s"},
		"Acme Disk 500": {"Vendor": " Acme ", "Model": "Disk 500 "},
		"S-1":           {"Serial": " S-1 "},
	} {
		drives := made{}.add("d", "Drive", values).block("sdb", "d", "", "").drives()
		// An empty drive is listed too.
		if drives[0].Name != want || !slices.Equal(devices(drives), []string{"/dev/sdb"}) {
			t.Errorf("got %+v, not %q", drives, want)
		}
	}
}

func TestWhatADriveSaysOfItself(t *testing.T) {
	values := properties{"Size": uint64(5000), "RotationRate": int32(-1), "MediaRemovable": true}
	got := made{}.add("d", "Drive", values).block("sdb", "d", "", "").drives()[0]
	if got.Size != 5000 || !got.Spinning || !got.Removable {
		t.Errorf("got %+v", got)
	}
	values["Media"] = "thumb"
	got = made{}.add("d", "Drive", values).block("sdb", "d", "", "").drives()[0]
	if got.Spinning {
		t.Error("a stick is called a hard disk")
	}
	// Volumes made from several drives have none of their own.
	got = made{}.block("md0", "/", "filesystem", "ext4").block("md1", "/", "filesystem", "ext4").drives()[0]
	if got.Size != 4_000_000_000 || got.Name != "" || got.Spinning || got.Removable {
		t.Errorf("got %+v", got)
	}
}

// folder is a folder of its own for one test, under its real name.
func folder(t *testing.T) string {
	real, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	return real
}

func point(t *testing.T, in, name, marker string) string {
	at := filepath.Join(in, name)
	if err := os.Mkdir(at, 0o700); err != nil {
		t.Fatal(err)
	}
	if marker != "" {
		if err := os.WriteFile(filepath.Join(at, marker), nil, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	return at
}

func mountinfo(at string) []byte {
	return []byte("36 35 98:0 / " + at + " rw,noatime - ext4 /dev/sdb rw\n")
}

func TestAMarkerMeansNothingIsMounted(t *testing.T) {
	in := folder(t)
	first, older := point(t, in, "a", ".no_mount"), point(t, in, "b", "no_mount")
	point(t, in, "just_a_folder", "")
	want := []mountPoint{{Path: first, State: unused, Marker: true}, {Path: older, State: unused, Marker: true}}
	if got := mountPoints(nil, nil, in); !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v", got)
	}
}

func TestALineInFstabWithoutADriveIsMissing(t *testing.T) {
	in := folder(t)
	at := point(t, in, "data", ".no_mount")
	fstab := "# comment\nUUID=1 / btrfs defaults 0 0\nUUID=2 none swap sw 0 0\n#UUID=4 /old ext4\nUUID=3 " + at + "/ ext4"
	// The path stays as it is written.
	want := []mountPoint{{Path: at + "/", State: missing, InFstab: true, Marker: true}}
	if got := mountPoints([]byte(fstab), nil, in); !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v", got)
	}
}

func TestALinkInFstabIsFollowedToTheMountedFolder(t *testing.T) {
	in := folder(t)
	real := point(t, in, "var_home", "")
	link := filepath.Join(in, "home")
	if err := os.Symlink("var_home", link); err != nil {
		t.Fatal(err)
	}
	want := []mountPoint{{Path: link, State: mounted, InFstab: true}}
	if got := mountPoints([]byte("UUID=1 "+link+" btrfs"), mountinfo(real), in); !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v", got)
	}
}

func TestLinksInACircleComeToAnEnd(t *testing.T) {
	in := folder(t)
	for from, to := range map[string]string{"a": "b", "b": "a"} {
		if err := os.Symlink(to, filepath.Join(in, from)); err != nil {
			t.Fatal(err)
		}
	}
	resolve(filepath.Join(in, "a"), nil)
}

func TestCodesInAPathAreTurnedBack(t *testing.T) {
	for line, want := range map[string]string{
		`UUID=1 /mnt/my\040films ext4`: "/mnt/my films",
		`UUID=1 /mnt/odd\9 ext4`:       `/mnt/odd\9`,
		`UUID=1 /mnt/big\777 ext4`:     `/mnt/big\777`,
		"UUID=1 \t /mnt/\xff ext4":     "/mnt/\xff",
		"UUID=1 /mnt/a\vb":             "/mnt/a\vb",
		"UUID=1":                       "",
	} {
		if got, ok := field([]byte(line), 1); got != want || ok != (want != "") {
			t.Errorf("%q: got %q", line, got)
		}
	}
}

func example() listing {
	only := volume{Device: "/dev/sdb", UUID: "1", Size: 2_000_398_934_016, Encryption: locked, MountedAt: []string{}}
	return listing{
		Drives:      []drive{{Name: "Disk 500", Size: only.Size, Spinning: true, Volumes: []volume{only}}},
		MountPoints: []mountPoint{{Path: "/mnt/films", State: missing, InFstab: true}},
	}
}

func TestTheListingReadsAsAPage(t *testing.T) {
	want := "Drives\n\n  Disk 500, 2.0 TB, hard disk\n    /dev/sdb  2.0 TB  encrypted  locked\n\n" +
		"Mount points\n\n    /mnt/films  expected, but missing  no .no_mount file\n"
	if got := example().asText(); got != want {
		t.Errorf("got %q", got)
	}
	if got, want := (listing{}).asText(), "Drives\n\n  None found.\n\nMount points\n\n  None.\n"; got != want {
		t.Errorf("got %q", got)
	}
}

func TestColumnsLineUpAcrossDrives(t *testing.T) {
	two := example()
	second := example().Drives[0]
	second.Volumes[0].Device = "/dev/nvme0n1p1"
	two.Drives = append(two.Drives, second)
	var columns []int
	for line := range strings.SplitSeq(two.asText(), "\n") {
		if at := strings.Index(line, "encrypted"); at >= 0 {
			columns = append(columns, at)
		}
	}
	if len(columns) != 2 || columns[0] != columns[1] {
		t.Errorf("got %v", columns)
	}
}

// hostile has a character of each kind that must not reach a terminal.
const hostile = "a\x1b]0;b\x07\n\x7f\u009b\u202e\u2066\u2028\u2029z"

func steering(text string) bool {
	return strings.ContainsFunc(text, func(r rune) bool { return r != '\n' && steers(r) })
}

func hostileListing() listing {
	l := example()
	l.Drives[0].Name = hostile
	v := &l.Drives[0].Volumes[0]
	v.Device, v.Label, v.Content, v.Encryption = "/dev/"+hostile, hostile, hostile, notEncrypted
	v.UUID, v.MountedAt = hostile, []string{"/" + hostile}
	l.MountPoints[0].Path = "/" + hostile
	return l
}

func TestNothingSteersTheTerminal(t *testing.T) {
	l := hostileListing()
	text := l.asText()
	if steering(text) || strings.Count(text, "\n") != 8 {
		t.Errorf("got %q", text)
	}
	form, err := l.asJSON()
	if err != nil || steering(form) {
		t.Fatalf("got %q, %v", form, err)
	}
	// It means the same all the same.
	var back listing
	if err := json.Unmarshal([]byte(form), &back); err != nil || !reflect.DeepEqual(back, l) {
		t.Errorf("got %+v, %v", back, err)
	}
}

// The form is read by other programs: each byte of it is fixed.
func TestTheBytesOfTheJSON(t *testing.T) {
	l := example()
	l.Drives[0].Volumes[0].Label = "<a&b> \"c\" \\ \b\f\n\r\t\x01 räka"
	want := `{
  "drives": [
    {
      "name": "Disk 500",
      "removable": false,
      "size": 2000398934016,
      "spinning": true,
      "volumes": [
        {
          "content": "",
          "device": "/dev/sdb",
          "encryption": "locked",
          "label": "<a&b> \"c\" \\ \b\f\n\r\t\u0001 räka",
          "mounted_at": [],
          "size": 2000398934016,
          "system": false,
          "uuid": "1"
        }
      ]
    }
  ],
  "format": 0,
  "mount_points": [
    {
      "in_fstab": true,
      "marker": false,
      "path": "/mnt/films",
      "state": "missing"
    }
  ]
}
`
	if got, err := l.asJSON(); err != nil || got != want {
		t.Errorf("got %s, %v", got, err)
	}
	empty := listing{Drives: made{}.drives(), MountPoints: mountPoints(nil, nil, "/nowhere")}
	want = "{\n  \"drives\": [],\n  \"format\": 0,\n  \"mount_points\": []\n}\n"
	if got, err := empty.asJSON(); err != nil || got != want {
		t.Errorf("got %s, %v", got, err)
	}
}

func TestAFileNameThatIsNotUTF8IsNotPutInJSON(t *testing.T) {
	for _, change := range []func(*listing){
		func(l *listing) { l.Drives[0].Volumes[0].Device = "/dev/\xff" },
		func(l *listing) { l.Drives[0].Volumes[0].MountedAt = []string{"/\xff"} },
		func(l *listing) { l.MountPoints[0].Path = "/\xff" },
	} {
		l := example()
		change(&l)
		if got, err := l.asJSON(); err == nil {
			t.Errorf("got %s", got)
		}
	}
}

func TestSizesAreInTheUnitsOnTheBox(t *testing.T) {
	for bytes, want := range map[uint64]string{
		0: "0 bytes", 999: "999 bytes", 1000: "1.0 kB", 1500: "1.5 kB", 999_960_000: "1.0 GB",
		4_000_787_030_016: "4.0 TB", 5_000_000_000_000_000: "5000.0 TB",
	} {
		if got := inUnits(bytes); got != want {
			t.Errorf("%d: got %q, not %q", bytes, got, want)
		}
	}
}

type closed struct{}

func (closed) Write([]byte) (int, error) { return 0, &os.PathError{Op: "write", Err: syscall.EPIPE} }

type full struct{}

func (full) Write([]byte) (int, error) { return 0, &os.PathError{Op: "write", Err: syscall.ENOSPC} }

func TestArguments(t *testing.T) {
	for _, arguments := range [][]string{nil, {"help"}, {"-h"}, {"--help"}} {
		var out, problems bytes.Buffer
		if status := run(arguments, &out, &problems); status != 0 || out.String() != help || problems.Len() != 0 {
			t.Errorf("%q: %d %q %q", arguments, status, out.String(), problems.String())
		}
	}
	for _, arguments := range [][]string{{"-V"}, {"--version"}} {
		var out bytes.Buffer
		if status := run(arguments, &out, &out); status != 0 || out.String() != "homeport 0.1.0\n" {
			t.Errorf("%q: %d %q", arguments, status, out.String())
		}
	}
	for _, arguments := range [][]string{{"lst"}, {"list", "--yaml"}, {"list", "--json", "x"}, {"--json", "list"}} {
		var out, problems bytes.Buffer
		want := fmt.Sprintf("homeport: unknown command: %s\n\n%s", strings.Join(arguments, " "), help)
		if status := run(arguments, &out, &problems); status != 2 || out.Len() != 0 || problems.String() != want {
			t.Errorf("%q: %d %q", arguments, status, problems.String())
		}
	}
	var problems bytes.Buffer
	if run([]string{"\x1b[2J\x9b"}, &problems, &problems); steering(problems.String()) {
		t.Errorf("got %q", problems.String())
	}
	if status := run(nil, closed{}, &problems); status != 0 {
		t.Error("a closed pipe was taken for a fault")
	}
	if status := run(nil, full{}, &problems); status != 1 {
		t.Error("a full disk went unnoticed")
	}
}

// Without a bus there is nothing to ask. No test asks this computer's own.
func TestNoBus(t *testing.T) {
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path="+filepath.Join(t.TempDir(), "none"))
	var out, problems bytes.Buffer
	status := run([]string{"list"}, &out, &problems)
	if status != 1 || out.Len() != 0 || !strings.HasPrefix(problems.String(), "homeport: UDisks did not answer: ") {
		t.Errorf("%d %q %q", status, out.String(), problems.String())
	}
}

func TestAServiceThatCannotStartCountsAsMissing(t *testing.T) {
	for name, gone := range map[string]bool{
		"org.freedesktop.DBus.Error.ServiceUnknown": true,
		"org.freedesktop.DBus.Error.NameHasNoOwner": true,
		"org.freedesktop.DBus.Error.NoReply":        false,
	} {
		got := refusal(&dbus.Message{Type: dbus.Error, ErrorName: name})
		if (got == errMissing) != gone {
			t.Errorf("%s: %v", name, got)
		}
	}
}

// ownBus starts a bus of its own, which takes the place of the system's for this test.
func ownBus(t *testing.T) {
	daemonPath, err := exec.LookPath("dbus-daemon")
	if err != nil {
		t.Skip("there is no dbus-daemon")
	}
	socket := filepath.Join(t.TempDir(), "bus")
	daemon := exec.Command(daemonPath, "--session", "--nofork", "--print-address", "--address=unix:path="+socket)
	address, err := daemon.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := daemon.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { daemon.Process.Kill(); daemon.Wait() })
	if _, err := bufio.NewReader(address).ReadString('\n'); err != nil {
		t.Fatal(err)
	}
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path="+socket)
}

func TestUDisksThatDoesNotAnswer(t *testing.T) {
	ownBus(t)
	// One that has the name and reads nothing.
	silent, err := dbus.System()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { silent.Close() })
	name, err := silent.Call(&dbus.Message{Destination: dbus.Bus, Path: "/org/freedesktop/DBus", Interface: dbus.Bus,
		Member: "RequestName", Body: []any{service, uint32(0)}})
	if err != nil {
		t.Fatal(err)
	}
	for m := (&dbus.Message{}); m.Answers != name; {
		if m, err = silent.Read(); err != nil {
			t.Fatal(err)
		}
	}
	old := patience
	patience = 200 * time.Millisecond
	defer func() { patience = old }()
	done := make(chan error, 1)
	go func() {
		_, err := readObjects()
		done <- err
	}()
	select {
	case err := <-done:
		if err == nil || !strings.Contains(err.Error(), "no answer in") {
			t.Error(err)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("still waiting")
	}
}

// Whatever a drive and the two files say, the answers are formed and steer nothing.
func FuzzListing(f *testing.F) {
	f.Add("Disk", "label", []byte("/dev/sdb\x00"), []byte("UUID=1 /mnt/a\\040b ext4"), []byte("1 2 3:4 / /mnt/a rw"))
	f.Add(hostile, hostile, []byte(hostile), []byte("x /"+hostile), []byte(hostile))
	f.Fuzz(func(t *testing.T, name, label string, device, fstab, mounts []byte) {
		m := made{}.add("d", "Drive", properties{"Model": name}).block("sdb", "d", "filesystem", label)
		m["sdb"]["Block"]["IdLabel"], m["sdb"]["Block"]["Device"] = label, device
		m.add("sdb", "Filesystem", properties{"MountPoints": [][]byte{device, fstab}})
		// Below a folder that is not there, so that only the two texts count.
		l := listing{Drives: m.drives(), MountPoints: mountPoints(fstab, mounts, "/nowhere")}
		if text := l.asText(); steering(text) {
			t.Fatalf("got %q", text)
		}
		if form, err := l.asJSON(); err == nil && (steering(form) || !json.Valid([]byte(form))) {
			t.Fatalf("got %q", form)
		}
	})
}
