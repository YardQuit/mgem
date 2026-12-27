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

int main() {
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
