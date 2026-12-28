// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Files
import Mgem.Region

TestCase {
    name: "Region"

    readonly property date afternoon: new Date(2026, 0, 5, 15, 4, 9)

    function cleanup() {
        Format.hours = "";
        Format.weekStart = "";
    }

    function test_forms_data() {
        return [
            { tag: "24 as it is", form: "HH:mm", hours: "", seconds: false, wanted: "HH:mm" },
            { tag: "12 as it is", form: "h:mm Ap", hours: "", seconds: false, wanted: "h:mm Ap" },
            { tag: "24 stays", form: "H.mm", hours: "24", seconds: true, wanted: "H.mm.ss" },
            { tag: "12 stays", form: "h:mm Ap", hours: "12", seconds: true, wanted: "h:mm:ss Ap" },
            { tag: "24 from 12", form: "h:mm Ap", hours: "24", seconds: false, wanted: "HH:mm" },
            { tag: "12 from 24", form: "HH:mm", hours: "12", seconds: false, wanted: "h:mm Ap" },
            { tag: "Korean", form: "Ap h:mm", hours: "24", seconds: false, wanted: "HH:mm" },
            { tag: "Chinese", form: "Aph:mm", hours: "", seconds: true, wanted: "Aph:mm:ss" },
            { tag: "Chinese, 24", form: "Aph:mm", hours: "24", seconds: false, wanted: "HH:mm" },
            { tag: "a word between", form: "HH 'h' mm", hours: "", seconds: true, wanted: "HH 'h' mm:ss" },
            { tag: "a word between, 12", form: "HH 'h' mm", hours: "12", seconds: false, wanted: "h 'h' mm Ap" },
            { tag: "seconds already", form: "HH:mm:ss", hours: "", seconds: false, wanted: "HH:mm" },
            { tag: "seconds already, wanted", form: "h:mm:ss Ap", hours: "24", seconds: true, wanted: "HH:mm:ss" }
        ];
    }

    function test_forms(row) {
        compare(Format.timeFormat(row.form, row.hours, row.seconds), row.wanted);
    }

    // Every region has hours and minutes in it once, whatever is chosen.
    function test_forms_of_all_regions() {
        for (const name of ["C", "ar_EG", "bg_BG", "da_DK", "en_US", "fa_IR", "fi_FI", "fr_CA", "ko_KR", "my_MM", "sv_SE", "zh_TW"]) {
            const form = Qt.locale(name).timeFormat(Locale.ShortFormat);
            for (const seconds of [false, true]) {
                const day = Format.timeFormat(form, "24", seconds), half = Format.timeFormat(form, "12", seconds);
                verify(/^HH?[^hap]*mm[^hap]*$/i.test(day.replace(/'[^']*'/g, "")), name + " " + day);
                verify(/h/.test(half) && !/H/.test(half) && /ap/i.test(half), name + " " + half);
                compare(/ss/.test(day), seconds, name);
                compare(/ss/.test(half), seconds, name);
            }
        }
    }

    function test_files_follow_the_clock() {
        const seconds = afternoon.getTime() / 1000;
        Format.hours = "24";
        verify(Listing.dateText(seconds).endsWith(" 15:04"), Listing.dateText(seconds));
        Format.hours = "12";
        verify(Listing.dateText(seconds).endsWith(" 3:04 PM"), Listing.dateText(seconds));
        compare(Format.time(afternoon, true), "3:04:09 PM");
    }

    function test_weeks_data() {
        return [
            { tag: "the last of a long year", date: new Date(2026, 11, 28), monday: 53, sunday: 1, saturday: 1 },
            { tag: "New Year in the old year's week", date: new Date(2027, 0, 1), monday: 53, sunday: 1, saturday: 1 },
            { tag: "the Sunday after it", date: new Date(2027, 0, 3), monday: 53, sunday: 2, saturday: 2 },
            { tag: "the Monday after it", date: new Date(2027, 0, 4), monday: 1, sunday: 2, saturday: 2 },
            { tag: "December in the new year's week", date: new Date(2024, 11, 30), monday: 1, sunday: 1, saturday: 1 },
            { tag: "summer, late at night", date: new Date(2026, 6, 1, 23, 59), monday: 27, sunday: 27, saturday: 27 }
        ];
    }

    function test_weeks(row) {
        for (const start of ["monday", "sunday", "saturday"]) {
            Format.weekStart = start;
            compare(Format.week(row.date), row[start], start);
        }
    }
}
