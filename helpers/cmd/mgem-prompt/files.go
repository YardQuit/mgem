// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"errors"
	"io"
	"os"
	"syscall"
)

// readSmall reads an ordinary file of at most so many bytes. Anything else, such as a pipe that nobody writes to,
// is refused without waiting for it.
func readSmall(path string, most int64) ([]byte, error) {
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() || info.Size() > most {
		return nil, errors.New(path + " is not a file of a size that is read")
	}
	return io.ReadAll(io.LimitReader(file, most))
}
