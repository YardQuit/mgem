// SPDX-License-Identifier: GPL-3.0-or-later
#include "Layout.hpp"

#include <QGuiApplication>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client-protocol.h>
#include <xkbcommon/xkbcommon.h>

void Layout::Release::operator()(wl_keyboard* keyboard) const {
    if (wl_keyboard_get_version(keyboard) >= WL_KEYBOARD_RELEASE_SINCE_VERSION)
        wl_keyboard_release(keyboard);
    else
        wl_keyboard_destroy(keyboard);
}

void Layout::Release::operator()(xkb_keymap* keymap) const {
    xkb_keymap_unref(keymap);
}

void Layout::Release::operator()(xkb_state* state) const {
    xkb_state_unref(state);
}

struct Layout::Listener {
    static void keymap(void* data, wl_keyboard*, uint32_t format, int fd, uint32_t size) {
        auto* layout = static_cast<Layout*>(data);
        layout->state.reset();
        layout->keymap.reset();
        void* text = format == WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1 && size > 0
            ? mmap(nullptr, size, PROT_READ, MAP_PRIVATE, fd, 0) : MAP_FAILED;
        close(fd);
        if (text == MAP_FAILED)
            return;
        if (auto* context = xkb_context_new(XKB_CONTEXT_NO_FLAGS)) {
            layout->keymap.reset(xkb_keymap_new_from_buffer(context, static_cast<const char*>(text),
                strnlen(static_cast<const char*>(text), size), XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS));
            xkb_context_unref(context);
        }
        munmap(text, size);
        if (layout->keymap)
            layout->state.reset(xkb_state_new(layout->keymap.get()));
    }

    static void modifiers(void* data, wl_keyboard*, uint32_t, uint32_t held, uint32_t latched, uint32_t locked,
        uint32_t group) {
        if (const auto& state = static_cast<Layout*>(data)->state)
            xkb_state_update_mask(state.get(), held, latched, locked, 0, 0, group);
    }

    static void enter(void*, wl_keyboard*, uint32_t, wl_surface*, wl_array*) {}
    static void leave(void*, wl_keyboard*, uint32_t, wl_surface*) {}
    static void key(void*, wl_keyboard*, uint32_t, uint32_t, uint32_t, uint32_t) {}
    static void repeat(void*, wl_keyboard*, int32_t, int32_t) {}

    static constexpr wl_keyboard_listener all = {keymap, enter, leave, key, modifiers, repeat};
};

const Layout& Layout::current() {
    // Never taken down: the connection to the desktop, which its keyboard belongs to, is gone before statics are.
    static Layout& layout = *new Layout;
    layout.follow();
    return layout;
}

void Layout::follow() {
    const auto* wayland = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>();
    // Asking a seat that never had a keyboard for one ends the program.
    wl_keyboard* now = wayland ? wayland->keyboard() : nullptr;
    if (now == known)
        return;
    known = now;
    state.reset();
    keymap.reset();
    keyboard.reset(now ? wl_seat_get_keyboard(wayland->seat()) : nullptr);
    if (keyboard)
        wl_keyboard_add_listener(keyboard.get(), &Listener::all, this);
}

char32_t Layout::plain(quint32 scanCode) const {
    if (!state)
        return 0;
    const xkb_keysym_t* signs = nullptr;
    const auto group = xkb_state_key_get_layout(state.get(), scanCode);
    if (group == XKB_LAYOUT_INVALID || xkb_keymap_key_get_syms_by_level(keymap.get(), scanCode, group, 0, &signs) != 1)
        return 0;
    return xkb_keysym_to_utf32(signs[0]);
}
