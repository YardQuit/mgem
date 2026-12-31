// SPDX-License-Identifier: GPL-3.0-or-later
#include "Pty.hpp"

#include <algorithm>
#include <cerrno>
#include <csignal>
#include <cstdlib>
#include <fcntl.h>
#include <fstream>
#include <pwd.h>
#include <string_view>
#include <sys/ioctl.h>
#include <sys/pidfd.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

namespace {

std::unexpected<std::error_code> failure(int error = errno) {
    return std::unexpected(std::error_code(error, std::generic_category()));
}

winsize toWinsize(TerminalSize size) {
    return {size.rows, size.columns, uint16_t(size.columns * size.cellWidth), uint16_t(size.rows * size.cellHeight)};
}

std::vector<char*> pointers(const std::vector<std::string>& strings) {
    std::vector<char*> found;
    for (const auto& string : strings)
        found.push_back(const_cast<char*>(string.c_str()));
    found.push_back(nullptr);
    return found;
}

std::string_view nameOf(std::string_view path) {
    return path.substr(path.rfind('/') + 1);
}

// Whether a command is a shell for a person, by the list of the system's shells. With a file or a command to run it
// is not.
bool isShell(const std::vector<std::string>& command) {
    bool found = false;
    setusershell();
    while (const char* shell = getusershell())
        found |= nameOf(shell) == nameOf(command[0]);
    endusershell();
    return found && std::all_of(command.begin() + 1, command.end(),
        [](const std::string& word) { return word.starts_with('-') && word != "-c"; });
}

// What the new process does until it is the program. Between fork and exec only system calls are safe, as another
// thread may have held a lock.
[[noreturn]] void become(char* const* command, char* const* environment, const char* folder, int terminal, int report) {
    setsid();
    ioctl(terminal, TIOCSCTTY, 0);
    for (int fd = 0; fd <= 2; ++fd)
        dup2(terminal, fd);
    // The report goes by itself when the program starts.
    if (report != 3) {
        dup3(report, 3, O_CLOEXEC);
        report = 3;
    }
    close_range(4, ~0U, 0);

    struct sigaction usual {};
    usual.sa_handler = SIG_DFL;
    for (int number = 1; number < NSIG; ++number)
        sigaction(number, &usual, nullptr);
    sigset_t none;
    sigemptyset(&none);
    sigprocmask(SIG_SETMASK, &none, nullptr);

    if (chdir(folder) != 0 && chdir("/") != 0) {}
    execvpe(command[0], command, environment);
    const int error = errno;
    if (write(report, &error, sizeof error) < 0) {}
    _exit(127);
}

} // namespace

std::expected<std::unique_ptr<Pty>, std::error_code> Pty::start(const std::vector<std::string>& command,
    const std::vector<std::string>& environment, const std::string& folder, TerminalSize size) {
    const int master = posix_openpt(O_RDWR | O_NOCTTY | O_CLOEXEC | O_NONBLOCK);
    if (master < 0)
        return failure();
    if (grantpt(master) != 0 || unlockpt(master) != 0) {
        const auto error = failure();
        close(master);
        return error;
    }
    const int terminal = ioctl(master, TIOCGPTPEER, O_RDWR | O_NOCTTY | O_CLOEXEC);
    int report[2] = {-1, -1};
    if (terminal < 0 || pipe2(report, O_CLOEXEC) != 0) {
        const auto error = failure();
        close(master);
        if (terminal >= 0)
            close(terminal);
        return error;
    }
    termios settings;
    if (tcgetattr(terminal, &settings) == 0) {
        settings.c_iflag |= IUTF8;
        tcsetattr(terminal, TCSANOW, &settings);
    }
    const winsize cells = toWinsize(size);
    ioctl(terminal, TIOCSWINSZ, &cells);

    const auto arguments = pointers(command), variables = pointers(environment);
    // No signal handler of this process runs in the new one.
    sigset_t all, before;
    sigfillset(&all);
    pthread_sigmask(SIG_SETMASK, &all, &before);
    const pid_t pid = fork();
    if (pid == 0)
        become(arguments.data(), variables.data(), folder.c_str(), terminal, report[1]);
    int error = errno;
    pthread_sigmask(SIG_SETMASK, &before, nullptr);
    close(terminal);
    close(report[1]);

    if (pid > 0) {
        const ssize_t length = read(report[0], &error, sizeof error);
        if (length != sizeof error)
            error = 0;
    }
    close(report[0]);
    const int process = pid > 0 && error == 0 ? pidfd_open(pid, 0) : -1;
    if (process < 0) {
        const auto found = failure(error ? error : errno);
        if (pid > 0)
            waitpid(pid, nullptr, 0);
        close(master);
        return found;
    }
    return std::unique_ptr<Pty>(new Pty(master, process, pid, isShell(command)));
}

Pty::~Pty() {
    // The kernel tells the program in front. A shell that waits for it is told here.
    close(master);
    if (pid > 0) {
        pidfd_send_signal(process, SIGHUP, nullptr, 0);
        waitpid(pid, nullptr, WNOHANG);
    }
    close(process);
}

int Pty::status() {
    int found = 0;
    waitpid(pid, &found, 0);
    pid = 0;
    return WIFSIGNALED(found) ? 128 + WTERMSIG(found) : WEXITSTATUS(found);
}

std::optional<Pty::Front> Pty::foreground() const {
    const pid_t own = pid, group = tcgetpgrp(master);
    if (own == 0 || group <= 0 || (group == own && shell))
        return {};
    // The first of the group may have ended before the others.
    std::string name;
    std::getline(std::ifstream("/proc/" + std::to_string(group) + "/comm"), name);
    return Front{group, name};
}

void Pty::resize(TerminalSize size) {
    const winsize cells = toWinsize(size);
    ioctl(master, TIOCSWINSZ, &cells);
}

std::vector<std::string> terminalEnvironment() {
    using namespace std::string_view_literals;
    // Those of the window's own start, of Quickshell and of a terminal this one may have been started from.
    static constexpr std::string_view dropped[] = {"QML_IMPORT_PATH=", "QML2_IMPORT_PATH=", "MGEM_TERMINAL_", "QS_",
        "TERM=", "TERMINFO=", "TERM_PROGRAM", "COLORTERM=", "COLUMNS=", "LINES=", "WINDOWID=", "VTE_VERSION=", "KITTY_",
        "XDG_ACTIVATION_TOKEN=", "DESKTOP_STARTUP_ID=", "SHLVL=", "OLDPWD=", "_="};
    std::vector<std::string> found = {"TERM=xterm-256color", "COLORTERM=truecolor", "TERM_PROGRAM=mgem-terminal"};
    for (char** variable = environ; *variable; ++variable) {
        const std::string_view text = *variable;
        if (std::ranges::none_of(dropped, [&](auto name) { return text.starts_with(name); }))
            found.emplace_back(text);
    }
    return found;
}

std::string loginShell() {
    const auto runs = [](const char* path) {
        struct stat found;
        return path && stat(path, &found) == 0 && S_ISREG(found.st_mode) && access(path, X_OK) == 0;
    };
    if (const char* shell = getenv("SHELL"); runs(shell))
        return shell;
    const passwd* account = getpwuid(getuid());
    return account && runs(account->pw_shell) ? account->pw_shell : "/bin/sh";
}
