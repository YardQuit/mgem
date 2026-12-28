// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Files
import Mgem.Region
import Mgem.Toolkit

TestCase {
    name: "Region"

    readonly property date afternoon: new Date(2026, 0, 5, 15, 4, 9)

    function cleanup() {
        Format.region = "";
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

    readonly property string cities: "# made up\nSE\t+5920+01803\tEurope/Stockholm\n"
        + "AR\t-3436-05827\tAmerica/Argentina/Buenos_Aires\tBuenos Aires (BA, CF)\nXX\t+0+0\tAsia/Nowhere\n"
    readonly property string countries: "#code\tname\nSE\tSweden\nAR\tArgentina\n"

    function test_zones() {
        const zones = Zones.known(cities, countries);
        compare(zones.map(zone => zone.name), ["Buenos Aires", "Nowhere", "Stockholm", "UTC"]);
        compare(zones[0].value, "America/Argentina/Buenos_Aires");
        compare(Search.nameOf("Europe/Stockholm", zones), "Stockholm, Sweden");
        compare(Search.nameOf("Asia/Nowhere", zones), "Nowhere, XX", "a country without a name has its code");
        compare(Search.nameOf("UTC", zones), "UTC");
        compare(Search.nameOf("CET", zones), "CET", "one that is not in the list");
        compare(Zones.known("", "").length, 1, "without the lists of the system");
    }

    function test_search() {
        const zones = Zones.known(cities, countries), found = text => Search.found(zones, text).map(zone => zone.name).join();
        compare(found("  "), "Buenos Aires,Nowhere,Stockholm,UTC");
        compare(found("SWED"), "Stockholm", "by country");
        compare(found("aires arg"), "Buenos Aires", "all words, in any order");
        compare(found("aires sweden"), "");
    }

    function test_typed_times_data() {
        return [
            { tag: "usual", text: "2026-12-28 15:04", date: new Date(2026, 11, 28, 15, 4) },
            { tag: "short", text: " 2027-1-2  3.04 ", date: new Date(2027, 0, 2, 3, 4) },
            { tag: "a leap day", text: "2028-02-29 00:00", date: new Date(2028, 1, 29) },
            { tag: "no leap day", text: "2027-02-29 00:00" }, { tag: "month 13", text: "2027-13-01 00:00" },
            { tag: "25 hours", text: "2027-01-01 25:00" }, { tag: "24 hours", text: "2027-01-01 24:00" },
            { tag: "60 minutes", text: "2027-01-01 10:60" }, { tag: "no time", text: "2027-01-01" },
            { tag: "another order", text: "01/02/2027 10:00" }, { tag: "nothing", text: "" }
        ];
    }

    function test_typed_times(row) {
        const read = Zones.read(row.text, Date.now());
        if (row.date)
            compare(read, row.date.getTime());
        else
            verify(isNaN(read));
    }

    function test_written_times_are_read() {
        const date = new Date(2026, 0, 5, 9, 7);
        compare(Zones.written(date), "2026-01-05 09:07");
        compare(Zones.read(Zones.written(date), Date.now()), date.getTime());
    }

    function test_regions() {
        const list = "locale: C.utf8  directory: x\n----\n title | none\n\n"
            + "locale: sv_SE   archive: x\n----\n language | Swedish\nterritory | Sweden\n codeset | ISO-8859-1\n\n"
            + "locale: sv_SE.utf8  archive: x\n----\n language | Swedish\nterritory | Sweden\n codeset | UTF-8\n\n"
            + "locale: sr_RS.utf8@lati archive: x\n----\n language | Serbian\nterritory | Serbia\n\n"
            + "locale: eo.utf8 archive: x\n----\n language | Esperanto\n\n"
            + "locale: aa_BB.utf8 archive: x\n----\n title | none\n";
        const regions = Regions.known(list);
        compare(regions[0].value, "", "that of the system is the first");
        // The rest is in the order of the language that the test runs in.
        compare(regions.slice(1).map(region => region.value).sort(), ["aa_BB", "sv_SE"]);
        compare(regions.find(region => region.value === "aa_BB").name, "aa_BB", "one that says nothing of itself");
        compare(Search.nameOf("sv_SE", regions), "Sweden, Swedish");
        compare(Search.nameOf("", regions), regions[0].name);
        compare(Search.nameOf("fi_FI", regions), "fi_FI");
    }

    function test_a_region_writes_everything() {
        Format.region = "sv_SE";
        compare(Format.day(afternoon, "dddd d MMMM"), "m\u00e5ndag 5 januari");
        compare(Format.moment(afternoon), "2026-01-05 15:04");
        compare(Listing.sizeText(3.2e9), "3,2 GB");
        compare(Format.week(new Date(2027, 0, 1)), 53);
        verify(/kr/.test(Format.money(5)), Format.money(5));
        Format.region = "en_US";
        compare(Format.time(afternoon), "3:04\u202fPM", "with the narrow space that Americans have there");
        compare(Format.week(new Date(2027, 0, 1)), 1);
        compare(Listing.sizeText(3.2e9), "3.2 GB");
        Format.hours = "24";
        compare(Format.time(afternoon), "15:04");
    }

    // In a zone where summer time ends on the 25th of October, as "dev test" has it.
    function test_the_hour_that_comes_twice() {
        const first = Date.UTC(2026, 9, 25, 0, 30), second = first + 3600000;
        if (new Date(first).getHours() !== new Date(second).getHours())
            skip("There is no summer time in this zone.");
        const text = Zones.written(new Date(first));
        compare(Zones.read(text, first + 60000), first);
        compare(Zones.read(text, second - 60000), second);
    }
}
