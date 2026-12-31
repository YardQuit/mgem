// SPDX-License-Identifier: GPL-3.0-or-later
//
// Began as hyprbars, whose licence is in LICENSE.hyprbars.
#include "Mouse.hpp"
#include "Frame.hpp"

#include <linux/input-event-codes.h>
#include <lua.hpp>

namespace {

/// A button that was pressed on a frame and is still down.
struct Press {
    WP<Frame> frame; ///< The one that shows it.
    Spot      spot;
    uint32_t  button   = 0;
    bool      dragging = false;
};
std::optional<Press> held;
bool                 overSizer = false;
uint32_t             touched   = 0; ///< How often a button was pressed or let go, or something was scrolled.

/// What Lua calls as hl.plugin.mgem_frame.touches(). Returns a number that is another one after each click and each
/// scrolling, or nil while a button is held.
int touches(lua_State* lua) {
    if (held || g_pInputManager->hasHeldButtons())
        lua_pushnil(lua);
    else
        lua_pushinteger(lua, touched);
    return 1;
}

/// Whether a menu of X11 is at this place. Hyprland says that the window in use is there.
bool onX11Menu(const Vector2D& place) {
    return std::ranges::any_of(Desktop::windowState()->windows(), [&](const auto& window) {
        return validMapped(window) && !window->isHidden() && window->backend().isX11()
            && window->backend().traits().overrideRedirect && window->getWindowMainSurfaceBox().containsPoint(place);
    });
}

/// Whether something is over the windows at this place: the menu bar, a menu, a list of letters
/// to choose from.
bool covered(const Vector2D& place) {
    const auto MONITOR = State::monitorState()->query().vec(place).run();
    if (!MONITOR || onX11Menu(place) || g_pInputManager->m_relay.popupFromCoords(place))
        return true;
    const auto HITS = Desktop::viewState()->hitTest();
    PHLLS      found;
    Vector2D   local;
    if (HITS.layerPopupSurfaceAt(place, MONITOR, &local, &found))
        return true;
    for (const auto LAYER : {ZWLR_LAYER_SHELL_V1_LAYER_TOP, ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY}) {
        if (HITS.layerSurfaceAt(place, &MONITOR->m_layerSurfaceLayers[LAYER], &local, &found); found)
            return true;
    }
    return false;
}

/// Returns the frame that a press at this place is on, and what it is for.
std::pair<SP<Frame>, Spot> frameAt(const Vector2D& place) {
    // The windows are still there under a locked screen, and while the mouse is lent to another
    // computer the pointer stands still.
    if (g_pSessionLockManager->isSessionLocked() || PROTO::inputCapture->isCaptured() || g_pInputManager->getClickMode() == CLICKMODE_KILL)
        return {};
    const auto WINDOW = Desktop::viewState()->hitTest().windowAt(
        place, Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING);
    const auto FRAME = WINDOW ? frameOf(WINDOW) : nullptr;
    const auto SPOT  = FRAME ? FRAME->spotAt(place) : Spot{};
    if (SPOT.part == Part::None || WINDOW->hasPopupAt(place) || covered(place))
        return {};
    // A menu that is open takes the press, and closes.
    if (g_pSeatManager->m_seatGrab && !g_pSeatManager->m_seatGrab->accepts(WINDOW->backend().surface()))
        return {};
    return {FRAME, SPOT};
}

/// Forgets the press, and ends what it had begun.
void letGo() {
    if (!held)
        return;
    if (held->dragging)
        g_layoutManager->endDragTarget();
    if (const auto FRAME = held->frame.lock())
        FRAME->press({});
    held.reset();
}

void down(const IPointer::SButtonEvent& event, Event::SCallbackInfo& info) {
    // A mouse that was taken away never let go. Its press must not take the end of this one.
    if (held && held->button == event.button)
        letGo();
    // With a key held it is one of the shortcuts, such as Super and dragging.
    if (held || g_pInputManager->getModsFromAllKBs())
        return;
    const auto [FRAME, SPOT] = frameAt(g_pInputManager->getMouseCoordsInternal());
    if (!FRAME)
        return;

    info.cancelled = true;
    held           = Press{FRAME, event.button == BTN_LEFT ? SPOT : Spot{}, event.button};
    // A press on a window's part of a stack brings it to the front. One on its close box leaves it where it is.
    const auto WINDOW = SPOT.part == Part::Close ? FRAME->window() : SPOT.window.lock();
    // The desktop can have the keyboard while the window still counts as the one in use.
    if (Desktop::focusState()->window() != WINDOW || Desktop::focusState()->surface() != WINDOW->backend().surface())
        Desktop::focusState()->fullWindowFocus(WINDOW, Desktop::FOCUS_REASON_CLICK);
    if (WINDOW->isFloating())
        Desktop::windowState()->raise(WINDOW);
    if (held->spot.part == Part::Close || held->spot.part == Part::Full || held->spot.part == Part::Sizer)
        FRAME->press(held->spot);
}

void up(const IPointer::SButtonEvent& event, Event::SCallbackInfo& info) {
    if (!held || held->button != event.button)
        return;
    info.cancelled   = true;
    const auto PRESS = *held;
    letGo();
    const auto FRAME  = PRESS.frame.lock();
    const auto WINDOW = PRESS.spot.window.lock();
    if (PRESS.dragging || !FRAME || !validMapped(WINDOW) || g_pSessionLockManager->isSessionLocked()
        || FRAME->spotAt(g_pInputManager->getMouseCoordsInternal()) != PRESS.spot)
        return;
    if (PRESS.spot.part == Part::Close)
        (void)Config::Actions::closeWindow(WINDOW);
    else if (PRESS.spot.part == Part::Full)
        (void)Config::Actions::fullscreenWindow(Fullscreen::FSMODE_MAXIMIZED, true, WINDOW);
}

void drag() {
    if (g_pSessionLockManager->isSessionLocked()) {
        letGo();
        return;
    }
    const auto WINDOW = held->spot.window.lock();
    if (held->dragging || !validMapped(WINDOW) || !WINDOW->isFloating() || Fullscreen::controller()->isFullscreen(WINDOW))
        return;
    if (held->spot.part == Part::Title)
        g_layoutManager->beginDragTarget(WINDOW->layoutTarget(), MBIND_MOVE);
    else if (held->spot.part == Part::Sizer)
        g_layoutManager->beginDragTarget(WINDOW->layoutTarget(), MBIND_RESIZE, Layout::CORNER_BOTTOMRIGHT);
    else
        return;
    held->dragging = true;
}

/// Shows over the sizer that it can be dragged.
void showSizer(const Vector2D& place) {
    // Which window is on top is asked only when the pointer is at some sizer, since this runs
    // each time the mouse moves.
    const bool NEAR = std::ranges::any_of(g_state->frames, [&](const auto& frame) {
        return frame && frame->form() == Measures::Form::Full && frame->spotAt(place).part == Part::Sizer;
    });
    const bool OVER = NEAR && frameAt(place).second.part == Part::Sizer;
    if (OVER == overSizer)
        return;
    overSizer = OVER;
    if (OVER)
        Pointer::Cursor::overrideController->setOverride("nwse-resize", Pointer::Cursor::CURSOR_OVERRIDE_UNKNOWN);
    else
        Pointer::Cursor::overrideController->unsetOverride(Pointer::Cursor::CURSOR_OVERRIDE_UNKNOWN);
}

}

void Mouse::start() {
    auto& events = Event::bus()->m_events.input.mouse;
    g_state->listeners.push_back(events.button.listen([](IPointer::SButtonEvent event, Event::SCallbackInfo& info) {
        ++touched;
        if (event.state == WL_POINTER_BUTTON_STATE_PRESSED)
            down(event, info);
        else
            up(event, info);
    }));
    g_state->listeners.push_back(events.move.listen([](Vector2D place, Event::SCallbackInfo&) {
        if (held)
            drag();
        else
            showSizer(place);
    }));
    g_state->listeners.push_back(events.axis.listen([](IPointer::SAxisEvent event, Event::SCallbackInfo&) {
        // Fingers that are lifted after scrolling send one without a distance.
        if (event.delta != 0)
            ++touched;
    }));
    HyprlandAPI::addLuaFunction(g_state->handle, "mgem_frame", "touches", touches);
}

void Mouse::stop() {
    letGo();
    if (overSizer)
        Pointer::Cursor::overrideController->unsetOverride(Pointer::Cursor::CURSOR_OVERRIDE_UNKNOWN);
}
