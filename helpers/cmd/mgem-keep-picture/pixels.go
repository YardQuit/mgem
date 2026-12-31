// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"image"
	"image/png"
	"io"
)

// mostSide and mostPixels are the largest picture that is taken: more than any screen has.
const (
	mostSide   = 32768
	mostPixels = 250_000_000
)

// parsePart reads "left,top,width,height".
func parsePart(text string) (image.Rectangle, error) {
	var left, top, width, height int
	var rest string
	if n, _ := fmt.Sscanf(text+" .", "%d,%d,%d,%d %s", &left, &top, &width, &height, &rest); n != 5 || rest != "." ||
		left < 0 || top < 0 || width < 1 || height < 1 || max(left, top, width, height) > mostSide {
		return image.Rectangle{}, fmt.Errorf("%q is no part of a picture", text)
	}
	return image.Rect(left, top, left+width, top+height), nil
}

// readPart returns a part of the picture that a binary PPM has, as Qt writes one. It has to have the
// size: where a graphics card cannot draw one as large as it was to be, Qt makes it smaller and says nothing.
func readPart(in io.Reader, size image.Point, part image.Rectangle) (*image.RGBA, error) {
	reader := bufio.NewReaderSize(in, 1<<16)
	var width, height, most int
	if n, _ := fmt.Fscanf(reader, "P6\n%d %d\n%d\n", &width, &height, &most); n != 3 || most != 255 {
		return nil, errors.New("not a PPM with 8 bits to a colour")
	}
	if width < 1 || height < 1 || width > mostSide || height > mostSide || width*height > mostPixels {
		return nil, fmt.Errorf("%d x %d is no size for a picture", width, height)
	}
	if size != image.Pt(width, height) {
		return nil, fmt.Errorf("the picture came out as %d x %d and not as %d x %d", width, height, size.X, size.Y)
	}
	if !part.In(image.Rect(0, 0, width, height)) {
		return nil, fmt.Errorf("%v is not all in %d x %d", part, width, height)
	}
	if _, err := io.CopyN(io.Discard, reader, int64(part.Min.Y)*int64(width)*3); err != nil {
		return nil, err
	}
	picture := image.NewRGBA(image.Rect(0, 0, part.Dx(), part.Dy()))
	row := make([]byte, width*3)
	for y := range part.Dy() {
		if _, err := io.ReadFull(reader, row); err != nil {
			return nil, err
		}
		to := picture.Pix[y*picture.Stride:]
		for x, from := 0, row[part.Min.X*3:]; x < part.Dx(); x++ {
			to[x*4], to[x*4+1], to[x*4+2], to[x*4+3] = from[x*3], from[x*3+1], from[x*3+2], 255
		}
	}
	return picture, nil
}

// packed returns a picture as a PNG, which has its pixels and nothing else.
func packed(picture *image.RGBA) ([]byte, error) {
	var out bytes.Buffer
	// Half the time of the usual packing, for some more bytes.
	encoder := png.Encoder{CompressionLevel: png.BestSpeed}
	err := encoder.Encode(&out, picture)
	return out.Bytes(), err
}
