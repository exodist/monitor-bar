import QtQuick
import Quickshell

ShellRoot {
    Variants {
        model: Quickshell.screens.filter(s => {
            const cfg = Config.cfg;
            if (!Config.loaded || !Outputs.loaded)
                return false;
            if (Outputs.matchesAny(s, cfg.excludeScreens))
                return false;
            return cfg.screens.length === 0 || Outputs.matchesAny(s, cfg.screens);
        })

        Bar {
            required property var modelData
            screen: modelData
        }
    }
}
