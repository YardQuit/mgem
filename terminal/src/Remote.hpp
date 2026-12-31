// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Emulator.hpp"

#include <QBasicTimer>
#include <QSocketNotifier>
#include <span>

/**
 * For a program that has a shell or files on another computer, ssh, sftp or mosh-client, returns what was typed as
 * the destination in its command line, without the account. It is empty when it cannot be told for certain, and
 * nothing is returned for another program or without a command line.
 */
std::optional<std::string> remoteDestination(std::string_view program, std::span<const std::string> words);

/**
 * Says whether such a program is the one in front in a terminal. It looks after the terminal has printed something,
 * and is told by the system when the program ends, so a terminal where nothing happens costs nothing.
 */
class RemoteWatch : public QObject {
    Q_OBJECT

public:
    /** The emulator has to live as long as this. */
    explicit RemoteWatch(Emulator& emulator);
    ~RemoteWatch() override { forget(); }

    /** "ssh: " and the computer's name, only "ssh" when that cannot be told, or empty. */
    QString tag() const { return shown; }

signals:
    void changed();

protected:
    void timerEvent(QTimerEvent* event) override;

private:
    void stir();
    void look();
    void follow(pid_t program);
    void forget();
    void show(const QString& tag);

    Emulator& emulator;
    QString shown;
    // Runs after output, until a last look.
    QBasicTimer timer;
    bool again = false, last = false;
    // The program that the tag is about, to hear of its end.
    pid_t followed = 0;
    std::unique_ptr<QSocketNotifier> ending;
};
