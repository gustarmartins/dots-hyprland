import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Wayland
import qs.services

Scope {
	id: root
	property bool failed: false
	property string errorString: ""

	function showPopup() {
		if (HyprlandData.anyMonitorHasFullscreen())
			return;
		if (popupLoader.active && popupLoader.item) {
			popupLoader.item.restartCountdown();
		} else {
			popupLoader.active = true;
		}
	}

	// Connect to the Quickshell global to listen for the reload signals.
	Connections {
		target: Quickshell

		function onReloadCompleted() {
			root.failed = false;
			root.errorString = "";
			root.showPopup();
		}

		function onReloadFailed(error: string) {
			root.failed = true;
			root.errorString = error;
			root.showPopup();
		}
	}

	// Use synchronous Loader (not async LazyLoader) so a back-to-back reload
	// cannot destroy the QML engine mid-incubation and orphan the PanelWindow
	// layer surface forever.
	Loader {
		id: popupLoader
		active: false
		asynchronous: false

		sourceComponent: PanelWindow {
			id: popup

			function restartCountdown() {
				autoHideTimer.restart();
				Qt.callLater(() => {
					if (!popupLoader.active)
						return;
					anim.stop();
					bar.width = Math.max(0, rect.width - bar.anchors.margins * 2);
					anim.start();
				});
			}

			exclusiveZone: 0
			anchors.top: true
			margins.top: 0

			implicitWidth: rect.width + shadow.radius * 2
			implicitHeight: rect.height + shadow.radius * 2

			WlrLayershell.namespace: "quickshell:reloadPopup"

			// color blending is a bit odd as detailed in the type reference.
			color: "transparent"

			// Guaranteed fallback timer so the popup can never stay stuck if
			// PropertyAnimation starts before layout width settles or is raced by
			// back-to-back reloads.
			Timer {
				id: autoHideTimer
				interval: (root.failed ? 10000 : 1000) + 250
				repeat: false
				running: !mouseArea.containsMouse
				onTriggered: popupLoader.active = false
			}

			Rectangle {
				id: rect
				anchors.centerIn: parent
				color: root.failed ? "#ffe99195" : "#ffD1E8D5"

				implicitHeight: layout.implicitHeight + 30
				implicitWidth: layout.implicitWidth + 30
				radius: 12

				// Fills the whole area of the rectangle, making any clicks go to it,
				// which dismiss the popup.
				MouseArea {
					id: mouseArea
					anchors.fill: parent
					onPressed: {
						popupLoader.active = false
					}

					// makes the mouse area track mouse hovering, so the hide animation
					// can be paused when hovering.
					hoverEnabled: true
					onContainsMouseChanged: {
						if (containsMouse) {
							autoHideTimer.stop();
						} else if (popupLoader.active) {
							autoHideTimer.restart();
						}
					}
				}

				ColumnLayout {
					id: layout
					spacing: 10
					anchors {
						top: parent.top
						topMargin: 10
						horizontalCenter: parent.horizontalCenter
					}

					Text {
						renderType: Text.NativeRendering
						font.family: "Google Sans Flex"
						font.pointSize: 14
						text: root.failed ? "Quickshell: Reload failed" : "Quickshell reloaded"
						color: root.failed ? "#ff93000A" : "#ff0C1F13"
					}

					Text {
						renderType: Text.NativeRendering
						font.family: "JetBrains Mono NF"
						font.pointSize: 11
						text: root.errorString
						color: root.failed ? "#ff93000A" : "#ff0C1F13"
						// When visible is false, it also takes up no space.
						visible: root.errorString != ""
					}
				}

				// A progress bar on the bottom of the screen, showing how long until the
				// popup is removed.
				Rectangle {
					z: 2
					id: bar
					color: root.failed ? "#ff93000A" : "#ff0C1F13"
					anchors.bottom: parent.bottom
					anchors.left: parent.left
					anchors.margins: 10
					height: 5
					radius: 9999

					PropertyAnimation {
						id: anim
						target: bar
						property: "width"
						from: Math.max(0, rect.width - bar.anchors.margins * 2)
						to: 0
						duration: root.failed ? 10000 : 1000
						onFinished: popupLoader.active = false

						// Pause the animation when the mouse is hovering over the popup,
						// so it stays onscreen while reading. This updates reactively
						// when the mouse moves on and off the popup.
						paused: mouseArea.containsMouse
					}
				}
				// Its bg
				Rectangle {
					z: 1
					id: bar_bg
					color: root.failed ? "#30af1b25" : "#4027643e"
					anchors.bottom: parent.bottom
					anchors.left: parent.left
					anchors.margins: 10
					height: 5
					radius: 9999
					width: Math.max(0, rect.width - bar.anchors.margins * 2)
				}

				Component.onCompleted: popup.restartCountdown()
			}

			DropShadow {
				id: shadow
				anchors.fill: rect
				horizontalOffset: 0
				verticalOffset: 2
				radius: 6
				samples: radius * 2 + 1 // Ideally should be 2 * radius + 1, see qt docs
				color: "#44000000"
				source: rect
			}
		}
	}
}
