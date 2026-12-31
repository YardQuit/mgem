// SPDX-License-Identifier: GPL-3.0-or-later
// The terminal as QML has it, in a window: what is drawn, input methods and the mouse. Needs a session with a
// graphics card, as the letters are put together there.
#include <QClipboard>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QInputMethodEvent>
#include <QProcess>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSignalSpy>
#include <QStyleHints>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTest>
#include <atomic>
#include <cmath>
#include <limits>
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

// How much ink a part of a picture has, in pixels that are all of it.
double weight(const QImage& picture, QRect part, QColor ink, QColor paper) {
    const double red = ink.red() - paper.red(), green = ink.green() - paper.green(), blue = ink.blue() - paper.blue();
    double found = 0;
    for (int y = part.top(); y <= part.bottom(); ++y)
        for (int x = part.left(); x <= part.right(); ++x) {
            const QRgb pixel = picture.pixel(x, y);
            found += (qRed(pixel) - paper.red()) * red + (qGreen(pixel) - paper.green()) * green
                + (qBlue(pixel) - paper.blue()) * blue;
        }
    return found / (red * red + green * green + blue * blue);
}

} // namespace

class ItemTest : public QObject {
    Q_OBJECT

private slots:
    // With a real ssh into this computer. The other side gives the window a title that reads like the tag, resets the
    // terminal and takes the title away again, none of which is heard by the tag.
    void sshIsToldOf() {
        if (!QFile::exists("/usr/bin/sshd"))
            QSKIP("no sshd here");
        QTemporaryDir folder;
        const auto made = [&](const char* name) {
            return QProcess::execute("ssh-keygen", {"-q", "-t", "ed25519", "-N", "", "-f", folder.filePath(name)}) == 0;
        };
        QVERIFY(made("host") && made("key"));
        QTcpServer free;
        QVERIFY(free.listen(QHostAddress::LocalHost));
        const QString port = QString::number(free.serverPort());
        free.close();
        QProcess server;
        server.start("/usr/bin/sshd", {"-D", "-e", "-f", "/dev/null", "-h", folder.filePath("host"), "-p", port,
            "-o", "ListenAddress=127.0.0.1", "-o", "UsePAM=no", "-o", "StrictModes=no", "-o", "PidFile=none",
            "-o", "AuthorizedKeysFile=" + folder.filePath("key.pub")});
        QVERIFY(QTest::qWaitFor([&] {
            QTcpSocket socket;
            socket.connectToHost(QHostAddress::LocalHost, port.toUShort());
            return socket.waitForConnected(100);
        }, 5000));

        const QString there = "printf '\\033]2;ssh: elsewhere\\007'; sleep 2; printf '\\033c\\033]2;\\007'; sleep 2";
        Shown shown("set -m; ssh -F none -tt -p " + port + " -i " + folder.filePath("key")
            + " -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \"$(id -un)@localhost\" \""
            + QString(there).replace('"', "\\\"").replace('\\', "\\\\") + "\"; sleep 30");
        const auto tag = [&] { return shown.terminal->property("remote").toString(); };
        const auto title = [&] { return shown.terminal->property("title").toString(); };
        QTRY_COMPARE_WITH_TIMEOUT(tag(), "ssh: localhost", 1500);
        QTRY_COMPARE(title(), "ssh: elsewhere");
        QCOMPARE(tag(), "ssh: localhost");
        QTRY_COMPARE_WITH_TIMEOUT(title(), "", 4000);
        QCOMPARE(tag(), "ssh: localhost");
        QTRY_COMPARE_WITH_TIMEOUT(tag(), "", 5000);
        server.kill();
        server.waitForFinished();
    }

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

    void lettersAreAsStrongAsThoseOfWindows_data() {
        QTest::addColumn<QColor>("ink");
        QTest::addColumn<QColor>("paper");
        const std::tuple<const char*, QColor, QColor> looks[] = {{"dark on light", "#000000", "#ffffff"},
            {"light on dark", "#dadada", "#080d15"}, {"red on light", "#b3261e", "#ffffff"},
            {"blue on dark", "#6ea3f5", "#080d15"}, {"dark on an accent", "#000000", "#35a152"}};
        for (const auto& [name, ink, paper] : looks)
            QTest::newRow(name) << ink << paper;
    }

    // Text in the terminal and in a Text of the same font and size, as MGEM's windows have it.
    void lettersAreAsStrongAsThoseOfWindows() {
        QFETCH(QColor, ink);
        QFETCH(QColor, paper);
        const QString words = "The quick brown fox jumps over 0123 {}[]";
        Shown shown("printf '\033[?25l%s\n\033[1m%s' '" + words + "' '" + words + "'; sleep 9");
        shown.terminal->setProperty("foreground", ink);
        shown.terminal->setProperty("background", paper);
        shown.window.setColor(paper);
        for (const bool bold : {false, true}) {
            QQmlComponent component(&shown.engine);
            component.setData("import QtQuick\nText { textFormat: Text.PlainText; font.family: \"Cascadia Mono NF\" }", {});
            std::unique_ptr<QQuickItem> text(qobject_cast<QQuickItem*>(component.create()));
            text->setProperty("text", words);
            text->setProperty("color", ink);
            QFont font = text->property("font").value<QFont>();
            font.setPixelSize(shown.terminal->property("fontSize").toInt());
            font.setBold(bold);
            text->setProperty("font", font);
            text->setParentItem(shown.window.contentItem());
            text->setPosition({0, shown.terminal->height() + 10});
            const QImage picture = shown.window.grabWindow();
            const qreal ratio = picture.width() / qreal(shown.window.width());
            const auto part = [&](qreal y, qreal width, qreal height) {
                return QRectF(0, y * ratio, width * ratio, height * ratio).toRect();
            };
            const double here = weight(picture, part(bold * shown.cell.height(), shown.terminal->width(), shown.cell.height()), ink, paper);
            const double there = weight(picture, part(text->y(), text->width() + 2, text->height()), ink, paper);
            qInfo("at %g %s: %.0f and %.0f pixels, %.3f", ratio, bold ? "bold" : "plain", here, there, here / there);
            QCOMPARE_LT(std::abs(here / there - 1), 0.04);
        }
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

    void keptLines_data() {
        QTest::addColumn<QString>("script");
        QTest::newRow("the same letters in another colour") << R"(printf '\033[31msame\033[0m\n'; sleep 0.3;
            printf '\033[1;1H\033[2K\033[34msame\033[0m\n'; sleep 0.3; echo end)";
        QTest::newRow("another accent") << R"(printf 'e\314\201 x\n'; sleep 0.3;
            printf '\033[1;1He\314\200 x\n'; sleep 0.3)";
        QTest::newRow("a part that scrolls") << R"(seq 9; sleep 0.3; printf '\033[3;6r\033[6;1H'; sleep 0.3;
            for i in a b c; do printf "\n$i"; sleep 0.1; done; printf '\033[3;1H\033[2M\033[1L new')";
        QTest::newRow("colours of the palette") << R"(printf '\033[31mred\033[0m\n'; sleep 0.3;
            printf '\033]4;1;rgb:00/ff/00\007'; sleep 0.3)";
        QTest::newRow("many lines") << R"(for i in $(seq 9); do seq -f "$i %g" 1100; sleep 0.05; done; seq -s_ 30)";
        QTest::newRow("the other screen") << R"(seq 30; sleep 0.2; printf '\033[?1049hother'; sleep 0.3;
            printf '\033[?1049l')";
        QTest::newRow("a line scrolled in below") << R"(seq 30; sleep 0.2; printf '\033[1;1H\033M\033Mtop'; sleep 0.2)";
    }

    // Lines that were kept look as if all had been drawn anew.
    void keptLines() {
        QFETCH(QString, script);
        Shown shown("printf '\033[?25l'; " + script + "; sleep 30");
        QTest::qWait(700);
        const QImage kept = shown.window.grabWindow();
        shown.terminal->setProperty("foreground", QColor(Qt::red));
        shown.window.grabWindow();
        shown.terminal->setProperty("foreground", QColor(Qt::black));
        QCOMPARE(kept, shown.window.grabWindow());
        // And there is something to compare.
        shown.terminal->setProperty("visible", false);
        QVERIFY(kept != shown.window.grabWindow());
    }

    void newLettersWithoutEnd_data() {
        QTest::addColumn<QString>("letter");
        QTest::newRow("Chinese signs") << "chr(any(0x3400, 0x9fff))";
        QTest::newRow("accents") << "chr(any(97, 123)) + ''.join(chr(any(0x300, 0x36f)) for _ in range(6))";
        QTest::newRow("many accents") << "chr(any(97, 123)) + ''.join(chr(any(0x300, 0x36f)) for _ in range(31))";
        QTest::newRow("plain text") << "chr(any(33, 127))";
    }

    // However many letters a program shows for the first time, the window goes on answering.
    void newLettersWithoutEnd() {
        QFETCH(QString, letter);
        // Before the window, which counts in it from the thread that draws until it is gone.
        std::atomic<int> pictures = 0;
        Shown shown("exec python3 -c \"\nimport random\nany = random.Random(1).randrange\nwhile True:\n"
            " print(''.join(" + letter + " for _ in range(4000)), end='')\n\"");
        shown.window.resize(2500, 1350);
        shown.terminal->setSize({2500, 1350});
        connect(&shown.window, &QQuickWindow::frameSwapped, this, [&] { ++pictures; }, Qt::DirectConnection);
        // The best of three spells, as another program may hold the machine up in one.
        qint64 longest = std::numeric_limits<qint64>::max();
        for (int spell = 0; spell < 3; ++spell) {
            qint64 wait = 0;
            QElapsedTimer all, one;
            for (all.start(); all.elapsed() < 1400; wait = std::max(wait, one.elapsed())) {
                one.start();
                QTest::qWait(1);
            }
            longest = std::min(longest, wait);
        }
        qInfo("%d pictures, the longest wait %lld ms", pictures.load(), longest);
        QVERIFY(longest < LONGEST_WAIT);
        QVERIFY(pictures > 20);
    }

    // What one picture has no time for comes in the next ones, though nothing is printed any more.
    void manyLettersAtOnce() {
        Shown shown("printf '\033[?25l'; sleep 1; python3 -c \"\nfor row in range(9):\n"
            " print(''.join(chr(0x4e00 + 7 * (row * 20 + x)) for x in range(20)))\n\"; sleep 30");
        QTest::qWait(1500);
        for (int row = 0; row < 9; ++row)
            for (int x = 0; x < 40; x += 2)
                QVERIFY2(shown.ink({qreal(x), qreal(row), 2, 1}) > 0.01, qPrintable(QString("%1, %2").arg(x).arg(row)));
    }

    void aSelectionOnKeptLines() {
        Shown shown("printf '\033[?25l'; seq 30; sleep 9");
        const double before = shown.ink({0, 2, 10, 3});
        shown.terminal->setProperty("firstRow", 5);
        QMetaObject::invokeMethod(shown.terminal.get(), "selectAll");
        QTest::qWait(100);
        QVERIFY(shown.ink({0, 2, 2, 3}) > 0.5);
        const QPoint place = QPointF(12 * shown.cell.width(), 0.5 * shown.cell.height()).toPoint();
        QTest::mouseClick(&shown.window, Qt::LeftButton, {}, place);
        QTest::qWait(100);
        QVERIFY(shown.ink({0, 2, 10, 3}) < 2 * before);
    }

    void theScrollBarIsToldOfTheEnd() {
        // More changes at once than it is told of.
        Shown shown("for i in $(seq 300); do echo $i; sleep 0.001; done; sleep 9");
        QTRY_COMPARE(shown.terminal->property("totalRows").toInt(), 301);
        QSignalSpy told(shown.terminal.get(), SIGNAL(viewChanged()));
        shown.terminal->setProperty("firstRow", 7);
        QTRY_VERIFY(!told.isEmpty());
        QTRY_COMPARE(shown.terminal->property("firstRow").toInt(), 7);
        QTest::qWait(150);
        QCOMPARE(shown.terminal->property("firstRow").toInt(), 7);
        QVERIFY(told.size() <= 2);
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
