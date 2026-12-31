// SPDX-License-Identifier: GPL-3.0-or-later
#include "Remote.hpp"

#include <algorithm>
#include <fstream>
#include <sys/pidfd.h>
#include <unistd.h>

using namespace std::chrono_literals;

namespace {

// After output, and once more when it has been quiet: a script may start ssh later, and ssh may print nothing.
constexpr std::chrono::milliseconds soon = 250ms, later = 1s;
// Far more than a command line that is typed.
constexpr size_t mostOfCommandLine = 64 << 10;
// Of a computer's name, in letters. What is left out is taken from the middle, as both ends tell it apart.
constexpr qsizetype longestName = 40;

// The options of ssh and of sftp that have a value, as their own getopt has them, and those that have none.
struct Options {
    std::string_view valued, flags;
};
constexpr Options sshOptions{"BbcDEeFIiJLlmOoPpQRSWw", "1246AaCfGgKkMNnqsTtVvXxYy"};
constexpr Options sftpOptions{"BbcDFiJloPRSsX", "1246AaCfNpqrv"};

// The first word that is neither an option nor the value of one, or nothing when an option is not known.
std::optional<std::string_view> destinationWord(std::span<const std::string> words, const Options& options) {
    for (size_t at = 1; at < words.size(); ++at) {
        const std::string_view word = words[at];
        if (word == "--")
            return at + 1 < words.size() ? std::optional<std::string_view>(words[at + 1]) : std::nullopt;
        if (word.size() < 2 || word[0] != '-')
            return word;
        // Several letters can be in one word, and the value of the last one after it or in the next word.
        for (size_t letter = 1; letter < word.size(); ++letter) {
            if (options.valued.contains(word[letter])) {
                at += letter + 1 == word.size();
                break;
            }
            if (!options.flags.contains(word[letter]))
                return {};
        }
    }
    return {};
}

// The computer in [user@]host or scheme://[user@]host[:port][/path]. With paths, as sftp has it, also in
// [user@]host:path.
std::string hostIn(std::string_view destination, std::string_view scheme, bool paths) {
    const bool uri = destination.starts_with(scheme);
    if (uri) {
        destination.remove_prefix(scheme.size());
        destination = destination.substr(0, destination.find('/'));
    }
    // An account's name may have an @ of its own.
    if (const auto at = destination.rfind('@'); at != destination.npos)
        destination.remove_prefix(at + 1);
    // An IPv6 address is in brackets where a port or a path may follow.
    if ((uri || paths) && destination.starts_with('['))
        return std::string(destination.substr(1, std::max<size_t>(destination.find(']'), 1) - 1));
    if (uri || paths)
        destination = destination.substr(0, destination.find(':'));
    return std::string(destination);
}

// mosh hands mosh-client its own command line in one word, "-# ... |", where the quotes are gone. The last word is
// the computer only when every other is an option written as one word; a command may else follow the computer.
std::string moshHost(std::span<const std::string> words) {
    if (words.size() < 2 || !words[1].starts_with("-# ") || !words[1].ends_with(" |"))
        return {};
    std::string_view given = std::string_view(words[1]).substr(3, words[1].size() - 5);
    for (size_t space; (space = given.find(' ')) != given.npos; given.remove_prefix(space + 1))
        if (!given.starts_with("--"))
            return {};
    return given.starts_with('-') ? std::string() : hostIn(given, "ssh://", false);
}

// The words that a program was started with.
std::vector<std::string> commandLine(pid_t pid) {
    std::ifstream file("/proc/" + std::to_string(pid) + "/cmdline");
    std::vector<std::string> words;
    std::string word;
    // A word that the limit cuts off has no end, and is left out.
    for (size_t length = 0; length < mostOfCommandLine && std::getline(file, word, '\0') && !file.eof();
            length += word.size() + 1)
        words.push_back(word);
    return words;
}

QString shortened(const QString& name) {
    const auto letters = name.toUcs4();
    if (letters.size() <= longestName)
        return name;
    const qsizetype start = longestName / 2, end = longestName - start - 1;
    return QString::fromUcs4(reinterpret_cast<const char32_t*>(letters.data()), start) + u'…'
        + QString::fromUcs4(reinterpret_cast<const char32_t*>(letters.data()) + letters.size() - end, end);
}

} // namespace

std::optional<std::string> remoteDestination(std::string_view program, std::span<const std::string> words) {
    const bool ssh = program == "ssh", sftp = program == "sftp";
    if (words.empty() || !(ssh || sftp || program == "mosh-client"))
        return {};
    // A program may have written something else over its command line.
    const std::string_view own = words[0];
    if (own.substr(own.rfind('/') + 1) != program)
        return std::string();
    if (!ssh && !sftp)
        return moshHost(words);
    const auto word = destinationWord(words, ssh ? sshOptions : sftpOptions);
    return word ? hostIn(*word, ssh ? "ssh://" : "sftp://", sftp) : std::string();
}

RemoteWatch::RemoteWatch(Emulator& emulator) : emulator(emulator) {
    connect(&emulator, &Emulator::changed, this, &RemoteWatch::stir);
}

void RemoteWatch::stir() {
    again = true;
    if (!timer.isActive() || last) {
        again = last = false;
        timer.start(soon, this);
    }
}

void RemoteWatch::timerEvent(QTimerEvent*) {
    look();
    if (again) {
        again = last = false;
        timer.start(soon, this);
    } else if (!std::exchange(last, true)) {
        timer.start(later, this);
    } else {
        timer.stop();
    }
}

void RemoteWatch::look() {
    const auto front = emulator.front();
    const auto destination = front ? remoteDestination(front->name, commandLine(front->pid)) : std::nullopt;
    if (!destination) {
        forget();
        return show({});
    }
    follow(front->pid);
    const QString name = printable(QString::fromStdString(*destination));
    show(name.isEmpty() ? QStringLiteral("ssh") : QStringLiteral("ssh: ") + shortened(name));
}

// Has the system tell when a program ends.
void RemoteWatch::follow(pid_t program) {
    if (program == followed)
        return;
    forget();
    const int process = pidfd_open(program, 0);
    if (process < 0)
        return;
    followed = program;
    ending = std::make_unique<QSocketNotifier>(process, QSocketNotifier::Read);
    connect(ending.get(), &QSocketNotifier::activated, this, [this] {
        forget();
        show({});
        // Another program may be in front already.
        stir();
    });
}

void RemoteWatch::forget() {
    if (!ending)
        return;
    ending->setEnabled(false);
    close(int(ending->socket()));
    // It may be the one that is telling.
    ending.release()->deleteLater();
    followed = 0;
}

void RemoteWatch::show(const QString& tag) {
    if (tag == shown)
        return;
    shown = tag;
    emit changed();
}
