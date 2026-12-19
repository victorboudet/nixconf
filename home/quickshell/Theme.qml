pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Colors and sizes, read live from ~/.config/hub/palette.json
// (generated from theme/palette.nix). Defaults below = the same palette.
Singleton {
    id: root

    property var p: ({})

    function load() {
        try { root.p = JSON.parse(file.text()) } catch (e) { root.p = {} }
    }

    FileView {
        id: file
        path: Quickshell.env("HOME") + "/.config/hub/palette.json"
        blockLoading: true
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.load()
    }
    Component.onCompleted: load()

    function c(key, fallback) { return "#" + (root.p[key] ?? fallback) }

    readonly property color bg:       c("bg", "0b0c10")
    readonly property color bgAlt:    c("bgAlt", "111219")
    readonly property color surface:  c("surface", "1a1b26")
    readonly property color overlay:  c("overlay", "24283b")
    readonly property color border:   c("border", "292e42")
    readonly property color muted:    c("muted", "565f89")
    readonly property color subtle:   c("subtle", "737aa2")
    readonly property color fgDim:    c("fgDim", "a9b1d6")
    readonly property color fg:       c("fg", "c0caf5")
    readonly property color accent:   c("accent", "7aa2f7")
    readonly property color accent2:  c("accent2", "bb9af7")
    readonly property color cyan:     c("cyan", "7dcfff")
    readonly property color green:    c("green", "9ece6a")
    readonly property color yellow:   c("yellow", "e0af68")
    readonly property color orange:   c("orange", "ff9e64")
    readonly property color red:      c("red", "f7768e")

    readonly property string monoFont: p.monoFont ?? "JetBrainsMono Nerd Font"
    readonly property string uiFont:   p.uiFont ?? "Inter"
    readonly property int fontSize:    Math.round((p.fontSize ?? 11) * 1.25)
    readonly property int radius:      p.radius ?? 6
    readonly property int barHeight:   p.barHeight ?? 30
}
