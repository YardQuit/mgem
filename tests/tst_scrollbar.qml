// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit

Item {
    width: 400
    height: 332

    GridView {
        id: grid
        width: 300
        height: 300
        cellWidth: 100
        cellHeight: 100
        model: 90
        delegate: Item {}
    }

    // Track of 300, contents of 3000: the bar is 30 long and has 270 to move in.
    ScrollBar {
        id: bar
        x: 320
        width: 16
        height: 332
        flickable: grid
    }

    ScrollBar {
        id: thin
        x: 360
        height: 300
        overlay: true
        flickable: grid
    }

    TestCase {
        name: "ScrollBar"
        when: windowShown

        function init() {
            grid.model = 90;
            bar.moveTo(0);
        }

        function test_length_shows_how_much_is_in_view() {
            compare(bar.most, 2700);
            compare(bar.thumbLength, 30);
        }

        function test_bar_stays_long_enough_to_grab() {
            grid.model = 20000;
            compare(bar.thumbLength, 24);
            bar.moveTo(1e9);
            compare(bar.position, bar.most);
        }

        function test_move_stays_within_the_contents() {
            bar.moveTo(-50);
            compare(grid.contentY, 0);
            bar.moveTo(9999);
            compare(grid.contentY, 2700);
        }

        function test_drag() {
            mousePress(bar, 8, 16 + 10);
            mouseMove(bar, 8, 16 + 10 + 135);
            compare(grid.contentY, 1350);
            mouseMove(bar, 8, 900);
            compare(grid.contentY, 2700);
            mouseRelease(bar, 8, 900);
        }

        function test_press_in_track_moves_a_page() {
            mouseClick(bar, 8, 250);
            tryCompare(grid, "contentY", 270);
            wait(300);
            compare(grid.contentY, 270);
        }

        function test_held_page_stops_at_the_pointer() {
            mousePress(bar, 8, 16 + 100);
            wait(1800);
            const start = bar.thumbAt(bar.position);
            mouseRelease(bar, 8, 16 + 100);
            verify(start <= 100 && start + bar.thumbLength > 100, "bar at " + start);
        }

        function test_arrows() {
            mouseClick(bar, 8, 324);
            tryCompare(grid, "contentY", 60);
            mouseClick(bar, 8, 8);
            tryCompare(grid, "contentY", 0);
        }

        function test_quick_presses_add_up() {
            mouseClick(bar, 8, 324);
            mouseClick(bar, 8, 324);
            mouseClick(bar, 8, 324);
            tryCompare(grid, "contentY", 180);
        }

        function test_held_arrow_goes_on() {
            mousePress(bar, 8, 324);
            tryVerify(() => grid.contentY > 300);
            mouseRelease(bar, 8, 324);
        }

        function test_nothing_to_scroll() {
            grid.model = 3;
            compare(bar.most, 0);
            verify(!thin.visible);
            verify(bar.visible);
            mouseClick(bar, 8, 324);
            wait(50);
            compare(grid.contentY, 0);
        }

        function test_overlay_drags() {
            verify(thin.visible);
            mousePress(thin, 6, 10);
            mouseMove(thin, 6, 10 + 135);
            compare(grid.contentY, 1350);
            mouseRelease(thin, 6, 145);
        }

        function test_without_contents() {
            bar.flickable = null;
            mouseClick(bar, 8, 324);
            bar.page(1);
            compare(bar.position, 0);
            bar.flickable = grid;
        }
    }
}
