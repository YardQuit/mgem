// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

/*!
    The sound of the computer: its devices, the programs that play, and how loud each is.
    PipeWire is asked and told directly, and its session manager remembers what is chosen.

    A device or program has an \c id, a \c name for PipeWire, a \c title to show, its
    \c volume in percent and whether it is \c muted.
*/
Scope {
    id: sound

    /*! Whether all devices and programs are followed, and not only the output in use. */
    property bool whole: false
    /*! Whether \l level follows the input in use. The microphone is open while it does. */
    property bool listening: false

    /*! The output in use, or null. */
    readonly property var output: entry(Pipewire.defaultAudioSink)
    /*! The input in use, or null. */
    readonly property var input: whole && inputs.some(device => device.id === Pipewire.defaultAudioSource?.id)
        ? entry(Pipewire.defaultAudioSource) : null
    readonly property var outputs: devices.filter(node => node.isSink).map(entry).filter(device => device)
    readonly property var inputs: devices.filter(node => !node.isSink).map(entry).filter(device => device)
    /*! The programs that play something. */
    readonly property var programs: nodes.filter(node => node.type === PwNodeType.AudioOutStream)
        .map(entry).filter(program => program)
    /*! How loud the input is at this moment, from 0 to 1. */
    readonly property real level: monitor.enabled ? Math.min(1, Math.cbrt(monitor.peak)) : 0

    readonly property var nodes: whole ? Pipewire.nodes.values.filter(node => node.audio) : []
    readonly property var devices: nodes.filter(node => !node.isStream)

    function entry(node: var): var {
        if (!node?.ready || !node.audio)
            return null;
        const own = node.description || node.nickname || node.name;
        return {
            id: node.id,
            name: node.name,
            title: node.isStream ? node.properties["application.name"] || own : own,
            volume: node.audio.volume * 100,
            muted: node.audio.muted
        };
    }

    function find(id: int): var {
        return [Pipewire.defaultAudioSink, ...nodes].find(node => node?.id === id && node.ready) ?? null;
    }

    /*! Changes the \c volume, from 0 to 100, or \c muted of the device or program with this \a id. */
    function change(id: int, changes: var) {
        const audio = find(id)?.audio;
        if (!audio)
            return;
        if (changes.volume !== undefined)
            audio.volume = Math.max(0, Math.min(100, changes.volume)) / 100;
        if (changes.muted !== undefined)
            audio.muted = changes.muted;
    }

    /*! Plays through the output, or records from the input, with this \a id from now on. */
    function use(id: int) {
        const node = find(id);
        if (!node || node.isStream)
            return;
        if (node.isSink)
            Pipewire.preferredDefaultAudioSink = node;
        else
            Pipewire.preferredDefaultAudioSource = node;
    }

    // PipeWire tells the volume only of what is tracked.
    PwObjectTracker { objects: sound.whole ? sound.nodes : [Pipewire.defaultAudioSink] }

    PwNodePeakMonitor {
        id: monitor
        node: Pipewire.defaultAudioSource
        enabled: sound.listening && sound.input !== null
    }
}
