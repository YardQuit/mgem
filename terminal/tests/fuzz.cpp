// SPDX-License-Identifier: GPL-3.0-or-later
// Gives the terminal and what draws its screen what no careful program would print, in sizes and with keys, mouse and
// selections that change all the while. libFuzzer makes the input; "fuzz FILE" repeats one that found a fault.
#include "Emulator.hpp"
#include "Grid.hpp"
#include "Signs.hpp"

#include <QGuiApplication>
#include <QImage>
#include <QPainter>
#include <QQuickRenderControl>
#include <QQuickWindow>
#include <fuzzer/FuzzedDataProvider.h>
#include <linux/input-event-codes.h>
#include <memory>
#include <string>

namespace {

// A window that the letters can be given to, with a graphics card that does nothing.
QQuickWindow* window;

// The most a screen may have for it to be drawn more than once in one input; the largest take seconds.
constexpr int usualCells = 20'000;

uint32_t number(FuzzedDataProvider& from, uint32_t most) {
    return from.ConsumeIntegralInRange<uint32_t>(0, most);
}

template <typename T, size_t Count> const T& oneOf(FuzzedDataProvider& from, const T (&all)[Count]) {
    return all[number(from, Count - 1)];
}

// A parameter of a sequence: mostly small, else one at which counting goes wrong.
std::string parameter(FuzzedDataProvider& from) {
    static constexpr const char* edges[] = {"", "0", "1", "2", "132", "255", "256", "4096", "32767", "32768", "65535",
        "65536", "2147483647", "2147483648", "4294967295", "4294967296", "18446744073709551616",
        "99999999999999999999999999"};
    return from.ConsumeBool() ? std::to_string(number(from, 90)) : oneOf(from, edges);
}

// Letters of one and of two cells, what adds to the one before, what joins, and what turns the direction.
std::string letters(FuzzedDataProvider& from) {
    static constexpr const char* all[] = {"a", "M", " ", "~", "å", "漢", "한", "👩", "🚀", "🇸", "🇪", "\u0301",
        "\u0489", "\u200d", "\ufe0f", "\ufe0e", "\u202e", "\u2028", "\u00ad", "\u115f", "\ue0b0", "\ue0b1", "\uf000",
        "\U000f0001", "─", "╳", "╬", "╭", "█", "▒", "▟", "⣿", "🬀", "🬻", "\U0010fffd", "ﷺ", "𒐫", "｡", "\u3000"};
    std::string made;
    for (uint32_t i = 0, count = 1 + number(from, 30); i < count; ++i)
        made += oneOf(from, all);
    return made;
}

std::string repeated(FuzzedDataProvider& from, const std::string& text, uint32_t most) {
    std::string made;
    for (uint32_t i = 0, count = number(from, most); i < count && made.size() < 300'000; ++i)
        made += text;
    return made;
}

std::string controlSequence(FuzzedDataProvider& from) {
    std::string made = "\x1b[";
    if (from.ConsumeBool())
        made += oneOf(from, {"?", ">", "<", "="});
    for (uint32_t i = 0, count = number(from, from.ConsumeBool() ? 4 : 40); i < count; ++i)
        made += parameter(from) + (from.ConsumeBool() ? ";" : ":");
    made += parameter(from);
    if (from.ConsumeBool())
        made += oneOf(from, {" ", "!", "\"", "$", "#", "'", "*", "+"});
    return made + char(from.ConsumeIntegralInRange<int>(0x40, 0x7e));
}

// The modes that change what the screen is and what is sent.
std::string mode(FuzzedDataProvider& from) {
    static constexpr const char* all[] = {"?1", "?3", "?5", "?6", "?7", "?9", "?12", "?25", "?40", "?45", "?47",
        "?66", "?69", "?80", "?95", "?1000", "?1002", "?1003", "?1004", "?1005", "?1006", "?1007", "?1015", "?1016",
        "?1035", "?1036", "?1039", "?1045", "?1047", "?1048", "?1049", "?2004", "?2026", "?2027", "?2031", "?2048",
        "?5522", "2", "4", "12", "20"};
    return std::string("\x1b[") + oneOf(from, all) + (from.ConsumeBool() ? "h" : "l");
}

std::string end(FuzzedDataProvider& from) {
    static constexpr const char* all[] = {"\x1b\\", "\x07", "\x1b\\", "\x07", "\x9c", "\x18", "\x1a", ""};
    return oneOf(from, all);
}

std::string systemCommand(FuzzedDataProvider& from) {
    static constexpr const char* kinds[] = {"0", "1", "2", "4", "5", "7", "8", "9", "10", "11", "12", "21", "22", "52",
        "66", "99", "104", "110", "133", "777", "1337", "3008", "5522", "9;4", ""};
    static constexpr const char* bodies[] = {"?", "c;?", "c;aGVsbG8=", "c;!!!!", "0;?", "1;rgb:ff/00/00", "#123456",
        "A", "B", "C", "D;1", "A;aid=1;cl=m", "P;k=i", "file://host/%zz", "w=2;x", "s=2:w=3:n=1:d=2;漢", ";;;;",
        "4;1;50", "type=read;", "type=write", "notify;a;b", "right_ptr", "foreground=?;1=#fff"};
    std::string body = from.ConsumeBool() ? std::string(oneOf(from, bodies)) : from.ConsumeRandomLengthString(40);
    if (number(from, 9) == 0)
        body += repeated(from, from.ConsumeBool() ? letters(from) : "QUFB", 40'000);
    return std::string("\x1b]") + oneOf(from, kinds) + ";" + body + end(from);
}

std::string link(FuzzedDataProvider& from) {
    std::string made = "\x1b]8;";
    if (from.ConsumeBool())
        made += "id=" + (from.ConsumeBool() ? parameter(from) : repeated(from, "i", 3000));
    made += ";https://example.org/" + (from.ConsumeBool() ? parameter(from) : repeated(from, "p", 5000)) + end(from);
    made += letters(from);
    if (from.ConsumeBool())
        made += "\x1b]8;;\x1b\\";
    // Many links of their own, in few cells, fill what a page of the screen holds of them.
    for (uint32_t i = 0, count = number(from, 7) ? 0 : number(from, 3000); i < count; ++i)
        made += "\x1b]8;;e:" + std::to_string(i) + "\x07x";
    return made;
}

std::string deviceCommand(FuzzedDataProvider& from) {
    static constexpr const char* starts[] = {"$q", "+q", "q", "0;1;0q", "1000p", "=1s", "=2s", "tmux;", ""};
    static constexpr const char* bodies[] = {"m", "r", "s", " q", "\"p", "544e", "#0;2;0;0;0#0~~$-", "!4294967295~",
        "%begin 1 1 1\n%end 1 1 1\n", "%output %1 a\\033b\n", "%layout-change @0 b25d,80x24,0,0,0\n"};
    std::string made = std::string("\x1bP") + oneOf(from, starts);
    made += from.ConsumeBool() ? std::string(oneOf(from, bodies)) : from.ConsumeRandomLengthString(60);
    if (number(from, 9) == 0)
        made += repeated(from, "A", 100'000);
    return made + end(from);
}

// Kitty's pictures. None is kept, but all of the sequence is read.
std::string picture(FuzzedDataProvider& from) {
    static constexpr const char* keys[] = {"a", "f", "s", "v", "i", "I", "p", "o", "m", "q", "t", "c", "r", "x", "y",
        "w", "h", "X", "Y", "z", "C", "U", "d", "S", "O", "P", "Q", "H", "V"};
    static constexpr const char* values[] = {"t", "T", "q", "p", "d", "f", "a", "c", "z", "1", "24", "32", "100", "0"};
    std::string made = "\x1b_G";
    for (uint32_t i = 0, count = number(from, 12); i < count; ++i)
        made += std::string(oneOf(from, keys)) + "=" + (from.ConsumeBool() ? parameter(from) : oneOf(from, values))
            + ",";
    made += ";";
    made += from.ConsumeBool() ? std::string("AAAAAAAA") : from.ConsumeRandomLengthString(60);
    if (number(from, 9) == 0)
        made += repeated(from, "eJwDAAAAAAE=", 10'000);
    return made + end(from);
}

std::string escape(FuzzedDataProvider& from) {
    static constexpr const char* all[] = {"7", "8", "c", "D", "E", "H", "M", "N", "O", "V", "W", "Z", "=", ">", "#8",
        "#3", "#4", "#6", "(0", "(B", ")0", "*A", "+0", "n", "o", "|", "}", "~", "6", "9", " F", "%G", "X", "^", "_"};
    return std::string("\x1b") + oneOf(from, all);
}

// What a program asks, and what it asks for, that changes how keys and the mouse are sent.
std::string question(FuzzedDataProvider& from) {
    static constexpr const char* all[] = {"c", ">c", "=c", "6n", "?6n", "?996n", ">q", "14t", "16t", "18t", "21t",
        "22;0t", "23;0t", "?u", ">1u", ">13u", ">31u", "<u", "=5;1u", ">1s", ">0s", ">4;2m", "?4m", "?2004$p",
        "4$p", "0 q", "3 q", "6 q", "!p", "3g"};
    return std::string("\x1b[") + oneOf(from, all);
}

// Letters that follow each other, each a picture of its own, as many as fill all there is room for.
std::string alphabet(FuzzedDataProvider& from) {
    static constexpr char32_t firsts[] = {0x21, 0xa1, 0x400, 0x2500, 0x2800, 0x4e00, 0xac00, 0x1f300};
    const char32_t first = oneOf(from, firsts) + number(from, 0x400);
    const std::string style = "\x1b[" + std::to_string(number(from, 9)) + "m";
    QString made;
    for (uint32_t i = 0, count = number(from, 3000); i < count; ++i) {
        const char32_t sign = first + i;
        made += QString::fromUcs4(&sign, 1);
    }
    return style + made.toStdString();
}

// Something a program could print, in part or whole.
std::string printed(FuzzedDataProvider& from) {
    std::string made;
    switch (number(from, 15)) {
    case 0:
        made = letters(from);
        break;
    case 1:
        made = from.ConsumeRandomLengthString(80);
        break;
    case 2:
    case 3:
        made = controlSequence(from);
        break;
    case 4:
        made = mode(from);
        break;
    case 5:
        made = systemCommand(from);
        break;
    case 6:
        made = link(from);
        break;
    case 7:
        made = deviceCommand(from);
        break;
    case 8:
        made = picture(from);
        break;
    case 9:
        made = escape(from);
        break;
    case 10:
        // To the edge and past it, with a letter of two cells there.
        made = "\x1b[" + parameter(from) + ";" + parameter(from) + "H" + letters(from);
        break;
    case 11:
        made = oneOf(from, {"\r", "\n", "\r\n", "\t", "\b", "\x0b", "\x0c", "\x0e", "\x0f", "\x05", "\x18", "\x1b",
            "\x84", "\x85", "\x8d", "\x9b", "\x9d", "\x90", "\x9f", "\xc2\x9b", "\xc2\x9d"});
        break;
    case 12:
        // Lines enough to fill the screen and what is kept of it.
        made = repeated(from, letters(from) + (from.ConsumeBool() ? "\r\n" : ""), 3000);
        break;
    case 13:
        made = question(from);
        break;
    case 14:
        made = number(from, 3) ? question(from) : alphabet(from);
        break;
    default:
        made = "\x1b[" + std::to_string(number(from, 8)) + ";38;5;" + parameter(from) + ";4:" + parameter(from)
            + ";58;2;1;2;3;9;53m" + letters(from);
    }
    // Cut short, what follows is read as the rest of it.
    if (number(from, 15) == 0 && !made.empty())
        made.resize(number(from, uint32_t(made.size())));
    return made;
}

QString typed(FuzzedDataProvider& from) {
    return QString::fromStdString(from.ConsumeBool() ? letters(from) : from.ConsumeRandomLengthString(30));
}

TerminalSize someSize(FuzzedDataProvider& from) {
    const auto side = [&](int usual) -> uint16_t {
        switch (number(from, 9)) {
        case 0:
            return 1;
        case 1:
            return 2;
        case 2:
            // As many cells as the window gives at most.
            return uint16_t(1 + number(from, 1999));
        default:
            return uint16_t(1 + number(from, uint32_t(usual)));
        }
    };
    const auto pixels = [&] { return uint16_t(number(from, from.ConsumeBool() ? 40 : 1000)); };
    TerminalSize made{side(100), side(40), pixels(), pixels()};
    if (made.columns * made.rows > 200'000)
        made.rows = 3;
    return made;
}

const Grid::Look& someLook(FuzzedDataProvider& from) {
    static const auto all = [] {
        const auto look = [](qreal size, qreal ratio) {
            return Grid::Look{CellFont(QStringLiteral("Cascadia Mono NF"), size, ratio), ratio, Qt::black, Qt::white};
        };
        return std::array{look(14, 1), look(10.5, 1.25), look(1, 1), look(14, 2), look(72, 2)};
    }();
    // The small and the large ones now and then.
    return all[number(from, 7) % all.size()];
}

void press(Emulator& emulator, FuzzedDataProvider& from) {
    const int key = from.ConsumeBool() ? from.ConsumeIntegralInRange<int>(0, 0x200)
        : from.ConsumeBool() ? Qt::Key_Escape + int(number(from, 0x80)) : from.ConsumeIntegral<int>();
    const auto held = Qt::KeyboardModifiers(from.ConsumeIntegral<uint8_t>() << 24);
    const QKeyEvent event(from.ConsumeBool() ? QEvent::KeyPress : QEvent::KeyRelease, key, held,
        number(from, from.ConsumeBool() ? KEY_MICMUTE + 8 : ~0U), 0, 0, typed(from), from.ConsumeBool());
    emulator.sendKey(event, from.ConsumeBool() ? 0 : char32_t(number(from, 0x110010)));
}

void mouse(Emulator& emulator, FuzzedDataProvider& from) {
    const auto held = Qt::KeyboardModifiers(from.ConsumeIntegral<uint8_t>() << 24);
    const QPointF place(from.ConsumeIntegralInRange<int>(-100'000, 100'000),
        from.ConsumeIntegralInRange<int>(-100'000, 100'000));
    const QMouseEvent event(QEvent::MouseMove, place, place, Qt::LeftButton,
        from.ConsumeBool() ? Qt::LeftButton : Qt::NoButton, held);
    if (from.ConsumeBool()) {
        emulator.wheel(from.ConsumeIntegralInRange<int>(-200, 200), event, place);
    } else if (emulator.takesMouse(held)) {
        const auto action = oneOf(from, {GHOSTTY_MOUSE_ACTION_PRESS, GHOSTTY_MOUSE_ACTION_RELEASE,
            GHOSTTY_MOUSE_ACTION_MOTION});
        emulator.sendMouse(action, GhosttyMouseButton(number(from, GHOSTTY_MOUSE_BUTTON_ELEVEN)), event, place);
    }
}

void select(Emulator& emulator, FuzzedDataProvider& from) {
    const auto cell = [&] {
        return from.ConsumeBool() ? QPoint(int(number(from, 120)), int(number(from, 50)))
            : QPoint(from.ConsumeIntegral<int>(), from.ConsumeIntegral<int>());
    };
    switch (number(from, 5)) {
    case 0:
        emulator.startSelection(cell(), Emulator::Unit(number(from, 2)));
        break;
    case 1:
        emulator.extendSelection(cell());
        break;
    case 2:
        emulator.selectAll();
        break;
    case 3:
        emulator.clearSelection();
        break;
    default:
        emulator.selectedText();
    }
}

void scroll(Emulator& emulator, FuzzedDataProvider& from) {
    const qint64 rows = from.ConsumeBool() ? from.ConsumeIntegralInRange<int>(-100, 100)
        : from.ConsumeIntegral<qint64>();
    from.ConsumeBool() ? emulator.scrollBy(rows) : emulator.scrollTo(rows);
}

void colours(Emulator& emulator, FuzzedDataProvider& from) {
    const auto colour = [&] { return QColor::fromRgb(from.ConsumeIntegral<uint32_t>()); };
    TerminalColours made{colour(), colour(), {}};
    made.palette.fill(colour());
    emulator.setColours(made);
}

// Signs that are drawn here and not by a font, also in cells that no font gives.
void sign(FuzzedDataProvider& from) {
    static constexpr char32_t firsts[] = {0x2500, 0x2580, 0x2800, 0x1fb00, 0xe0b0};
    const QSize cell(1 + int(number(from, 80)), 1 + int(number(from, 160)));
    QImage picture(cell, QImage::Format_ARGB32_Premultiplied);
    QPainter painter(&picture);
    drawSign(painter, oneOf(from, firsts) + number(from, 0x100), cell, 1 + int(number(from, 8)));
}

} // namespace

// Qt and fontconfig keep the fonts they have opened until the process ends, which would be called leaks.
extern "C" const char* __lsan_default_suppressions() {
    return "leak:QFontDatabasePrivate\nleak:libfontconfig\n";
}

extern "C" int LLVMFuzzerInitialize(int*, char***) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    qputenv("LC_ALL", "C.UTF-8");
    // Said for every script a font has no shaping for.
    qputenv("QT_LOGGING_RULES", "qt.text.font.db=false");
    // What Qt has to say goes to the output, not the journal.
    qputenv("QT_FORCE_STDERR_LOGGING", "1");
    // All of this stays until the process ends.
    static int count = 1;
    static char name[] = "fuzz";
    static char* words[] = {name, nullptr};
    new QGuiApplication(count, words);
    // Without this Qt takes its own drawing where there is no graphics card, which has no letters to give.
    qputenv("QT_QUICK_BACKEND", "rhi");
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Null);
    auto* control = new QQuickRenderControl;
    window = new QQuickWindow(control);
    if (!control->initialize())
        qFatal("no scene graph");
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t length) {
    FuzzedDataProvider from(data, length);
    Emulator emulator;
    Grid grid(window);
    TerminalSize size = someSize(from);
    Grid::Look look = someLook(from);
    GhosttyRenderState state = nullptr;
    ghostty_render_state_new(nullptr, &state);
    emulator.resize(size);
    colours(emulator, from);
    int largeDrawn = 0;

    const auto draw = [&] {
        if (size.columns * size.rows > usualCells && largeDrawn++ > 0)
            return;
        Grid::Writing writing{from.ConsumeBool(), from.ConsumeBool(), {}};
        if (number(from, 7) == 0)
            writing.unfinished = typed(from);
        // Letters left for later are drawn by the next pictures.
        for (int pictures = 0; pictures < 4 && grid.update(emulator, look, writing) == Grid::Drawn::Part; ++pictures) {}
    };

    while (from.remaining_bytes() > 0) {
        switch (number(from, 24)) {
        case 0:
            size = someSize(from);
            emulator.resize(size);
            break;
        case 1:
        case 2:
        case 3:
            draw();
            break;
        case 4:
            emulator.view();
            emulator.cursor();
            emulator.title();
            emulator.running();
            emulator.update(state);
            break;
        case 5:
            scroll(emulator, from);
            break;
        case 6:
        case 7:
            select(emulator, from);
            break;
        case 8:
            press(emulator, from);
            break;
        case 9:
            mouse(emulator, from);
            break;
        case 10:
            emulator.paste(QByteArray::fromStdString(printed(from)), from.ConsumeBool());
            emulator.sendText(typed(from).toUtf8());
            emulator.sendFocus(from.ConsumeBool());
            break;
        case 11:
            if (number(from, 3) == 0)
                colours(emulator, from);
            else if (number(from, 1) == 0)
                look = someLook(from);
            else
                sign(from);
            break;
        default:
            emulator.print(printed(from));
        }
    }
    draw();
    emulator.selectAll();
    emulator.selectedText();
    ghostty_render_state_free(state);
    return 0;
}
