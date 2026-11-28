import QtQuick

// Filled sparkline. `max` <= 0 means autoscale to the largest value shown.
Canvas {
    id: root

    property var values: []
    property real max: 100
    property real minScale: 1
    property color color: "white"
    // Optional v => color; when set, each sample is colored by its own value.
    property var colorFor: null
    property int slots: Config.cfg.history

    implicitHeight: Config.cfg.graphHeight

    onValuesChanged: requestPaint()
    onColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const w = width, h = height;

        ctx.fillStyle = Qt.rgba(color.r, color.g, color.b, 0.08);
        ctx.fillRect(0, 0, w, h);

        const n = values.length;
        if (n < 2)
            return;

        let top = max;
        if (top <= 0)
            top = Math.max(minScale, ...values);

        const step = w / Math.max(1, slots - 1);
        const x0 = w - (n - 1) * step;
        const y = v => h - Math.min(1, Math.max(0, v / top)) * (h - 1);

        if (colorFor) {
            for (let i = 1; i < n; i++) {
                const c = colorFor(values[i]);
                const xa = x0 + (i - 1) * step, xb = x0 + i * step;
                const ya = y(values[i - 1]), yb = y(values[i]);
                ctx.beginPath();
                ctx.moveTo(xa, h);
                ctx.lineTo(xa, ya);
                ctx.lineTo(xb, yb);
                ctx.lineTo(xb, h);
                ctx.closePath();
                ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, 0.35);
                ctx.fill();
                ctx.beginPath();
                ctx.moveTo(xa, ya);
                ctx.lineTo(xb, yb);
                ctx.strokeStyle = c;
                ctx.lineWidth = 1.2;
                ctx.stroke();
            }
            return;
        }

        ctx.beginPath();
        ctx.moveTo(x0, h);
        for (let i = 0; i < n; i++)
            ctx.lineTo(x0 + i * step, y(values[i]));
        ctx.lineTo(w, h);
        ctx.closePath();
        ctx.fillStyle = Qt.rgba(color.r, color.g, color.b, 0.35);
        ctx.fill();

        ctx.beginPath();
        for (let i = 0; i < n; i++) {
            const px = x0 + i * step, py = y(values[i]);
            if (i === 0)
                ctx.moveTo(px, py);
            else
                ctx.lineTo(px, py);
        }
        ctx.strokeStyle = color;
        ctx.lineWidth = 1.2;
        ctx.stroke();
    }
}
