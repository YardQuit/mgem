// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit

Item {
    width: 500
    height: 400

    Frame {
        id: frame
        width: 401
        height: 301
        title: "Home/library/"
        info: "70 items."
        flickable: page

        Flickable {
            id: page
            anchors.fill: parent
            contentWidth: width
            contentHeight: 2000
        }
    }

    SignalSpy { id: closes; target: frame; signalName: "closeRequested" }
    SignalSpy { id: fulls; target: frame; signalName: "fullRequested" }
    SignalSpy { id: moves; target: frame; signalName: "moveRequested" }
    SignalSpy { id: resizes; target: frame; signalName: "resizeRequested" }

    TestCase {
        name: "Frame"
        when: windowShown

        function cleanup() { Theme.fontSize = 14; }

        function test_title_is_in_the_middle_of_its_bar() {
            const title = findChild(frame, "titleText"), box = findChild(frame, "closeBox");
            for (const size of [10, 14, 20]) {
                Theme.fontSize = size;
                const middle = title.mapToItem(frame, 0, title.height / 2).y;
                const wanted = box.mapToItem(frame, 0, box.height / 2).y;
                verify(Math.abs(middle - wanted) <= 1, `at ${size}: ${middle}, not ${wanted}`);
            }
        }

        function init() {
            frame.form = Frame.Full;
            frame.resizable = false;
            frame.ratio = 1;
            frame.info = "70 items.";
            [closes, fulls, moves, resizes].forEach(spy => spy.clear());
        }

        function test_a_thin_bar_is_as_long_as_what_it_scrolls() {
            const bar = findChild(frame, "verticalBar"), view = findChild(frame, "view");
            const ends = () => [bar.y - view.y, view.y + view.height - bar.y - bar.height];
            page.anchors.topMargin = 40;
            page.anchors.bottomMargin = 50;
            compare(ends(), [0, 0], "the bar of a full frame is part of the frame");
            frame.form = Frame.Accessory;
            compare(ends(), [46, 56]);
            page.anchors.topMargin = page.anchors.bottomMargin = 0;
            compare(ends(), [6, 6]);
        }

        function test_parts_data() {
            return [
                { tag: "full", form: Frame.Full, close: true, full: true, info: true, sizer: true, overlay: false },
                { tag: "slim", form: Frame.Slim, close: true, full: false, info: true, sizer: false, overlay: true },
                { tag: "thin", form: Frame.Thin, close: false, full: false, info: false, sizer: false, overlay: true },
                { tag: "clean", form: Frame.Clean, close: false, full: false, info: false, sizer: false,
                  overlay: true },
                { tag: "accessory", form: Frame.Accessory, close: true, full: false, info: false, sizer: false,
                  overlay: true }
            ];
        }

        function test_parts(row) {
            frame.form = row.form;
            compare(findChild(frame, "closeBox").visible, row.close);
            compare(findChild(frame, "fullBox").visible, row.full);
            compare(findChild(frame, "infoLine").visible, row.info);
            compare(findChild(frame, "sizer").visible, row.sizer);
            compare(findChild(frame, "verticalBar").overlay, row.overlay);
        }

        function test_clean_gives_the_contents_everything() {
            frame.form = Frame.Clean;
            compare(page.width, frame.width);
            compare(page.height, frame.height);
        }

        function test_no_info_no_line() {
            const before = page.height;
            frame.info = "";
            compare(page.height, before + 25);
        }

        function test_buttons() {
            mouseClick(findChild(frame, "closeBox"));
            mouseClick(findChild(frame, "closeBox"), 5, 5, Qt.LeftButton, Qt.ShiftModifier);
            compare(closes.signalArguments.map(given => given[0]), [false, true], "Shift asks for more");
            mouseClick(findChild(frame, "fullBox"));
            compare(fulls.count, 1);
            mouseDrag(findChild(frame, "sizer"), 8, 8, 30, 30);
            compare(resizes.count, 1);
            compare(moves.count, 0);
        }

        function test_accessory_with_a_sizer() {
            frame.form = Frame.Accessory;
            frame.resizable = true;
            mouseDrag(findChild(frame, "sizer"), 8, 8, 30, 30);
            compare(resizes.count, 1);
            frame.form = Frame.Slim;
            verify(!findChild(frame, "sizer").visible, "in a strip the desktop sets the size");
        }

        function test_a_tag_stands_before_the_title() {
            const title = findChild(frame, "titleText"), mark = findChild(frame, "titleTag");
            const left = item => item.mapToItem(frame, 0, 0).x;
            const usual = frame.title;
            verify(!mark.visible);
            frame.tag = "ssh: box";
            for (const form of [Frame.Full, Frame.Slim, Frame.Thin])
                for (const style of Titles.names()) {
                    Theme.titleStyle = Theme.tiledTitleStyle = style;
                    for (const focused of [true, false]) {
                        frame.form = form;
                        frame.focused = focused;
                        const at = `${style}, form ${form}, focused ${focused}`;
                        verify(mark.visible, at);
                        verify(Qt.colorEqual(mark.color, Theme.accent), at);
                        verify(left(mark) + mark.width <= left(title), at);
                        compare(findChild(frame, "tagText").text, "ssh: box");
                    }
                }
            // A title of any length takes no room from the tag.
            const wide = mark.width;
            frame.title = "ssh: elsewhere ".repeat(50);
            compare(mark.width, wide);
            verify(left(mark) + mark.width <= left(title));
            frame.title = "";
            verify(mark.visible);
            frame.title = usual;
            frame.focused = true;
            Theme.titleStyle = "lines";
            Theme.tiledTitleStyle = "ink";
            frame.tag = "";
            verify(!mark.visible);
        }

        function test_title_moves_the_window() {
            mouseDrag(frame, 120, 14, 60, 30);
            compare(moves.count, 1);
            compare(closes.count, 0);
        }

        function test_title_stays_put_in_a_grid() {
            frame.form = Frame.Thin;
            mouseDrag(frame, 120, 14, 60, 30);
            compare(moves.count, 0);
        }

        function test_title_is_cut_only_when_too_long_data() {
            return test_edges_on_whole_pixels_data();
        }

        function test_title_is_cut_only_when_too_long(row) {
            frame.ratio = row.ratio;
            const text = findChild(frame, "titleText");
            for (const title of ["Calc", "readme.txt", "Home/library/", "Home/projects/", "notes"]) {
                frame.title = title;
                verify(!text.truncated, title);
            }
            frame.title = "a/very/long/path/".repeat(8);
            verify(text.truncated);
            frame.title = "Home/library/";
        }

        function test_edges_on_whole_pixels_data() {
            return [{ tag: "1", ratio: 1 }, { tag: "1.25", ratio: 1.25 }, { tag: "1.5", ratio: 1.5 },
                    { tag: "2", ratio: 2 }];
        }

        function test_edges_on_whole_pixels(row) {
            frame.ratio = row.ratio;
            for (const name of ["view", "verticalBar", "horizontalBar", "sizer", "closeBox", "fullBox"]) {
                const item = findChild(frame, name), at = item.mapToItem(frame, 0, 0);
                for (const value of [at.x, at.y, at.x + item.width, at.y + item.height])
                    fuzzyCompare(value * row.ratio, Math.round(value * row.ratio), 1e-6, name);
            }
        }
    }
}
