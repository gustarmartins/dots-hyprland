pragma Singleton
import Quickshell

Singleton {
    readonly property string defaultEdge: Config.options.bar.vertical
        ? (Config.options.bar.bottom ? "right" : "left")
        : (Config.options.bar.bottom ? "bottom" : "top")

    function defaultFor(output: string): string {
        const list = Config.options.bar.screenList;
        return !list.length || list.includes(output) ? defaultEdge : "hidden";
    }

    function overrideFor(output: string): var {
        return Config.options.bar.perMonitor
            ? Config.options.bar.monitorOverrides.find(row => row?.output === output)
            : null;
    }

    function edgeFor(output: string): string {
        const edge = overrideFor(output)?.edge;
        return ["left", "right", "top", "bottom", "hidden"].includes(edge) ? edge : defaultFor(output);
    }

    // On outputs without a bar, detached panels retain the global orientation.
    function anchorFor(screen: ShellScreen): string {
        const edge = edgeFor(screen?.name ?? "");
        return edge === "hidden" ? defaultEdge : edge;
    }

    function autoHideFor(output: string): bool {
        const mode = overrideFor(output)?.visibility;
        return mode === "hover" || (mode !== "always" && Config.options.bar.autoHide.enable);
    }

    function screensFor(vertical: bool): var {
        return Quickshell.screens.filter(screen => {
            const edge = edgeFor(screen.name);
            return vertical ? edge === "left" || edge === "right" : edge === "top" || edge === "bottom";
        });
    }
}
