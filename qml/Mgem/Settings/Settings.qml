// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Region
import Mgem.Toolkit
import "Depth.js" as Depth
import "Look.js" as Look

/*!
    The settings file, ~/.config/mgem/settings.json, and the theme it names. A
    program has one of these. It dresses the toolkit and
    sets the region as the file says, and follows the file while the program runs. What cannot be read changes nothing.
*/
Scope {
    id: settings

    /*!
        Whether only light or dark mode is taken from the file, and all else is as usual, the colours too. Such a program
        can be seen and read whatever the settings and themes are.
    */
    property bool modeOnly: false
    /*! The settings, as Look.settings returns them. */
    property var values: Look.settings("{}").values
    /*! Whether the file has been read, or is known not to be there. Until then all is as usual, whatever it says. */
    property bool known: false
    /*! The names of the settings that have a mistake in the file, and so their usual values. */
    property var mistaken: []
    /*!
        Why the file that is there is not read and never written over: it is no ordinary file, or cannot be opened. Empty
        for one that is read, and where there is none.
    */
    property string barred: ""
    /*! The name and colours of the theme, as Look.dressed returns them. */
    property var colours: Look.dressed(Look.theme("{}", false).values, Look.settings("{}").values)

    /*!
        Changes some settings, by name, and saves them. What depends on the settings themselves, such as one more in a
        list, is a function that returns the \a changes from the values it is given: another program can have saved
        some a moment ago. Returns why it cannot, or an empty text.
    */
    function save(changes: var): string {
        const before = onDisk(), text = changed(before, changes);
        // This program first: it needs the time that the others take to notice, and all change together.
        if (text !== null)
            take(text);
        // Another program can have saved something in that time.
        const now = onDisk(), wanted = now === before ? text : changed(now, changes);
        const problem = wanted === null ? refusal(now, changes) : write(wanted, now);
        if (problem !== "" || wanted !== text)
            read();
        return problem;
    }

    // The changes that save was given, for a settings file with this text.
    function made(text: string, changes: var): var {
        return typeof changes !== "function" ? changes : changes(Look.settings(text || "{}").values);
    }

    // Returns the text of a settings file with the changes, or null for one that is not to be written over.
    function changed(text: string, changes: var): var {
        return barred ? null : Look.changed(text, made(text, changes));
    }

    // Why a file that is not to be written over is left, with what is wrong where that can be told.
    function refusal(text: string, changes: var): string {
        if (barred)
            return file.path + " is left as it is, as " + barred + ".";
        const why = Look.mistake(text, made(text, changes));
        return why ? file.path + " is left as it is, as " + why + "."
            : file.path + " has a mistake in it and is left as it is.";
    }

    function onDisk(): string {
        file.reload();
        return file.text();
    }

    // Writes the file, which has the text `before`. Returns why it cannot, or an empty text.
    function write(text: string, before: string): string {
        file.failed = false;
        file.setText(text);
        // A disk without room is not always told of, so it is seen whether the file is still as it was. What another
        // program has written since is a change too.
        if (!file.failed && (text === before || onDisk() !== before))
            return "";
        // Until then it has the text that was to be written.
        file.reload();
        console.warn(file.path + " cannot be written.");
        return file.path + " cannot be written, so nothing is changed.";
    }

    /*!
        Returns the colours of a theme by day, or with \a dark by night, as \l colours has them: of the theme in use
        with what the settings put in their place, or with an \a id those of that theme as it is.
    */
    function themeColours(dark: bool, id: string): var {
        return Look.dressed(themes.read(id || values.theme, dark).values, id ? Look.settings("{}").values : values);
    }

    /*! Returns the settings file as it is, to put back later. */
    function snapshot(): string {
        return file.text();
    }

    /*!
        Puts the settings with these \a names back to what they were when \l snapshot returned the \a text. What
        another program has changed since stays.
    */
    function restore(text: string, names: var) {
        const now = onDisk(), back = Look.restored(now, text, names);
        // One that is not read looks empty, and would be given the old settings alone.
        if (barred || back === null || back === now)
            return;
        write(back || "{}\n", now);
        read();
    }

    function read() {
        // Without a file all is as usual. One that is empty or cannot be opened says nothing.
        take(file.text() || (file.absent && folder.opens() ? "{}" : ""));
    }

    function take(text: string) {
        const found = Look.settings(modeOnly ? Look.modeOnly(text) : text);
        if (found.broken) {
            if (!file.absent)
                console.warn(file.path + " is not used, as " + (barred || "it is not valid JSON") + ".");
            if (!known)
                dress();
            return;
        }
        for (const problem of found.problems)
            console.warn(file.path + ": " + problem + ".");
        readTheme(found.values);
        if (differ(found.values, values))
            values = found.values;
        mistaken = found.mistaken;
        known = true;
        dress();
    }

    function readTheme(values: var) {
        // The colours that are known here need no file.
        const id = values.theme;
        const found = modeOnly ? Look.theme(Look.usualTheme, values.dark) : themes.read(id, values.dark);
        if (found.broken) {
            console.warn(`The theme "${id}" is not valid JSON.`);
            return;
        }
        for (const problem of found.problems)
            console.warn(`Theme "${id}": ${problem}.`);
        const dressed = Look.dressed(found.values, values);
        if (differ(dressed, colours))
            colours = dressed;
    }

    // What this program saves itself is read again when the file is seen to change. Then nothing is to be done anew.
    function differ(one: var, other: var): bool {
        return JSON.stringify(one) !== JSON.stringify(other);
    }

    function dress() {
        Theme.wear(Object.assign({}, colours, { frame: Look.colourOf("frameColour", values.frameColour, colours) }));
        Theme.titleStyle = values.titleStyle;
        Theme.tiledTitleStyle = values.tiledTitleStyle;
        Theme.fontFamily = values.font;
        Theme.fontSize = values.fontSize;
        Theme.barFontFamily = values.barFont || values.font;
        Theme.barFontSize = values.barFontSize || values.fontSize;
        Theme.corner = values.corners;
        Theme.shadow = Depth.valuesIn(values.depth, values.dark, "").shadow / 100;
        Theme.iconSheets = values.sheets;
        Theme.iconSize = values.iconSize;
        // What mgem-session gave to the programs may be a region that was chosen before.
        Format.region = values.region || Quickshell.env("MGEM_SYSTEM_REGION") || "";
        Format.hours = values.clockHours;
        Format.weekStart = values.weekStart;
    }

    // Read before the first window is drawn, so that it opens in the right colours.
    Component.onCompleted: read()

    // A program that ends right after a change has still saved it.
    WatchedFile {
        id: file
        place: folders.config + "/settings.json"
        onChanged: settings.read()
        // Known as soon as setText returns.
        property bool failed: false
        onSaveFailed: failed = true
        // Known as soon as text returns.
        property bool absent: false
        onLoaded: {
            absent = false;
            settings.barred = "";
        }
        onLoadFailed: error => {
            absent = error === FileViewError.FileNotFound;
            settings.barred = absent ? "" : error === FileViewError.NotAFile ? "it is no ordinary file" : "it cannot be read";
        }
    }

    // A file that is not there and one in a folder that cannot be opened fail alike, and so does "." in such a folder.
    FileView {
        id: folder
        path: folders.config + "/."
        preload: false
        blockAllReads: true
        printErrors: false
        property bool open: false
        onLoadFailed: error => open = error === FileViewError.NotAFile

        function opens(): bool {
            reload();
            text();
            return open;
        }
    }

    Folders { id: folders }
    ThemeFile { id: themes }
}
