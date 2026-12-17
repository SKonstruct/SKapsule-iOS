// SKapsule self-contained JIT script for StikDebug (iOS 26 / Trusted Execution
// Monitor devices). Derived from AngelAuraMC's UniversalJIT26.js, with the
// legacy brk #0x69 handler inlined so no app-side brk "syscalls" are needed.
//
// The AngelAuraMC libjvm's MirrorMappedCodeCache reserves its code cache by
// calling BreakGetJITMapping(size), which executes `brk #0x69` with the size in
// x0. On a TXM device the app itself cannot create executable pages, so an
// attached debugger (StikDebug) running this script services that trap: it asks
// StikDebug to allocate an RX region and writes the address back into x0. After
// the first mapping is created the whole reserved code cache is mirror-mapped,
// so we detach immediately afterwards to let HotSpot's SIGSEGV-based mechanisms
// (implicit null checks, safepoints) run natively at full speed.
// Only brk #0x69 is serviced: the app never sends scripts (brk #0x68) or x16 commands (brk #0xf00d), and handling them would run
// memory from the game process through eval() in the debugger's context.
const legacyCommands = {
    [0x69]: JIT26HandleBrk0x69
};

// Detach right after servicing the first JIT mapping request. HotSpot only asks
// for the mirror-mapped code cache once at startup; staying attached would route
// every later SIGSEGV through the gdb-remote loop and make the game unplayable.
let detachAfterFirstBr = true;

// Log levels
//const LOG_NONE = 0;
const LOG_INFO = 1;
const LOG_VERBOSE = 2;
let logLevel = LOG_INFO;
function log_verbose(msg) {
    if (logLevel >= LOG_VERBOSE) {
        log(msg);
    }
}

// To avoid having to re-parse these in each function, we save some registers here
let tid, x0, x1, x16, pc;
let detached = false;
let pid = get_pid();
let attachResponse = send_command(`vAttach;${pid.toString(16)}`);

log(`pid = ${pid}`);
log(`attach_response = ${attachResponse}`);

let totalBreakpoints = 0;
while (!detached) {
    totalBreakpoints++;
    log(`Handling signal ${totalBreakpoints}`);

    let brkResponse = send_command(`c`);
    log_verbose(`brkResponse = ${brkResponse}`);

    // extract tid, pc, x16
    let tmpMatch = /T[0-9a-f]+thread:(?<tid>[0-9a-f]+);/.exec(brkResponse);
    tid = tmpMatch ? tmpMatch.groups['tid'] : null;
    tmpMatch = /20:(?<reg>[0-9a-f]{16});/.exec(brkResponse);
    pc = tmpMatch ? tmpMatch.groups['reg'] : null;
    tmpMatch = /10:(?<reg>[0-9a-f]{16});/.exec(brkResponse);
    x16 = tmpMatch ? tmpMatch.groups['reg'] : null;
    if (!tid || !pc || !x16) {
        log(`Failed to extract registers: tid=${tid}, pc=${pc}, x16=${x16}`);
        continue;
    }
    pc = littleEndianHexStringToNumber(pc);
    x16 = littleEndianHexStringToNumber(x16);

    let instructionResponse = send_command(`m${pc.toString(16)},4`);
    log(`instruction at pc: ${instructionResponse}`);
    // A debugserver error ("E08") is not an instruction: treat the read as a non-brk so the signal is forwarded.
    let instrU32 = /^[0-9a-fA-F]{8}$/.test(instructionResponse) ? littleEndianHexToU32(instructionResponse) : 0;

    // check if this is a brk
    if ((instrU32 & 0xFFE0001F)>>>0 != 0xD4200000) {
        log(`Skipping: instruction was not a brk (was 0x${instrU32.toString(16)})`);
        let signum = /^T(?<sig>[a-z0-9;]{2})/.exec(brkResponse);
        signum = signum ? signum.groups['sig'] : null;
        if (!signum) {
            log(`Failed to extract signal number: ${signum}`);
            continue;
        }
        log(`Continuing with signal 0x${signum}`);
        send_command(`vCont;S${signum}:${tid}`);
        continue;
    }

    let brkImmediate = extractBrkImmediate(instrU32);
    log(`BRK immediate: 0x${brkImmediate.toString(16)} (${brkImmediate})`);
    if (legacyCommands[brkImmediate] != undefined) {
        // when we find a valid brk immediate command, parse x0 and x1
        tmpMatch = /00:(?<reg>[0-9a-f]{16});/.exec(brkResponse);
        x0 = tmpMatch ? tmpMatch.groups['reg'] : null;
        tmpMatch = /01:(?<reg>[0-9a-f]{16});/.exec(brkResponse);
        x1 = tmpMatch ? tmpMatch.groups['reg'] : null;
        if (!x0 || !x1) {
            log(`Failed to extract registers: x0=${x0}, x1=${x1}`);
            continue;
        }
        x0 = littleEndianHexStringToNumber(x0);
        x1 = littleEndianHexStringToNumber(x1);

        // jump over brk
        let pcPlus4 = numberToLittleEndianHexString(pc + 4n);
        let pcPlus4Response = send_command(`P20=${pcPlus4};thread:${tid};`);
        log(`pcPlus4Response = ${pcPlus4Response}`);

        // dispatch brk-immediate command
        const command = legacyCommands[brkImmediate];
        command(brkResponse);
    } else {
        log(`Skipping breakpoint: brk immediate 0x${brkImmediate.toString(16)} was not handled by this script.`);
        continue;
    }
}

function JIT26Detach() {
    let detachResponse = send_command(`D`);
    log_verbose(`detachResponse = ${detachResponse}`);
    detached = true;
}

// brk 0x69 — libjvm's BreakGetJITMapping(size): size arrives in x0. Allocate an
// RX region of that size and return its address in x0, then detach.
function JIT26HandleBrk0x69(brkResponse) {
    x1 = x0;
    x0 = 0n;
    JIT26PrepareRegion(brkResponse);
    if (detachAfterFirstBr) {
        JIT26Detach();
    }
}

function JIT26PrepareRegion(brkResponse) {
    if (x0 == 0n && x1 == 0n) {
        return;
    }

    let jitPageAddress = x0;
    if (x0 == 0n) {
        let requestRXResponse = send_command(`_M${x1.toString(16)},rx`);
        log_verbose(`requestRXResponse = ${requestRXResponse}`);

        // "E03" is valid hex but is debugserver's error reply, not an address.
        if (!requestRXResponse || !/^[0-9a-fA-F]+$/.test(requestRXResponse) || /^E[0-9a-fA-F]{2}$/.test(requestRXResponse)) {
            log(`Failed to allocate RX memory: ${requestRXResponse}`);
            return;
        }

        jitPageAddress = BigInt(`0x${requestRXResponse}`);
        log(`Allocated JIT page at address: 0x${jitPageAddress.toString(16)}`);
    }

    let prepareJITPageResponse = prepare_memory_region(jitPageAddress, x1);
    log(`prepareJITPageResponse = ${prepareJITPageResponse}`);
    if (prepareJITPageResponse !== "OK") {
        // Handing libjvm an unblessed region would fault later; a null address makes it fail at once.
        log(`Could not bless the JIT region`);
        jitPageAddress = 0n;
    }

    let putX0Response = send_command(`P0=${numberToLittleEndianHexString(jitPageAddress)};thread:${tid};`);
    log(`putX0Response = ${putX0Response}`);
}

// utilities
function littleEndianHexStringToNumber(hexStr) {
    const bytes = [];
    for (let i = 0; i < hexStr.length; i += 2) {
        bytes.push(parseInt(hexStr.substr(i, 2), 16));
    }
    let num = 0n;
    for (let i = 7; i >= 0; i--) {
        num = (num << 8n) | BigInt(bytes[i]);
    }
    return num;
}

function numberToLittleEndianHexString(num) {
    const bytes = [];
    for (let i = 0; i < 8; i++) {
        bytes.push(Number(num & 0xFFn));
        num >>= 8n;
    }
    return bytes.map(b => b.toString(16).padStart(2, '0')).join('');
}

function littleEndianHexToU32(hexStr) {
    return parseInt(hexStr.match(/../g).reverse().join(''), 16);
}

function extractBrkImmediate(u32) {
    return (u32 >> 5) & 0xFFFF;
}

