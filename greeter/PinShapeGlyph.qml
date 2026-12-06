import QtQuick

Item {
    id: glyph
    required property int glyphIndex
    required property color accentColor
    required property color restingColor
    required property bool expressiveShapes

    width: 18
    height: 18
    opacity: 0
    scale: 0.35

    property color currentColor: accentColor
    onCurrentColorChanged: canvas.requestPaint()
    onExpressiveShapesChanged: canvas.requestPaint()

    Component.onCompleted: enterAnim.start()

    ParallelAnimation {
        id: enterAnim
        NumberAnimation {
            target: glyph
            property: "opacity"
            to: 1.0
            duration: 90
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: glyph
            property: "scale"
            to: 1.0
            duration: 240
            easing.type: Easing.OutBack
            easing.overshoot: 1.5
        }
        ColorAnimation {
            target: glyph
            property: "currentColor"
            from: glyph.accentColor
            to: glyph.restingColor
            duration: 720
            easing.type: Easing.OutCubic
        }
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        antialiasing: true

        onPaint: {
            const ctx = getContext("2d");
            const w = width;
            const h = height;
            const cx = w * 0.5;
            const cy = h * 0.5;
            ctx.reset();
            ctx.fillStyle = glyph.currentColor.toString();

            if (!glyph.expressiveShapes) {
                ctx.beginPath();
                ctx.arc(cx, cy, 4.4, 0, Math.PI * 2);
                ctx.fill();
                return;
            }

            const kind = glyph.glyphIndex % 6;
            ctx.beginPath();
            if (kind === 0) {
                // 4-leaf clover (Material 3 expressive)
                const r = 3.5;
                const d = 2.6;
                const lobes = [[cx - d, cy], [cx + d, cy], [cx, cy - d], [cx, cy + d]];
                for (let i = 0; i < lobes.length; i++) {
                    ctx.moveTo(lobes[i][0] + r, lobes[i][1]);
                    ctx.arc(lobes[i][0], lobes[i][1], r, 0, Math.PI * 2);
                }
            } else if (kind === 1) {
                // Soft rounded diamond
                const r = 6.2;
                ctx.moveTo(cx, cy - r);
                ctx.quadraticCurveTo(cx + r * 0.65, cy - r * 0.65, cx + r, cy);
                ctx.quadraticCurveTo(cx + r * 0.65, cy + r * 0.65, cx, cy + r);
                ctx.quadraticCurveTo(cx - r * 0.65, cy + r * 0.65, cx - r, cy);
                ctx.quadraticCurveTo(cx - r * 0.65, cy - r * 0.65, cx, cy - r);
                ctx.closePath();
            } else if (kind === 2) {
                // Tilted soft pill
                ctx.translate(cx, cy);
                ctx.rotate(-0.48);
                ctx.roundedRect(-6.0, -3.5, 12.0, 7.0, 3.5, 3.5);
            } else if (kind === 3) {
                // 6-petal soft burst
                const petals = 6;
                const steps = 48;
                for (let i = 0; i <= steps; i++) {
                    const a = (i / steps) * Math.PI * 2;
                    const rad = 5.0 + 1.55 * Math.cos(petals * a);
                    const x = cx + Math.cos(a) * rad;
                    const y = cy + Math.sin(a) * rad;
                    if (i === 0) ctx.moveTo(x, y);
                    else ctx.lineTo(x, y);
                }
                ctx.closePath();
            } else if (kind === 4) {
                // Rounded pentagon
                const sides = 5;
                const r = 5.9;
                const rot = -Math.PI / 2;
                const pts = [];
                for (let i = 0; i < sides; i++) {
                    const a = rot + (i * Math.PI * 2) / sides;
                    pts.push([cx + Math.cos(a) * r, cy + Math.sin(a) * r]);
                }
                for (let i = 0; i < sides; i++) {
                    const p0 = pts[i];
                    const p1 = pts[(i + 1) % sides];
                    const midX = (p0[0] + p1[0]) * 0.5;
                    const midY = (p0[1] + p1[1]) * 0.5;
                    if (i === 0) {
                        const prev = pts[sides - 1];
                        ctx.moveTo((prev[0] + p0[0]) * 0.5, (prev[1] + p0[1]) * 0.5);
                    }
                    ctx.quadraticCurveTo(p0[0], p0[1], midX, midY);
                }
                ctx.closePath();
            } else {
                // Squircle
                ctx.roundedRect(cx - 5.2, cy - 5.2, 10.4, 10.4, 3.8, 3.8);
            }
            ctx.fill();
        }
    }
}
