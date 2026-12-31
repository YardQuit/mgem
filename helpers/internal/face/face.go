// SPDX-License-Identifier: GPL-3.0-or-later

// Package face reads the pictures of accounts, which AccountsService keeps in one folder for everyone to see. It copies
// whatever a person gives it there, so nothing in them is trusted: a picture is read whole, checked, and made anew.
package face

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"image"
	"image/draw"
	"image/png"
	"path/filepath"
	"regexp"
	"strings"

	"mgem/helpers/internal/whole"
)

const (
	// folder is where AccountsService puts them, each by the username.
	folder = "/var/lib/AccountsService/icons"
	// keeper is whose files count there: root's.
	keeper = 0
	// side is how many points they are wide and high, as Users makes them.
	side = 192
	// most is how many bytes one may have. Even without packing one of that size has fewer.
	most = 200 << 10
)

// Face is the picture of an account.
type Face struct {
	// Drawing is the name of one of MGEM's own drawings, which is drawn in the colours in use, or empty.
	Drawing string `json:"drawing"`
	// Picture is the picture itself, as a URL that holds all of it.
	Picture string `json:"picture"`
}

// Of returns the picture of the account with this username. The error is that of package os when there is none.
func Of(login string) (Face, error) { return read(folder, keeper, login) }

func read(folder string, owner uint32, login string) (Face, error) {
	if login == "" || strings.ContainsRune(login, '/') {
		return Face{}, errors.New("no username")
	}
	data, err := whole.ReadOf(owner, filepath.Join(folder, login), most)
	if err != nil {
		return Face{}, err
	}
	// What it says of itself comes first, before any room is made for its points.
	about, err := png.DecodeConfig(bytes.NewReader(data))
	if err != nil {
		return Face{}, err
	}
	if about.Width != side || about.Height != side {
		return Face{}, errors.New("the picture has another size")
	}
	found, err := png.Decode(bytes.NewReader(data))
	if err != nil {
		return Face{}, err
	}
	points := image.NewNRGBA(image.Rect(0, 0, side, side))
	draw.Draw(points, points.Rect, found, found.Bounds().Min, draw.Src)
	var made bytes.Buffer
	if err := png.Encode(&made, points); err != nil {
		return Face{}, err
	}
	return Face{drawing(data), "data:image/png;base64," + base64.StdEncoding.EncodeToString(made.Bytes())}, nil
}

// mark is the text in a PNG that names one of MGEM's drawings, as read.py of Mgem.Pictures writes it.
var mark = regexp.MustCompile("^MGEM drawing\x00([a-z]{1,20})$")

// drawing returns the name in the mark of a PNG that was read before, or an empty text.
func drawing(data []byte) string {
	// After the first 8 bytes come parts, each with its length, a name of 4 bytes, what is in it and 4 bytes to check it.
	for data = data[8:]; len(data) >= 12; {
		length := uint64(binary.BigEndian.Uint32(data))
		if length > uint64(len(data)-12) {
			break
		}
		if string(data[4:8]) == "tEXt" {
			if found := mark.FindSubmatch(data[8 : 8+length]); found != nil {
				return string(found[1])
			}
		}
		data = data[12+length:]
	}
	return ""
}
