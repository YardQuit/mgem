// SPDX-License-Identifier: GPL-3.0-or-later

package main

import "time"

// maxCounted is for how many programs it is remembered how much they said.
const maxCounted = 500

// rate is how much is let through: so many at once, and then so many a second.
type rate struct{ atOnce, perSecond float64 }

type level struct {
	left float64
	at   time.Time
}

// meter counts by name what is let through.
type meter struct {
	rate   rate
	levels map[string]level
}

func newMeter(atOnce, perSecond float64) *meter {
	return &meter{rate{atOnce, perSecond}, map[string]level{}}
}

// passes reports whether one more is let through for a name, and counts it if so.
func (m *meter) passes(name string, now time.Time) bool {
	left := m.left(name, now)
	if left < 1 {
		return false
	}
	if len(m.levels) >= maxCounted {
		for other := range m.levels {
			if m.left(other, now) >= m.rate.atOnce {
				delete(m.levels, other)
			}
		}
		// So many that have all just said something are one that changes its name.
		if len(m.levels) >= maxCounted {
			return false
		}
	}
	m.levels[name] = level{left - 1, now}
	return true
}

func (m *meter) left(name string, now time.Time) float64 {
	before, known := m.levels[name]
	if !known {
		return m.rate.atOnce
	}
	// A clock that was put back does not take anything away.
	passed := max(0, now.Sub(before.at).Seconds())
	return min(m.rate.atOnce, before.left+passed*m.rate.perSecond)
}
