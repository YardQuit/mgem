// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <atomic>
#include <cstdint>
#include <expected>
#include <memory>
#include <optional>
#include <string>
#include <system_error>
#include <vector>

/** The size of a terminal, in cells and in pixels of the screen. */
struct TerminalSize {
    uint16_t columns = 80, rows = 24;
    uint16_t cellWidth = 0, cellHeight = 0;

    bool operator==(const TerminalSize&) const = default;
};

/** A program in a session of its own, on a pseudo-terminal that it alone has. */
class Pty {
public:
    /**
     * Starts a program. The command is its name, looked up in PATH, and its arguments; the environment is
     * made of NAME=VALUE. Of this process it gets no other files and no signal settings.
     */
    static std::expected<std::unique_ptr<Pty>, std::error_code> start(const std::vector<std::string>& command,
        const std::vector<std::string>& environment, const std::string& folder, TerminalSize size);

    /** Hangs up: the program and what it runs in front are told that their terminal is gone. */
    ~Pty();
    Pty(const Pty&) = delete;
    Pty& operator=(const Pty&) = delete;

    /** What the program prints and is sent. Reading and writing never wait. */
    int fd() const { return master; }
    /** Turns readable when the program has ended. */
    int ending() const { return process; }
    /** Returns how the program ended, as a shell counts it. To be called once, after it has. */
    int status();
    /** A program by its number and its name, which is empty when it cannot be named. */
    struct Front {
        int pid;
        std::string name;
    };
    /** The program that has the keyboard, unless that is the shell started here. */
    std::optional<Front> foreground() const;
    void resize(TerminalSize size);

private:
    Pty(int master, int process, int pid, bool shell) : master(master), process(process), pid(pid), shell(shell) {}

    int master, process;
    // 0 once it has ended.
    std::atomic<int> pid;
    // Whether it is one that waits for commands.
    bool shell;
};

/** Returns the environment for a terminal's program: this process's own, without what belongs to its window. */
std::vector<std::string> terminalEnvironment();

/** Returns the shell of the person who runs this. */
std::string loginShell();
