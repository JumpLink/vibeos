// The screen lock the rest of the extension talks to: Power, KeyLaunch, MicPrompt, PairDialog, the services that ask
// "is the phone locked". keyguard.js's Keyguard is the implementation; a test, or a shell that keeps GNOME's own lock
// screen, supplies another. Nothing here is instantiated except NO_LOCK.
//
// Required:
//   get showing           the phone is locked now
//   get secure            a secret is set: unlocking asks for it (false: a swipe unlocks)
//   lock()                lock now
//   dismissThen(then, cancelled = null)
//                         run then() once the phone is unlocked (at once when it is not locked); cancelled(), if
//                         given, when the user gives up the unlock. Android's requestDismissKeyguard
//   signal 'changed'      showing or the lock's state changed
//
// Optional, callers use `?.`:
//   setNotice(text)       a line of text on the lock screen
//   setOccluded(window)   a window shown over the lock screen (null: none)
//   wokeUp()              the screen came on
//   tvShown()             a TV or monitor is on beside the phone
//   signal 'unlocking'    an unlock has started
//
//   get ownsShellLock     true when this lock replaces GNOME Shell's own screen shield (Keyguard: true). Power
//                         then holds the shield and org.gnome.ScreenSaver (power.js holdShellLock) and sends each way
//                         into GNOME's lock screen to lock(). Absent or false: GNOME's lock screen stays the
//                         shell's, and Power only calls lock() and reads showing
import * as Signals from 'resource:///org/gnome/shell/misc/signals.js';

// a lock that is never locked and never secure, for a test that needs a ScreenLock and nothing else
class NoLock extends Signals.EventEmitter {
    get showing() {
        return false;
    }

    get secure() {
        return false;
    }

    get ownsShellLock() {
        return false;
    }

    lock() {}

    dismissThen(then) {
        then();
    }
}

export const NO_LOCK = new NoLock();
