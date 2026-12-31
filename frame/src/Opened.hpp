// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// Opens a private member of one of Hyprland's classes, for what a plugin has no other way to learn or to set. It goes
// by the rule that access is not checked where a template is instantiated. After OPEN(Name, Class, m_member) the member
// of an object is object.*member(Name{}).
template <auto Member, typename Tag>
struct Opened {
    friend constexpr auto member(Tag) { return Member; }
};
#define OPEN(NAME, CLASS, MEMBER)                                                                                       \
    struct NAME {                                                                                                      \
        friend constexpr auto member(NAME);                                                                            \
    };                                                                                                                 \
    template struct Opened<&CLASS::MEMBER, NAME>
