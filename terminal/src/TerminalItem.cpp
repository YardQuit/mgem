// SPDX-License-Identifier: GPL-3.0-or-later
#include "TerminalItem.hpp"

#include <QClipboard>
#include <QGuiApplication>
#include <QInputMethodEvent>
#include <QQuickWindow>
#include <QStyleHints>
#include <QTimer>

namespace {

// Wider or higher than any screen; a line is one row of the scene graph, which counts to 65535.
constexpr int mostCells = 2000;
constexpr int linesOfOneNotch = 3;

} // namespace

TerminalItem::TerminalItem(QQuickItem* parent) : QQuickItem(parent) {
    setFlags(ItemHasContents | ItemAcceptsInputMethod);
    setAcceptedMouseButtons(Qt::LeftButton);
    colours.foreground = Qt::black;
    colours.background = Qt::white;
    colours.palette.fill(Qt::black);
    connect(&emulator, &Emulator::changed, this, &TerminalItem::follow);
    connect(&emulator, &Emulator::titleChanged, this, [this] {
        name = emulator.title();
        emit titleChanged();
    });
    connect(&emulator, &Emulator::ended, this, [this](int status) { emit finished(status, {}); });
}

void TerminalItem::start(const QStringList& command, const QString& folder) {
    std::vector<std::string> words;
    for (const auto& word : command)
        words.push_back(word.toStdString());
    if (words.empty())
        words.push_back(loginShell());
    refit();
    if (const auto problem = emulator.start(words, folder.toStdString()))
        emit finished(127, QString::fromStdString(problem.message()));
}

void TerminalItem::copy() {
    if (const QString text = emulator.selectedText(); !text.isEmpty())
        QGuiApplication::clipboard()->setText(text);
}

void TerminalItem::paste(bool evenUnsafe) {
    const QByteArray text = QGuiApplication::clipboard()->text().toUtf8();
    if (!text.isEmpty() && emulator.paste(text, evenUnsafe) == Emulator::Paste::Unsafe)
        emit pasteRefused();
}

void TerminalItem::setFontFamily(const QString& wanted) {
    family = wanted;
    refit();
    emit lookChanged();
}

void TerminalItem::setFontSize(qreal wanted) {
    fontSize = wanted;
    refit();
    emit lookChanged();
}

void TerminalItem::setForeground(const QColor& colour) {
    colours.foreground = colour;
    changeColours();
}

void TerminalItem::setBackground(const QColor& colour) {
    colours.background = colour;
    changeColours();
}

void TerminalItem::setPalette(const QList<QColor>& palette) {
    std::copy_n(palette.begin(), std::min<qsizetype>(palette.size(), qsizetype(colours.palette.size())),
        colours.palette.begin());
    changeColours();
}

void TerminalItem::changeColours() {
    if (isComponentComplete())
        emulator.setColours(colours);
    emit lookChanged();
}

void TerminalItem::componentComplete() {
    QQuickItem::componentComplete();
    emulator.setColours(colours);
    refit();
}

QSizeF TerminalItem::cell() const {
    return QSizeF(font.cell) / ratio;
}

// Fits the font to the screen's pixels and the number of cells to the size.
void TerminalItem::refit() {
    if (!isComponentComplete() || !window())
        return;
    // The window's own ratio: the screen's is rounded up at 1.25 and 1.5.
    ratio = window()->effectiveDevicePixelRatio();
    if (const CellFont wanted(family, fontSize, ratio); wanted != font) {
        font = wanted;
        emit cellChanged();
    }
    const auto fitting = [this](qreal length, int one) {
        return uint16_t(std::clamp(int(length * ratio + 0.01) / one, 1, mostCells));
    };
    if (width() > 0 && height() > 0)
        emulator.resize({fitting(width(), font.cell.width()), fitting(height(), font.cell.height()),
            uint16_t(font.cell.width()), uint16_t(font.cell.height())});
    update();
}

// Goes after what the program printed.
void TerminalItem::follow() {
    if (const TerminalView now = emulator.view(); now != view) {
        view = now;
        emit viewChanged();
    }
    update();
}

void TerminalItem::setFirstRow(qreal row) {
    if (const auto wanted = qRound64(row); wanted != view.first)
        emulator.scrollTo(wanted);
}

QSGNode* TerminalItem::updatePaintNode(QSGNode* old, UpdatePaintNodeData*) {
    auto* grid = static_cast<Grid*>(old);
    if (!grid)
        grid = new Grid(window());
    // What holds the item may lie between two pixels.
    const QPointF corner = mapToScene({}) * ratio;
    QMatrix4x4 shift;
    shift.translate(float((std::round(corner.x()) - corner.x()) / ratio),
        float((std::round(corner.y()) - corner.y()) / ratio));
    if (shift != grid->matrix())
        grid->setMatrix(shift);
    if (!grid->update(emulator, {font, ratio, colours.foreground, colours.background, hasActiveFocus()}))
        // This is not the thread of the item, which waits meanwhile.
        QMetaObject::invokeMethod(this, [this] {
            QTimer::singleShot(Emulator::longestHold, this, &QQuickItem::update);
        }, Qt::QueuedConnection);
    return grid;
}

void TerminalItem::geometryChange(const QRectF& now, const QRectF& before) {
    QQuickItem::geometryChange(now, before);
    if (now.size() != before.size())
        refit();
}

void TerminalItem::itemChange(ItemChange change, const ItemChangeData& data) {
    QQuickItem::itemChange(change, data);
    if (change == ItemDevicePixelRatioHasChanged || change == ItemSceneChange)
        refit();
}

void TerminalItem::keyPressEvent(QKeyEvent* event) {
    event->setAccepted(emulator.sendKey(*event));
}

void TerminalItem::keyReleaseEvent(QKeyEvent* event) {
    event->setAccepted(emulator.sendKey(*event));
}

void TerminalItem::inputMethodEvent(QInputMethodEvent* event) {
    if (!event->commitString().isEmpty())
        emulator.sendText(event->commitString().toUtf8());
    event->accept();
}

QVariant TerminalItem::inputMethodQuery(Qt::InputMethodQuery query) const {
    switch (query) {
    case Qt::ImEnabled:
        return true;
    case Qt::ImHints:
        return int(Qt::ImhNoPredictiveText | Qt::ImhNoAutoUppercase | Qt::ImhSensitiveData);
    default:
        return QQuickItem::inputMethodQuery(query);
    }
}

void TerminalItem::focusInEvent(QFocusEvent* event) {
    QQuickItem::focusInEvent(event);
    emulator.sendFocus(true);
    update();
}

void TerminalItem::focusOutEvent(QFocusEvent* event) {
    QQuickItem::focusOutEvent(event);
    emulator.sendFocus(false);
    update();
}

QPoint TerminalItem::cellAt(QPointF place) const {
    return {int(place.x() / cell().width()), int(view.first + qint64(std::floor(place.y() / cell().height())))};
}

void TerminalItem::mousePressEvent(QMouseEvent* event) {
    forceActiveFocus(Qt::MouseFocusReason);
    const auto* hints = QGuiApplication::styleHints();
    const bool again = presses && sincePress.elapsed() < hints->mouseDoubleClickInterval()
        && (event->position() - pressedAt).manhattanLength() < hints->startDragDistance();
    presses = again ? presses % 3 + 1 : 1;
    sincePress.start();
    pressedAt = event->position();
    pressedCell = cellAt(pressedAt);
    selecting = presses > 1;
    if (selecting)
        mouseMoveEvent(event);
    else
        emulator.clearSelection();
}

void TerminalItem::mouseMoveEvent(QMouseEvent* event) {
    selecting |= (event->position() - pressedAt).manhattanLength()
        >= QGuiApplication::styleHints()->startDragDistance();
    if (selecting)
        emulator.select(pressedCell, cellAt(event->position()),
            presses == 2 ? Emulator::Unit::Word : presses == 3 ? Emulator::Unit::Line : Emulator::Unit::Cell);
}

void TerminalItem::mouseReleaseEvent(QMouseEvent*) {
    selecting = false;
}

void TerminalItem::wheelEvent(QWheelEvent* event) {
    // On Wayland a mouse gives pixels too, but only a touchpad says when it starts and stops. It turns in parts of
    // a line; what is left over counts with the next.
    const bool touchpad = event->phase() != Qt::NoScrollPhase && !event->pixelDelta().isNull();
    const int line = touchpad ? std::max(1, qRound(cell().height())) : 120 / linesOfOneNotch;
    wheelTurned += touchpad ? event->pixelDelta().y() : event->angleDelta().y();
    if (const int lines = wheelTurned / line) {
        wheelTurned -= lines * line;
        emulator.wheel(-lines);
    }
}
