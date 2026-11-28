/* SPDX-License-Identifier: GPL-2.0-only */
'use strict';

const execUri = 'luna://org.webosbrew.hbchannel.service/exec';
const control = '/media/developer/apps/usr/palm/applications/io.github.sirulex.lgdtspassthrough/payload/control.sh';
const commands = Object.freeze({
    status: `/bin/sh ${control} status`,
    activate: `/bin/sh ${control} activate`,
    deactivate: `/bin/sh ${control} deactivate`,
    'install-boot': `/bin/sh ${control} install-boot`,
    'remove-boot': `/bin/sh ${control} remove-boot`,
});

const runtime = document.getElementById('runtime');
const runtimeDetail = document.getElementById('runtime-detail');
const startup = document.getElementById('startup');
const startupDetail = document.getElementById('startup-detail');
const kernel = document.getElementById('kernel');
const feedback = document.getElementById('feedback');
const activate = document.getElementById('activate');
const deactivate = document.getElementById('deactivate');
const boot = document.getElementById('boot');
const buttons = [activate, deactivate, boot];
let state;
let pending = false;
let changing = false;
let focused = false;
let queuedClick;
let bridge;

function call(action) {
    return new Promise((resolve, reject) => {
        if (typeof PalmServiceBridge === 'undefined') {
            reject(new Error('Open the app on a rooted webOS TV with Homebrew Channel.'));
            return;
        }
        const request = new PalmServiceBridge();
        bridge = request;
        const timer = setTimeout(() => finish(reject, new Error('Homebrew Channel did not respond.')), 25000);
        function finish(callback, value) {
            if (bridge !== request) return;
            clearTimeout(timer);
            bridge = null;
            request.cancel();
            callback(value);
        }
        request.onservicecallback = (response) => {
            let result;
            try {
                result = JSON.parse(response);
                if (result.returnValue !== true || result.error) {
                    const output = result.stderrString || result.stdoutString || '';
                    const lastLine = output.trim().split('\n').pop();
                    throw new Error(String(lastLine || result.errorText || result.error || 'Homebrew Channel refused the request.').slice(0, 300));
                }
            } catch (error) {
                finish(reject, error);
                return;
            }
            finish(resolve, result.stdoutString || '');
        };
        try {
            request.call(execUri, JSON.stringify({command: commands[action]}));
        } catch (error) {
            finish(reject, error);
        }
    });
}

const runtimeLabels = {
    active: ['Active', 'Switch away from the HDMI input and back if DTS was already playing.'],
    inactive: ['Inactive', 'Activate to enable DTS and DTS-HD passthrough over eARC.'],
    incomplete: ['Module needs attention', 'Deactivate the loaded module before trying again.'],
    unsupported: ['Unsupported kernel', 'This app targets LG G5 firmware 43.21.96.'],
};

const startupLabels = {
    installed: ['On', 'DTS will be applied at the next cold boot.'],
    absent: ['Off', 'Install the boot hook to apply DTS automatically.'],
    broken: ['Needs repair', 'Remove the boot hook and reinstall the app.'],
    conflict: ['Unavailable', 'The boot hook path is already occupied.'],
};

function setText(node, text) {
    if (node.textContent !== text) node.textContent = text;
}

function render() {
    const runtimeState = state ? state.runtime : 'unknown';
    const [label, detail] = state ? runtimeLabels[runtimeState] : ['Status unavailable', 'Waiting for the DTS controller.'];
    runtime.dataset.state = runtimeState;
    setText(runtime, label);
    setText(runtimeDetail, state && state.busy ? 'A DTS operation is in progress…' : detail);
    const removable = state && ['installed', 'broken'].includes(state.boot);
    const [bootLabel, bootDetail] = state ? startupLabels[state.boot] : ['Unknown', ''];
    setText(startup, bootLabel);
    let bootMessage = bootDetail;
    if (state && ['installed', 'absent'].includes(state.boot) && !state.startup) {
        bootMessage = 'Homebrew Channel startup is required.';
    } else if (state && state.boot === 'installed' && runtimeState === 'unsupported') {
        bootMessage = 'Automatic startup is blocked on this kernel.';
    } else if (state && state.boot === 'installed' && state.bootFailed === '1') {
        bootMessage = 'Startup failed this boot. See /run/lg-dts-webos26/boot.log.';
    }
    setText(startupDetail, bootMessage);
    setText(boot, removable ? 'Remove boot hook' : 'Install boot hook');
    setText(kernel, state ? `Kernel ${state.kernel}` : '');

    const locked = !state || changing || state.busy;
    activate.setAttribute('aria-disabled', String(locked || runtimeState !== 'inactive'));
    deactivate.setAttribute('aria-disabled', String(locked || !['active', 'incomplete'].includes(runtimeState)));
    boot.setAttribute('aria-disabled', String(locked || (!removable &&
        (!state.startup || state.boot !== 'absent' || ['unsupported', 'incomplete'].includes(runtimeState)))));
}

async function readStatus() {
    const output = await call('status');
    const values = Object.fromEntries(output.trim().split('\n').map(line => line.split('=')));
    if (!Object.hasOwn(runtimeLabels, values.runtime) || !Object.hasOwn(startupLabels, values.boot) ||
        !values.kernel || ![values.busy, values.startup, values.bootFailed].every(value => ['0', '1'].includes(value))) {
        throw new Error('The DTS controller returned an invalid status.');
    }
    return {...values, busy: values.busy === '1', startup: values.startup === '1'};
}

function notify(message, error = false) {
    feedback.dataset.error = String(error);
    setText(feedback, message);
}

const messages = {
    activate: ['Activating…', 'DTS passthrough is active.'],
    deactivate: ['Deactivating…', 'DTS passthrough is inactive. Switch inputs if DTS is still playing.'],
    'install-boot': ['Installing boot hook…', 'Boot hook installed.'],
    'remove-boot': ['Removing boot hook…', 'Boot hook removed.'],
};
let connectionError = false;

async function update(action) {
    if (pending) return;
    pending = true;
    changing = Boolean(action);
    if (action) {
        notify(messages[action][0]);
        render();
        try {
            await call(action);
            notify(messages[action][1]);
        } catch (error) {
            notify(error.message, true);
        }
    }
    try {
        state = await readStatus();
        if (!action && connectionError) notify('');
        connectionError = false;
    } catch (error) {
        state = null;
        connectionError = true;
        notify(error.message, true);
    } finally {
        changing = false;
        pending = false;
        render();
        if (state && !focused) {
            focused = true;
            (buttons.find(button => button.getAttribute('aria-disabled') === 'false') || activate).focus();
        }
        const click = queuedClick;
        queuedClick = null;
        if (click) click();
    }
}

function bind(button, action) {
    button.addEventListener('click', () => {
        if (button.getAttribute('aria-disabled') === 'true') return;
        const requested = action();
        if (!pending) {
            update(requested);
        } else {
            queuedClick = () => {
                if (button.getAttribute('aria-disabled') === 'false' && action() === requested) update(requested);
            };
        }
    });
}

bind(activate, () => 'activate');
bind(deactivate, () => 'deactivate');
bind(boot, () => state.boot === 'absent' ? 'install-boot' : 'remove-boot');

document.addEventListener('keydown', (event) => {
    const step = {ArrowLeft: -1, ArrowUp: -1, ArrowRight: 1, ArrowDown: 1}[event.key];
    if (!step) return;
    event.preventDefault();
    const index = buttons.indexOf(document.activeElement);
    const next = index < 0 ? 0 : Math.max(0, Math.min(index + step, buttons.length - 1));
    buttons[next].focus();
});
document.addEventListener('visibilitychange', () => {
    if (!document.hidden) update();
});
update();
setInterval(() => {
    if (!document.hidden) update();
}, 5000);
