// Runs the shipped polkit rules against a mocked polkit object.
// Usage: node polkit-rule-test.js <path to 20-gnome-setup.rules>

'use strict';

const fs = require('fs');
const vm = require('vm');
const assert = require('assert');

const rulePath = process.argv[2];
if (!rulePath) {
    console.error('usage: polkit-rule-test.js <rules file>');
    process.exit(2);
}

const DONE = '/var/lib/ccbdos/firstboot-done';
const PENDING = '/var/lib/ccbdos/recovery-keys-pending';
const SESSION = 'gnome-initial-setup';

// Asks every rule in order, like polkitd: the first one that answers wins. `files` lists the markers that exist.
function check(files, action, subject) {
    const rules = [];
    const polkit = {
        Result: { YES: 'YES' },
        addRule(fn) { rules.push(fn); },
        spawn(argv) {
            const args = Array.from(argv);
            assert.strictEqual(args[0], '/usr/bin/test');
            const exists = files.includes(args[args.length - 1]);
            if (exists !== (args[1] !== '!'))
                throw new Error('exit status 1');
            return '';
        },
    };
    vm.runInNewContext(fs.readFileSync(rulePath, 'utf8'), { polkit });
    for (const rule of rules) {
        const result = rule(action, subject);
        if (result !== undefined)
            return result;
    }
    return undefined;
}

function act(id, details = {}) {
    return { id, lookup: (key) => details[key] };
}

function start(unit, verb = 'start') {
    return act('org.freedesktop.systemd1.manage-units', { unit, verb });
}

// The session account is a member of its own group: a rule on the group would apply to the workstation
function subject({ user = SESSION, active = true, local = true } = {}) {
    return { user, active, local, isInGroup: (group) => group === user };
}

const CREATE_HOME = act('org.freedesktop.home1.create-home');
const SHOW = start('ccbdos-recovery-keys-show.service');
const CONFIRM = start('ccbdos-recovery-keys-confirm.service');
const FIRSTBOOT_DONE = start('ccbdos-firstboot-done.service');

const cases = [
    // [name, markers, action, subject, expected]
    ['first boot: account creation', [], CREATE_HOME, subject(), 'YES'],
    ['first boot: end of the wizard', [], FIRSTBOOT_DONE, subject(), 'YES'],
    ['account created: no other account', [DONE], CREATE_HOME, subject(), undefined],
    ['account created: end of the wizard refused', [DONE], FIRSTBOOT_DONE, subject(), undefined],
    ['another user cannot create an account', [], CREATE_HOME, subject({ user: 'alice' }), undefined],

    ['after a reset: keys shown', [PENDING], SHOW, subject(), 'YES'],
    ['after a reset: keys confirmed', [PENDING], CONFIRM, subject(), 'YES'],
    ['keys confirmed: not shown again', [], SHOW, subject(), undefined],
    ['keys confirmed: no second confirmation', [], CONFIRM, subject(), undefined],
    ['after a reset: another user gets no keys', [PENDING], SHOW, subject({ user: 'alice' }), undefined],
    ['after a reset: inactive session', [PENDING], SHOW, subject({ active: false }), undefined],
    ['after a reset: remote session', [PENDING], SHOW, subject({ local: false }), undefined],
    ['after a reset: start only', [PENDING], start('ccbdos-recovery-keys-show.service', 'stop'), subject(), undefined],
    ['after a reset: no other unit', [PENDING], start('sshd.service'), subject(), undefined],

    // The rights to install a system are on the USB drive only
    ['no installation', [], act('io.systemd.sysinstall.Run'), subject(), undefined],
    ['no disk list', [], act('io.systemd.sysinstall.ListCandidateDevices'), subject(), undefined],
    ['no key enrollment', [PENDING], act('io.systemd.cryptenroll.enroll'), subject(), undefined],
    ['no installer unit', [PENDING], start('ccbdos-recovery-keys@dev-sda.service'), subject(), undefined],
];

let failed = 0;
for (const [name, files, action, who, expected] of cases) {
    try {
        assert.strictEqual(check(files, action, who), expected);
        console.log(`ok - ${name}`);
    } catch (err) {
        failed++;
        console.log(`not ok - ${name}: ${err.message}`);
    }
}

if (failed) {
    console.log(`${failed} test(s) failed`);
    process.exit(1);
}
