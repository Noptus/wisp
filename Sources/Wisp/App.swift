import SwiftUI
import AppKit
import FluidAudio
import AVFoundation
import ServiceManagement

@MainActor final class App: NSObject, NSApplicationDelegate, ObservableObject, NSMenuDelegate {
    let engine=Engine(),keys=Hotkeys(),prefs=UserDefaults.standard
    private var item:NSStatusItem!
    var window:NSWindow?
    private var mic:Microphone?
    private var worker:Task<Void,Never>?
    private var preload:Task<Void,Never>?
    private var timeout:Timer?
    private var pressure:DispatchSourceMemoryPressure?
    private var session=0
    private var lastSpeech=now()
    private var lastMic=now()
    private var level=0.0, lastHUD=0.0
    private var messageUntil=0.0
    private var previous:NSRunningApplication?
    private var sleepTime=0.0
    private var wakeSession=false
    private var pressed=false
    private var suppressFinal=false
    private var inputID=""
    private var stream:StreamingEouAsrManager?
    private var accurate:AsrManager?
    @Published var live=false
    @Published var continuous=false
    @Published var practice=false
    @Published var model="Checking speech models…"
    @Published var progress=0.0
    @Published var state="Paused"
    @Published var detail=""
    @Published var heard=""
    @Published var timing=""
    @Published var hotkeysReady=true
    @Published var permission=false
    @Published var microphone=false
    @Published var screen=false
    @Published var devices=[AVCaptureDevice]()
    @Published var ready=false
    @Published var busy=false
    @Published var launchAtLogin=SMAppService.mainApp.status == .enabled
    @Published var tab=0
    @Published var aliases=[String:String]()
    @Published var practiceStep=0
    @Published var phrase=""
    @Published var command=""
    @Published var settingsError=""
    var started=now()
    func applicationDidFinishLaunching(_ notification:Notification) {
        prefs.register(defaults:["speed":440.0,"scroll":300.0,"ramp":0.36,"silence":320.0,"timeout":180.0,"transcript":true,"tdt":true])
        aliases=prefs.dictionary(forKey:"aliases") as? [String:String] ?? [:]
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.menu=NSMenu();item.menu?.delegate=self
        icon()
        keys.press={ [weak self] id,down in
            guard let self else {return}
            switch id {
            case 0:if down {self.halt()}
            case 1:
                if down && !self.pressed {self.pressed=true;self.begin(false)}
                else if !down {self.pressed=false;if !self.continuous {self.release()}}
            case 2:if down {self.toggleSession()}
            default:break
            }
        }
        keys.takeover={ [weak self] in
            guard let self else {return}
            if self.live || self.engine.automation || self.worker != nil {self.halt()}
        }
        engine.notify={ [weak self] s,d in self?.show(s,d) }
        engine.pause={ [weak self] in self?.halt() }
        engine.report={ [weak self] elapsed in
            self?.timing=String(format:"Dispatch %.1f ms",elapsed)
            if let self, self.state=="Acting" {self.show(self.live ? "Listening":"Ready","")}
        }
        engine.saveAlias={ [weak self] k,v in self?.add(k,v) }
        register();diagnose()
        previous=NSWorkspace.shared.frontmostApplication
        let wc=NSWorkspace.shared.notificationCenter
        wc.addObserver(self,selector:#selector(changed),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        wc.addObserver(self,selector:#selector(sleeping),name:NSWorkspace.willSleepNotification,object:nil)
        wc.addObserver(self,selector:#selector(waking),name:NSWorkspace.didWakeNotification,object:nil)
        wc.addObserver(self,selector:#selector(locked),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        for event in [AVCaptureDevice.wasDisconnectedNotification,AVCaptureDevice.wasConnectedNotification,AVCaptureSession.runtimeErrorNotification] {
            NotificationCenter.default.addObserver(self,selector:#selector(audioChanged),name:event,object:nil)
        }
        pressure=DispatchSource.makeMemoryPressureSource(eventMask:[.warning,.critical],queue:.main)
        pressure?.setEventHandler { [weak self] in
            guard let self else {return}
            self.engine.ground.cancel()
            if !self.live && self.worker==nil {self.unload()}
        }
        pressure?.resume()
        load()
        if !prefs.bool(forKey:"introduced") || args.contains("--settings") {
            settings();prefs.set(true,forKey:"introduced")
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {settings();return true}
    func applicationWillTerminate(_ notification:Notification) {halt();engine.ground.cancel()}
    @objc func changed() {
        let next=NSWorkspace.shared.frontmostApplication
        engine.changedApp(previous)
        if next?.processIdentifier != getpid() {previous=next}
    }
    @objc func locked() {wakeSession=false;halt()}
    @objc func sleeping() {wakeSession=live && continuous;sleepTime=now();halt()}
    @objc func waking() {
        let resume=wakeSession
        wakeSession=false
        let version=session
        Task {
            try? await Task.sleep(nanoseconds:1_500_000_000)
            guard version==session else {return}
            diagnose()
            if !ready {load()}
            if resume && now()-sleepTime < prefs.double(forKey:"timeout") && !devices.isEmpty {begin(true)}
        }
    }
    @objc nonisolated func audioChanged(_ note:Notification) {
        let name=note.name
        DispatchQueue.main.async { [weak self] in
            guard let self else {return}
            self.devices=Microphone.inputs
            guard self.live else {return}
            if !self.devices.contains(where:{$0.uniqueID==self.inputID}) || name==AVCaptureSession.runtimeErrorNotification {
                self.halt(); self.show("Mic unavailable","Reconnect and start a new session")
            }
        }
    }
    func register() {hotkeysReady=keys.install(prefs.integer(forKey:"hotkey"))}
    func diagnose() {
        permission=AXIsProcessTrusted();microphone=AVCaptureDevice.authorizationStatus(for:.audio) == .authorized
        screen=CGPreflightScreenCaptureAccess()
        devices=Microphone.inputs
        keys.watch()
    }
    func requestMic() {
        if AVCaptureDevice.authorizationStatus(for:.audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for:.audio) { _ in DispatchQueue.main.async {self.diagnose()} }
        } else {privacy("Microphone")}
    }
    func privacy(_ kind:String) {
        if kind=="Accessibility" && !permission {
            let options=["AXTrustedCheckOptionPrompt":true] as CFDictionary
            _=AXIsProcessTrustedWithOptions(options)
        } else if kind=="ScreenCapture" && !screen {_=CGRequestScreenCaptureAccess()}
        if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_"+kind) {NSWorkspace.shared.open(url)}
    }
    func load(download:Bool=false) {
        guard !busy,!live else {return}
        let useTDT=prefs.bool(forKey:"tdt")
        ready=false; busy=true;progress=0;model=download ? "Downloading and verifying…":"Verifying local files…"
        stream=nil;accurate=nil
        preload=Task {
            do {
                for (i,key) in (useTDT ? ["Model","TDT"]:["Model"]).enumerated() {
                    try await Models.check(key,download:download) { fraction in
                        DispatchQueue.main.async {self.progress=(Double(i)+fraction)/(useTDT ? 2:1)}
                    }
                }
                model="Warming local speech…"
                let asr=try await Models.warm()
                if useTDT {accurate=try await Models.tdt()}
                stream=asr
                ready=true
                model=useTDT ? "Realtime + TDT ready":"Realtime ready"
                if args.contains("--diagnostics") {print("ready ms",(now()-started)*1000,"AX",permission,"mic",microphone,"screen",screen,"hotkeys",hotkeysReady);fflush(stdout)}
            } catch {model=error.localizedDescription}
            busy=false
        }
    }
    func unload() {
        if live || busy {return}
        ready=false;stream=nil;accurate=nil;model="Unloaded · choose Load to warm speech"
    }
    func icon() {
        item.button?.image=NSImage(systemSymbolName:live ? "waveform.circle.fill":"waveform.circle",accessibilityDescription:"WhisperMouse")
        item.button?.contentTintColor=live ? .systemGreen:nil
        item.button?.toolTip="WhisperMouse • "+(live ? "Listening":model)
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func add(_ text:String,_ selector:Selector?) {
            let entry=menu.addItem(withTitle:text,action:selector,keyEquivalent:"")
            entry.target=self
        }
        add(live ? "● Listening":"Hold "+Hotkeys.choices[prefs.integer(forKey:"hotkey")]+" to talk",nil)
        add(live ? "Pause listening    ⌃⌥C":"Start conversation    ⌃⌥C",#selector(toggleSession))
        add("Emergency stop    ⌃⌥Esc",#selector(halt))
        menu.addItem(.separator())
        if !ready {add(model,nil)}
        if prefs.bool(forKey:"monitor") {add(timing,nil)}
        add("Settings…",#selector(settings));add("Quit WhisperMouse",#selector(quit))
    }
    @objc func quit() {NSApp.terminate(nil)}
    @objc func settings() {
        diagnose()
        if window==nil {
            let w=NSWindow(contentRect:NSRect(x:0,y:0,width:580,height:558),styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
            w.title="WhisperMouse";w.contentView=NSHostingView(rootView:Settings(app:self));w.isReleasedWhenClosed=false
            w.center();window=w
        }
        NSApp.activate(ignoringOtherApps:true);window?.makeKeyAndOrderFront(nil)
    }
    func show(_ title:String,_ message:String) {
        state=title;detail=message;messageUntil=now()+2.3
        refreshHUD()
    }
    func refreshHUD() {
        lastHUD=now()
        engine.overlay.status(state,detail,live:live,level:level)
    }
    func add(_ k:String,_ value:String) {
        let key=Parser.clean(k)
        guard !key.isEmpty,key.count<=60,Parser.interrupt(key)==nil,key != "confirm action",!Parser.plan(Parser.clean(value)).isEmpty else {return}
        aliases[key]=value;prefs.set(aliases,forKey:"aliases")
    }
    func remove(_ k:String) {aliases.removeValue(forKey:k);prefs.set(aliases,forKey:"aliases")}
    @objc func toggleSession() {
        if live {halt()} else {begin(true)}
    }
    func begin(_ conversation:Bool) {
        guard hotkeysReady else {show("Shortcut conflict","Check settings");return}
        if live {halt()}
        guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized else {settings();requestMic();return}
        guard let stream,ready else {if !busy {load()};show("Preparing speech","Try again when ready");return}
        if !practice && !AXIsProcessTrusted() {settings();show("Enable Accessibility","Or try practice mode");return}
        if !practice && NSApp.isActive {window?.orderOut(nil);NSApp.hide(nil)}
        engine.motor.speed=prefs.double(forKey:"speed")
        engine.motor.scrollSpeed=prefs.double(forKey:"scroll")
        engine.motor.ramp=prefs.double(forKey:"ramp")
        session+=1
        let version=session, prior=worker,finalizer=accurate
        prior?.cancel()
        let input=Microphone(),uid=prefs.string(forKey:"device") ?? ""
        inputID=uid.isEmpty ? AVCaptureDevice.default(for:.audio)?.uniqueID ?? "":uid
        mic=input;live=true;continuous=conversation;heard="";suppressFinal=false
        lastSpeech=now();lastMic=now();level=0
        icon();show("Starting microphone",conversation ? "Conversation":"Hold to talk")
        let silence=Int(prefs.double(forKey:"silence"))
        input.start(uid)
        worker=Task.detached(priority:.userInitiated) { [weak self] in
            await prior?.value
            if Task.isCancelled {return}
            await stream.reset()
            let decoder=StreamDecoder(stream,continuous:conversation,ms:silence)
            decoder.finalizer=finalizer
            do {
                var lastMeter=0.0, previous=""
                for try await pcm in input.frames {
                    try Task.checkCancellation()
                    let final=try await decoder.feed(pcm)
                    if decoder.text != previous || now()-lastMeter>0.08 || final != nil {
                        lastMeter=now();previous=decoder.text
                        await self?.receive(version,decoder.text,Double(decoder.level),final)
                    }
                }
                try Task.checkCancellation()
                let result = conversation ? "":try await decoder.finalize()
                await self?.finished(version,result,nil)
            } catch {
                if !Task.isCancelled {await self?.finished(version,"",error.localizedDescription)}
            }
        }
        timeout?.invalidate()
        timeout=Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
            Task { @MainActor in
                guard let self,self.live else {return}
                if now()-self.lastSpeech>self.prefs.double(forKey:"timeout") || now()-self.lastMic>6 {
                    self.halt();self.show("Paused","Session timed out")
                }
            }
        }
    }
    func receive(_ version:Int,_ partial:String,_ amplitude:Double,_ final:String?) {
        guard version==session else {return}
        lastMic=now();level=amplitude
        if let final {
            if !final.isEmpty && !suppressFinal {route(final)}
            suppressFinal=false
        } else if !partial.isEmpty && heard != partial {
            heard=partial;lastSpeech=now()
            if !practice,let signal=Parser.interrupt(Parser.clean(partial)) {
                suppressFinal=true
                if signal == .pause {halt();return}
                engine.accept("stop",aliases:[:])
            } else if !practice {engine.partial(partial)}
        }
        if state=="Starting microphone" || (now()>messageUntil && engine.pending==nil) {state=practice ? "Practice":"Listening";detail=""}
        if !partial.isEmpty && prefs.bool(forKey:"transcript") && engine.pending==nil {detail=partial}
        if live && now()-lastHUD>0.075 {refreshHUD()}
    }
    func route(_ raw:String) {
        heard=raw;lastSpeech=now()
        if practice {
            let command=Parser.parse(raw,aliases:aliases)
            let steps:[[Action]]=[[.show(.grid)],[.number(6,.single)],[.stop]]
            if practiceStep<steps.count && command==steps[practiceStep] {practiceStep+=1}
            show(command.isEmpty ? "Try again":"Practice",prefs.bool(forKey:"transcript") ? raw:"Recognized")
            return
        }
        show("Acting",prefs.bool(forKey:"transcript") ? raw:"")
        engine.accept(raw,aliases:aliases)
    }
    func finished(_ version:Int,_ final:String,_ failure:String?) {
        guard version==session else {return}
        mic?.stop();mic=nil;worker=nil;timeout?.invalidate();live=false;icon()
        if let failure {engine.cancel();show("Paused",failure)}
        else if !final.isEmpty && !suppressFinal {route(final)}
        else {show("Ready",suppressFinal ? "Stopped":"No speech detected")}
    }
    func release() {
        guard live else {return}
        mic?.stop();timeout?.invalidate()
        show("Finishing","")
    }
    @objc func halt() {
        engine.forget()
        session+=1;worker?.cancel()
        if let ending=worker {
            let v=session
            Task {await ending.value;if v==session {worker=nil}}
        }
        mic?.stop();mic=nil;timeout?.invalidate()
        live=false;continuous=false;pressed=false;heard="";level=0
        icon();show("Paused","")
    }
}
