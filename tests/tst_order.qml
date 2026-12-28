// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Pdf/Order.js" as Order

TestCase {
    name: "Order"

    function pages(order: var): var {
        return order.map(entry => entry.page);
    }

    function test_turned() {
        const order = Order.start(3);
        compare(Order.turned(order, [0, 2], 90).map(entry => entry.turn), [90, 0, 90]);
        compare(Order.turned(Order.turned(order, [1], -90), [1], -90)[1], { page: 1, turn: 180 });
        verify(!Order.changed(order, 3), "what is given stays as it is");
        verify(!Order.changed(Order.turned(Order.turned(order, [1], 270), [1], 90), 3), "once around is no change");
    }

    function test_without() {
        const order = Order.without(Order.start(4), [1, 3]);
        compare(pages(order), [0, 2]);
        verify(Order.changed(order, 4));
        verify(Order.changed(Order.without(Order.start(4), [3]), 4), "the last one too");
    }

    function test_moved_data() {
        return [
            { tag: "on", chosen: [0], to: 2, pages: [1, 0, 2, 3, 4], after: [1] },
            { tag: "back", chosen: [3], to: 1, pages: [0, 3, 1, 2, 4], after: [1] },
            { tag: "to the end", chosen: [0, 1], to: 5, pages: [2, 3, 4, 0, 1], after: [3, 4] },
            { tag: "together", chosen: [0, 2, 4], to: 3, pages: [1, 0, 2, 4, 3], after: [1, 2, 3] },
            { tag: "onto itself", chosen: [1, 2], to: 2, pages: [0, 1, 2, 3, 4], after: [1, 2] }
        ];
    }
    function test_moved(data) {
        const { order, chosen } = Order.moved(Order.start(5), data.chosen, data.to);
        compare(pages(order), data.pages);
        compare(chosen, data.after);
    }

    function test_choosing() {
        compare(Order.range(4, 2), [2, 3, 4]);
        compare(Order.range(1, 1), [1]);
        compare(Order.toggled([1, 10], 2), [1, 2, 10]);
        compare(Order.toggled([1, 2], 1), [2]);
    }
}
