// SPDX-License-Identifier: GPL-3.0-or-later
// When a helper that has ended is started again.
.pragma library

/** For how long its ends are remembered, in milliseconds. */
const memory = 600000;

/** Returns those of the times in `ends` that still count at the time `now`, with that added. */
function remembered(ends, now) {
    return ends.filter(end => now - end < memory && end <= now).concat(now);
}

/**
 * Returns after how many milliseconds a helper with these remembered `ends` is started again: at once, but for one
 * that has ended more than five times. That one comes back when all of them are forgotten, and has five more.
 */
function pauseAfter(ends) {
    return ends.length <= 5 ? 1000 : memory;
}
