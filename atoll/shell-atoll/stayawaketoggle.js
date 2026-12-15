// The Stay Awake tile (stayawake.js decides what it shows and what a tap does): GNOME's own QuickToggle in the quick
// settings, and an icon in the top bar while anything holds the phone awake. The icon is Atoll's own (Adwaita has no
// cup): icons/atoll-stay-awake-symbolic.svg, recoloured as any symbolic icon.
//
// Also the shell's side of the power key: GNOME Shell sends a grabbed accelerator to gsd-media-keys through
// shellDBus.js's _emitAcceleratorActivated(); hookPowerKey() wraps that one method of the running service, for the
// power key's binding only. Several parts take the key (powerkey.js, stayawake.js): the first handler that returns
// true has the press, in the order they were hooked.
import Gio from 'gi://Gio';
import Meta from 'gi://Meta';
import {QuickToggle, SystemIndicator} from 'resource:///org/gnome/shell/ui/quickSettings.js';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {POWER_KEYCODE} from './stayawake.js';

export class StayAwakeToggle {
    // @onTap: called on a tap; @gettext: the extension's; @dir: the extension's directory (a Gio.File)
    constructor(onTap, gettext, dir) {
        const gicon = new Gio.FileIcon({file: dir.get_child('icons').get_child('atoll-stay-awake-symbolic.svg')});
        this._toggle = new QuickToggle({title: gettext('Stay Awake'), gicon, toggleMode: true});
        this._toggle.connect('clicked', () => onTap());
        this._indicator = new SystemIndicator();
        this._icon = this._indicator._addIndicator();
        this._icon.gicon = gicon;
        this._icon.visible = false;
        this._indicator.quickSettingsItems.push(this._toggle);
        Main.panel.statusArea.quickSettings.addExternalIndicator(this._indicator);
    }

    // own: the tile's own hold is on; holders: the names of the apps and services that hold the phone awake besides
    setState({own, holders}) {
        this._toggle.checked = own;
        this._toggle.subtitle = holders.length > 0 ? holders.join(', ') : null;
        this._icon.visible = own || holders.length > 0;
    }

    destroy() {
        this._indicator.quickSettingsItems.forEach(item => item.destroy());
        this._indicator.destroy();
    }
}

const powerKeyHandlers = [];

// handler() on each press of the power key; returns the restore, or null where the shell has no such service
export function hookPowerKey(handler) {
    const service = Main.shellDBusService;
    const emit = service?._emitAcceleratorActivated;
    if (typeof emit !== 'function')
        return null;
    if (powerKeyHandlers.length === 0) {
        service._emitAcceleratorActivated = function (action, device, timestamp) {
            // looked up at each press: gsd-media-keys grabs its keys again when it restarts, under new actions
            const power = global.display.get_keybinding_action(POWER_KEYCODE, 0);
            if (action !== Meta.KeyBindingAction.NONE && action === power && powerKeyHandlers.some(h => h()))
                return;
            emit.call(this, action, device, timestamp);
        };
    }
    powerKeyHandlers.push(handler);
    return () => {
        const i = powerKeyHandlers.indexOf(handler);
        if (i >= 0)
            powerKeyHandlers.splice(i, 1);
        if (powerKeyHandlers.length === 0)
            delete service._emitAcceleratorActivated;
    };
}

export function isLocked() {
    return !!Main.screenShield?.locked;
}

export function lock() {
    Main.screenShield?.lock(true);
}
