// SPDX-License-Identifier: GPL-3.0-or-later
// What is said while the prompt of Bash is put on another computer, or taken away there.
.pragma library
.import Mgem.Keys as Keys

const back = { id: "back", name: qsTr("Back") };
const done = { id: "done", name: qsTr("Done"), primary: true };

// By the states of mgem-put-key, as StepRules.outcome takes them, for those where a key has other words.
const says = qsTr("%1 says:");
const both = {
    password: [qsTr("That was not the password."), qsTr("Nothing was changed on %1.")],
    cancelled: [qsTr("No password was given."), qsTr("Nothing was changed on %1.")],
    refused: [qsTr("%1 wants more than a key."), qsTr("It took one, and asks for something else after that, which " +
        "cannot be given from here. Nothing was changed there.")],
    odd: [qsTr("%1 asks for something else than the password."),
        qsTr("Only the password is given from here, so nothing was changed there. It says:")],
    keysonly: [qsTr("%1 does not let you in."), qsTr("It takes no passwords, and none of the keys that ssh could " +
        "try here. One that it does take can be named for it in the window Keys, by \"Use for a computer...\".")],
    halted: [qsTr("It was not done."), "%3."],
    broken: [qsTr("The program that reaches other computers has ended."),
        qsTr("It is mgem-put-key, in the package mgem-helpers."), [back]]
};
// Return cancels, as in a question to stop at: what the computer says can be longer than the window.
const putting = Object.assign({}, both, {
    asked: [qsTr("Put the prompt on %1?"), says,
        [{ id: "back", name: qsTr("Cancel"), primary: true }, { id: "yes", name: qsTr("Put it there"), held: true }]],
    there: [qsTr("There is nothing to do on %1."), says, [done]],
    done: [qsTr("The prompt was put on %1."), says, [done]],
    failed: [qsTr("The prompt was not put on %1."), says]
});
const removing = Object.assign({}, both, {
    done: [qsTr("It is done on %1."), says, [done]],
    failed: [qsTr("The prompt was not taken away on %1."), says]
});

/** Returns what ComputerSteps says while the prompt is put on a computer, or taken away with \a remove. */
function steps(remove) {
    const fill = Keys.KeyRules.fill, brief = Keys.KeyRules.brief;
    const login = { title: qsTr("Logging in..."),
        words: qsTr("A window may ask for the password of the account, or for that of a key.") };
    const sent = qsTr("MGEM's program for the prompt is sent first, which can take a while on a slow line.");
    return {
        lines: [{ name: qsTr("Prompt"), detail: remove ? qsTr("Take it away from another computer")
            : qsTr("Put it on another computer, for your account there") }],
        choose: remove ? qsTr("The files that MGEM has put there go, and its line in ~/.bashrc. What was changed " +
                "since then stays, and is named.")
            : qsTr("It is for Bash on a computer without MGEM. What is to be changed there is shown before it is " +
                "done."),
        button: remove ? qsTr("Take it away") : undefined,
        working: stage => stage === "login" ? login
            : stage === "agreed" ? { title: qsTr("Putting the prompt there..."), words: "" }
            : { title: remove ? qsTr("Taking the prompt away...") : qsTr("Looking at what is there..."), words: sent },
        outcome: (told, name) => Keys.StepRules.outcome(told, name, remove ? removing : putting),
        stopped: (stage, name) => fill(stage === "agreed" ? qsTr("Stopped. The prompt may be on %1 by now.")
            : stage === "reached" && remove ? qsTr("Stopped. The prompt may be gone from %1 by now.")
            : qsTr("Stopped. Nothing was changed on %1."), brief(name))
    };
}
