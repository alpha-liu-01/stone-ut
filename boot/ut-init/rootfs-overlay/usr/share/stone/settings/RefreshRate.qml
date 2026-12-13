/*
 * stone: refresh rate section of System Settings > Brightness.
 * Loaded by the page copy that stone-display-setup bind-mounts over
 * lomiri-system-settings' brightness/PageComponent.qml. One choice per panel
 * rate; a tap switches the panel at once (stone-display.service, through
 * refresh_rate.py and pyotherside), and the rate is kept for the next boot.
 * Hidden when the service does not answer. docs/roadmap-release.md, item 21.
 */
import QtQuick 2.12
import Lomiri.Components 1.3
import Lomiri.Components.ListItems 1.3 as ListItem
import SystemSettings 1.0
import io.thp.pyotherside 1.5

Column {
    id: refreshRate

    property bool available: false
    property var rates: []          // ascending, from the service
    property int rate: 0            // the panel's rate now
    property bool busy: false

    visible: available

    function label(hz, i) {
        if (i === 0)
            return i18n.tr("Standard (%1 Hz)").arg(hz);
        if (i === rates.length - 1)
            return i18n.tr("Smooth (%1 Hz)").arg(hz);
        return i18n.tr("%1 Hz").arg(hz);
    }

    function update(st) {
        refreshRate.rates = st.rates;
        refreshRate.rate = st.rate;
        refreshRate.available = st.available && st.rates.length > 1;
        selector.selectedIndex = st.rates.indexOf(st.rate);
        if (st.error)
            console.warn("refresh rate: " + st.error);
    }

    Python {
        id: py
        Component.onCompleted: {
            addImportPath("/usr/share/stone/settings");
            importModule("refresh_rate", function() {
                py.call("refresh_rate.state", [], refreshRate.update);
            });
        }
        onError: console.warn("refresh rate: " + traceback)
    }

    SettingsItemTitle {
        text: i18n.tr("Refresh rate:")
    }

    ListItem.ItemSelector {
        id: selector
        objectName: "refreshRateSelector"
        expanded: true
        showDivider: false
        enabled: !refreshRate.busy
        model: refreshRate.rates.map(function(hz, i) { return refreshRate.label(hz, i) })
        selectedIndex: -1
        onDelegateClicked: {
            var want = refreshRate.rates[index];
            if (want === refreshRate.rate || refreshRate.busy)
                return;
            refreshRate.busy = true;
            py.call("refresh_rate.set_rate", [want], function(st) {
                refreshRate.busy = false;
                refreshRate.update(st);
            });
        }
    }

    ListItem.Caption {
        text: i18n.tr("Higher rates make scrolling and animations smoother, and use more battery.")
    }
}
