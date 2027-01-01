// SPDX-License-Identifier: GPL-3.0-or-later
// A stack of a layout while it is changed in the Layouts window: its `programs` and the number of the one in `front`,
// as StripLayouts.js has it. Each change returns a stack anew.
.pragma library

/** Returns a stack with a program more, as the last one. */
function added(stack, program) {
    return { programs: stack.programs.concat(program), front: stack.front };
}

/** Returns a stack without a program, by its number. Where that was in front the next one is, or else the last. */
function without(stack, index) {
    const programs = stack.programs.filter((_, at) => at !== index);
    const front = stack.front > index ? stack.front - 1 : stack.front;
    return { programs: programs, front: Math.max(0, Math.min(front, programs.length - 1)) };
}

/** Returns a stack with a program, by its number, one further `by` 1, or before `by` -1. What is in front stays so. */
function moved(stack, index, by) {
    const programs = stack.programs.slice(), to = index + by;
    programs.splice(to, 0, programs.splice(index, 1)[0]);
    return { programs: programs, front: stack.front === index ? to : stack.front === to ? index : stack.front };
}

/**
 * Returns what a stack is, such as "Stack of 3, Files in front", or an empty text for null. What is known of its
 * programs stands in place of these here, each with its `name`.
 */
function described(stack) {
    if (!stack)
        return "";
    return stack.programs.length === 0 ? qsTr("Stack without programs")
        : qsTr("Stack of %1, %2 in front").arg(stack.programs.length).arg(stack.programs[stack.front].name);
}
