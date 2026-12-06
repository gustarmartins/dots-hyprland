import QtQuick

QtObject {
    id: root
    required property bool active
    property bool watching: false
    function update() {
        if (watching === active) return;
        watching = active;
        MemoryTools.watchers += watching ? 1 : -1;
    }
    onActiveChanged: update()
    Component.onCompleted: update()
    Component.onDestruction: if (watching) MemoryTools.watchers--
}
