// SPDX-License-Identifier: GPL-3.0-or-later
//
// Checks where the parts of a frame are, on screens of several scales.
#include "Measures.hpp"

#include <cstdio>

using namespace Measures;

static int failed = 0;

static void check(const char* what, bool right) {
    std::printf("%s %s\n", right ? "PASS" : "FAIL", what);
    if (!right) failed = 1;
}

/// Returns the parts of a window of 400 x 300 units whose contents begin at 100, 100.
static Parts at(double scale, Form form) {
    const Pixels pixels{scale};
    const int title = titleHeight(form, 14), edge = edgeHeight(form);
    const Box window{pixels.of(100), pixels.of(100), pixels.of(400), pixels.of(300)};
    const int top = pixels.of(100 - title);
    return partsOf(form, {window.x, top, window.w, pixels.of(400 + edge) - top}, window, pixels);
}

/// Whether the parts of a stack fill its title from end to end, each with room to be pressed.
static bool meet(const StackParts& parts, const Box& title, int line) {
    int x = title.x;
    for (const auto& tab : parts.tabs) {
        const bool inside = tab.middle.x >= tab.box.x && tab.middle.x + tab.middle.w <= tab.box.x + tab.box.w
            && tab.closeBox.w <= tab.box.w;
        if (tab.box.x != x || tab.box.w < 3 || !inside) return false;
        x += tab.box.w + line;
    }
    return x == parts.fullBox.x && x + parts.fullBox.w == title.x + title.w;
}

static void stacks() {
    const Box  title{100, 72, 600, 28};
    const auto three = stackPartsOf(Form::Slim, title, 3, 1, {1});
    check("three windows have equal parts", three.tabs[0].box == Box{100, 72, 190, 27} && three.tabs[1].box == Box{291, 72, 189, 27}
        && three.tabs[2].box == Box{481, 72, 190, 27});
    check("each with a close box", three.tabs[0].closeBox == Box{100, 72, 28, 27} && three.tabs[2].closeBox == Box{481, 72, 28, 27});
    check("and full at the right, in every form", three.fullBox == Box{672, 72, 28, 27});
    check("the name is beside the close box", three.tabs[0].middle == Box{128, 79, 154, 13});

    const auto eight = stackPartsOf(Form::Full, title, 8, 4, {1});
    bool       only  = true;
    for (int index = 0; index < 8; ++index) only = only && eight.tabs[index].closeBox.empty() == (index != 4);
    check("of eight the one in front has more room", eight.tabs[4].box.w == 119 && eight.tabs[0].box.w < 70);
    check("and only it a close box", only);

    const auto one = stackPartsOf(Form::Thin, title, 1, 0, {1});
    check("one alone has all of it", one.tabs.size() == 1 && one.tabs[0].box.w == 571);

    for (const double scale : {1.0, 1.25, 1.5, 1.75, 2.0, 3.0}) {
        const Pixels pixels{scale};
        bool         whole = true;
        for (const int width : {120, 333, 623, 1258}) {
            const Box wide{pixels.of(11), pixels.of(40), pixels.of(width), pixels.of(28)};
            for (int count = 1; count <= 12; ++count) {
                for (int front = 0; front < count; ++front)
                    whole = whole && meet(stackPartsOf(Form::Full, wide, count, front, pixels), wide, pixels.line());
            }
        }
        char what[80];
        std::snprintf(what, sizeof what, "the parts of a stack meet at scale %g", scale);
        check(what, whole);
    }

    const Box  low{100, 72, 300, titleHeight(Form::Ruler, 14)};
    const auto ruler = stackPartsOf(Form::Ruler, low, 3, 1, {1});
    check("a ruler has a thin line for each window", ruler.tabs[0].middle == Box{112, 79, 88, 1});
    check("and a thick one for the one in front", ruler.tabs[1].middle == Box{206, 77, 88, 5});
    check("it is pressed from end to end", ruler.tabs[0].box.x == 100 && ruler.tabs[2].box.x + ruler.tabs[2].box.w == 400);
    check("it has no boxes", ruler.tabs[1].closeBox.empty() && ruler.fullBox.empty());
    const auto many = stackPartsOf(Form::Ruler, {0, 0, 60, 14}, 30, 3, {1});
    check("many windows all have a line", std::ranges::all_of(many.tabs, [](const Tab& tab) { return tab.middle.w > 0 && tab.box.w > 0; }));
    check("no windows and no title have no parts", stackPartsOf(Form::Full, title, 0, 0, {1}).tabs.empty()
        && stackPartsOf(Form::Full, {}, 3, 0, {1}).tabs.empty());
}

int main() {
    stacks();
    const Parts full = at(1, Form::Full);
    check("the title is as high as in the toolkit", full.title == Box{100, 72, 400, 28});
    check("close is at the left", full.closeBox == Box{100, 72, 28, 27});
    check("full is at the right", full.fullBox == Box{472, 72, 28, 27});
    check("the lines are between them", full.middle == Box{128, 79, 344, 13});
    check("the edge is under the contents", full.edge == Box{100, 400, 400, 17});
    check("the sizer is in its corner", full.sizer == Box{484, 401, 16, 16});

    check("a strip has only close", !at(1, Form::Slim).closeBox.empty() && at(1, Form::Slim).fullBox.empty());
    check("a grid has no boxes", at(1, Form::Thin).closeBox.empty() && at(1, Form::Thin).fullBox.empty());
    check("both have no edge", at(1, Form::Slim).edge.empty() && at(1, Form::Thin).sizer.empty());
    check("a dialog has close and no sizer", !at(1, Form::Accessory).closeBox.empty() && at(1, Form::Accessory).sizer.empty());
    check("no frame has no parts", at(1, Form::None).title.empty());

    for (const double scale : {1.0, 1.25, 1.5, 1.75, 2.0, 3.0}) {
        const Parts parts = at(scale, Form::Full);
        const bool whole = parts.closeBox.x + parts.closeBox.w == parts.middle.x
            && parts.middle.x + parts.middle.w == parts.fullBox.x
            && parts.sizer.x + parts.sizer.w == parts.edge.x + parts.edge.w
            && parts.sizer.y + parts.sizer.h == parts.edge.y + parts.edge.h;
        char what[64];
        std::snprintf(what, sizeof what, "the parts meet at scale %g", scale);
        check(what, whole);
    }
    check("a thin line at 1.5 is one pixel", Pixels{1.5}.line() == 1 && Pixels{2}.line() == 2);

    check("a short name is in the middle", nameBox({0, 0, 300, 13}, 75, {1}) == Box{100, 0, 100, 13});
    check("a long name stays between the boxes", nameBox({10, 0, 300, 13}, 900, {1}) == Box{10, 0, 300, 13});

    const Parts tiny = partsOf(Form::Full, {0, 0, 20, 60}, {0, 28, 20, 15}, {1});
    check("a tiny window keeps both boxes apart", tiny.closeBox.w + tiny.fullBox.w <= 20 && tiny.middle.w == 0);
    check("a name has no room there", nameRoom(tiny.middle, {1}) == 0);

    check("names of forms", formFrom("slim") == Form::Slim && formFrom("none") == Form::None && !formFrom("Full"));
    return failed;
}
