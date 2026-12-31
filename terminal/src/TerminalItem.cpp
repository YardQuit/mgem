// SPDX-License-Identifier: GPL-3.0-or-later
#include "TerminalItem.hpp"
#include "Layout.hpp"

#include <QClipboard>
#include <QFile>
#include <QGuiApplication>
#include <QInputMethodEvent>
#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QStyleHints>
#include <QTimer>

using namespace std::chrono_literals;

namespace {

// Wider or higher than any screen; a line is one row of the scene graph, which counts to 65535.
constexpr int mostCells = 2000;
constexpr int linesOfOneNotch = 3;
// A cursor that is not used stops blinking, so that an idle window draws nothing.
constexpr std::chrono::milliseconds blinksFor = 15s;
constexpr std::chrono::milliseconds pullInterval = 40ms;
constexpr std::chrono::milliseconds tellInterval = 50ms;

GhosttyMouseButton toButton(Qt::MouseButtons buttons) {
    return buttons & Qt::LeftButton ? GHOSTTY_MOUSE_BUTTON_LEFT
        : buttons & Qt::RightButton ? GHOSTTY_MOUSE_BUTTON_RIGHT
        : buttons & Qt::MiddleButton ? GHOSTTY_MOUSE_BUTTON_MIDDLE
        : buttons & Qt::BackButton ? GHOSTTY_MOUSE_BUTTON_EIGHT
        : buttons & Qt::ForwardButton ? GHOSTTY_MOUSE_BUTTON_NINE : GHOSTTY_MOUSE_BUTTON_UNKNOWN;
}

} // namespace

TerminalItem::TerminalItem(QQuickItem* parent) : QQuickItem(parent) {
    setFlags(ItemHasContents | ItemAcceptsInputMethod);
    setAcceptedMouseButtons(Qt::AllButtons);
    setAcceptHoverEvents(true);
    setCursor(Qt::IBeamCursor);
    // It has to be there before the window gets the keyboard, to be told how the layout stands.
    Layout::current();
    colours.foreground = Qt::black;
    colours.background = Qt::white;
    colours.palette.fill(Qt::black);
    connect(&emulator, &Emulator::changed, this, &TerminalItem::follow);
    connect(&watch, &RemoteWatch::changed, this, &TerminalItem::remoteChanged);
    // Not at once, as a program may change it without end. No more is told until it is read.
    connect(&emulator, &Emulator::titleChanged, this, [this] {
        QTimer::singleShot(100ms, this, [this] {
            name = emulator.title();
            emit titleChanged();
        });
    });
    connect(&emulator, &Emulator::ended, this, [this](int status) { emit finished(status, {}); });
}

void TerminalItem::start(const QStringList& command, const QString& folder) {
    std::vector<std::string> words;
    for (const auto& word : command)
        words.push_back(word.toStdString());
    if (words.empty())
        words.push_back(loginShell());
    toStart.emplace(std::move(words), folder.toStdString());
    if (window() && window()->isSceneGraphInitialized())
        begin();
}

// Starts the program now that the window is drawn, or tells why that cannot be.
void TerminalItem::begin() {
    if (!toStart || !window())
        return;
    const auto [words, folder] = *std::exchange(toStart, {});
    // The letters are put together by the graphics card. Drawn without one, by Qt itself, the window stays empty.
    if (!QSGRendererInterface::isApiRhiBased(window()->rendererInterface()->graphicsApi())) {
        emit undrawable(tr("Qt draws without OpenGL here (QT_QUICK_BACKEND), which the terminal needs"));
        return;
    }
    refit();
    // Tells bin/mgem-open-terminal that no other terminal may run the program after this.
    if (const QString note = qEnvironmentVariable("MGEM_TERMINAL_NOTE"); !note.isEmpty())
        QFile::remove(note);
    if (const auto problem = emulator.start(words, folder))
        emit finished(127, QString::fromStdString(problem.message()));
    else
        // The cursor is to blink also before the program prints anything.
        follow();
}

void TerminalItem::copy() {
    if (const QString text = emulator.selectedText(); !text.isEmpty())
        QGuiApplication::clipboard()->setText(text);
}

void TerminalItem::paste(bool chosen) {
    const QString text = QGuiApplication::clipboard()->text(chosen ? QClipboard::Selection : QClipboard::Clipboard);
    if (text.isEmpty() || emulator.paste(text.toUtf8(), false) != Emulator::Paste::Unsafe)
        return;
    refused = text;
    emit pasteRefused();
}

void TerminalItem::pasteAnyway() {
    emulator.paste(std::exchange(refused, {}).toUtf8(), true);
}

QVariant TerminalItem::running() {
    const auto name = emulator.running();
    return name ? QVariant(*name) : QVariant::fromValue(nullptr);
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
        // At once, and then no more often than anybody sees: each time, all that shows the place is laid out again.
        if (telling.isActive()) {
            untold = true;
        } else {
            emit viewChanged();
            telling.start(tellInterval, this);
        }
    }
    if (const TerminalCursor now = emulator.cursor(); now != writing) {
        writing = now;
        showCursor();
        updateInputMethod(Qt::ImCursorRectangle);
    }
    update();
}

// Shows the cursor, which has moved or been used, and lets it blink from now on.
void TerminalItem::showCursor() {
    const int flash = QGuiApplication::styleHints()->cursorFlashTime();
    sinceUse.start();
    if (!std::exchange(cursorShown, true))
        update();
    blink.stop();
    hold(blink, writing.blinking && flash > 0 && hasActiveFocus(), std::chrono::milliseconds(flash / 2));
}

void TerminalItem::hold(QBasicTimer& timer, bool wanted, std::chrono::milliseconds interval) {
    if (!wanted)
        timer.stop();
    else if (!timer.isActive())
        timer.start(interval, this);
}

void TerminalItem::timerEvent(QTimerEvent* event) {
    if (event->timerId() == blink.timerId()) {
        cursorShown = !cursorShown || sinceUse.durationElapsed() > blinksFor;
        if (cursorShown && sinceUse.durationElapsed() > blinksFor)
            blink.stop();
        update();
    } else if (event->timerId() == telling.timerId()) {
        if (std::exchange(untold, false)) {
            // Someone may have scrolled since.
            view = emulator.view();
            emit viewChanged();
        } else {
            telling.stop();
        }
    } else if (event->timerId() == pulling.timerId()) {
        // The further out, the faster.
        const qreal over = pulledTo.y() < 0 ? pulledTo.y() : std::max(0.0, pulledTo.y() - height());
        emulator.scrollBy(qint64(std::copysign(1 + std::abs(over) / (2 * cell().height()), over)));
        emulator.extendSelection(cellAt(pulledTo));
    } else {
        QQuickItem::timerEvent(event);
    }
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
    const auto drawn = grid->update(emulator, {font, ratio, colours.foreground, colours.background},
        {hasActiveFocus(), cursorShown, unfinished});
    // This is not the thread of the item, which waits meanwhile.
    if (drawn != Grid::Drawn::All)
        QMetaObject::invokeMethod(this, [this, later = drawn == Grid::Drawn::Nothing ? Emulator::longestHold : 0ms] {
            QTimer::singleShot(later, this, &QQuickItem::update);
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
    if (change == ItemSceneChange && data.window) {
        // From the thread that draws. When something is connected to the second, Qt does not end the process.
        connect(data.window, &QQuickWindow::sceneGraphInitialized, this, &TerminalItem::begin, Qt::QueuedConnection);
        connect(data.window, &QQuickWindow::sceneGraphError, this,
            [this](QQuickWindow::SceneGraphError, const QString& reason) { emit undrawable(reason); },
            Qt::QueuedConnection);
    }
    if (change == ItemDevicePixelRatioHasChanged || change == ItemSceneChange)
        refit();
}

void TerminalItem::keyPressEvent(QKeyEvent* event) {
    event->setAccepted(emulator.sendKey(*event, Layout::current().plain(event->nativeScanCode())));
    showCursor();
}

void TerminalItem::keyReleaseEvent(QKeyEvent* event) {
    event->setAccepted(emulator.sendKey(*event, Layout::current().plain(event->nativeScanCode())));
}

void TerminalItem::inputMethodEvent(QInputMethodEvent* event) {
    if (!event->commitString().isEmpty())
        emulator.sendText(event->commitString().toUtf8());
    if (event->preeditString() != unfinished) {
        unfinished = event->preeditString();
        showCursor();
        update();
    }
    event->accept();
}

QVariant TerminalItem::inputMethodQuery(Qt::InputMethodQuery query) const {
    switch (query) {
    case Qt::ImEnabled:
        return true;
    case Qt::ImHints:
        return int(Qt::ImhNoPredictiveText | Qt::ImhNoAutoUppercase | Qt::ImhSensitiveData);
    case Qt::ImCursorRectangle:
        return QRectF({writing.cell.x() * cell().width(), writing.cell.y() * cell().height()}, cell());
    default:
        return QQuickItem::inputMethodQuery(query);
    }
}

void TerminalItem::focusInEvent(QFocusEvent* event) {
    QQuickItem::focusInEvent(event);
    emulator.sendFocus(true);
    showCursor();
    update();
}

void TerminalItem::focusOutEvent(QFocusEvent* event) {
    QQuickItem::focusOutEvent(event);
    emulator.sendFocus(false);
    blink.stop();
    update();
}

// The cell of what is in view, beside it when the place is.
QPoint TerminalItem::cellAt(QPointF place) const {
    return {int(std::floor(place.x() / cell().width())), int(std::floor(place.y() / cell().height()))};
}

// Tells the program of the mouse if it wants to know. Returns whether it does.
bool TerminalItem::tellMouse(GhosttyMouseAction action, const QSinglePointEvent& event) {
    if (!emulator.takesMouse(event.modifiers()))
        return false;
    const auto button = action == GHOSTTY_MOUSE_ACTION_MOTION ? event.buttons() : Qt::MouseButtons(event.button());
    emulator.sendMouse(action, toButton(button), event, event.position() * ratio);
    return true;
}

void TerminalItem::mousePressEvent(QMouseEvent* event) {
    forceActiveFocus(Qt::MouseFocusReason);
    given = tellMouse(GHOSTTY_MOUSE_ACTION_PRESS, *event);
    if (given)
        return;
    if (event->button() == Qt::MiddleButton)
        return paste(true);
    if (event->button() != Qt::LeftButton)
        return;
    const auto* hints = QGuiApplication::styleHints();
    const bool again = presses && sincePress.elapsed() < hints->mouseDoubleClickInterval()
        && (event->position() - pressedAt).manhattanLength() < hints->startDragDistance();
    presses = again ? presses % 3 + 1 : 1;
    sincePress.start();
    pressedAt = event->position();
    emulator.startSelection(cellAt(pressedAt),
        presses == 2 ? Emulator::Unit::Word : presses == 3 ? Emulator::Unit::Line : Emulator::Unit::Cell);
    selecting = presses > 1;
    if (selecting)
        selectTo(pressedAt);
}

void TerminalItem::mouseMoveEvent(QMouseEvent* event) {
    if (given) {
        tellMouse(GHOSTTY_MOUSE_ACTION_MOTION, *event);
        return;
    }
    if (!(event->buttons() & Qt::LeftButton))
        return;
    selecting |= (event->position() - pressedAt).manhattanLength()
        >= QGuiApplication::styleHints()->startDragDistance();
    if (selecting)
        selectTo(event->position());
}

void TerminalItem::selectTo(QPointF place) {
    pulledTo = place;
    hold(pulling, place.y() < 0 || place.y() > height(), pullInterval);
    emulator.extendSelection(cellAt(place));
}

void TerminalItem::mouseReleaseEvent(QMouseEvent* event) {
    if (given) {
        tellMouse(GHOSTTY_MOUSE_ACTION_RELEASE, *event);
        given = event->buttons() != Qt::NoButton;
        return;
    }
    pulling.stop();
    if (event->button() == Qt::LeftButton && std::exchange(selecting, false))
        if (auto* clipboard = QGuiApplication::clipboard(); clipboard->supportsSelection())
            if (const QString text = emulator.selectedText(); !text.isEmpty())
                clipboard->setText(text, QClipboard::Selection);
}

void TerminalItem::hoverMoveEvent(QHoverEvent* event) {
    const auto shape = tellMouse(GHOSTTY_MOUSE_ACTION_MOTION, *event) ? Qt::ArrowCursor : Qt::IBeamCursor;
    if (QQuickItem::cursor().shape() != shape)
        setCursor(shape);
}

void TerminalItem::wheelEvent(QWheelEvent* event) {
    // On Wayland a mouse gives pixels too, but only a touchpad says when it starts and stops. It turns in parts of
    // a line; what is left over counts with the next.
    const bool touchpad = event->phase() != Qt::NoScrollPhase && !event->pixelDelta().isNull();
    const int line = touchpad ? std::max(1, qRound(cell().height())) : 120 / linesOfOneNotch;
    wheelTurned += touchpad ? event->pixelDelta().y() : event->angleDelta().y();
    if (const int lines = wheelTurned / line) {
        wheelTurned -= lines * line;
        emulator.wheel(-lines, *event, event->position() * ratio);
    }
}
