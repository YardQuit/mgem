// SPDX-License-Identifier: GPL-3.0-or-later
//
// Began as hyprbars, whose licence is in LICENSE.hyprbars.
#pragma once

#include "Drawing.hpp"
#include "Hyprland.hpp"
#include "Measures.hpp"
#include "Titles.hpp"

#include <vector>

/// The parts of a frame that a press can be on.
enum class Part { None, Title, Close, Full, Sizer };

/// A part of a frame, and the window that it is for: in the title of a stack each window has a part.
struct Spot {
    Part         part = Part::None;
    PHLWINDOWREF window;

    bool operator==(const Spot& other) const { return part == other.part && window.lock() == other.window.lock(); }
};

/// The windows that share the place of one, in the order of their stack.
struct Stack {
    std::vector<PHLWINDOW> windows; ///< Empty for a window that is in no stack.
    int                    front = 0;

    explicit Stack(const PHLWINDOW& window);
};

class Brush;
class Depth;
class TitleStyle;

/// The frame around one window: its title, and in Desktop mode an edge with the sizer. Hyprland
/// draws the outer line, the corners and the shadow. The windows of a stack have one title, which
/// the frame of the one in front draws. The others are not drawn.
class Frame : public IHyprWindowDecoration {
  public:
    explicit Frame(PHLWINDOW window);

    SDecorationPositioningInfo getPositioningInfo() override;
    void                       onPositioningReply(const SDecorationPositioningReply& reply) override {}
    void draw(Render::CRenderContext& ctx, PHLMONITOR monitor, const float& alpha,
              const Render::SWindowRenderPresentation& presentation) override;
    eDecorationType  getDecorationType() override { return DECORATION_CUSTOM; }
    eDecorationLayer getDecorationLayer() override { return DECORATION_LAYER_UNDER; }
    uint64_t         getDecorationFlags() override { return DECORATION_ALLOWS_MOUSE_INPUT | DECORATION_PART_OF_MAIN_WINDOW; }
    std::string      getDisplayName() override { return "mgem-frame"; }
    void             updateWindow(PHLWINDOW) override { damageEntire(); }
    void             damageEntire() override;

    /// The window the frame is around, or nullptr once it has gone.
    PHLWINDOW window() const { return owningWindow(); }
    Measures::Form form() const { return m_form; }

    /// Looks again which form the window is to have, and makes room for it.
    void refresh();

    /// Draws the name anew: the colours, the font or the name have changed.
    void forgetName() { m_name = {}; }

    /// Returns what is at a place on the desktop. Does not look whether something covers it.
    Spot spotAt(const Vector2D& place) const;

    /// Shows a box as pressed, or none with an empty spot.
    void press(const Spot& spot);

    /// Draws the frame, when its turn comes in the pass.
    void render(Render::CRenderContext& ctx, float alpha, const Render::SWindowRenderPresentation& presentation);

    /// The room the frame takes, with the window, in units of length on the monitor.
    CBox place(const Render::SWindowRenderPresentation& presentation, const PHLMONITOR& monitor) const;

    /// Whether the window gets its frame from here. A program that draws its own does not, but for one in a stack.
    bool wanted() const;

  private:
    struct Name {
        std::string          text;
        CHyprColor           ink;
        bool                 strong = false;
        int                  room   = 0;
        double               scale  = 0;
        bool                 made   = false; ///< Also when there turned out to be nothing to draw.
        SP<Render::ITexture> texture;
    };

    /// What a window rule of the plugin says for the window, or nullptr if none does.
    const std::string* ruled(Desktop::Rule::CWindowRuleEffectContainer::storageType rule) const;

    Measures::Form  wantedForm() const;
    Measures::Parts parts(const Render::SWindowRenderPresentation& presentation, const PHLMONITOR& monitor,
                          Measures::Box& outer, Measures::Box& inner) const;
    /// Draws the name of the window in the middle of a title, on `paper`.
    void            drawName(Brush& brush, const Measures::Box& middle, const CHyprColor& ink, const CHyprColor& paper, bool strong,
                             int pad, double scale);
    void            drawTabs(Brush& brush, const Stack& stack, const Measures::Box& outer, const Measures::Box& title, int round,
                             float power, bool focused, double scale);
    void            drawMark(Brush& brush, const Measures::Box& box, const Spot& spot, Drawing::Mark mark, const CHyprColor& ink,
                             const CHyprColor& paper, double scale) const;
    void            drawPattern(Brush& brush, const Measures::Box& middle, const CHyprColor& pen, double scale) const;
    TitleStyle&     titleStyle() const;

    Measures::Form            m_form     = Measures::Form::None;
    int                       m_fontSize = 0;
    bool                      m_ours; ///< False for a program of X11 that draws its own frame.
    Spot                      m_pressed;
    Name                      m_name;
    UP<SEventLoopDoLaterLock> m_later; ///< Set while refresh is about to be called.
    Time::steady_tp           m_asked; ///< When a picture last had it looked at who draws the frame.
};

/// The style of the active window's title, as one of the plugin's settings has it.
class TitleStyle {
  public:
    /// `usual` is the style where nothing was set, and where what was set cannot be read.
    TitleStyle(const char* name, const char* description, const char* usual);

    /// Looks whether the setting has changed since the last time, and reads it if so.
    const Titles::Style& style();
    /// The text of what style() returned last: the usual one where the setting cannot be read.
    const std::string&         text() const { return m_text; }
    SP<Config::Values::IValue> setting() const { return m_setting; }

  private:
    SP<Config::Values::CStringValue> m_setting;
    std::string                      m_set; ///< The setting as it was the last time.
    std::string                      m_usual, m_text;
    Titles::Style                    m_style;
};

/// A colour of one's own for parts of the title of a stack, and that of what is drawn on it. Both are
/// clear where the theme's look stays.
struct Fill {
    SP<Config::Values::CColorValue> back, ink;
};

/// What all frames share.
struct Shared {
    HANDLE                                  handle = nullptr;
    Desktop::Rule::CWindowRuleEffectContainer::storageType formRule = 0, alwaysRule = 0;
    std::vector<WP<Frame>>                  frames;
    std::vector<WP<Depth>>                  depths;
    UP<SEventLoopDoLaterLock>               depthsLater; ///< Set while all of these are about to be looked at.
    SP<Config::Values::CColorValue>         paper, ink, dim;
    Fill                                    stackActive, stackOther; ///< Of the window in front, and of the others.
    SP<Config::Values::CStringValue>        font;
    SP<Config::Values::CIntValue>           fontSize;
    UP<TitleStyle>                          title, tiledTitle; ///< Of windows that float, and of the others.
    std::vector<CHyprSignalListener>        listeners;
};
inline UP<Shared> g_state;

/// Returns the frame of a window, or nullptr.
SP<Frame> frameOf(const PHLWINDOW& window);

/// Returns the open window with this address, written as Hyprland's Lua has it, or nullptr.
PHLWINDOW windowAt(const std::string& address);
