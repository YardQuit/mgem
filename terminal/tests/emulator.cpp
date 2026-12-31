// SPDX-License-Identifier: GPL-3.0-or-later
// The part of the terminal that needs no window: programs, keys, pasting, and what a program may not do.
#include "Remote.hpp"

#include <QDir>
#include <QElapsedTimer>
#include <QTemporaryDir>
#include <QRegularExpression>
#include <QMouseEvent>
#include <QSignalSpy>
#include <QTest>
#include <memory>
#include <fcntl.h>
#include <linux/input-event-codes.h>
#include <pwd.h>
#include <sys/prctl.h>
#include <unistd.h>

namespace {

// A terminal with a program, and what is on its screen.
struct Running {
    std::unique_ptr<Emulator> owned = std::make_unique<Emulator>();
    Emulator& emulator = *owned;
    QSignalSpy ended{&emulator, &Emulator::ended};

    // Its thread may be telling the spy that the program has ended.
    ~Running() { owned.reset(); }

    explicit Running(const char* script) {
        const auto problem = emulator.start({"/bin/sh", "-c", script}, "/");
        if (problem)
            qFatal("%s", problem.message().c_str());
    }

    QString text() {
        emulator.selectAll();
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
        // Looked at once it has ended: each look reads all the lines, which would keep the terminal from reading.
        QVERIFY(running.ended.wait(30000));
        QVERIFY(running.text().contains("finished"));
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
            running.emulator.startSelection(from, unit);
            running.emulator.extendSelection(to);
            return running.emulator.selectedText();
        };
        QCOMPARE(chosen({4, 0}, {6, 0}, Emulator::Unit::Cell), "two");
        QCOMPARE(chosen({3, 1}, {14, 0}, Emulator::Unit::Cell), "four\nlast");
        QCOMPARE(chosen({1, 0}, {1, 0}, Emulator::Unit::Word), "one");
        QCOMPARE(chosen({5, 1}, {5, 1}, Emulator::Unit::Line), "last line");
        // Outside the screen is its nearest cell.
        QCOMPARE(chosen({5, 1}, {900, -3}, Emulator::Unit::Cell), chosen({5, 1}, {79, 0}, Emulator::Unit::Cell));
    }

    void aSelectionStaysWhereItStarted() {
        Running running("echo first; read go; seq 40; sleep 5");
        QVERIFY(running.shows("first"));
        running.emulator.startSelection({0, 0}, Emulator::Unit::Word);
        running.press(Qt::Key_Return, {}, "\r");
        QTRY_VERIFY(running.emulator.view().total > 40);
        running.emulator.extendSelection({1, 0});
        QVERIFY2(running.emulator.selectedText().startsWith("first\n"), qPrintable(running.emulator.selectedText()));
    }

    void aProgramChangesTheScreenWhileSelecting() {
        GhosttyRenderState state = nullptr;
        ghostty_render_state_new(nullptr, &state);
        Running running("seq 9; read go; printf '\\033[?1049hother'; read go; printf '\\033[?1049l'; sleep 5");
        QVERIFY(running.shows("9"));
        for (const auto unit : {Emulator::Unit::Cell, Emulator::Unit::Word, Emulator::Unit::Line}) {
            running.emulator.startSelection({0, 1}, unit);
            running.emulator.extendSelection({0, 2});
            QCOMPARE(running.emulator.selectedText(), "2\n3");
        }
        running.press(Qt::Key_Return, {}, "\r");
        QVERIFY(running.shows("other"));
        // The mouse moves on in a screen where nothing was pressed.
        running.emulator.extendSelection({9, 5});
        QVERIFY(running.emulator.update(state));
        QCOMPARE(running.emulator.selectedText(), "");
        running.emulator.startSelection({0, 0}, Emulator::Unit::Word);
        running.press(Qt::Key_Return, {}, "\r");
        QVERIFY(running.shows("9"));
        running.emulator.extendSelection({9, 5});
        QVERIFY(running.emulator.update(state));
        QCOMPARE(running.emulator.selectedText(), "");
        ghostty_render_state_free(state);
    }

    void facesOfSeveralParts() {
        // A person, a joiner and a rocket are one letter, two cells wide; also after a program has set all back.
        Running running("printf '\\033c👩\342\200\215🚀🇸🇪'; sleep 5");
        QVERIFY(running.shows("🇸🇪"));
        QCOMPARE(running.emulator.cursor().cell, QPoint(4, 0));
    }

    void selectingUpwards() {
        Running running("seq 100; sleep 5");
        QVERIFY(running.shows("100"));
        running.emulator.startSelection({2, 5}, Emulator::Unit::Cell);
        for (int i = 0; i < 90; ++i) {
            running.emulator.scrollBy(-1);
            running.emulator.extendSelection({0, -1});
        }

        QVERIFY(running.emulator.selectedText().startsWith("1\n2\n"));
    }

    void mouse_data() {
        QTest::addColumn<QByteArray>("modes");
        QTest::addColumn<int>("held");
        QTest::addColumn<QString>("sent");
        // Pressed at 2, 1 and let go there, moved to 3, 1 with nothing pressed, and the wheel down by two steps.
        QTest::newRow("not asked for") << QByteArray() << int(Qt::NoModifier) << "";
        QTest::newRow("buttons") << QByteArray("\\033[?1000h\\033[?1006h") << int(Qt::NoModifier)
                                 << "E[<0;3;2ME[<0;3;2mE[<65;3;2ME[<65;3;2M";
        QTest::newRow("all moves") << QByteArray("\\033[?1003h\\033[?1006h") << int(Qt::NoModifier)
                                   << "E[<0;3;2ME[<0;3;2mE[<35;4;2ME[<65;3;2ME[<65;3;2M";
        QTest::newRow("Shift is the person's") << QByteArray("\\033[?1003h\\033[?1006h")
                                               << int(Qt::ShiftModifier) << "";
        QTest::newRow("Shift given away") << QByteArray("\\033[?1000h\\033[?1006h\\033[>1s") << int(Qt::ShiftModifier)
                                          << "E[<4;3;2ME[<4;3;2mE[<69;3;2ME[<69;3;2M";
    }

    void mouse() {
        QFETCH(QByteArray, modes);
        QFETCH(int, held);
        QFETCH(QString, sent);
        const QByteArray script = "stty raw -echo; printf '" + modes + "ready'; timeout --foreground 0.5 cat"
            " | tr '\\033' E; echo .";
        Running running(script.constData());
        auto& emulator = running.emulator;
        emulator.resize({80, 24, 10, 20});
        QVERIFY(running.shows("ready"));
        const auto event = [&](QEvent::Type type, Qt::MouseButton button, Qt::MouseButtons buttons) {
            return QMouseEvent(type, QPointF(), QPointF(), button, buttons, Qt::KeyboardModifiers(held));
        };
        const QPointF place(25, 30);
        if (emulator.takesMouse(Qt::KeyboardModifiers(held))) {
            emulator.sendMouse(GHOSTTY_MOUSE_ACTION_PRESS, GHOSTTY_MOUSE_BUTTON_LEFT,
                event(QEvent::MouseButtonPress, Qt::LeftButton, Qt::LeftButton), place);
            emulator.sendMouse(GHOSTTY_MOUSE_ACTION_RELEASE, GHOSTTY_MOUSE_BUTTON_LEFT,
                event(QEvent::MouseButtonRelease, Qt::LeftButton, Qt::NoButton), place);
            for (const int within : {0, 3})
                emulator.sendMouse(GHOSTTY_MOUSE_ACTION_MOTION, GHOSTTY_MOUSE_BUTTON_UNKNOWN,
                    event(QEvent::MouseMove, Qt::NoButton, Qt::NoButton), place + QPointF(10 + within, 0));
        }
        for (int line = 0; line < 6; ++line)
            emulator.wheel(1, event(QEvent::MouseMove, Qt::NoButton, Qt::NoButton), place);
        QVERIFY(running.ended.wait(5000));
        QCOMPARE(running.text(), "ready" + sent + ".");
    }

    // Ended the program: with a button held a program hears of the mouse outside the window too.
    void theMouseFarOutside() {
        Running running("stty raw -echo; printf '\\033[?1003h\\033[?1006hready'; timeout --foreground 0.5 cat"
            " | tr '\\033' E; echo .");
        QVERIFY(running.shows("ready"));
        const QMouseEvent event(QEvent::MouseMove, QPointF(), QPointF(), Qt::NoButton, Qt::LeftButton, Qt::NoModifier);
        running.emulator.sendMouse(GHOSTTY_MOUSE_ACTION_MOTION, GHOSTTY_MOUSE_BUTTON_LEFT, event, {1e12, 1e12});
        QVERIFY(running.ended.wait(5000));
        QCOMPARE(running.text(), "readyE[<32;80;24M.");
    }

    void signsWithShiftInKittysProtocol() {
        // Asks for all keys as escape codes, with what they give without Shift.
        Running running("stty raw -echo; printf '\\033[>13uready'; timeout --foreground 0.5 cat"
            " | tr '\\033' E; echo .");
        QVERIFY(running.shows("ready"));
        const QKeyEvent key(QEvent::KeyPress, Qt::Key_Exclam, Qt::ShiftModifier, KEY_1 + 8, 0, 0, "!");
        running.emulator.sendKey(key, U'1');
        QVERIFY(running.ended.wait(5000));
        QCOMPARE(running.text(), "readyE[49:33;2u.");
    }

    void whatAnInputMethodSendsIsTyped() {
        Running running("seq 100; sleep 5");
        QVERIFY(running.shows("100"));
        running.emulator.scrollTo(0);
        running.emulator.selectAll();
        running.emulator.sendText("é");
        const auto view = running.emulator.view();
        QCOMPARE(view.first, view.total - view.rows);
        QCOMPARE(running.emulator.selectedText(), "");
    }

    void aShellThatIsGone() {
        const QByteArray before = qgetenv("SHELL");
        const std::string own = getpwuid(getuid())->pw_shell;
        for (const char* gone : {"/no/such/shell", "/etc/passwd", "/etc", ""}) {
            qputenv("SHELL", gone);
            QCOMPARE(loginShell(), own);
        }
        qputenv("SHELL", "/bin/sh");
        QCOMPARE(loginShell(), "/bin/sh");
        qputenv("SHELL", before);
    }

    void aCrashLeavesNothingOnTheDisk() {
        // What the kernel writes no core file of has files in /proc that are not the person's.
        Running running("[ -O /proc/$$/environ ] && echo as others; ulimit -c; sleep 5");
        QCOMPARE(prctl(PR_GET_DUMPABLE), 0);
        QVERIFY(running.shows("as others"));
    }

    void whatIsRunning() {
        const auto start = [](std::vector<std::string> command) {
            auto emulator = std::make_unique<Emulator>();
            emulator->start(command, "/");
            return emulator;
        };
        // A shell for a person gives what it starts a group of its own.
        const auto shell = start({"/bin/bash", "--norc", "-i"});
        QTRY_VERIFY(shell->cursor().cell.x() > 0);
        QCOMPARE(shell->running(), std::nullopt);
        shell->sendText("sleep 30 | cat\r");
        QTRY_COMPARE(shell->running(), "sleep");
        shell->sendText("\x03");
        QTRY_COMPARE(shell->running(), std::nullopt);
        const auto direct = start({"/bin/sleep", "30"});
        QTRY_COMPARE(direct->running(), "sleep");
        const auto script = start({"/bin/sh", "-c", "sleep 30; true"});
        QTRY_COMPARE(script->running(), "sh");
        const auto file = start({"/bin/sh", "/dev/stdin"});
        QTRY_COMPARE(file->running(), "sh");
    }

    void titlesWithoutEnd() {
        // The window has to answer meanwhile, and is told of a new title only after it has read the last.
        Running running("while :; do printf '\\033]2;%s\\007' $((i = i + 1)); done");
        QSignalSpy titled(&running.emulator, &Emulator::titleChanged);
        QTRY_VERIFY(!titled.isEmpty());
        QTest::qWait(500);
        QCOMPARE(titled.size(), 1);
        running.emulator.title();
        QTRY_COMPARE(titled.size(), 2);
    }

    void aFloodDoesNotKeepTheWindow() {
        Running running("yes \"$(head -c 2000 /dev/urandom | base64 -w 0)\"");
        QTRY_VERIFY(running.emulator.view().total > 1000);
        qint64 longest = 0;
        for (int i = 0; i < 200; ++i) {
            QElapsedTimer timer;
            timer.start();
            running.emulator.view();
            running.press(Qt::Key_A, {}, "a");
            longest = std::max(longest, timer.elapsed());
            QTest::qWait(1);
        }
        QVERIFY2(longest < 100, qPrintable(QString::number(longest)));
    }

    void oddOutput() {
        // Whatever the bytes, the next command is shown.
        Running running("head -c 3000000 /dev/urandom; printf '\\030\\033c'; echo still here; sleep 5");
        QVERIFY(QTest::qWaitFor([&] { return running.text().contains("still here"); }, 20000));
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

    void screensDrawnWithoutAPause() {
        // The next begins as soon as one is done, so whenever the window looks one is half drawn.
        GhosttyRenderState state = nullptr;
        ghostty_render_state_new(nullptr, &state);
        Running running("printf '\\033[?2026h'; while :; do printf 'half'; sleep 0.02;"
                        "printf ' done\\r\\033[?2026l\\033[?2026h'; done");
        QTRY_VERIFY(running.text().contains("done"));
        QElapsedTimer timer;
        timer.start();
        int shown = 0, looks = 0;
        for (; timer.elapsed() < 1500; ++looks) {
            shown += running.emulator.update(state);
            QTest::qWait(8);
        }
        QVERIFY2(shown >= 5 && shown < looks / 2, qPrintable(QString("%1 of %2").arg(shown).arg(looks)));
        ghostty_render_state_free(state);
    }

    void destinations_data() {
        QTest::addColumn<QStringList>("words");
        // Null for a program that the terminal says nothing about.
        QTest::addColumn<QString>("host");
        const auto row = [](const char* words, const char* host) {
            QTest::newRow(words) << QString(words).split(' ') << (host ? QString(host) : QString());
        };
        row("ssh box", "box");
        row("/usr/bin/ssh kim@box.example.org", "box.example.org");
        row("ssh kim@work.org@box", "box");
        row("ssh -p 2222 box", "box");
        row("ssh -p2222 -l kim box", "box");
        row("ssh -tt -vvv box", "box");
        row("ssh -vp 22 box", "box");
        row("ssh -J kim@jump:22 kim@box", "box");
        row("ssh -o ProxyJump=jump -i key -L 80:web:80 box", "box");
        row("ssh -- box", "box");
        row("ssh -v -- kim@box uptime", "box");
        row("ssh box ls -l /tmp", "box");
        row("ssh box ssh other@inner", "box");
        row("ssh ssh://kim@box:2222", "box");
        row("ssh ssh://box/", "box");
        row("ssh ssh://kim@[fe80::1]:22", "fe80::1");
        row("ssh kim@fe80::1%eth0", "fe80::1%eth0");
        row("ssh", "");
        row("ssh -p", "");
        row("ssh -V", "");
        row("ssh --", "");
        row("ssh -Z box", "");
        row("ssh --help box", "");
        row("ssh kim@", "");
        row("ssh: /run/mux [mux]", "");
        row("sftp box", "box");
        row("sftp -P 2222 -r kim@box:files/a", "box");
        row("sftp -b list -o Port=22 kim@box", "box");
        row("sftp sftp://kim@box:22/files", "box");
        row("sftp kim@[::1]:files", "::1");
        row("sftp -z box", "");
        // mosh puts its own words in one, which is split here.
        row("mosh-client~-# box |~10.0.0.1~60001", "box");
        row("mosh-client~-# kim@box |~10.0.0.1~60001", "box");
        row("mosh-client~-# --no-init --ssh=ssh box |~10.0.0.1~60001", "box");
        row("mosh-client~-# box tmux |~10.0.0.1~60001", "");
        row("mosh-client~-# --ssh=ssh -p 22 box |~10.0.0.1~60001", "");
        row("mosh-client~-# -p 60001 box |~10.0.0.1~60001", "");
        row("mosh-client~10.0.0.1~60001", "");
        row("scp a box:", nullptr);
        row("vim ssh", nullptr);
    }

    void destinations() {
        QFETCH(QStringList, words);
        QFETCH(QString, host);
        // The rows of mosh are split at another sign, as one of their words has spaces.
        if (words[0].startsWith("mosh-client~"))
            words = words.join(' ').split('~');
        const std::string program = words[0].section('/', -1).section(':', 0, 0).toStdString();
        std::vector<std::string> given;
        for (const auto& word : words)
            given.push_back(word.toStdString());
        const auto found = remoteDestination(program, given);
        QCOMPARE(found.has_value(), !host.isNull());
        if (found)
            QCOMPARE(QString::fromStdString(*found), host);
    }

    void sshInFrontIsToldOf_data() {
        QTest::addColumn<QString>("destination");
        QTest::addColumn<QString>("tag");
        QTest::newRow("a name") << "kim@box" << "ssh: box";
        QTest::newRow("none") << "-V" << "ssh";
        QTest::newRow("signs that turn the text around") << "$(printf 'b\\342\\200\\256ox\\033')" << "ssh: box";
        QTest::newRow("a long one") << "kim@start-of-a-very-long-name.of-a-computer.example.org"
                                    << "ssh: start-of-a-very-long…omputer.example.org";
    }

    // A copy of Bash stands in for ssh, which takes "-c words" as ssh does. It prints a title of its own and clears
    // the screen and the terminal, as the other computer could.
    void sshInFrontIsToldOf() {
        QFETCH(QString, destination);
        QFETCH(QString, tag);
        QTemporaryDir folder;
        QVERIFY(QFile::copy("/usr/bin/bash", folder.filePath("ssh")));
        Emulator emulator;
        connect(&emulator, &Emulator::changed, this, [&] { emulator.view(); });
        RemoteWatch watch(emulator);
        QCOMPARE(watch.tag(), "");
        const QString script = "set -m; sleep 0.5; " + folder.filePath("ssh")
            + " -c 'printf \"\\033]2;ssh: elsewhere\\007\\033c\\033]2;\\007\"; sleep 2; :' " + destination
            + "; sleep 30";
        QVERIFY(!emulator.start({"/bin/sh", "-c", script.toStdString()}, "/"));
        QTRY_COMPARE_WITH_TIMEOUT(watch.tag(), tag, 2000);
        QTest::qWait(1000);
        QCOMPARE(watch.tag(), tag);
        // It goes when the program does, though nothing more is printed.
        QElapsedTimer since;
        since.start();
        QTRY_COMPARE_WITH_TIMEOUT(watch.tag(), "", 3000);
        QCOMPARE_LT(since.elapsed(), 1500);
    }
};

QTEST_GUILESS_MAIN(EmulatorTest)
#include "emulator.moc"
