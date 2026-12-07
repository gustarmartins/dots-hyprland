import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import Quickshell
import Quickshell.Io

Rectangle {
    id: root
    property string entry
    property real maxWidth
    property real maxHeight
    property bool blur: false
    property string blurText: "Image hidden"

    property string imageDecodePath: Directories.cliphistDecode
    property string imageDecodeFileName: `${entryNumber}`
    property string imageDecodeFilePath: `${imageDecodePath}/${imageDecodeFileName}`
    property string source: ""
    property bool decodePending: false
    property bool retriedError: false

    property int entryNumber: {
        if (!root.entry)
            return 0;
        const match = root.entry.match(/^(\d+)\t/);
        return match ? parseInt(match[1]) : 0;
    }
    property int imageWidth: {
        if (!root.entry)
            return 0;
        const match = root.entry.match(/(\d+)x(\d+)/);
        return match ? parseInt(match[1]) : 0;
    }
    property int imageHeight: {
        if (!root.entry)
            return 0;
        const match = root.entry.match(/(\d+)x(\d+)/);
        return match ? parseInt(match[2]) : 0;
    }
    property real scale: (root.imageWidth > 0 && root.imageHeight > 0 && root.maxWidth > 0 && root.maxHeight > 0)
        ? Math.min(root.maxWidth / root.imageWidth, root.maxHeight / root.imageHeight, 1)
        : 0

    color: Appearance.colors.colLayer1
    radius: Appearance.rounding.small
    implicitHeight: imageHeight * scale
    implicitWidth: imageWidth * scale

    function reloadImage(forceDecode = false) {
        root.source = "";
        if (!forceDecode) {
            root.retriedError = false;
        }
        if (!root.entry || root.entryNumber <= 0 || !Cliphist.entryIsImage(root.entry)) {
            root.decodePending = false;
            return;
        }
        if (decodeImageProcess.running) {
            root.decodePending = true;
            return;
        }
        root.decodePending = false;
        decodeImageProcess.targetEntry = root.entry;
        decodeImageProcess.targetPath = root.imageDecodeFilePath;
        decodeImageProcess.command = Cliphist.decodeImageCommand(root.entry, root.imageDecodeFilePath, forceDecode);
        decodeImageProcess.running = true;
    }

    Component.onCompleted: reloadImage()
    onEntryChanged: reloadImage()

    Process {
        id: decodeImageProcess
        property string targetEntry: ""
        property string targetPath: ""
        onExited: (exitCode, exitStatus) => {
            if (root.decodePending || targetEntry !== root.entry) {
                Qt.callLater(root.reloadImage);
                return;
            }
            if (exitCode === 0) {
                root.source = targetPath;
            } else {
                console.error("[CliphistImage] Failed to decode image for entry:", targetEntry);
                root.source = "";
            }
        }
    }

    layer.enabled: true
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: image.width
            height: image.height
            radius: root.radius
        }
    }

    StyledImage {
        id: image
        anchors.fill: parent

        source: (root.source && root.scale > 0) ? `file://${root.source}` : ""
        fillMode: Image.PreserveAspectFit
        antialiasing: true
        asynchronous: true
        sourceSize: {
            const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
            const w = root.imageWidth * root.scale;
            const h = root.imageHeight * root.scale;
            return (w > 0 && h > 0)
                ? Qt.size(Math.max(1, Math.round(w * dpr)), Math.max(1, Math.round(h * dpr)))
                : Qt.size(1, 1);
        }
        onStatusChanged: {
            if (status === Image.Error && root.source !== "" && !root.retriedError) {
                root.retriedError = true;
                Qt.callLater(() => root.reloadImage(true));
            }
        }
    }

    Loader {
        id: blurLoader
        active: root.blur
        anchors.fill: image
        sourceComponent: GaussianBlur {
            source: image
            radius: 35
            samples: radius * 2 + 1

            Rectangle {
                anchors.fill: parent
                color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.5)

                Column {
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                    }
                    MaterialSymbol {
                        visible: width <= image.width
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "visibility_off"
                        font.pixelSize: 28
                    }
                    StyledText {
                        visible: width <= image.width
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.blurText
                        color: Appearance.colors.colOnSurface
                        font.pixelSize: Appearance.font.pixelSize.smallie
                    }
                }
            }
        }
    }
}
