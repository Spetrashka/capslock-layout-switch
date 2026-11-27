const Main = imports.ui.main;
const KeyboardManager = imports.ui.keyboardManager;
const { St, GLib, Clutter } = imports.gi;

const HOTKEY_NAME = 'capslock-layout-switch-toggle';
const HOTKEY = 'XF86Launch5';

let ism = null;
let signalId = 0;
// Global MRU pair, plus one pair per window when per-window layouts are on.
let globalMru = { current: null, prev: null };
let windowMru = new WeakMap();

const OSD_VISIBLE_MS = 900;
const OSD_FADE_MS = 250;
let osd = null;
let osdTimeoutId = 0;

function createOsd() {
    // Reuse the theme's media-keys OSD style so it matches volume/brightness popups.
    const box = new St.BoxLayout({ vertical: true, style_class: 'media-keys-osd', important: true });
    box.add_child(new St.Label({ style: 'font-size: 40pt; font-weight: bold;', x_align: Clutter.ActorAlign.CENTER }));
    box.add_child(new St.Label({ x_align: Clutter.ActorAlign.CENTER }));
    box.hide();
    Main.uiGroup.add_child(box);
    return box;
}

function showOsd(source) {
    if (!osd)
        osd = createOsd();

    const [shortLabel, nameLabel] = osd.get_children();
    shortLabel.text = (source.shortName || '').toUpperCase();
    nameLabel.text = source.displayName || '';

    osd.remove_all_transitions();
    osd.opacity = 255;
    osd.show();
    Main.uiGroup.set_child_above_sibling(osd, null);

    const monitor = Main.layoutManager.currentMonitor;
    const [, width] = osd.get_preferred_width(-1);
    const [, height] = osd.get_preferred_height(width);
    osd.set_position(
        Math.floor(monitor.x + (monitor.width - width) / 2),
        Math.floor(monitor.y + (monitor.height - height) / 2));

    if (osdTimeoutId)
        GLib.source_remove(osdTimeoutId);
    osdTimeoutId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, OSD_VISIBLE_MS, () => {
        osdTimeoutId = 0;
        osd.ease({
            opacity: 0,
            duration: OSD_FADE_MS,
            mode: Clutter.AnimationMode.EASE_OUT_QUAD,
            onComplete: () => osd.hide(),
        });
        return GLib.SOURCE_REMOVE;
    });
}

function pushSource(mru, index) {
    if (mru.current === index)
        return;
    mru.prev = mru.current;
    mru.current = index;
}

function onSourceChanged(_manager, oldSource) {
    const current = ism.currentSource;
    if (!current)
        return;

    const win = global.display.focus_window;
    let mru = win ? windowMru.get(win) : null;
    // Per-window mode re-activates the window's own layout on focus change;
    // that is not a user switch and must not touch the history.
    if (mru && mru.current === current.index)
        return;

    if (win) {
        if (!mru) {
            // A switch inside this window started from the layout it was using.
            mru = { current: oldSource ? oldSource.index : null, prev: null };
            windowMru.set(win, mru);
        }
        pushSource(mru, current.index);
    }
    pushSource(globalMru, current.index);
    showOsd(current);
}

function toggle() {
    const current = ism.currentSource;
    if (!current)
        return;

    const win = global.display.focus_window;
    const mru = (win && windowMru.get(win)) || globalMru;
    let target = mru.current === current.index ? mru.prev : mru.current;
    if (target === null || target === current.index || !ism.inputSources[target]) {
        // No history yet: fall back to the next layout in the list.
        const indexes = Object.keys(ism.inputSources).map(Number).sort((a, b) => a - b);
        target = indexes[(indexes.indexOf(current.index) + 1) % indexes.length];
    }
    ism.activateInputSourceIndex(target);
}

function init(_meta) {}

function enable() {
    ism = KeyboardManager.getInputSourceManager();
    if (ism.currentSource)
        globalMru.current = ism.currentSource.index;
    signalId = ism.connect('current-source-changed', onSourceChanged);
    Main.keybindingManager.addHotKey(HOTKEY_NAME, HOTKEY, toggle);
}

function disable() {
    Main.keybindingManager.removeHotKey(HOTKEY_NAME);
    if (ism && signalId)
        ism.disconnect(signalId);
    signalId = 0;
    ism = null;
    if (osdTimeoutId)
        GLib.source_remove(osdTimeoutId);
    osdTimeoutId = 0;
    if (osd)
        osd.destroy();
    osd = null;
    globalMru = { current: null, prev: null };
    windowMru = new WeakMap();
}
