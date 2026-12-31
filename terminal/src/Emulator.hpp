// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Pty.hpp"

#include <QColor>
#include <QKeyEvent>
#include <QObject>
#include <QPoint>
#include <QPointerEvent>
#include <array>
#include <atomic>
#include <chrono>
#include <ghostty/vt.h>
#include <mutex>
#include <optional>
#include <thread>

/** The colours a terminal starts with. Programs may change them for themselves. */
struct TerminalColours {
    QColor foreground, background;
    std::array<QColor, 16> palette;

    bool operator==(const TerminalColours&) const = default;
};

/** The part of the scrollback and the screen that is in view, in rows. */
struct TerminalView {
    qint64 total = 0, first = 0, rows = 0;

    bool operator==(const TerminalView&) const = default;
};

/** Where the next letter goes, in cells of what is in view, and whether the program wants the place to blink. */
struct TerminalCursor {
    QPoint cell;
    bool blinking = false;

    bool operator==(const TerminalCursor&) const = default;
};

/** Returns a text without line ends, and without what turns the direction of the text around it. */
QString printable(QString text);

/**
 * A program and the screen it prints on, kept by libghostty-vt. A thread of its own reads what the program
 * prints. The functions here are for the thread of the window, and wait at most for the block being read.
 */
class Emulator : public QObject {
    Q_OBJECT

public:
    /** What became of a text that was to be pasted. */
    enum class Paste { Done, Unsafe };
    /** How much a selection takes at a time. */
    enum class Unit { Cell, Word, Line };

    explicit Emulator(QObject* parent = nullptr);
    ~Emulator() override;

    /** Starts the program, as Pty::start does. To be called once. */
    std::error_code start(const std::vector<std::string>& command, const std::string& folder);

    /**
     * Works on what the program printed, a piece at a time, so that the window gets its turns. The thread that reads
     * calls it; another may only when start() was not.
     */
    void print(std::string_view bytes);
    void resize(TerminalSize size);
    void setColours(const TerminalColours& colours);

    /**
     * Sends a key as the program asks for keys at the moment. Returns whether it means anything to a terminal. Plain
     * is the sign the key gives without Shift, or 0 when that is not known.
     */
    bool sendKey(const QKeyEvent& event, char32_t plain = 0);
    /** Sends text that was typed in another way, such as with an input method, and does for the rest as a key does. */
    void sendText(const QByteArray& text);
    /** Pastes a text, unless it is unsafe: it could run commands, and the program does not ask for pastes marked. */
    Paste paste(const QByteArray& text, bool evenUnsafe);
    /** Tells a program that asked for it whether its window has the keyboard. */
    void sendFocus(bool focused);
    /** Whether the program takes the mouse. With Shift it is the person's, unless the program asked for that too. */
    bool takesMouse(Qt::KeyboardModifiers held);
    /** Tells the program what the mouse did, at a place in pixels. Button is the one that changed, if one did. */
    void sendMouse(GhosttyMouseAction action, GhosttyMouseButton button, const QSinglePointEvent& event, QPointF place);
    /**
     * Turns the wheel by lines, down when positive: tells the program, sends it keys when it fills the screen, or
     * scrolls.
     */
    void wheel(int lines, const QSinglePointEvent& event, QPointF place);

    void scrollTo(qint64 row);
    void scrollBy(qint64 rows);
    /** Returns what is in view. The next changed() comes only after this was called. */
    TerminalView view();
    TerminalCursor cursor();

    /** Starts to select at a cell of what is in view, and forgets what was selected. */
    void startSelection(QPoint cell, Unit unit);
    /** Selects from where it started to another cell, both included, wherever the first has scrolled to. */
    void extendSelection(QPoint cell);
    void selectAll();
    void clearSelection();
    QString selectedText();

    /** The program in front, when that is another than a shell waiting for a command. */
    std::optional<Pty::Front> front() const { return pty ? pty->foreground() : std::nullopt; }
    /** Its name, as it can be shown. */
    std::optional<QString> running();

    /** The title the program gave, on one line and of a bounded length. */
    QString title();
    /** How long a program can keep a half-drawn screen from being shown. */
    static constexpr std::chrono::milliseconds longestHold{150};
    /**
     * Brings a render state up to date. Returns false when the program asked for its screen not to be shown until
     * it has printed more, or there is no memory for it.
     */
    bool update(GhosttyRenderState state);

signals:
    /** There is something new to draw. */
    void changed();
    void titleChanged();
    /** The program ended, all it printed has been read, and nothing more will come. */
    void ended(int status);

private:
    // Held while the library is used. The window goes before the reader, which would else take it again at once.
    class Turn;
    void read();
    bool readBlock();
    void enqueue(const char* bytes, size_t length, bool reply);
    void writeQueued();
    void showPrompt();
    void scroll(GhosttyTerminalScrollViewport where);
    bool mode(GhosttyMode mode);
    GhosttyPoint pointAt(QPoint cell) const;
    GhosttySelection around(const GhosttyGridRef& cell) const;
    void announce();
    void set(GhosttyTerminalOption option, const void* value) { ghostty_terminal_set(terminal, option, value); }

    GhosttyTerminal terminal = nullptr;
    GhosttyKeyEncoder encoder = nullptr;
    GhosttyKeyEvent keyEvent = nullptr;
    GhosttyMouseEncoder mouseEncoder = nullptr;
    GhosttyMouseEvent mouseEvent = nullptr;
    int wheelTurned = 0;
    GhosttyTrackedGridRef anchor = nullptr;
    Unit unit = Unit::Cell;
    std::unique_ptr<Pty> pty;
    TerminalSize size;
    bool dark = false;

    std::mutex library;
    std::atomic<int> waiting = 0;
    std::atomic<bool> announced = false;
    std::atomic<bool> titled = false;
    // Whether the program asks for its screen not to be shown, and since when no picture was, once it has.
    bool held = false;
    std::optional<std::chrono::steady_clock::time_point> hiddenSince;

    std::mutex outbox;
    QByteArray queued;
    qsizetype replies = 0;

    int wake = -1;
    std::atomic<bool> stopping = false;
    std::thread reader;
};
