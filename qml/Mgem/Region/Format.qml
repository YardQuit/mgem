// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

/*!
    How dates, times and numbers are written everywhere in MGEM. The values here follow
    the session; Settings puts a person's own in their place.
*/
QtObject {
    id: format

    /*! The region by the name of its locale, such as "sv_SE" or "sv_SE.UTF-8", or empty for that of the session. */
    property string region
    /*! The hours of a clock, "12" or "24", or empty for those of the region. */
    property string hours
    /*! The day a week begins with, "monday", "saturday" or "sunday", or empty for that of the region. */
    property string weekStart

    readonly property var locale: region === "" ? Qt.locale() : Qt.locale(region)
    readonly property string shortTime: timeFormat(locale.timeFormat(Locale.ShortFormat), hours, false)
    readonly property string longTime: timeFormat(locale.timeFormat(Locale.ShortFormat), hours, true)

    /*! Returns the time of a date, with the \a seconds if they are wanted. */
    function time(date: date, seconds = false): string {
        return date.toLocaleString(locale, seconds ? longTime : shortTime);
    }

    /*! Returns a date in a form of Qt's, such as "ddd d MMM", with the names of the region. */
    function day(date: date, form: string): string {
        return date.toLocaleDateString(locale, form);
    }

    /*!
        Returns what the clock of the menu bar says at \a date, by the settings \a values: the date, the week and the
        time, with its seconds, as they say. Without the date the time is always there.
    */
    function clock(date: date, values: var): string {
        return [values.clockDate ? day(date, "ddd d MMM") : "",
            values.clockWeek ? qsTr("Week %1").arg(week(date)) : "",
            timed(values) ? time(date, values.clockSeconds) : ""].filter(part => part !== "").join("  ");
    }

    /*! Whether the clock of the menu bar says the time, by the settings \a values. */
    function timed(values: var): bool {
        return values.clockTime || !values.clockDate;
    }

    /*! Whether that clock changes every second, by the settings \a values. */
    function everySecond(values: var): bool {
        return values.clockSeconds && timed(values);
    }

    /*! Returns a date and its time, both short. */
    function moment(date: date): string {
        return date.toLocaleDateString(locale, Locale.ShortFormat) + " " + time(date);
    }

    /*! Returns a number with so many \a decimals. */
    function number(value: real, decimals = 0): string {
        return Number(value).toLocaleString(locale, "f", decimals);
    }

    /*! Returns an amount of the region's money. */
    function money(value: real): string {
        return Number(value).toLocaleCurrencyString(locale);
    }

    /*!
        Returns the number of the week. Weeks from Monday are counted as ISO 8601 does, where the first
        one has the year's first Thursday. Of others the first one has the first of January.
    */
    function week(date: date): int {
        const first = { sunday: 0, monday: 1, saturday: 6 }[weekStart] ?? locale.firstDayOfWeek;
        const least = first === 1 ? 4 : 1, length = 86400000;
        // Counted in UTC, whose days are all equally long.
        const startOf = day => day - (new Date(day).getUTCDay() - first + 7) % 7 * length;
        const start = startOf(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
        const year = new Date(start + (7 - least) * length).getUTCFullYear();
        return Math.round((start - startOf(Date.UTC(year, 0, least))) / (7 * length)) + 1;
    }

    /*! Returns the short \a form of a region's time with 12 or 24 \a hours, if they are given, and with \a seconds or without. */
    function timeFormat(form: string, hours: string, seconds: bool): string {
        // Quoted text, the letters that stand for something, and what is between them.
        let parts = form.match(/'[^']*'|h+|H+|m+|s+|ap?|[^'hHmsa]+/gi) ?? [];
        const at = kind => parts.findIndex(part => kind.test(part));
        const between = parts.slice(at(/^h+$/i) + 1, at(/^m+$/)).join("");
        if (at(/^s+$/) > 0)
            parts.splice(at(/^s+$/) - 1, 2);
        if (seconds)
            parts.splice(at(/^m+$/) + 1, 0, /^[.:]$/.test(between) ? between : ":", "ss");
        const half = at(/^ap?$/i);
        if (hours === "24" && half >= 0) {
            parts.splice(half, 1);
            parts = parts.map(part => /^h+$/i.test(part) ? "HH" : part);
        } else if (hours === "12" && half < 0) {
            parts = parts.map(part => /^h+$/i.test(part) ? "h" : part).concat(" ", "Ap");
        }
        return parts.join("").trim();
    }
}
