import qs.modules.common
import qs.services
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
pragma Singleton
pragma ComponentBehavior: Bound

Singleton {
    id: root
    property bool barOpen: true
    property bool calculatorOpen: false
    property var calculatorHistory: []
    property bool crosshairOpen: false
    property bool sidebarLeftOpen: false
    property bool sidebarRightOpen: false
    property ShellScreen mediaControlsScreen: null
    property bool mediaControlsOpen: false
    function toggleMediaFromBar(screen: ShellScreen): void {
        if (!mediaControlsOpen && Config.options.bar.perMonitor)
            mediaControlsScreen = screen;
        mediaControlsOpen = !mediaControlsOpen;
    }
    onMediaControlsOpenChanged: if (!mediaControlsOpen) mediaControlsScreen = null
    property bool osdBrightnessOpen: false
    property bool osdVolumeOpen: false
    property bool oskOpen: false
    property bool overlayOpen: false
    property ShellScreen overviewScreen: null
    property bool overviewOpen: false
    function toggleOverviewFromDock(screen: ShellScreen): void {
        if (!overviewOpen) overviewScreen = screen;
        overviewOpen = !overviewOpen;
    }
    onOverviewOpenChanged: {
        if (!overviewOpen) overviewScreen = null;
        else if (!overviewScreen) overviewScreen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? null;
    }
    property bool regionSelectorOpen: false
    property bool searchOpen: false
    property bool screenLocked: false
    property bool screenLockContainsCharacters: false
    property bool screenUnlockFailed: false
    property bool screenTranslatorOpen: false
    property bool sessionOpen: false
    property bool superDown: false
    property bool superReleaseMightTrigger: true
    property bool wallpaperSelectorOpen: false
    property bool workspaceShowNumbers: false

    onSidebarRightOpenChanged: {
        if (GlobalStates.sidebarRightOpen) {
            Notifications.timeoutAll();
            Notifications.markAllRead();
        }
    }

    GlobalShortcut {
        name: "workspaceNumber"
        description: "Hold to show workspace numbers, release to show icons"

        onPressed: {
            root.superDown = true
        }
        onReleased: {
            root.superDown = false
        }
    }
}