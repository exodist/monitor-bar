import QtQuick
import Quickshell

ShellRoot {
    Variants {
        model: Quickshell.screens.filter(s => {
            const cfg = Config.cfg;
            if (!Config.loaded)
                return false;
            if (cfg.excludeScreens.indexOf(s.name) >= 0)
                return false;
            return cfg.screens.length === 0 || cfg.screens.indexOf(s.name) >= 0;
        })

        Bar {
            required property var modelData
            screen: modelData
        }
    }
}
