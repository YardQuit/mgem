// SPDX-License-Identifier: GPL-3.0-or-later

//! The `homeport` command.

use std::io::{self, Write};
use std::process::ExitCode;

use homeport::{Listing, show};

const HELP: &str = "\
Homeport sets up drives to be unlocked and mounted at boot.

Usage: homeport list [--json]

  list        Show the drives and mount points. Changes nothing.
    --json    As JSON, for other programs. Its form may change before version 1.
  --help      Show this text.
  --version   Show the version.
";

fn main() -> ExitCode {
    let arguments: Vec<String> = std::env::args_os()
        .skip(1)
        .map(|word| word.to_string_lossy().into_owned())
        .collect();
    let words: Vec<&str> = arguments.iter().map(String::as_str).collect();
    let text = match words[..] {
        ["list"] => Listing::read().map(|listing| show::listing(&listing)),
        ["list", "--json"] => Listing::read().map(|listing| format!("{:#}\n", serde_json::json!(listing))),
        [] | ["help" | "-h" | "--help"] => Ok(HELP.to_owned()),
        ["-V" | "--version"] => Ok(format!("homeport {}\n", env!("CARGO_PKG_VERSION"))),
        _ => {
            eprint!("homeport: unknown command: {}\n\n{HELP}", words.join(" "));
            return ExitCode::from(2);
        }
    };
    match text {
        // A reader that has seen enough, such as `head`, closes the pipe. That is no error.
        Ok(text) => match io::stdout().write_all(text.as_bytes()) {
            Err(error) if error.kind() != io::ErrorKind::BrokenPipe => fail(&error),
            _ => ExitCode::SUCCESS,
        },
        Err(error) => fail(&error),
    }
}

fn fail(error: &dyn std::error::Error) -> ExitCode {
    eprintln!("homeport: {error}");
    ExitCode::FAILURE
}
