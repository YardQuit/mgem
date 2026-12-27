// SPDX-License-Identifier: GPL-3.0-or-later
#include "Decorations.hpp"

// Hyprland answers every program that the desktop draws the frame, and has no way for a plugin
// to ask which programs heard it. These open five of its private members for reading, by the
// rule that access is not checked where a template is instantiated.
template <auto Member, typename Tag>
struct Opened {
    friend constexpr auto member(Tag) { return Member; }
};
#define OPEN(NAME, CLASS, MEMBER)                                                                                       \
    struct NAME {                                                                                                      \
        friend constexpr auto member(NAME);                                                                            \
    };                                                                                                                 \
    template struct Opened<&CLASS::MEMBER, NAME>

OPEN(ToplevelResource, CXDGToplevelResource, m_resource);
OPEN(XdgDecorations, CXDGDecorationProtocol, m_decorations);
OPEN(KdeDecorations, CServerDecorationKDEProtocol, m_decos);
OPEN(X11Surface, Desktop::View::CX11Backend, m_xwaylandSurface);
OPEN(XConnection, CXWM, m_connection);

/// Whether the program has asked who draws the frame, by the protocol made for it. It has to
/// follow the answer.
static bool askedByXdg(const SP<CWLSurfaceResource>& surface) {
    if (!PROTO::xdgDecoration || surface->m_role->role() != SURFACE_ROLE_XDG_SHELL)
        return false;
    const auto XDG = static_cast<CXDGSurfaceRole*>(surface->m_role.get())->m_xdgSurface.lock();
    const auto TOPLEVEL = XDG ? XDG->m_toplevel.lock() : nullptr;
    if (!TOPLEVEL)
        return false;
    const auto& RESOURCE = (*TOPLEVEL).*member(ToplevelResource{});
    return RESOURCE && ((*PROTO::xdgDecoration).*member(XdgDecorations{})).contains(RESOURCE->resource());
}

/// Whether the program leaves the frame to the desktop by KDE's older protocol. GTK says there
/// that it draws its own when a window has a header bar, and then draws it whatever the answer.
static bool leftByKde(const SP<CWLSurfaceResource>& surface) {
    static constexpr uint32_t OWN = 1; // org_kde_kwin_server_decoration.mode.client
    if (!PROTO::serverDecorationKDE)
        return false;
    for (const auto& decoration : (*PROTO::serverDecorationKDE).*member(KdeDecorations{})) {
        if (decoration->m_surf == surface)
            return decoration->m_mostRecentlyRequested != OWN;
    }
    return false;
}

bool drawsOwnOverX11(const PHLWINDOW& window) {
    // _MOTIF_WM_HINTS is five numbers. The second bit of the first says that the third is given,
    // which is 0 for no frame.
    static constexpr uint32_t HAS_DECORATIONS = 1 << 1;
    if (!window->backend().isX11() || !g_pXWayland || !g_pXWayland->m_wm)
        return false;
    const auto  SURFACE = (static_cast<Desktop::View::CX11Backend&>(window->backend()).*member(X11Surface{})).lock();
    const auto& KEPT = (*g_pXWayland->m_wm).*member(XConnection{});
    if (!SURFACE || !KEPT)
        return false;
    xcb_connection_t* const CONNECTION = *KEPT;
    const auto ATOM  = HYPRATOMS["_MOTIF_WM_HINTS"];
    const auto REPLY = std::unique_ptr<xcb_get_property_reply_t, decltype(&free)>{
        xcb_get_property_reply(CONNECTION, xcb_get_property(CONNECTION, 0, SURFACE->m_xID, ATOM, ATOM, 0, 5), nullptr), free};
    if (!REPLY || REPLY->format != 32 || xcb_get_property_value_length(REPLY.get()) < 12)
        return false;
    const auto* HINTS = static_cast<const uint32_t*>(xcb_get_property_value(REPLY.get()));
    return (HINTS[0] & HAS_DECORATIONS) && HINTS[2] == 0;
}

bool leavesFrameToUs(const PHLWINDOW& window) {
    if (window->backend().traits().suggestsNoBorder)
        return false; // a menu, a tooltip or a splash screen of X11
    if (window->backend().isX11())
        return true;
    const auto SURFACE = window->backend().surface();
    return SURFACE && SURFACE->m_role && (askedByXdg(SURFACE) || leftByKde(SURFACE));
}
