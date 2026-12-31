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
        tick(){now += 500; return vm.runInContext('flxTick()',c)},
        calls(){return calls}, pulseCalls(){return pulseCalls} };
}

// A presented cover sheet when already unlocked is Notification Centre.
const fresh = newEngine({pulse:true});
fresh.csMgr.isPresented = true;
fresh.userAuth.isAuthenticated = true;
assert.equal(fresh.tick(), 'unlocked');
assert.equal(fresh.calls(), 0);
fresh.userAuth.isAuthenticated = false;
assert.equal(fresh.tick(), 'unlocked');
assert.equal(fresh.pulseCalls(), 0);

// A real lock, screen off -> awake -> Face ID -> dismissal.
const a = newEngine();
a.mgr.isUILocked = true;
a.csMgr.isPresented = true;
a.env.isInScreenOffMode = true;
assert.equal(a.tick(), 'screen-off');
assert.equal(a.calls(), 0);
a.env.isInScreenOffMode = false;
assert.equal(a.tick(), 'waiting-auth');
assert.equal(a.calls(), 0);
a.mgr.isUILocked = false; // authenticated while sheet is still presented
a.userAuth.isAuthenticated = true;
assert.equal(a.tick(), 'authed-dismiss');
assert.equal(a.calls(), 1);
a.csMgr.isPresented = true;
for(let i=0;i<5;i++) assert.equal(a.tick(), 'unlocked');
assert.equal(a.calls(), 1);
a.mgr.isUILocked = true;
a.userAuth.isAuthenticated = false;
assert.equal(a.tick(), 'waiting-auth');
a.userAuth.isAuthenticated = true;
assert.equal(a.tick(), 'authed-dismiss');
assert.equal(a.calls(), 2);

// If dismissal fails, the same observed lock must not repeatedly dismiss.
const b = newEngine({failing:true});
b.mgr.isUILocked = true;
b.csMgr.isPresented = true;
b.userAuth.isAuthenticated = true;
assert.equal(b.tick(), 'authed-dismiss');
for(let i=0;i<5;i++) assert.equal(b.tick(), 'unlocked');
assert.equal(b.calls(), 1);

// A manual unlock in progress consumes the cycle, preventing competition.
const m = newEngine();
m.mgr.isUILocked = true;
assert.equal(m.tick(), 'waiting-auth');
m.userAuth.isAuthenticated = true;
m.mgr.isUIUnlocking = true;
assert.equal(m.tick(), 'already-unlocking');
m.mgr.isUIUnlocking = false;
m.mgr.isUILocked = false;
m.csMgr.isPresented = true;
assert.equal(m.tick(), 'unlocked');
assert.equal(m.calls(), 0);

// Unknown lock status fails closed.
const u = newEngine();
u.mgr.isUILocked = undefined;
u.csMgr.isPresented = true;
u.userAuth.isAuthenticated = true;
assert.equal(u.tick(), 'unknown-lock-state');
assert.equal(u.calls(), 0);
console.log('FastLock: six regression scenarios passed.');
