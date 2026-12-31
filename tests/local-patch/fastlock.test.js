'use strict';
const fs = require('fs');
const vm = require('vm');
const assert = require('assert/strict');
const js = fs.readFileSync(0, 'utf8');

function newEngine({ failing = false, pulse = false } = {}) {
    let calls = 0, pulseCalls = 0, now = 10000;
    let mgr = { isUILocked: false, isUIUnlocking: false, isLockScreenVisible: false };
    let csMgr = { isPresented: false, isCoverSheetPresented: false };
    let userAuth = { isAuthenticated: false };
    let env = { isInScreenOffMode: false };
    const c = { mgr, csMgr, userAuth, env, coord:null, cover:null,
        bio: { isMatchingEnabled:false, biometricLockoutState:0 },
        cfgPulse:pulse, retryGapMs:300,
        invIntent3: {invoke() {
            ++calls;
            if (failing) return;
            mgr.isUILocked = false;
            csMgr.isPresented = csMgr.isCoverSheetPresented = false;
        }},
        invUnlock:null, invCoverDismiss:null, invIntent2:null, invUnlockEmpty:null, invMesa:null,
        invRetryOff:{invoke(){++pulseCalls}}, invRetryOn:{invoke(){++pulseCalls}},
        Date:{now(){return now}} };
    vm.createContext(c); vm.runInContext(js, c);
    return {mgr, csMgr, userAuth, env,
        tick(ms=500){now += ms; return vm.runInContext('flxTick()',c)},
        calls(){return calls}, pulseCalls(){return pulseCalls} };
}

function sleepLocked(e, authed=false) {
    e.mgr.isUILocked = true;
    e.csMgr.isPresented = true;
    e.env.isInScreenOffMode = true;
    e.userAuth.isAuthenticated = authed;
    assert.equal(e.tick(), 'screen-off');
    e.env.isInScreenOffMode = false;
}

// Notification Centre when already unlocked, even if its presentation says locked.
const fresh = newEngine({pulse:true});
fresh.csMgr.isPresented = true;
fresh.mgr.isUILocked = true;
fresh.userAuth.isAuthenticated = true;
for(let i=0;i<5;i++) assert.equal(fresh.tick(), 'unlocked');
fresh.userAuth.isAuthenticated = false;
assert.equal(fresh.tick(), 'unlocked');
fresh.userAuth.isAuthenticated = true;
assert.equal(fresh.tick(), 'unlocked');
assert.equal(fresh.calls(), 0);
assert.equal(fresh.pulseCalls(), 0);

// Actual screen-off, wake, authenticated dismissal, then Notification Centre.
const a = newEngine();
sleepLocked(a);
assert.equal(a.tick(), 'waiting-auth');
a.mgr.isUILocked = false;
a.userAuth.isAuthenticated = true;
assert.equal(a.tick(), 'authed-dismiss');
assert.equal(a.calls(), 1);
a.csMgr.isPresented = true;
a.mgr.isUILocked = true;
for(let i=0;i<5;i++) assert.equal(a.tick(), 'unlocked');
assert.equal(a.calls(), 1);
sleepLocked(a);
assert.equal(a.tick(), 'waiting-auth');
a.userAuth.isAuthenticated = true;
assert.equal(a.tick(), 'authed-dismiss');
assert.equal(a.calls(), 2);

// An authenticated wake without a newly observed unauthenticated state never dismisses.
const stale = newEngine();
sleepLocked(stale, true);
assert.equal(stale.tick(), 'no-fresh-auth');
assert.equal(stale.calls(), 0);

// Fast authentication can happen before the first awake tick if the device was
// unauthenticated during the actual screen-off interval.
const fast = newEngine();
sleepLocked(fast);
fast.userAuth.isAuthenticated = true;
assert.equal(fast.tick(), 'authed-dismiss');
assert.equal(fast.calls(), 1);

// Failed dismissals must never repeat during the same wake cycle.
const b = newEngine({failing:true});
sleepLocked(b);
b.userAuth.isAuthenticated = true;
assert.equal(b.tick(), 'authed-dismiss');
for(let i=0;i<5;i++) assert.equal(b.tick(), 'unlocked');
assert.equal(b.calls(), 1);

// Manual unlock consumes the cycle, even if opening Notification Centre later
// makes the lock flag true.
const m = newEngine();
sleepLocked(m);
assert.equal(m.tick(), 'waiting-auth');
m.userAuth.isAuthenticated = true;
m.mgr.isUIUnlocking = true;
assert.equal(m.tick(), 'already-unlocking');
m.mgr.isUIUnlocking = false;
m.mgr.isUILocked = true;
m.csMgr.isPresented = true;
assert.equal(m.tick(), 'unlocked');
assert.equal(m.calls(), 0);

// Manual dismissal observed without the unlocking flag also clears stale state.
const leave = newEngine();
sleepLocked(leave);
assert.equal(leave.tick(), 'waiting-auth');
leave.mgr.isUILocked = false;
leave.csMgr.isPresented = false;
assert.equal(leave.tick(), 'unlocked');
leave.mgr.isUILocked = true;
leave.csMgr.isPresented = true;
leave.userAuth.isAuthenticated = true;
assert.equal(leave.tick(), 'unlocked');
assert.equal(leave.calls(), 0);

// No dismissal from an expired wake window.
const late = newEngine();
sleepLocked(late);
assert.equal(late.tick(), 'waiting-auth');
late.userAuth.isAuthenticated = true;
assert.equal(late.tick(8500), 'unlocked');
assert.equal(late.calls(), 0);

// Unknown device state fails closed.
const u = newEngine();
u.mgr.isUILocked = undefined;
u.csMgr.isPresented = true;
u.userAuth.isAuthenticated = true;
assert.equal(u.tick(), 'unknown-lock-state');
assert.equal(u.calls(), 0);
const screen = newEngine();
screen.env.isInScreenOffMode = undefined;
screen.mgr.isUILocked = true;
screen.csMgr.isPresented = true;
screen.userAuth.isAuthenticated = true;
assert.equal(screen.tick(), 'unknown-screen-state');
assert.equal(screen.calls(), 0);
console.log('FastLock: ten regression scenarios passed.');
