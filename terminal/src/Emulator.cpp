// SPDX-License-Identifier: GPL-3.0-or-later
#include "Emulator.hpp"
#include "Keys.hpp"

#include <algorithm>
#include <cerrno>
#include <poll.h>
#include <sys/eventfd.h>
#include <sys/prctl.h>
#include <unistd.h>

using namespace std::chrono_literals;

namespace {

// What a program can make this process keep.
constexpr size_t scrollbackLines = 100'000;
constexpr size_t scrollbackBytes = 256 << 20;
constexpr qsizetype mostReplies = 1 << 20;
constexpr size_t longestTitle = 256;
constexpr size_t longestString = 64 << 10;
// A program that takes the wheel moves about this much at each of its steps.
constexpr int linesOfOneStep = 3;
// How much is read at once, and how much of it is worked on before the window gets its turn. Letters with many accents
// take the library a hundred times as long as plain ones.
constexpr size_t blockLength = 128 << 10;
constexpr size_t pieceLength = 16 << 10;
// More than the kernel keeps of what was printed and not yet read.
constexpr int blocksAfterTheEnd = 8;
// How far from the window the mouse is told of, in pixels. The library counts cells in 16 bits and ends the process
// past that.
constexpr double farthestMouse = 65535;

GhosttyColorRgb toRgb(const QColor& colour) {
    return {uint8_t(colour.red()), uint8_t(colour.green()), uint8_t(colour.blue())};
}

// Returns a text without line ends, and without what turns the direction of the text around it.
QString printable(QString text) {
    return text.removeIf([](QChar c) { return !c.isPrint() && !c.isSurrogate(); });
}

GhosttyString toString(std::string_view text) {
    return {reinterpret_cast<const uint8_t*>(text.data()), text.size()};
}

} // namespace

class Emulator::Turn {
public:
    explicit Turn(Emulator& emulator) : emulator(emulator) {
        ++emulator.waiting;
        emulator.library.lock();
        --emulator.waiting;
        emulator.waiting.notify_one();
    }
    ~Turn() { emulator.library.unlock(); }

private:
    Emulator& emulator;
};

Emulator::Emulator(QObject* parent) : QObject(parent) {
    if (ghostty_terminal_new(nullptr, &terminal, size.columns, size.rows) != GHOSTTY_SUCCESS
        || ghostty_key_encoder_new(nullptr, &encoder) != GHOSTTY_SUCCESS
        || ghostty_key_event_new(nullptr, &keyEvent) != GHOSTTY_SUCCESS
        || ghostty_mouse_encoder_new(nullptr, &mouseEncoder) != GHOSTTY_SUCCESS
        || ghostty_mouse_event_new(nullptr, &mouseEvent) != GHOSTTY_SUCCESS)
        qFatal("no memory for a terminal");

    // Of what a program may ask, this is all that is answered or done. The clipboard, notifications, the window's
    // size, reports of the title and of what is on the screen, and pictures from files are off when nothing is set.
    set(GHOSTTY_TERMINAL_OPT_USERDATA, this);
    set(GHOSTTY_TERMINAL_OPT_WRITE_PTY, reinterpret_cast<const void*>(+[](GhosttyTerminal, void* self,
        const uint8_t* bytes, size_t length) {
        static_cast<Emulator*>(self)->enqueue(reinterpret_cast<const char*>(bytes), length, true);
    }));
    set(GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, reinterpret_cast<const void*>(+[](GhosttyTerminal, void* self) {
        // Told once until it is read, however many titles a program prints.
        if (!static_cast<Emulator*>(self)->titled.exchange(true))
            emit static_cast<Emulator*>(self)->titleChanged();
    }));
    set(GHOSTTY_TERMINAL_OPT_RENDER_HOLD, reinterpret_cast<const void*>(+[](GhosttyTerminal, void* self, bool held) {
        auto& emulator = *static_cast<Emulator*>(self);
        emulator.held = held;
        // A program may begin the next before the last was shown, and so on without end: then the time goes on.
        if (held && !emulator.hiddenSince)
            emulator.hiddenSince = std::chrono::steady_clock::now();
    }));
    set(GHOSTTY_TERMINAL_OPT_COLOR_SCHEME, reinterpret_cast<const void*>(+[](GhosttyTerminal, void* self,
        GhosttyColorScheme* scheme) {
        *scheme = static_cast<Emulator*>(self)->dark ? GHOSTTY_COLOR_SCHEME_DARK : GHOSTTY_COLOR_SCHEME_LIGHT;
        return true;
    }));
    set(GHOSTTY_TERMINAL_OPT_XTVERSION, reinterpret_cast<const void*>(+[](GhosttyTerminal, void*) {
        return toString("mgem-terminal");
    }));

    // Moving the mouse inside one cell tells a program nothing.
    const bool yes = true;
    ghostty_mouse_encoder_set(mouseEncoder, GHOSTTY_MOUSE_ENCODER_OPT_TRACK_LAST_CELL, &yes);
    // For a program that asks for the usual cursor, and before any does.
    const GhosttyTerminalModeConfig blinking{GHOSTTY_MODE_CURSOR_BLINKING, true};
    set(GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_BLINK, &yes);
    set(GHOSTTY_TERMINAL_OPT_MODE_DEFAULT, &blinking);
    // A letter made of several code points, as a flag is, takes the room of one. Also after a reset.
    const GhosttyTerminalModeConfig whole{GHOSTTY_MODE_GRAPHEME_CLUSTER, true};
    set(GHOSTTY_TERMINAL_OPT_MODE_DEFAULT, &whole);

    const uint64_t noPictures = 0;
    set(GHOSTTY_TERMINAL_OPT_KITTY_IMAGE_STORAGE_LIMIT, &noPictures);
    set(GHOSTTY_TERMINAL_OPT_APC_MAX_BYTES, &longestString);
    set(GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE_MAX_BYTES, &longestString);
    set(GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &scrollbackLines);
    set(GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &scrollbackBytes);
}

Emulator::~Emulator() {
    if (reader.joinable()) {
        stopping = true;
        eventfd_write(wake, 1);
        reader.join();
    }
    if (wake >= 0)
        close(wake);
    pty.reset();
    ghostty_tracked_grid_ref_free(anchor);
    ghostty_mouse_event_free(mouseEvent);
    ghostty_mouse_encoder_free(mouseEncoder);
    ghostty_key_event_free(keyEvent);
    ghostty_key_encoder_free(encoder);
    ghostty_terminal_free(terminal);
}

std::error_code Emulator::start(const std::vector<std::string>& command, const std::string& folder) {
    wake = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
    if (wake < 0)
        return {errno, std::generic_category()};
    auto started = Pty::start(command, terminalEnvironment(), folder, size);
    if (!started)
        return started.error();
    pty = std::move(*started);
    // What was on the screen must not end up in what a crash leaves on the disk. The program has that as before, as a
    // process gets it back when it becomes another program.
    prctl(PR_SET_DUMPABLE, 0);
    reader = std::thread(&Emulator::read, this);
    return {};
}

// The thread of the reader.
void Emulator::read() {
    pollfd files[] = {{pty->fd(), POLLIN, 0}, {pty->ending(), POLLIN, 0}, {wake, POLLIN, 0}};
    auto& [printed, ending, woken] = files;
    while (!stopping) {
        {
            const std::lock_guard lock(outbox);
            printed.events = short(queued.isEmpty() ? POLLIN : POLLIN | POLLOUT);
        }
        if (poll(files, std::size(files), -1) < 0 && errno != EINTR)
            break;
        if (woken.revents) {
            eventfd_t count;
            eventfd_read(wake, &count);
        }
        writeQueued();
        if (ending.revents) {
            // The last it printed. What it left in the background may print without end, so no more is waited for.
            for (int blocks = 0; blocks < blocksAfterTheEnd && readBlock(); ++blocks) {}
            emit ended(pty->status());
            break;
        }
        // Without a program that has the terminal there is nothing to read, but the one started here can go on.
        if (printed.revents & (POLLIN | POLLHUP | POLLERR) && !readBlock())
            printed.fd = -1;
    }
}

// Returns whether there can be more.
bool Emulator::readBlock() {
    static thread_local std::array<char, blockLength> block;
    size_t length = 0;
    ssize_t got = 0;
    // The kernel gives at most 4 KB at a time.
    while (length < block.size() && (got = ::read(pty->fd(), block.data() + length, block.size() - length)) > 0)
        length += size_t(got);
    const bool more = got > 0 || errno == EAGAIN || errno == EINTR;
    print({block.data(), length});
    return more;
}

void Emulator::print(std::string_view bytes) {
    for (size_t at = 0; at < bytes.size(); at += pieceLength) {
        for (int others; (others = waiting) > 0;)
            waiting.wait(others);
        const auto piece = bytes.substr(at, pieceLength);
        const std::lock_guard lock(library);
        ghostty_terminal_vt_write(terminal, reinterpret_cast<const uint8_t*>(piece.data()), piece.size());
    }
    if (!bytes.empty())
        announce();
}

void Emulator::announce() {
    if (!announced.exchange(true))
        emit changed();
}

void Emulator::enqueue(const char* bytes, size_t length, bool reply) {
    const std::lock_guard lock(outbox);
    // A program that asks and does not read the answers gets no more of them.
    if (reply && replies + qsizetype(length) > mostReplies)
        return;
    if (reply)
        replies += qsizetype(length);
    queued.append(bytes, qsizetype(length));
    eventfd_write(wake, 1);
}

void Emulator::writeQueued() {
    const std::lock_guard lock(outbox);
    while (!queued.isEmpty()) {
        const ssize_t length = write(pty->fd(), queued.constData(), size_t(queued.size()));
        if (length <= 0)
            break;
        queued.remove(0, length);
    }
    if (queued.isEmpty())
        replies = 0;
}

void Emulator::resize(TerminalSize wanted) {
    if (wanted == size)
        return;
    {
        const Turn turn(*this);
        size = wanted;
        ghostty_terminal_resize(terminal, size.columns, size.rows, size.cellWidth, size.cellHeight);
    }
    if (pty)
        pty->resize(size);
    announce();
}

void Emulator::setColours(const TerminalColours& colours) {
    {
        const Turn turn(*this);
        const auto foreground = toRgb(colours.foreground), background = toRgb(colours.background);
        std::array<GhosttyColorRgb, 256> palette;
        set(GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, nullptr);
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_COLOR_PALETTE_DEFAULT, palette.data());
        std::ranges::transform(colours.palette, palette.begin(), toRgb);
        set(GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, palette.data());
        set(GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &foreground);
        set(GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &background);
        dark = colours.background.lightness() < colours.foreground.lightness();
    }
    announce();
}

bool Emulator::sendKey(const QKeyEvent& event, char32_t plain) {
    QByteArray text;
    describeKey(keyEvent, event, plain, text);
    std::array<uint8_t, 256> bytes;
    size_t length = 0;
    {
        const Turn turn(*this);
        ghostty_key_encoder_set_from_terminal(encoder, terminal);
    }
    if (ghostty_key_encoder_encode(encoder, keyEvent, bytes.data(), bytes.size(), &length) != GHOSTTY_SUCCESS
        || !length)
        return false;
    enqueue(reinterpret_cast<const char*>(bytes.data()), length, false);
    if (event.type() == QEvent::KeyPress)
        showPrompt();
    return true;
}

void Emulator::sendText(const QByteArray& text) {
    enqueue(text.constData(), size_t(text.size()), false);
    showPrompt();
}

Emulator::Paste Emulator::paste(const QByteArray& text, bool evenUnsafe) {
    bool marked;
    {
        const Turn turn(*this);
        marked = mode(GHOSTTY_MODE_BRACKETED_PASTE);
    }
    // Inside marks a line end runs nothing, but the end of the marks would.
    const bool safe = marked ? !text.contains("\x1b[201~")
        : ghostty_paste_is_safe(text.constData(), size_t(text.size()));
    if (!safe && !evenUnsafe)
        return Paste::Unsafe;
    QByteArray given = text, bytes(text.size() + 64, Qt::Uninitialized);
    size_t length = 0;
    if (ghostty_paste_encode(given.data(), size_t(given.size()), marked, reinterpret_cast<uint8_t*>(bytes.data()),
            size_t(bytes.size()), &length) == GHOSTTY_SUCCESS)
        enqueue(bytes.constData(), length, false);
    showPrompt();
    return Paste::Done;
}

void Emulator::sendFocus(bool focused) {
    bool wanted;
    {
        const Turn turn(*this);
        wanted = mode(GHOSTTY_MODE_FOCUS_EVENT);
    }
    if (wanted)
        enqueue(focused ? "\x1b[I" : "\x1b[O", 3, false);
}

bool Emulator::mode(GhosttyMode mode) {
    GhosttyTerminalModeConfig found{mode, false};
    return ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MODE, &found) == GHOSTTY_SUCCESS && found.value;
}

bool Emulator::takesMouse(Qt::KeyboardModifiers held) {
    const Turn turn(*this);
    bool wanted = false, withShift = false;
    ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, &wanted);
    ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MOUSE_SHIFT_CAPTURE, &withShift);
    return wanted && (withShift || !(held & Qt::ShiftModifier));
}

void Emulator::sendMouse(GhosttyMouseAction action, GhosttyMouseButton button, const QSinglePointEvent& event,
    QPointF place) {
    ghostty_mouse_event_set_action(mouseEvent, action);
    if (button == GHOSTTY_MOUSE_BUTTON_UNKNOWN)
        ghostty_mouse_event_clear_button(mouseEvent);
    else
        ghostty_mouse_event_set_button(mouseEvent, button);
    ghostty_mouse_event_set_mods(mouseEvent, toMods(event.modifiers()));
    const auto within = [](double at) { return float(std::clamp(at, -farthestMouse, farthestMouse)); };
    ghostty_mouse_event_set_position(mouseEvent, {within(place.x()), within(place.y())});

    const bool pressed = event.buttons() != Qt::NoButton;
    auto room = GHOSTTY_INIT_SIZED(GhosttyMouseEncoderSize);
    room.cell_width = std::max<uint32_t>(1, size.cellWidth);
    room.cell_height = std::max<uint32_t>(1, size.cellHeight);
    room.screen_width = size.columns * room.cell_width;
    room.screen_height = size.rows * room.cell_height;
    ghostty_mouse_encoder_set(mouseEncoder, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &pressed);
    ghostty_mouse_encoder_set(mouseEncoder, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &room);
    {
        const Turn turn(*this);
        ghostty_mouse_encoder_set_from_terminal(mouseEncoder, terminal);
    }
    std::array<uint8_t, 128> bytes;
    size_t length = 0;
    if (ghostty_mouse_encoder_encode(mouseEncoder, mouseEvent, bytes.data(), bytes.size(), &length) == GHOSTTY_SUCCESS
        && length > 0)
        enqueue(reinterpret_cast<const char*>(bytes.data()), length, false);
}

void Emulator::wheel(int lines, const QSinglePointEvent& event, QPointF place) {
    if (takesMouse(event.modifiers())) {
        wheelTurned += lines;
        // The library has the wheel as two more buttons, up and down.
        const auto button = lines < 0 ? GHOSTTY_MOUSE_BUTTON_FOUR : GHOSTTY_MOUSE_BUTTON_FIVE;
        for (; std::abs(wheelTurned) >= linesOfOneStep; wheelTurned -= lines < 0 ? -linesOfOneStep : linesOfOneStep)
            sendMouse(GHOSTTY_MOUSE_ACTION_PRESS, button, event, place);
        return;
    }
    bool keys, cursorKeys;
    {
        const Turn turn(*this);
        GhosttyTerminalScreen screen = GHOSTTY_TERMINAL_SCREEN_PRIMARY;
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &screen);
        keys = screen == GHOSTTY_TERMINAL_SCREEN_ALTERNATE && mode(GHOSTTY_MODE_MOUSE_ALTERNATE_SCROLL);
        cursorKeys = mode(GHOSTTY_MODE_CURSOR_KEYS);
    }
    if (!keys)
        return scrollBy(lines);
    const QByteArray key = QByteArray("\x1b") + (cursorKeys ? 'O' : '[') + (lines > 0 ? 'B' : 'A');
    const QByteArray sent = key.repeated(std::abs(lines));
    enqueue(sent.constData(), size_t(sent.size()), false);
}

// Goes back to where is typed, without the selection. Draws nothing when that is in view already: the answer to a
// key would have to wait for the frame after it.
void Emulator::showPrompt() {
    clearSelection();
    bool there = true;
    {
        const Turn turn(*this);
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_VIEWPORT_ACTIVE, &there);
    }
    if (!there)
        scroll({GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM, {}});
}

void Emulator::scroll(GhosttyTerminalScrollViewport where) {
    {
        const Turn turn(*this);
        ghostty_terminal_scroll_viewport(terminal, where);
    }
    announce();
}

void Emulator::scrollTo(qint64 row) {
    GhosttyTerminalScrollViewport where{GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW, {}};
    where.value.row = size_t(std::max<qint64>(0, row));
    scroll(where);
}

void Emulator::scrollBy(qint64 rows) {
    GhosttyTerminalScrollViewport where{GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA, {}};
    where.value.delta = rows;
    scroll(where);
}

TerminalView Emulator::view() {
    // Before the look, so that what is printed after it is told of.
    announced = false;
    const Turn turn(*this);
    GhosttyTerminalScrollbar bar{};
    ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar);
    return {qint64(bar.total), qint64(bar.offset), qint64(bar.len)};
}

TerminalCursor Emulator::cursor() {
    const Turn turn(*this);
    uint16_t x = 0, y = 0;
    GhosttyTerminalScrollbar bar{};
    ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_X, &x);
    ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &y);
    ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar);
    return {{x, y + int(bar.total - bar.len - bar.offset)}, mode(GHOSTTY_MODE_CURSOR_BLINKING)};
}

GhosttyPoint Emulator::pointAt(QPoint cell) const {
    GhosttyPoint point{GHOSTTY_POINT_TAG_VIEWPORT, {}};
    point.value.coordinate = {uint16_t(std::clamp(cell.x(), 0, size.columns - 1)),
        uint32_t(std::clamp(cell.y(), 0, size.rows - 1))};
    return point;
}

// What one cell is widened to; itself where there is no word.
GhosttySelection Emulator::around(const GhosttyGridRef& cell) const {
    GhosttySelection found{cell, cell, false};
    if (unit == Unit::Word) {
        auto options = GHOSTTY_INIT_SIZED(GhosttyTerminalSelectWordOptions);
        options.ref = cell;
        ghostty_terminal_select_word(terminal, &options, &found);
    } else if (unit == Unit::Line) {
        auto options = GHOSTTY_INIT_SIZED(GhosttyTerminalSelectLineOptions);
        options.ref = cell;
        ghostty_terminal_select_line(terminal, &options, &found);
    }
    return found;
}

void Emulator::startSelection(QPoint cell, Unit wanted) {
    clearSelection();
    const Turn turn(*this);
    unit = wanted;
    ghostty_tracked_grid_ref_free(std::exchange(anchor, nullptr));
    ghostty_terminal_grid_ref_track(terminal, pointAt(cell), &anchor);
}

void Emulator::extendSelection(QPoint cell) {
    {
        const Turn turn(*this);
        GhosttyGridRef from{}, to{};
        GhosttyPointCoordinate start{}, end{};
        // Where it started may have left the scrollback since, or be in the other of the two screens. The library
        // ends the process when it is given a selection that is not all in the screen in use.
        if (!anchor || ghostty_tracked_grid_ref_snapshot(anchor, &from) != GHOSTTY_SUCCESS
            || ghostty_terminal_grid_ref(terminal, pointAt(cell), &to) != GHOSTTY_SUCCESS
            || ghostty_terminal_point_from_grid_ref(terminal, &from, GHOSTTY_POINT_TAG_SCREEN, &start)
                != GHOSTTY_SUCCESS
            || ghostty_terminal_point_from_grid_ref(terminal, &to, GHOSTTY_POINT_TAG_SCREEN, &end) != GHOSTTY_SUCCESS)
            return;
        const auto first = around(from), last = around(to);
        const bool forward = start.y < end.y || (start.y == end.y && start.x <= end.x);
        const GhosttySelection selection{forward ? first.start : first.end, forward ? last.end : last.start, false};
        set(GHOSTTY_TERMINAL_OPT_SELECTION, &selection);
    }
    announce();
}

void Emulator::selectAll() {
    {
        const Turn turn(*this);
        GhosttySelection selection{};
        if (ghostty_terminal_select_all(terminal, &selection) != GHOSTTY_SUCCESS)
            return;
        set(GHOSTTY_TERMINAL_OPT_SELECTION, &selection);
    }
    announce();
}

void Emulator::clearSelection() {
    {
        const Turn turn(*this);
        GhosttySelection selection;
        if (ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) != GHOSTTY_SUCCESS)
            return;
        set(GHOSTTY_TERMINAL_OPT_SELECTION, nullptr);
    }
    announce();
}

QString Emulator::selectedText() {
    const Turn turn(*this);
    GhosttySelection selection;
    GhosttyFormatter formatter = nullptr;
    if (ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) != GHOSTTY_SUCCESS
        || ghostty_formatter_terminal_new(nullptr, &formatter, terminal) != GHOSTTY_SUCCESS)
        return {};
    const bool unwrapped = true;
    uint8_t* text = nullptr;
    size_t length = 0;
    // Without the selection it would give all there is.
    if (ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_UNWRAP, &unwrapped) == GHOSTTY_SUCCESS
        && ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, &selection) == GHOSTTY_SUCCESS)
        ghostty_formatter_format_alloc(formatter, nullptr, &text, &length);
    ghostty_formatter_free(formatter);
    const QString found = QString::fromUtf8(reinterpret_cast<const char*>(text), qsizetype(length));
    ghostty_free(nullptr, text, length);
    return found;
}

std::optional<QString> Emulator::running() {
    const auto name = pty ? pty->foreground() : std::nullopt;
    return name ? std::optional(printable(QString::fromUtf8(*name))) : std::nullopt;
}

QString Emulator::title() {
    titled = false;
    QString found;
    {
        const Turn turn(*this);
        GhosttyString given{};
        if (ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_TITLE, &given) == GHOSTTY_SUCCESS)
            found = QString::fromUtf8(reinterpret_cast<const char*>(given.ptr),
                qsizetype(std::min(given.len, longestTitle)));
    }
    return printable(found);
}

bool Emulator::update(GhosttyRenderState state) {
    const Turn turn(*this);
    const auto now = std::chrono::steady_clock::now();
    if (held && hiddenSince && now - *hiddenSince < longestHold)
        return false;
    if (ghostty_render_state_update(state, terminal) != GHOSTTY_SUCCESS)
        return false;
    hiddenSince = held ? std::optional(now) : std::nullopt;
    return true;
}
