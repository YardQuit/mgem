// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "Hyprland.hpp"

/// How one window stands out from the others: how dim it is, how strong its shadow is, and the black gap around it
/// where it floats over others. Hyprland has one strength for all workspaces, and at least half for the window that a
/// dialog belongs to; here each workspace has its own, which modes.lua gives.
class Depth : public IHyprWindowDecoration {
  public:
    explicit Depth(PHLWINDOW window);

    /// Adds what Lua calls, and follows what happens to the windows. Needs g_state and its handle.
    static void start();
    static void stop();

    SDecorationPositioningInfo getPositioningInfo() override;
    void                       onPositioningReply(const SDecorationPositioningReply& reply) override {}
    void draw(Render::CRenderContext& ctx, PHLMONITOR monitor, const float& alpha,
              const Render::SWindowRenderPresentation& presentation) override;
    eDecorationType  getDecorationType() override { return DECORATION_CUSTOM; }
    eDecorationLayer getDecorationLayer() override { return DECORATION_LAYER_BOTTOM; }
    uint64_t         getDecorationFlags() override { return DECORATION_NON_SOLID; }
    std::string      getDisplayName() override { return "mgem-depth"; }
    void             updateWindow(PHLWINDOW) override {}
    void             damageEntire() override {}
    /// Hyprland has just given the window its own dimming and colours.
    void             updateState() override;

    /// The window it is of, or nullptr once it has gone.
    PHLWINDOW window() const { return owningWindow(); }

    /// Updates how the window looks, if that has changed. `asked` has the windows that another asks something about.
    void follow(const std::vector<PHLWINDOW>& asked);

    /// Draws the gap, when its turn comes in the pass.
    void render(Render::CRenderContext& ctx, float alpha, const Render::SWindowRenderPresentation& presentation) const;

    /// The window with its frame and the gap, in units of length on the monitor.
    CBox place(const Render::SWindowRenderPresentation& presentation, const PHLMONITOR& monitor) const;

  private:
    /// From 0 to 1, but for the gap, which is in units of length.
    struct Look {
        float dim = 0, shadow = 0;
        int   gap = 0;
        bool  operator==(const Look&) const = default;
    };

    Look wanted(const std::vector<PHLWINDOW>& asked) const;
    void apply(const Look& look);

    Look            m_look;
    Time::steady_tp m_asked; ///< When a picture last had it looked at whether a film is played.
};
