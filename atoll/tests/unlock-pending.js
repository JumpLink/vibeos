// unlock-pending.sh's automation script, inside GNOME Shell started with --mode=atoll. An AuthPrompt as the unlock
// dialog makes it, with a stand-in for the user verifier (no GDM here), is asked for the password as PAM asks:
//   A  the PIN typed after the question goes to PAM's answer handler
//   B  after clear(), which the unlock dialog calls when it goes back to the clock and when the keypad deletes
//      everything, the PIN still goes to the answer handler: clear() dropped the request while the question stayed
//      open, every later PIN threw "No pending request to complete" and the phone could not be unlocked
//   C  a new question after that replaces the open one
//   D  reset() ends the question: a PIN typed then is kept for the next question
//   E  a failed verification ends the question too: the next one is taken
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import GObject from 'gi://GObject';

import * as AuthPrompt from 'resource:///org/gnome/shell/gdm/authPrompt.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

const say = (...a) => console.log(['TEST', ...a].join(' '));
let failures = 0;
function check(name, ok, detail = '') {
    say(ok ? 'PASS' : 'FAIL', name, detail);
    if (!ok)
        failures++;
}
const sleep = ms => new Promise(resolve => GLib.timeout_add(GLib.PRIORITY_DEFAULT, ms, () => {
    resolve();
    return GLib.SOURCE_REMOVE;
}));

const SERVICE = 'gdm-password';

// the parts of ShellUserVerifier the prompt calls on the way from a question to its answer
const verifier = () => ({
    connectObject() {},
    disconnectObject() {},
    destroy() {},
    handlePendingMessages: () => Promise.resolve(),
    hasPendingMessages: false,
    selectedMechanism: {preemptiveInput: true},
    allowedFailures: 3,
    reset() {},
    cancel() {},
    clear() {},
    begin() {},
});

const TestPrompt = GObject.registerClass(class TestPrompt extends AuthPrompt.AuthPrompt {
    _createUserVerifier() {
        return verifier();
    }
});

function newPrompt() {
    const prompt = new TestPrompt(null, AuthPrompt.AuthPromptMode.UNLOCK_ONLY);
    Main.layoutManager.uiGroup.add_child(prompt);
    prompt.verificationStatus = AuthPrompt.AuthPromptStatus.VERIFYING;
    return prompt;
}

function ask(prompt, answers) {
    prompt._onAskQuestion({
        serviceName: SERVICE,
        question: 'Password:',
        secret: true,
        answerHandler: answer => answers.push(answer),
    });
}

// types the PIN and presses Enter, as the keypad's "activate" does; returns what was thrown
async function enter(prompt, pin) {
    prompt.updateSensitivity({sensitive: true});
    prompt._entry.text = pin;
    let error = null;
    try {
        prompt._activateNext();
    } catch (e) {
        error = e;
    }
    await sleep(50);
    return error;
}

let started = false;
export function init() {
    if (!Main.layoutManager._startingUp) {
        GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            run().catch(e => {
                logError(e);
                Meta.exit(Meta.ExitCode.ERROR);
            });
            return GLib.SOURCE_REMOVE;
        });
    }
    GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 300, () => {
        if (!started) {
            say('FAIL', 'the startup never completed');
            Meta.exit(Meta.ExitCode.ERROR);
        }
        return GLib.SOURCE_REMOVE;
    });
}

export async function run() {
    if (started)
        return;
    started = true;

    let prompt = newPrompt();
    let answers = [];
    ask(prompt, answers);
    let error = await enter(prompt, '1234');
    check('A: the PIN goes to the answer handler', !error && answers.join() === '1234', `${error ?? answers}`);
    prompt.destroy();

    prompt = newPrompt();
    answers = [];
    ask(prompt, answers);
    prompt.clear();
    error = await enter(prompt, '2468');
    check('B: after clear() the PIN still goes to the answer handler', !error && answers.join() === '2468',
        `${error ?? answers}`);
    prompt.destroy();

    prompt = newPrompt();
    answers = [];
    ask(prompt, answers);
    prompt.clear();
    const second = [];
    try {
        ask(prompt, second);
        error = await enter(prompt, '1357');
    } catch (e) {
        error = e;
    }
    check('C: a new question replaces the open one', !error && answers.length === 0 && second.join() === '1357',
        `${error ?? `${answers}|${second}`}`);
    prompt.destroy();

    prompt = newPrompt();
    answers = [];
    ask(prompt, answers);
    prompt.reset();
    prompt.verificationStatus = AuthPrompt.AuthPromptStatus.VERIFYING;
    error = await enter(prompt, '9753');
    const kept = [];
    if (!error) {
        try {
            ask(prompt, kept);
            await sleep(50);
        } catch (e) {
            error = e;
        }
    }
    check('D: after reset() the PIN waits for the next question', !error && answers.length === 0 &&
        kept.join() === '9753', `${error ?? `${answers}|${kept}`}`);
    prompt.destroy();

    prompt = newPrompt();
    answers = [];
    ask(prompt, answers);
    prompt._onVerificationFailed({serviceName: SERVICE, canRetry: true});
    const next = [];
    try {
        ask(prompt, next);
        error = await enter(prompt, '8642');
    } catch (e) {
        error = e;
    }
    check('E: after a failed verification the next question is taken', !error && next.join() === '8642',
        `${error ?? next}`);
    prompt.destroy();

    say(failures ? `${failures} FAILED` : 'ALL PASSED');
    Meta.exit(failures ? Meta.ExitCode.ERROR : Meta.ExitCode.SUCCESS);
}
