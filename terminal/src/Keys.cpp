// SPDX-License-Identifier: GPL-3.0-or-later
#include "Keys.hpp"

#include <algorithm>
#include <array>
#include <linux/input-event-codes.h>
#include <utility>

namespace {

// The keys by where they are on the keyboard, whatever the layout has on them.
constexpr auto physicalKeys = [] {
    std::array<GhosttyKey, 256> keys{};
    const auto row = [&](int code, std::initializer_list<GhosttyKey> names) {
        for (const auto name : names)
            keys[code++] = name;
    };
    const auto range = [&](int code, GhosttyKey first, int count) {
        for (int i = 0; i < count; ++i)
            keys[code + i] = GhosttyKey(first + i);
    };
    using enum GhosttyKey;
    row(KEY_ESC, {GHOSTTY_KEY_ESCAPE});
    range(KEY_1, GHOSTTY_KEY_DIGIT_1, 9);
    row(KEY_0, {GHOSTTY_KEY_DIGIT_0, GHOSTTY_KEY_MINUS, GHOSTTY_KEY_EQUAL, GHOSTTY_KEY_BACKSPACE, GHOSTTY_KEY_TAB,
        GHOSTTY_KEY_Q, GHOSTTY_KEY_W, GHOSTTY_KEY_E, GHOSTTY_KEY_R, GHOSTTY_KEY_T, GHOSTTY_KEY_Y, GHOSTTY_KEY_U,
        GHOSTTY_KEY_I, GHOSTTY_KEY_O, GHOSTTY_KEY_P, GHOSTTY_KEY_BRACKET_LEFT, GHOSTTY_KEY_BRACKET_RIGHT,
        GHOSTTY_KEY_ENTER, GHOSTTY_KEY_CONTROL_LEFT, GHOSTTY_KEY_A, GHOSTTY_KEY_S, GHOSTTY_KEY_D, GHOSTTY_KEY_F,
        GHOSTTY_KEY_G, GHOSTTY_KEY_H, GHOSTTY_KEY_J, GHOSTTY_KEY_K, GHOSTTY_KEY_L, GHOSTTY_KEY_SEMICOLON,
        GHOSTTY_KEY_QUOTE, GHOSTTY_KEY_BACKQUOTE, GHOSTTY_KEY_SHIFT_LEFT, GHOSTTY_KEY_BACKSLASH, GHOSTTY_KEY_Z,
        GHOSTTY_KEY_X, GHOSTTY_KEY_C, GHOSTTY_KEY_V, GHOSTTY_KEY_B, GHOSTTY_KEY_N, GHOSTTY_KEY_M, GHOSTTY_KEY_COMMA,
        GHOSTTY_KEY_PERIOD, GHOSTTY_KEY_SLASH, GHOSTTY_KEY_SHIFT_RIGHT, GHOSTTY_KEY_NUMPAD_MULTIPLY,
        GHOSTTY_KEY_ALT_LEFT, GHOSTTY_KEY_SPACE, GHOSTTY_KEY_CAPS_LOCK});
    range(KEY_F1, GHOSTTY_KEY_F1, 10);
    row(KEY_NUMLOCK, {GHOSTTY_KEY_NUM_LOCK, GHOSTTY_KEY_SCROLL_LOCK, GHOSTTY_KEY_NUMPAD_7, GHOSTTY_KEY_NUMPAD_8,
        GHOSTTY_KEY_NUMPAD_9, GHOSTTY_KEY_NUMPAD_SUBTRACT, GHOSTTY_KEY_NUMPAD_4, GHOSTTY_KEY_NUMPAD_5,
        GHOSTTY_KEY_NUMPAD_6, GHOSTTY_KEY_NUMPAD_ADD, GHOSTTY_KEY_NUMPAD_1, GHOSTTY_KEY_NUMPAD_2,
        GHOSTTY_KEY_NUMPAD_3, GHOSTTY_KEY_NUMPAD_0, GHOSTTY_KEY_NUMPAD_DECIMAL});
    row(KEY_102ND, {GHOSTTY_KEY_INTL_BACKSLASH, GHOSTTY_KEY_F11, GHOSTTY_KEY_F12, GHOSTTY_KEY_INTL_RO});
    row(KEY_HENKAN, {GHOSTTY_KEY_CONVERT, GHOSTTY_KEY_KANA_MODE, GHOSTTY_KEY_NON_CONVERT});
    row(KEY_KPENTER, {GHOSTTY_KEY_NUMPAD_ENTER, GHOSTTY_KEY_CONTROL_RIGHT, GHOSTTY_KEY_NUMPAD_DIVIDE,
        GHOSTTY_KEY_PRINT_SCREEN, GHOSTTY_KEY_ALT_RIGHT});
    row(KEY_HOME, {GHOSTTY_KEY_HOME, GHOSTTY_KEY_ARROW_UP, GHOSTTY_KEY_PAGE_UP, GHOSTTY_KEY_ARROW_LEFT,
        GHOSTTY_KEY_ARROW_RIGHT, GHOSTTY_KEY_END, GHOSTTY_KEY_ARROW_DOWN, GHOSTTY_KEY_PAGE_DOWN, GHOSTTY_KEY_INSERT,
        GHOSTTY_KEY_DELETE});
    row(KEY_KPEQUAL, {GHOSTTY_KEY_NUMPAD_EQUAL});
    row(KEY_PAUSE, {GHOSTTY_KEY_PAUSE});
    row(KEY_KPCOMMA, {GHOSTTY_KEY_NUMPAD_COMMA});
    row(KEY_YEN, {GHOSTTY_KEY_INTL_YEN, GHOSTTY_KEY_META_LEFT, GHOSTTY_KEY_META_RIGHT, GHOSTTY_KEY_CONTEXT_MENU});
    range(KEY_F13, GHOSTTY_KEY_F13, 12);
    return keys;
}();

// For keys that come without a place on the keyboard, as from a program that types.
constexpr std::pair<Qt::Key, GhosttyKey> namedKeys[] = {
    {Qt::Key_Escape, GHOSTTY_KEY_ESCAPE}, {Qt::Key_Tab, GHOSTTY_KEY_TAB}, {Qt::Key_Backtab, GHOSTTY_KEY_TAB},
    {Qt::Key_Backspace, GHOSTTY_KEY_BACKSPACE}, {Qt::Key_Return, GHOSTTY_KEY_ENTER},
    {Qt::Key_Enter, GHOSTTY_KEY_NUMPAD_ENTER}, {Qt::Key_Insert, GHOSTTY_KEY_INSERT},
    {Qt::Key_Delete, GHOSTTY_KEY_DELETE}, {Qt::Key_Home, GHOSTTY_KEY_HOME}, {Qt::Key_End, GHOSTTY_KEY_END},
    {Qt::Key_Left, GHOSTTY_KEY_ARROW_LEFT}, {Qt::Key_Up, GHOSTTY_KEY_ARROW_UP},
    {Qt::Key_Right, GHOSTTY_KEY_ARROW_RIGHT}, {Qt::Key_Down, GHOSTTY_KEY_ARROW_DOWN},
    {Qt::Key_PageUp, GHOSTTY_KEY_PAGE_UP}, {Qt::Key_PageDown, GHOSTTY_KEY_PAGE_DOWN},
    {Qt::Key_Space, GHOSTTY_KEY_SPACE}};

GhosttyKey physicalKey(const QKeyEvent& key) {
    // What a key is named says more than its place where the two differ: a person may have Caps Lock as Escape, and
    // a program that types makes up a keyboard of its own.
    for (const auto& [name, found] : namedKeys)
        if (key.key() == name && !(key.modifiers() & Qt::KeypadModifier))
            return found;
    if (key.key() >= Qt::Key_F1 && key.key() <= Qt::Key_F25)
        return GhosttyKey(GHOSTTY_KEY_F1 + key.key() - Qt::Key_F1);
    if (key.key() >= Qt::Key_A && key.key() <= Qt::Key_Z)
        return GhosttyKey(GHOSTTY_KEY_A + key.key() - Qt::Key_A);
    // Wayland and X11 count the kernel's codes from 8.
    const quint32 code = key.nativeScanCode() - 8;
    const GhosttyKey found = code < physicalKeys.size() ? physicalKeys[code] : GHOSTTY_KEY_UNIDENTIFIED;
    // A sign at the place of Caps Lock is no Caps Lock. The keys that type signs are the first of the library's list.
    const bool sign = key.key() > Qt::Key_Space && key.key() < Qt::Key_Escape
        && !(key.modifiers() & Qt::KeypadModifier);
    return sign && found > GHOSTTY_KEY_SLASH ? GHOSTTY_KEY_UNIDENTIFIED : found;
}

} // namespace

GhosttyMods toMods(Qt::KeyboardModifiers held) {
    GhosttyMods mods = 0;
    for (const auto& [modifier, bit] : {std::pair{Qt::ShiftModifier, GHOSTTY_MODS_SHIFT},
             {Qt::ControlModifier, GHOSTTY_MODS_CTRL}, {Qt::AltModifier, GHOSTTY_MODS_ALT},
             {Qt::MetaModifier, GHOSTTY_MODS_SUPER}})
        if (held & modifier)
            mods |= bit;
    return mods;
}

void describeKey(GhosttyKeyEvent event, const QKeyEvent& key, char32_t plain, QByteArray& text) {
    const auto held = key.modifiers();
    const GhosttyMods mods = toMods(held);

    // The library wants the letter itself and works out what Ctrl makes of it. Qt gives the result.
    QString typed = key.text();
    const bool letter = key.key() > 0x20 && key.key() < Qt::Key_Escape;
    const QString named = letter ? QString::fromUcs4(reinterpret_cast<const char32_t*>(std::array{key.key()}.data()), 1)
                                 : key.key() == Qt::Key_Space ? QStringLiteral(" ") : QString();
    // Qt names a key by what it gives with Shift: 1 is ! then.
    const QString bare = letter && plain ? QString::fromUcs4(&plain, 1) : named.toLower();
    if (typed.isEmpty() || typed[0].unicode() < 0x20 || typed[0].unicode() == 0x7f)
        typed = held & Qt::ShiftModifier ? named : bare;
    text = typed.toUtf8();

    ghostty_key_event_set_action(event, key.type() == QEvent::KeyRelease ? GHOSTTY_KEY_ACTION_RELEASE
            : key.isAutoRepeat() ? GHOSTTY_KEY_ACTION_REPEAT : GHOSTTY_KEY_ACTION_PRESS);
    ghostty_key_event_set_key(event, physicalKey(key));
    ghostty_key_event_set_mods(event, mods);
    ghostty_key_event_set_consumed_mods(event, typed != bare ? mods & GHOSTTY_MODS_SHIFT : 0);
    ghostty_key_event_set_utf8(event, {reinterpret_cast<const uint8_t*>(text.constData()), size_t(text.size())});
    const auto sign = bare.toUcs4();
    ghostty_key_event_set_unshifted_codepoint(event, sign.isEmpty() ? 0 : sign[0]);
}
