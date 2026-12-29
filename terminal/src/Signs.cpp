// SPDX-License-Identifier: GPL-3.0-or-later
#include "Signs.hpp"

#include <QPainterPath>
#include <algorithm>
#include <array>
#include <cmath>

namespace {

enum Weight { None, Light, Heavy, Double };

// The arms of U+2500 to U+257F to the left, up, right and down, each a Weight. "...." has a form of its own.
constexpr const char* arms =
    "1010" "2020" "0101" "0202" "...." "...." "...." "...." "...." "...." "...." "...." "0011" "0021" "0012" "0022"
    "1001" "2001" "1002" "2002" "0110" "0120" "0210" "0220" "1100" "2100" "1200" "2200" "0111" "0121" "0211" "0112"
    "0212" "0221" "0122" "0222" "1101" "2101" "1201" "1102" "1202" "2201" "2102" "2202" "1011" "2011" "1021" "2021"
    "1012" "2012" "1022" "2022" "1110" "2110" "1120" "2120" "1210" "2210" "1220" "2220" "1111" "2111" "1121" "2121"
    "1211" "1112" "1212" "2211" "1221" "2112" "1122" "2221" "2122" "2212" "1222" "2222" "...." "...." "...." "...."
    "3030" "0303" "0031" "0013" "0033" "3001" "1003" "3003" "0130" "0310" "0330" "3100" "1300" "3300" "0131" "0313"
    "0333" "3101" "1303" "3303" "3031" "1013" "3033" "3130" "1310" "3330" "3131" "1313" "3333" "...." "...." "...."
    "...." "...." "...." "...." "1000" "0100" "0010" "0001" "2000" "0200" "0020" "0002" "1020" "0102" "2010" "0201";

/** Draws along one direction, so that what lies and what stands is one piece of code. */
class Pen {
public:
    Pen(QPainter& painter, QSize cell, int line, bool upright) : painter(painter), upright(upright), line(line),
        length(upright ? cell.height() : cell.width()), across(upright ? cell.width() : cell.height()) {}

    /** Draws the arms of a sign in this direction. Side is an arm that crosses, before being that at the origin. */
    void arms(int before, int after, int firstSide, int secondSide) {
        if (before)
            arm(before, false, after, firstSide, secondSide);
        if (after)
            arm(after, true, before, firstSide, secondSide);
    }

    void dashes(int count, int thick) {
        const int gap = std::max(1, length / (count * 3));
        for (int i = 0; i < count; ++i) {
            const int from = i * length / count + gap / 2, to = (i + 1) * length / count - (gap - gap / 2);
            bar(from, to, (across - thick) / 2, thick);
        }
    }

private:
    void bar(int from, int to, int at, int thick) {
        painter.fillRect(upright ? QRect(at, from, thick, to - from) : QRect(from, at, to - from, thick), Qt::white);
    }

    void arm(int weight, bool onwards, int opposite, int firstSide, int secondSide) {
        const auto draw = [&](int reach, int at, int thick) {
            bar(onwards ? reach : 0, onwards ? length : reach, at, thick);
        };
        // Where the two lines of a double one start, along this direction and across it.
        const int nearLine = (length - 3 * line) / 2, farLine = nearLine + 2 * line, top = (across - 3 * line) / 2;
        const auto over = [&](int crossing) {
            const int start = (length - crossing) / 2;
            return onwards ? start : start + crossing;
        };
        // To the first of the two crossing lines from here, or past the second.
        const int toNear = onwards ? farLine : nearLine + line, toFar = onwards ? nearLine : farLine + line;
        if (weight != Double) {
            const int crossing = line
                * std::max(firstSide == Double ? 0 : firstSide, secondSide == Double ? 0 : secondSide);
            int reach = over(crossing);
            if (!opposite && (firstSide == Double || secondSide == Double))
                reach = firstSide == secondSide ? toNear : toFar;
            return draw(reach, (across - weight * line) / 2, weight * line);
        }
        for (const bool second : {false, true}) {
            const int side = second ? secondSide : firstSide, other = second ? firstSide : secondSide;
            const int reach = side == Double ? toNear : side ? over(side * line)
                : other == Double ? toFar : over(other * line);
            draw(reach, second ? top + 2 * line : top, line);
        }
    }

    QPainter& painter;
    bool upright;
    int line, length, across;
};

void stroke(QPainter& painter, const QPainterPath& path, qreal thick) {
    painter.setRenderHint(QPainter::Antialiasing);
    painter.strokePath(path, QPen(Qt::white, thick, Qt::SolidLine, Qt::FlatCap));
}

bool drawBox(QPainter& painter, int index, QSize cell, int line) {
    const int w = cell.width(), h = cell.height();
    Pen lying(painter, cell, line, false), upright(painter, cell, line, true);
    if (const char* arm = arms + index * 4; *arm != '.') {
        const int left = arm[0] - '0', up = arm[1] - '0', right = arm[2] - '0', down = arm[3] - '0';
        lying.arms(left, right, up, down);
        upright.arms(up, down, left, right);
        return true;
    }
    if (index < 0x0c || (index >= 0x4c && index < 0x50)) {
        // Three, four or two dashes; light and heavy, lying and upright by turns.
        (index & 2 ? upright : lying).dashes(index >= 0x4c ? 2 : index < 8 ? 3 : 4, (index & 1 ? 2 : 1) * line);
        return true;
    }
    QPainterPath path;
    if (index < 0x71) {
        const qreal x = (w - line) / 2 + line / 2.0, y = (h - line) / 2 + line / 2.0, round = std::min(w, h) / 2.0;
        const bool right = index == 0x6d || index == 0x70, down = index == 0x6d || index == 0x6e;
        path.moveTo(right ? w : 0, y);
        path.lineTo(right ? x + round : x - round, y);
        path.quadTo(x, y, x, down ? y + round : y - round);
        path.lineTo(x, down ? h : 0);
    } else {
        // Both for the cross. They go past the corners, where they meet those of the next cells.
        painter.setClipRect(QRect({}, cell));
        const qreal more = line, along = more * h / w;
        if (index != 0x72) {
            path.moveTo(-more, h + along);
            path.lineTo(w + more, -along);
        }
        if (index != 0x71) {
            path.moveTo(-more, -along);
            path.lineTo(w + more, h + along);
        }
    }
    stroke(painter, path, line);
    return true;
}

void drawBlock(QPainter& painter, int index, QSize cell) {
    const int w = cell.width(), h = cell.height();
    const auto fill = [&](int x, int y, int right, int bottom) {
        painter.fillRect(x, y, right - x, bottom - y, Qt::white);
    };
    const auto part = [](int length, int eighths) { return qRound(length * eighths / 8.0); };
    if (index == 0x00)
        fill(0, 0, w, part(h, 4));
    else if (index <= 0x08)
        fill(0, h - part(h, index), w, h);
    else if (index <= 0x0f)
        fill(0, 0, std::max(1, part(w, 0x10 - index)), h);
    else if (index == 0x10)
        fill(part(w, 4), 0, w, h);
    else if (index <= 0x13)
        painter.fillRect(0, 0, w, h, QColor(255, 255, 255, 64 * (index - 0x10)));
    else if (index == 0x14)
        fill(0, 0, w, part(h, 1));
    else if (index == 0x15)
        fill(w - std::max(1, part(w, 1)), 0, w, h);
    else {
        // Quarters: upper left 1, upper right 2, lower left 4, lower right 8.
        const int quarters = std::array{4, 8, 1, 13, 9, 7, 11, 2, 6, 14}[size_t(index - 0x16)];
        const int x = part(w, 4), y = part(h, 4);
        for (int i = 0; i < 4; ++i)
            if (quarters & 1 << i)
                fill(i & 1 ? x : 0, i & 2 ? y : 0, i & 1 ? w : x, i & 2 ? h : y);
    }
}

void drawBraille(QPainter& painter, int dots, QSize cell) {
    // The seventh and eighth came later, below the six.
    constexpr int bits[4][2] = {{0x01, 0x08}, {0x02, 0x10}, {0x04, 0x20}, {0x40, 0x80}};
    const int side = std::max(1, std::min(cell.width() / 4, cell.height() / 8));
    for (int row = 0; row < 4; ++row)
        for (int column = 0; column < 2; ++column)
            if (dots & bits[row][column])
                painter.fillRect((2 * column + 1) * cell.width() / 4 - side / 2,
                    (2 * row + 1) * cell.height() / 8 - side / 2, side, side, Qt::white);
}

void drawSixths(QPainter& painter, int index, QSize cell) {
    // All ways to fill two by three, but for those that are blocks already: nothing, the left half, the right
    // half, all.
    int parts = index + 1;
    parts += parts >= 0b010101;
    parts += parts >= 0b101010;
    for (int i = 0; i < 6; ++i) {
        const int column = i % 2, row = i / 2;
        const QPoint from(column * qRound(cell.width() / 2.0), qRound(row * cell.height() / 3.0));
        const QPoint to(column ? cell.width() : qRound(cell.width() / 2.0), qRound((row + 1) * cell.height() / 3.0));
        if (parts & 1 << i)
            painter.fillRect(QRect(from, QSize(to.x() - from.x(), to.y() - from.y())), Qt::white);
    }
}

// The arrows of status lines, which take a whole cell: right and left, filled or only the line.
void drawArrow(QPainter& painter, int index, QSize cell, int line) {
    const qreal w = cell.width(), h = cell.height(), back = index < 2 ? 0 : w, tip = w - back;
    QPainterPath path(QPointF(back, 0));
    path.lineTo(tip, h / 2);
    path.lineTo(back, h);
    painter.setClipRect(QRect({}, cell));
    if (index & 1)
        return stroke(painter, path, line);
    painter.setRenderHint(QPainter::Antialiasing);
    painter.fillPath(path, Qt::white);
}

} // namespace

bool drawSign(QPainter& painter, char32_t sign, QSize cell, int line) {
    if (sign >= 0x2500 && sign <= 0x257f)
        return drawBox(painter, int(sign - 0x2500), cell, line);
    if (sign >= 0x2580 && sign <= 0x259f)
        drawBlock(painter, int(sign - 0x2580), cell);
    else if (sign >= 0x2800 && sign <= 0x28ff)
        drawBraille(painter, int(sign - 0x2800), cell);
    else if (sign >= 0x1fb00 && sign <= 0x1fb3b)
        drawSixths(painter, int(sign - 0x1fb00), cell);
    else if (sign >= 0xe0b0 && sign <= 0xe0b3)
        drawArrow(painter, int(sign - 0xe0b0), cell, line);
    else
        return false;
    return true;
}
