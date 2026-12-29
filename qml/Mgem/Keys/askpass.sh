#!/usr/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Started by ssh-keygen and ssh-add whenever they want a password. Answers with the next line of the pipe that sshkey.py
# has filled, whose number is in MGEM_PASSWORDS. Without one it fails, and nobody is asked.
IFS= read -r line <&"$MGEM_PASSWORDS" && printf '%s\n' "$line"
