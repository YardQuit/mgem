// SPDX-License-Identifier: GPL-3.0-or-later
#include "Emulator.hpp"
#include "Keys.hpp"

#include <algorithm>
#include <cerrno>
#include <poll.h>
#include <sys/eventfd.h>
#include <unistd.h>

using namespace std::chrono_literals;

namespace {

// What a program can make this process keep.
constexpr size_t scrollbackLines = 100'000;
constexpr size_t scrollbackBytes = 256 << 20;
constexpr qsizetype mostReplies = 1 << 20;
constexpr size_t longestTitle = 256;
constexpr size_t longestString = 64 << 10;
// How much is read before others get their turn.
constexpr size_t blockLength = 128 << 10;
// More than the kernel keeps of what was printed and not yet read.
constexpr int blocksAfterTheEnd = 8;

GhosttyColorRgb toRgb(const QColor& colour) {
    return {uint8_t(colour.red()), uint8_t(colour.green()), uint8_t(colour.blue())};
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
        || ghostty_key_event_new(nullptr, &keyEvent) != GHOSTTY_SUCCESS)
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
        static_cast<Emulator*>(self)->held = held ? std::optional(std::chrono::steady_clock::now()) : std::nullopt;
    }));
    set(GHOSTTY_TERMINAL_OPT_COLOR_SCHEME, reinterpret_cast<const void*>(+[](GhosttyTerminal, void* self,
        GhosttyColorScheme* scheme) {
        *scheme = static_cast<Emulator*>(self)->dark ? GHOSTTY_COLOR_SCHEME_DARK : GHOSTTY_COLOR_SCHEME_LIGHT;
        return true;
    }));
    set(GHOSTTY_TERMINAL_OPT_XTVERSION, reinterpret_cast<const void*>(+[](GhosttyTerminal, void*) {
        return toString("mgem-terminal");
    }));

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
    if (length > 0) {
        for (int others; (others = waiting) > 0;)
            waiting.wait(others);
        {
            const std::lock_guard lock(library);
            ghostty_terminal_vt_write(terminal, reinterpret_cast<const uint8_t*>(block.data()), length);
        }
        announce();
    }
    return more;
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

bool Emulator::sendKey(const QKeyEvent& event) {
    QByteArray text;
    describeKey(keyEvent, event, text);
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

void Emulator::wheel(int lines) {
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
    sendText(key.repeated(std::abs(lines)));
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

void Emulator::select(QPoint from, QPoint to, Unit unit) {
    {
        const Turn turn(*this);
        bool whole = true;
        const auto at = [&](QPoint cell) {
            GhosttyPoint point{GHOSTTY_POINT_TAG_SCREEN, {}};
            point.value.coordinate = {uint16_t(std::clamp(cell.x(), 0, size.columns - 1)),
                uint32_t(std::max(0, cell.y()))};
            GhosttyGridRef found{};
            whole &= ghostty_terminal_grid_ref(terminal, point, &found) == GHOSTTY_SUCCESS;
            // What one cell is widened to; itself where there is no word.
            GhosttySelection around{found, found, false};
            if (unit == Unit::Word) {
                auto options = GHOSTTY_INIT_SIZED(GhosttyTerminalSelectWordOptions);
                options.ref = found;
                ghostty_terminal_select_word(terminal, &options, &around);
            } else if (unit == Unit::Line) {
                auto options = GHOSTTY_INIT_SIZED(GhosttyTerminalSelectLineOptions);
                options.ref = found;
                ghostty_terminal_select_line(terminal, &options, &around);
            }
            return around;
        };
        const auto first = at(from), last = at(to);
        const bool forward = from.y() < to.y() || (from.y() == to.y() && from.x() <= to.x());
        const GhosttySelection selection{forward ? first.start : first.end, forward ? last.end : last.start, false};
        set(GHOSTTY_TERMINAL_OPT_SELECTION, whole ? &selection : nullptr);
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
    ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_UNWRAP, &unwrapped);
    ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, &selection);
    uint8_t* text = nullptr;
    size_t length = 0;
    ghostty_formatter_format_alloc(formatter, nullptr, &text, &length);
    ghostty_formatter_free(formatter);
    const QString found = QString::fromUtf8(reinterpret_cast<const char*>(text), qsizetype(length));
    ghostty_free(nullptr, text, length);
    return found;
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
    // No line ends, and nothing that turns the direction of the text around it.
    found.removeIf([](QChar c) { return !c.isPrint() && !c.isSurrogate(); });
    return found;
}

bool Emulator::update(GhosttyRenderState state) {
    const Turn turn(*this);
    if (held && std::chrono::steady_clock::now() - *held < Emulator::longestHold)
        return false;
    ghostty_render_state_update(state, terminal);
    return true;
}
