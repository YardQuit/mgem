// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Pty.hpp"

#include <QColor>
#include <QKeyEvent>
#include <QObject>
#include <QPoint>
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

    void resize(TerminalSize size);
    void setColours(const TerminalColours& colours);

    /** Sends a key as the program asks for keys at the moment. Returns whether it means anything to a terminal. */
    bool sendKey(const QKeyEvent& event);
    /** Sends text that was typed in another way, such as with an input method. */
    void sendText(const QByteArray& text);
    /** Pastes a text, unless it is unsafe: it could run commands, and the program does not ask for pastes marked. */
    Paste paste(const QByteArray& text, bool evenUnsafe);
    /** Tells a program that asked for it whether its window has the keyboard. */
    void sendFocus(bool focused);
    /** Turns the wheel by lines, down when positive: scrolls, or sends keys to a program that fills the screen. */
    void wheel(int lines);

    void scrollTo(qint64 row);
    void scrollBy(qint64 rows);
    /** Returns what is in view. The next changed() comes only after this was called. */
    TerminalView view();

    /** Selects from one cell to another, both included. Their rows count from the start of the scrollback. */
    void select(QPoint from, QPoint to, Unit unit);
    void clearSelection();
    QString selectedText();

    /** The title the program gave, on one line and of a bounded length. */
    QString title();
    /** How long a program can keep a half-drawn screen from being shown. */
    static constexpr std::chrono::milliseconds longestHold{150};
    /**
     * Brings a render state up to date. Returns false when the program asked for its screen not to be shown until
     * it has printed more.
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
    void announce();
    void set(GhosttyTerminalOption option, const void* value) { ghostty_terminal_set(terminal, option, value); }

    GhosttyTerminal terminal = nullptr;
    GhosttyKeyEncoder encoder = nullptr;
    GhosttyKeyEvent keyEvent = nullptr;
    std::unique_ptr<Pty> pty;
    TerminalSize size;
    bool dark = false;

    std::mutex library;
    std::atomic<int> waiting = 0;
    std::atomic<bool> announced = false;
    std::atomic<bool> titled = false;
    std::optional<std::chrono::steady_clock::time_point> held;

    std::mutex outbox;
    QByteArray queued;
    qsizetype replies = 0;

    int wake = -1;
    std::atomic<bool> stopping = false;
    std::thread reader;
};
