"""Run an LLDB session for the simulator app just built by PomeCode."""
import json
import os
import plistlib
import platform
import select
import subprocess
import sys

import lldb

root, device, bundle, encoded_points = sys.argv[1:]
root = os.path.realpath(root)


def send(event, **fields):
    print(json.dumps(dict(event=event, **fields)), flush=True)


def simctl(*args):
    return subprocess.check_output(
        ["/usr/bin/xcrun", "simctl", *args], text=True
    ).strip()


def stopped_thread(process):
    for thread in process:
        if thread.GetStopReason() in (lldb.eStopReasonBreakpoint, lldb.eStopReasonPlanComplete,
                                      lldb.eStopReasonSignal, lldb.eStopReasonException):
            process.SetSelectedThread(thread)
            return thread
    return process.GetSelectedThread()


def inspect_frame(thread):
    frame = thread.GetFrameAtIndex(0)
    entry = frame.GetLineEntry()
    spec = entry.GetFileSpec()
    file = os.path.realpath(os.path.join(spec.GetDirectory() or "", spec.GetFilename() or ""))
    relative = os.path.relpath(file, root) if os.path.commonpath([root, file]) == root else None
    variables = []
    for item in frame.GetVariables(True, True, False, True):
        variables.append(dict(name=item.GetName(), type=item.GetTypeName(),
                              value=(item.GetSummary() or item.GetValue() or "")[:400]))
        if len(variables) == 100:
            break
    send("stopped", function=frame.GetFunctionName(), path=relative,
         line=entry.GetLine(), variables=variables)


def debug():
    app = simctl("get_app_container", device, bundle, "app")
    with open(os.path.join(app, "Info.plist"), "rb") as info:
        executable = os.path.join(app, plistlib.load(info)["CFBundleExecutable"])
    lldb.SBDebugger.Initialize()
    debugger = lldb.SBDebugger.Create()
    debugger.SetAsync(False)
    error = lldb.SBError()
    target = debugger.CreateTarget(executable, platform.machine() + "-apple-ios-simulator",
                                   "ios-simulator", True, error)
    if not target.IsValid():
        raise RuntimeError(error.GetCString() or "LLDB could not create a simulator target")
    for point in json.loads(encoded_points) or []:
        path = os.path.realpath(os.path.join(root, point["path"]))
        if os.path.commonpath([root, path]) != root:
            raise ValueError("Breakpoint is outside the project")
        target.BreakpointCreateByLocation(path, point["line"])
    pid = int(simctl("launch", "--wait-for-debugger", "--terminate-running-process",
                     device, bundle).rsplit(":", 1)[1])
    process = None
    attached = False
    try:
        error = lldb.SBError()
        process = target.AttachToProcessWithID(debugger.GetListener(), pid, error)
        if error.Fail():
            raise RuntimeError(error.GetCString())
        attached = True
        debugger.SetAsync(True)
        error = process.Continue()
        if error.Fail():
            raise RuntimeError(error.GetCString())
        send("running")
        previous_stop = -1
        while True:
            state = process.GetState()
            if state in (lldb.eStateExited, lldb.eStateDetached, lldb.eStateCrashed):
                send("ended", status=process.GetExitStatus())
                return
            if state == lldb.eStateStopped and process.GetStopID() != previous_stop:
                previous_stop = process.GetStopID()
                inspect_frame(stopped_thread(process))
            for read in (process.GetSTDOUT, process.GetSTDERR):
                message = read(4096)
                if message:
                    send("output", text=message)
            ready, _, _ = select.select([sys.stdin], [], [], .10)
            if not ready:
                continue
            command = sys.stdin.readline().strip()
            if not command or command == "stop":
                return
            if command == "pause" and state == lldb.eStateRunning:
                process.Stop()
            elif state == lldb.eStateStopped:
                thread = stopped_thread(process)
                if command == "continue":
                    process.Continue()
                elif command == "next":
                    thread.StepOver()
                elif command == "in":
                    thread.StepInto()
                elif command == "out":
                    thread.StepOut()
                else:
                    continue
                send("running")
    finally:
        if attached and process.GetState() not in (lldb.eStateExited, lldb.eStateDetached):
            process.Kill()
        elif not attached:
            subprocess.run(["/usr/bin/xcrun", "simctl", "terminate", device, bundle], check=False)
        lldb.SBDebugger.Destroy(debugger)
        lldb.SBDebugger.Terminate()


try:
    debug()
except (RuntimeError, subprocess.CalledProcessError) as failure:
    reason = str(failure)
    if "permission" in reason.lower() or "not permitted" in reason.lower():
        reason += " Authorize debugging for this developer account on the macOS desktop, then retry."
    print("LLDB: " + reason, file=sys.stderr, flush=True)
    sys.exit(1)
