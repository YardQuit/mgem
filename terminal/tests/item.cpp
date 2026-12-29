// SPDX-License-Identifier: GPL-3.0-or-later
// The terminal as QML has it, in a window: what is drawn, input methods and the mouse. Needs a session with a
// graphics card, as the letters are put together there.
#include <QClipboard>
#include <QGuiApplication>
#include <QInputMethodEvent>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QStyleHints>
#include <QTest>
#include <cmath>
#include <memory>

namespace {

// A window with a terminal of 40 columns and 10 rows.
struct Shown {
    QQmlEngine engine;
    QQuickWindow window;
    std::unique_ptr<QQuickItem> terminal;
    QSizeF cell;

    explicit Shown(const QString& script) {
        engine.addImportPath(QStringLiteral(TERMINAL_IMPORT_PATH));
        QQmlComponent component(&engine);
        component.setData("import Mgem.Terminal\nTerminal { fontFamily: \"Cascadia Mono NF\" }", {});
        terminal.reset(qobject_cast<QQuickItem*>(component.create()));
        if (!terminal)
            qFatal("%s", qPrintable(component.errorString()));
        window.setColor(Qt::white);
        terminal->setParentItem(window.contentItem());
        window.resize(500, 300);
        window.show();
        if (!QTest::qWaitForWindowActive(&window))
            qFatal("no window");
        cell = terminal->property("cell").toSizeF();
        terminal->setSize({cell.width() * 40, cell.height() * 10});
        terminal->forceActiveFocus();
        QMetaObject::invokeMethod(terminal.get(), "start", QStringList({"/bin/sh", "-c", script}), QString("/"));
        QTest::qWait(700);
    }

    // The dark share of a part of the terminal, given in cells.
    double ink(QRectF cells) {
        const QImage picture = window.grabWindow();
        const qreal ratio = picture.width() / qreal(window.width());
        const QRect part = QRectF(cells.x() * cell.width() * ratio, cells.y() * cell.height() * ratio,
            cells.width() * cell.width() * ratio, cells.height() * cell.height() * ratio).toRect();
        int dark = 0;
        for (int y = part.top(); y <= part.bottom(); ++y)
            for (int x = part.left(); x <= part.right(); ++x)
                dark += qGray(picture.pixel(x, y)) < 128;
        return dark / double(part.width() * part.height());
    }

    QString copied() {
        QMetaObject::invokeMethod(terminal.get(), "copy");
        return QGuiApplication::clipboard()->text();
    }
};

} // namespace

class ItemTest : public QObject {
    Q_OBJECT

private slots:
    void inputMethod() {
        // Without the cursor, and with what is sent told in the title.
        Shown shown("stty -echo; printf '\033[?25labc'; read text; printf '\033]2;%s\007' \"$text\"; sleep 9");
        const QRectF after(3, 0, 6, 1);
        QCOMPARE(shown.ink(after), 0.0);
        const auto place = [&] { return shown.terminal->inputMethodQuery(Qt::ImCursorRectangle).toRectF(); };
        QCOMPARE(place().x(), 3 * shown.cell.width());

        QInputMethodEvent making("漢字", {});
        QGuiApplication::sendEvent(shown.terminal.get(), &making);
        QVERIFY(shown.ink(after) > 0.05);
        QVERIFY(shown.ink({0, 0, 3, 1}) > 0.02);

        QInputMethodEvent done("", {});
        done.setCommitString("é漢");
        QGuiApplication::sendEvent(shown.terminal.get(), &done);
        QCOMPARE(shown.ink(after), 0.0);
        QTest::keyClick(&shown.window, Qt::Key_Return);
        QTRY_COMPARE(shown.terminal->property("title").toString(), "é漢");
    }

    void unfinishedTextFitsOnTheScreen() {
        Shown shown("printf '\033[?25l%38s' ''; sleep 9");
        QInputMethodEvent making("漢字漢字", {});
        QGuiApplication::sendEvent(shown.terminal.get(), &making);
        QVERIFY(shown.ink({31, 0, 8, 1}) > 0.05);
    }

    void linesMeet() {
        Shown shown("printf '\033[?25l'; for i in 1 2 3 4 5; do echo '││┃║──━━══'; done; sleep 9");
        const QImage picture = shown.window.grabWindow();
        const qreal ratio = picture.width() / qreal(shown.window.width());
        const int high = qRound(shown.cell.height() * ratio), wide = qRound(shown.cell.width() * ratio);
        for (const int column : {0, 1, 2}) {
            const int x = column * wide + wide / 2;
            for (int y = 0; y < 5 * high; ++y)
                QVERIFY2(qGray(picture.pixel(x, y)) < 64 || qGray(picture.pixel(x - 1, y)) < 64,
                    qPrintable(QString("column %1, %2 down").arg(column).arg(y)));
        }
        for (int x = 4 * wide; x < 8 * wide; ++x)
            QVERIFY2(qGray(picture.pixel(x, high / 2)) < 64 || qGray(picture.pixel(x, high / 2 - 1)) < 64,
                qPrintable(QString("%1 across").arg(x)));
    }

    void selectingPastTheEdge() {
        Shown shown("seq 100; sleep 9");
        const auto at = [&](qreal column, qreal row) {
            return QPointF(column * shown.cell.width(), row * shown.cell.height()).toPoint();
        };
        QTest::mousePress(&shown.window, Qt::LeftButton, {}, at(2.5, 5.5));
        QTest::mouseMove(&shown.window, at(2.5, 3));
        QMouseEvent out(QEvent::MouseMove, at(0, -1), at(0, -1), at(0, -1), Qt::NoButton, Qt::LeftButton, {});
        QGuiApplication::sendEvent(&shown.window, &out);
        // The mouse stays where it is.
        QTRY_COMPARE(shown.terminal->property("firstRow").toInt(), 0);
        QTest::mouseRelease(&shown.window, Qt::LeftButton, {}, at(0.5, 0.5));
        const QString text = shown.copied();
        QVERIFY2(text.startsWith("1\n2\n") && text.endsWith("\n96\n97"), qPrintable(text));
        const int row = shown.terminal->property("firstRow").toInt();
        QTest::qWait(200);
        QCOMPARE(shown.terminal->property("firstRow").toInt(), row);
    }

    void words() {
        Shown shown("echo one two-three; sleep 9");
        const QPoint place = QPointF(1.5 * shown.cell.width(), 0.5 * shown.cell.height()).toPoint();
        QTest::mouseDClick(&shown.window, Qt::LeftButton, {}, place);
        QCOMPARE(shown.copied(), "one");
    }

    void cursorBlinks() {
        Shown shown("sleep 30");
        const int half = QGuiApplication::styleHints()->cursorFlashTime() / 2;
        if (half <= 0)
            QSKIP("cursors do not blink here");
        bool seen[2] = {};
        for (int i = 0; i < 12; ++i) {
            seen[shown.ink({0, 0, 1, 1}) > 0.9] = true;
            QTest::qWait(half / 3);
        }
        QVERIFY(seen[0] && seen[1]);
        // A program can have it still, and a key shows it at once.
        Shown still("printf '\033[2 q'; sleep 30");
        for (int i = 0; i < 6; ++i) {
            QVERIFY(still.ink({0, 0, 1, 1}) > 0.9);
            QTest::qWait(half / 2);
        }
    }
};

QTEST_MAIN(ItemTest)
#include "item.moc"
