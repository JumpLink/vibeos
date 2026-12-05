// A phone's turns and the panel's transforms. rotation.js thinks in a phone's turns: upright (portrait), turned right
// (its left side up) and turned left (its right side up). On a phone's panel, portrait in its natural orientation,
// they are the transforms 0, 1 and 3. A panel that is landscape in its natural orientation (the Nintendo Switch's
// 720x1280 DSI panel, set to 1280x720 by the kernel's panel orientation) is upright a quarter turn on: t1, and turned
// left at t0, the way the console is held. Before, home turned "back" to t0 there, which is landscape, and a landscape
// game was held at t3, which is portrait (2026-12-03).
export const NORMAL = 0;                // MtkMonitorTransform
export const SEASCAPE = 1;              // 90: the phone turned right, its left side up
export const LANDSCAPE = 3;             // 270: turned left, its right side up (what an app asking for landscape gets)

// the quarter turns from the panel's natural orientation to a phone's upright
function offset(naturalLandscape) {
    return naturalLandscape ? 1 : 0;
}

// the panel's natural shape from its current mode (width, height as the mode has them, before any transform)
export function isNaturalLandscape(width, height) {
    return width > height;
}

// a phone's turn as the transform of the panel
export function panelTransform(turn, naturalLandscape) {
    return (turn + offset(naturalLandscape)) % 4;
}

// the panel's transform (the sensor's way, as mutter would turn it) as a phone's turn; null stays null (lying flat)
export function phoneTurn(transform, naturalLandscape) {
    if (transform === null || transform === undefined)
        return null;
    return (transform - offset(naturalLandscape) + 4) % 4;
}
