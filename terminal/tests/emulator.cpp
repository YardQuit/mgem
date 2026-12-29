// SPDX-License-Identifier: GPL-3.0-or-later
// The part of the terminal that needs no window: programs, keys, pasting, and what a program may not do.
#include "Emulator.hpp"

#include <QDir>
#include <QElapsedTimer>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTest>
#include <fcntl.h>
#include <linux/input-event-codes.h>
#include <unistd.h>

namespace {

// A terminal with a program, and what is on its screen.
struct Running {
    Emulator emulator;
    QSignalSpy ended{&emulator, &Emulator::ended};

    explicit Running(const char* script) {
        const auto problem = emulator.start({"/bin/sh", "-c", script}, "/");
        if (problem)
            qFatal("%s", problem.message().c_str());
    }

    QString text() {
        const auto view = emulator.view();
        emulator.select({0, 0}, {79, int(view.total) - 1}, Emulator::Unit::Cell);
        const QString found = emulator.selectedText();
        emulator.clearSelection();
        return found;
    }

    bool shows(const QString& wanted) {
        return QTest::qWaitFor([&] { return text().contains(wanted); }, 5000);
    }

    void press(int key, Qt::KeyboardModifiers held = {}, const QString& text = {}) {
        emulator.sendKey(QKeyEvent(QEvent::KeyPress, key, held, text));
    }
};

} // namespace

class EmulatorTest : public QObject {
    Q_OBJECT

private slots:
    void outputAndEnd() {
        Running running("printf 'one\\ntwo åäö 漢\\n'; exit 7");
        QVERIFY(running.ended.wait(5000));
        QCOMPARE(running.ended[0][0].toInt(), 7);
        QCOMPARE(running.text(), "one\ntwo åäö 漢");
    }

    void missingProgram() {
        Emulator emulator;
        QCOMPARE(emulator.start({"/no/such/program"}, "/"), std::errc::no_such_file_or_directory);
    }

    void aBackgroundProgramDoesNotKeepTheWindow() {
        Running running("sleep 30 & echo done");
        QVERIFY(running.ended.wait(5000));
        QVERIFY(running.text().contains("done"));
    }

    void aBackgroundProgramThatPrintsDoesNotEither() {
        Running running("yes & sleep 0.3; exit 3");
        QVERIFY(running.ended.wait(5000));
        QCOMPARE(running.ended[0][0].toInt(), 3);
    }

    void aProgramWithoutItsTerminal() {
        // Closes all its files and works on.
        Running done("exec <&- >&- 2>&-; sleep 0.5; exit 3");
        QVERIFY(!done.ended.wait(200));
        QVERIFY(done.ended.wait(5000));
        QCOMPARE(done.ended[0][0].toInt(), 3);

        QElapsedTimer timer;
        {
            Running running("trap '' HUP; exec <&- >&- 2>&-; sleep 4");
            QTest::qWait(300);
            timer.start();
        }
        QVERIFY2(timer.elapsed() < 1000, "closing the terminal waited for the program");
    }

    void theProgramGoesWithTheTerminal() {
        const QString mark = QDir::tempPath() + "/hung-up";
        QFile::remove(mark);
        {
            Running running(qPrintable("trap 'echo > " + mark
                + "; exit' HUP; echo ready; while :; do sleep 0.1; done"));
            QVERIFY(running.shows("ready"));
        }
        QTRY_VERIFY(QFile::exists(mark));
    }

    void onlyItsOwnFiles() {
        // One left open without the flag that closes it, as a library may.
        const int left = open("/dev/null", O_RDONLY);
        qputenv("QML_IMPORT_PATH", "/x");
        qputenv("KITTY_WINDOW_ID", "1");
        Running running("echo files: $(ls /proc/self/fd | wc -l); echo env: $QML_IMPORT_PATH$KITTY_WINDOW_ID $TERM;"
                        "ps -o tty= -p $$ | grep -q pts && echo has a terminal; tty; stty -a | grep -o ' iutf8'");
        QVERIFY(running.ended.wait(5000));
        ::close(left);
        // Its three, and the folder that ls reads.
        QVERIFY2(running.text().contains("files: 4\n"), qPrintable(running.text()));
        QVERIFY(running.text().contains("env: xterm-256color\n"));
        QVERIFY(running.text().contains("/dev/pts/"));
        QVERIFY(running.text().contains(" iutf8"));
    }

    void size() {
        Running running("trap 'stty size' WINCH; stty size; while :; do sleep 0.05; done");
        QVERIFY(running.shows("24 80"));
        running.emulator.resize({100, 30, 9, 20});
        QVERIFY(running.shows("30 100"));
    }

    void keys_data() {
        QTest::addColumn<int>("key");
        QTest::addColumn<int>("held");
        QTest::addColumn<QString>("text");
        QTest::addColumn<QString>("sent");
        QTest::newRow("letter") << int(Qt::Key_A) << int(Qt::NoModifier) << "a" << "61";
        QTest::newRow("capital") << int(Qt::Key_A) << int(Qt::ShiftModifier) << "A" << "41";
        QTest::newRow("Swedish letter") << int(Qt::Key_Aring) << int(Qt::NoModifier) << "å" << "c3a5";
        QTest::newRow("return") << int(Qt::Key_Return) << int(Qt::NoModifier) << "\r" << "0d";
        QTest::newRow("backspace") << int(Qt::Key_Backspace) << int(Qt::NoModifier) << "\b" << "7f";
        QTest::newRow("up") << int(Qt::Key_Up) << int(Qt::NoModifier) << "" << "1b5b41";
        QTest::newRow("Ctrl Left") << int(Qt::Key_Left) << int(Qt::ControlModifier) << "" << "1b5b313b3544";
        QTest::newRow("Ctrl D") << int(Qt::Key_D) << int(Qt::ControlModifier) << "\x04" << "04";
        QTest::newRow("Alt B") << int(Qt::Key_B) << int(Qt::AltModifier) << "b" << "1b62";
        QTest::newRow("Shift Tab") << int(Qt::Key_Backtab) << int(Qt::ShiftModifier) << "" << "1b5b5a";
        QTest::newRow("F5") << int(Qt::Key_F5) << int(Qt::NoModifier) << "" << "1b5b31357e";
        QTest::newRow("at sign with AltGr") << int(Qt::Key_At) << int(Qt::NoModifier) << "@" << "40";
    }

    void keys() {
        QFETCH(int, key);
        QFETCH(int, held);
        QFETCH(QString, text);
        QFETCH(QString, sent);
        Running reader("stty raw -echo; echo ready; timeout --foreground 0.4 cat | od -An -tx1 | tr -d ' \\n'; echo .");
        QVERIFY(reader.shows("ready"));
        reader.press(key, Qt::KeyboardModifiers(held), text);
        QVERIFY2(reader.shows(sent + "."), qPrintable(reader.text()));
    }

    void aLetterAtThePlaceOfAnotherKey() {
        Running running("stty raw -echo; echo ready; timeout --foreground 1 cat | od -An -tx1 | tr -d ' \\n'; echo .");
        QVERIFY(running.shows("ready"));
        // As with a layout of a person's own, or a program that types: at Caps Lock, Alt, Up, Escape and Return.
        for (const int code : {KEY_CAPSLOCK, KEY_LEFTALT, KEY_UP, KEY_ESC, KEY_ENTER})
            running.emulator.sendKey(QKeyEvent(QEvent::KeyPress, Qt::Key_Semicolon, {}, quint32(code + 8), 0, 0, ";"));
        QVERIFY2(running.shows("3b3b3b3b3b."), qPrintable(running.text()));
    }

    void paste() {
        Running plain("cat");
        QCOMPARE(plain.emulator.paste("echo hello", false), Emulator::Paste::Done);
        QVERIFY(plain.shows("echo hello"));
        QCOMPARE(plain.emulator.paste("rm x\n", false), Emulator::Paste::Unsafe);
        QCOMPARE(plain.emulator.paste("rm x\r", false), Emulator::Paste::Unsafe);

        Running marked("printf '\\033[?2004hready'; stty raw -echo;"
                       "timeout --foreground 1 cat | od -An -c | tr -d ' \\n'; echo .");
        QVERIFY(marked.shows("ready"));
        QCOMPARE(marked.emulator.paste("a\x1b[201~b", false), Emulator::Paste::Unsafe);
        QCOMPARE(marked.emulator.paste("a\nb", false), Emulator::Paste::Done);
        QVERIFY2(marked.shows("033[200~a\\nb033[201~."), qPrintable(marked.text()));
    }

    void whatAProgramMayNotDo_data() {
        QTest::addColumn<QByteArray>("asked");
        QTest::newRow("read the clipboard") << QByteArray("\\033]52;c;?\\007");
        QTest::newRow("have its title typed") << QByteArray("\\033]0;rm x\\007\\033[21t");
        QTest::newRow("read the screen") << QByteArray("\\033[1;1;1;1;1;1*y");
        QTest::newRow("send a picture") << QByteArray("\\033_Ga=q,i=1,s=1,v=1,f=24;AAAA\\033\\\\");
        QTest::newRow("answer to ENQ") << QByteArray("\\005");
    }

    // Each is asked for with the cursor's place after it, which is answered.
    void whatAProgramMayNotDo() {
        QFETCH(QByteArray, asked);
        const QByteArray script = "stty raw -echo; printf '" + asked
            + "\\033[6n'; timeout --foreground 0.5 cat | od -An -c | tr -d ' \\n'; echo .";
        Running running(script.constData());
        QVERIFY(running.ended.wait(5000));
        QVERIFY2(QRegularExpression("^033\\[\\d+;\\d+R\\.$").match(running.text()).hasMatch(),
            qPrintable(running.text()));
    }

    void answersAreBounded() {
        // Asks without end and reads nothing.
        Running running("stty raw -echo; yes \"$(printf '\\033[c')\" | head -c 30000000; echo finished");
        QVERIFY(QTest::qWaitFor([&] { return running.text().contains("finished"); }, 30000));
    }

    void title() {
        Running running("printf '\\033]2;a\\342\\200\\256b\\nc\\007'; sleep 0.2;"
                        "printf '\\033]2;%s\\007' $(head -c 1500 /dev/zero | tr '\\0' x); sleep 5");
        QTRY_COMPARE(running.emulator.title(), QString("abc"));
        QTRY_COMPARE(running.emulator.title(), QString(256, 'x'));
    }

    void linksPastTheCapacity() {
        // Ended the program in 1.1.0 as it was released.
        Running running("printf '\\033[?40h\\033[?3h'; awk 'BEGIN { for (i = 0; i < 2053; i++) {"
                        "printf \"\\033]8;;https://e/%d\\007a\\033]8;;\\007\", i;"
                        "n = i == 28 ? 162 : i == 1574 ? 186 : 0; for (j = 0; j < n; j++) printf \"\\r\\n\" } }';"
                        "printf '\\033[?3lstill here'");
        QVERIFY(running.shows("still here"));
    }

    void scrollback() {
        Running running("seq 150000; sleep 5");
        QVERIFY(running.shows("150000"));
        const auto view = running.emulator.view();
        QVERIFY2(view.total > 99000 && view.total < 102000, qPrintable(QString::number(view.total)));
        running.emulator.scrollTo(0);
        QCOMPARE(running.emulator.view().first, 0);
        running.press(Qt::Key_A, {}, "a");
        QCOMPARE(running.emulator.view().first, view.total - view.rows);
    }

    void whatIsPrintedAfterTheViewWasReadIsTold() {
        GhosttyRenderState state = nullptr;
        ghostty_render_state_new(nullptr, &state);
        Running running("echo one; read go; seq 100; sleep 5");
        QVERIFY(running.shows("one"));
        QSignalSpy changed(&running.emulator, &Emulator::changed);
        running.emulator.view();
        running.press(Qt::Key_Return, {}, "\r");
        QTRY_VERIFY(!changed.isEmpty());
        // Drawn with all of it, though the view was read when some was missing.
        QTest::qWait(300);
        running.emulator.update(state);
        QTRY_COMPARE(TerminalView(running.emulator.view()).total, 103);
        changed.clear();
        running.emulator.view();
        running.press(Qt::Key_X, {}, "x");
        QTRY_VERIFY(!changed.isEmpty());
        ghostty_render_state_free(state);
    }

    void selection() {
        Running running("printf 'one two-three four\\nlast line'; sleep 5");
        QVERIFY(running.shows("last line"));
        const auto chosen = [&](QPoint from, QPoint to, Emulator::Unit unit) {
            running.emulator.select(from, to, unit);
            return running.emulator.selectedText();
        };
        QCOMPARE(chosen({4, 0}, {6, 0}, Emulator::Unit::Cell), "two");
        QCOMPARE(chosen({3, 1}, {14, 0}, Emulator::Unit::Cell), "four\nlast");
        QCOMPARE(chosen({1, 0}, {1, 0}, Emulator::Unit::Word), "one");
        QCOMPARE(chosen({5, 1}, {5, 1}, Emulator::Unit::Line), "last line");
        QCOMPARE(chosen({0, 0}, {900, 900}, Emulator::Unit::Cell), "");
    }

    void aHalfDrawnScreenIsNotShown() {
        GhosttyRenderState state = nullptr;
        ghostty_render_state_new(nullptr, &state);
        Running quick("printf '\\033[?2026h'; printf half; sleep 5");
        QTRY_VERIFY(quick.text().contains("half"));
        QVERIFY(!quick.emulator.update(state));
        QTest::qWait(Emulator::longestHold.count() + 20);
        QVERIFY(quick.emulator.update(state));
        ghostty_render_state_free(state);
    }
};

QTEST_GUILESS_MAIN(EmulatorTest)
#include "emulator.moc"
