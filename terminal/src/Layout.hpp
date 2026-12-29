// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QtTypes>
#include <memory>

struct wl_keyboard;
struct xkb_keymap;
struct xkb_state;

/** The keyboard's layout, for what Qt does not tell: what a key gives when Shift is not held. */
class Layout {
public:
    /** Returns the one of this process, following the keyboard Qt has at the moment. */
    static const Layout& current();

    /** Returns the sign that a key gives by itself, by its scan code in Qt's count, or 0. */
    char32_t plain(quint32 scanCode) const;

private:
    struct Listener;
    struct Release {
        void operator()(wl_keyboard* keyboard) const;
        void operator()(xkb_keymap* keymap) const;
        void operator()(xkb_state* state) const;
    };

    void follow();

    // Qt's own, only to see when it has another one.
    wl_keyboard* known = nullptr;
    std::unique_ptr<wl_keyboard, Release> keyboard;
    std::unique_ptr<xkb_keymap, Release> keymap;
    std::unique_ptr<xkb_state, Release> state;
};
