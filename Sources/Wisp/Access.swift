import AppKit
import ApplicationServices

struct Target {
    var pid:pid_t
    var name:String
    var role:String
    var rect:CGRect
    var ref:AXUIElement? = nil
    var digest:Data? = nil
    var parent:Int? = nil
    var selected = false
    var actions = [String]()
    var visual:Bool {role=="OCR" || role=="Vision"}
    var field:Bool {["AXTextField","AXTextArea","AXComboBox","AXSearchField"].contains(role)}
    var label:String {Parser.clean(name)}
    var needsConfirmation:Bool {
        if visual || name.isEmpty {return true}
        let risk = ["send","pay","purchase","buy","delete","trash","remove","submit","confirm","post","transfer","place order","allow","grant","install","subscribe","book","checkout","save","share","accept","sign","security","reset","erase","publish","upload","authorize","order","download","join","connect","cancel","approve","unsubscribe","disconnect","clear","change","agree","turn on","enable","disable","invite","donate"]
        if risk.contains(where:label.contains) || Parser.sensitive(label) {return true}
        if field {return false}
        let benign = ["search","settings","play","pause","next","previous","home","back","forward","more","menu","help","history","show more","close sidebar","comments","open sidebar","refresh","new tab","mute","full screen","fullscreen"]
        return role != "AXLink" && !benign.contains(label)
    }
}

enum Ranking {
    static func score(_ name:String,_ query:String) -> Double {
        if name.isEmpty || query.isEmpty {return 0}
        if name == query {return 1}
        if name.hasPrefix(query+" ") || name.hasSuffix(" "+query) {return 0.9}
        if name.contains(query) && query.count>=3 {return 0.84}
        let a = Set(name.split(separator:" ")), b = Set(query.split(separator:" "))
        if b.isSubset(of:a) {return 0.8}
        if abs(name.count-query.count)>2 || query.count<4 || name.count>48 {return 0}
        let chars = Array(query)
        var row = Array(0...chars.count)
        for (i,c) in name.enumerated() {
            var next = [i+1]
            for (j,d) in chars.enumerated() {next.append(min(row[j]+(c==d ? 0:1),next[j]+1,row[j+1]+1))}
            row = next
        }
        return row.last! <= (query.count>7 ? 2:1) ? 0.72:0
    }
    static func matches(_ text:String, _ list:[Target], recent:CGRect? = nil) -> [Target] {
        let q = ["preferences":"settings","gear":"settings","search bar":"search","search box":"search","magnifying glass":"search","play button":"play","hamburger":"menu"][text] ?? text
        for (index,ord) in Parser.ordinals.enumerated() where q.hasPrefix(ord+" ") {
            let category = String(q.dropFirst(ord.count+1))
            var items = list.filter { item in
                switch category {
                case "link","result","video":return item.role=="AXLink"
                case "button":return item.role.contains("Button")
                default:return score(item.label,category)>0
                }
            }
            if ["result","video"].contains(category) {
                let broad = items.filter {$0.rect.width>120 && !$0.name.isEmpty}
                if broad.count>index {items=broad}
                var seen = Set<String>()
                items = items.filter {seen.insert($0.label).inserted}
            }
            return items.count>index ? [items[index]]:[]
        }
        var scored = [(Target,Double)]()
        for item in list {
            var value = score(item.label,q)
            if q=="search" && item.field && (item.label.contains("search") || item.role=="AXSearchField") {value=1.2}
            if value>0 {
                if item.rect==recent {value+=0.02}
                scored.append((item,value))
            }
        }
        guard let best=scored.map(\.1).max() else {return []}
        return scored.filter {$0.1>=best-0.06}.map(\.0)
    }
    static func neighbor(_ name:String,from origin:Target,items:[Target]) -> Target? {
        let c=origin.rect.center
        var ranked = [(Target,CGFloat)]()
        for item in items where item.pid==origin.pid {
            let p=item.rect.center, dx=p.x-c.x, dy=p.y-c.y
            if p.distance(c)<4 {continue}
            let cost:CGFloat
            switch name {
            case "one below":guard dy>2 else {continue}; cost=dy+abs(dx)*2
            case "one above":guard dy < -2 else {continue}; cost = -dy+abs(dx)*2
            case "left one":guard dx < -2 else {continue}; cost = -dx+abs(dy)*2
            case "right one":guard dx>2 else {continue}; cost=dx+abs(dy)*2
            default:cost=p.distance(c)+(item.role==origin.role ? 0:300)
            }
            ranked.append((item,cost))
        }
        return ranked.min{$0.1<$1.1}?.0
    }
}

enum AX {
    static func get(_ e:AXUIElement,_ key:String) -> CFTypeRef? {
        var result:CFTypeRef?
        return AXUIElementCopyAttributeValue(e,key as CFString,&result) == .success ? result:nil
    }
    static func element(_ e:AXUIElement,_ key:String) -> AXUIElement? {
        guard let v=get(e,key),CFGetTypeID(v)==AXUIElementGetTypeID() else {return nil}
        return (v as! AXUIElement)
    }
    static func string(_ e:AXUIElement,_ key:String) -> String {get(e,key) as? String ?? ""}
    static func app(_ pid:pid_t) -> AXUIElement {
        let a=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(a,0.12)
        return a
    }
    static func rect(_ e:AXUIElement) -> CGRect? {
        var p=CGPoint.zero, s=CGSize.zero
        guard let pos=get(e,"AXPosition"),let size=get(e,"AXSize"),
              CFGetTypeID(pos)==AXValueGetTypeID(),CFGetTypeID(size)==AXValueGetTypeID(),
              AXValueGetValue(pos as! AXValue,.cgPoint,&p), AXValueGetValue(size as! AXValue,.cgSize,&s),
              s.width>1,s.height>1 else {return nil}
        return CGRect(origin:p,size:s)
    }
    static func safe(_ e:AXUIElement) -> Bool {
        let sub=string(e,"AXSubrole")
        return !sub.contains("Secure") && !sub.contains("Password") && (get(e,"AXProtectedContent") as? Bool) != true
    }
    static func title(_ e:AXUIElement) -> String {
        for k in ["AXTitle","AXDescription","AXPlaceholderValue","AXHelp"] {
            let v=string(e,k)
            if !v.isEmpty {return String(v.prefix(160))}
        }
        if let text=element(e,"AXTitleUIElement"),safe(text),string(text,"AXRole")=="AXStaticText" {return String(string(text,"AXValue").prefix(160))}
        if string(e,"AXRole") == "AXLink" {
            for c in (get(e,"AXChildren") as? [AXUIElement] ?? []).prefix(4) where string(c,"AXRole")=="AXStaticText" && safe(c) {
                let t=string(c,"AXValue")
                if !t.isEmpty {return String(t.prefix(160))}
            }
        }
        return ""
    }
    static func allowed(_ pid:pid_t) -> Bool {
        guard pid>0,let app=NSRunningApplication(processIdentifier:pid) else {return false}
        let bundle = app.bundleIdentifier?.lowercased() ?? ""
        return !["systempreferences","systemsettings","securityagent","password","keychain","terminal","iterm","loginwindow","authkit","wallet","1password","bitwarden","keepass","secure","ghostty","warp-terminal","whispermouse"].contains(where:bundle.contains)
    }
    static func focused(_ pid:pid_t) -> AXUIElement? {element(app(pid),"AXFocusedUIElement")}
    static func safeFocus(_ pid:pid_t) -> Bool {
        guard allowed(pid) else {return false}
        guard let f=focused(pid) else {return true}
        return safe(f) && !Parser.sensitive(title(f))
    }
    static func window(_ pid:pid_t) -> AXUIElement? {element(app(pid),"AXFocusedWindow")}
    static func hit(_ p:CGPoint,pid:pid_t) -> AXUIElement? {
        let system=AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system,0.12)
        var node:AXUIElement?, owner:pid_t = 0
        guard AXUIElementCopyElementAtPosition(system,Float(p.x),Float(p.y),&node) == .success,
              let node,AXUIElementGetPid(node,&owner) == .success,owner==pid,safe(node) else {return nil}
        return node
    }
    static func describe(_ e:AXUIElement,pid:pid_t) -> Target? {
        guard safe(e), (get(e,"AXEnabled") as? Bool) != false,let r=rect(e) else {return nil}
        let name=title(e)
        if Parser.sensitive(name) {return nil}
        return Target(pid:pid,name:name,role:string(e,"AXRole"),rect:r,ref:e)
    }
    static func at(_ point:CGPoint,pid:pid_t) -> Target? {
        guard let hit=hit(point,pid:pid),let target=describe(hit,pid:pid),target.rect.contains(point) else {return nil}
        return target
    }
    static func valid(_ t:Target,point:CGPoint) -> Bool {
        guard front==t.pid, safeFocus(t.pid), let ref=t.ref, let live=describe(ref,pid:t.pid),
              t.name==live.name,live.role==t.role,live.rect.center.distance(t.rect.center)<4,
              live.rect.contains(point),var hit=hit(point,pid:t.pid) else {return false}
        for _ in 0..<7 {
            if CFEqual(ref,hit) {return true}
            guard let parent=element(hit,"AXParent") else {break}
            hit=parent
        }
        return false
    }
    static func tile(_ pid:pid_t,side:String,displays:[CGRect]) throws {
        guard let w=window(pid), let r=rect(w), let display=displays.first(where:{$0.contains(r.center)}) ?? displays.first else {throw Fault("Window unavailable")}
        var box=display
        if side != "maximize" {
            box.size.width *= side=="center" ? 0.7:0.5
            if side=="right" {box.origin.x=display.midX}
            if side=="center" {box.origin.x=display.midX-box.width/2}
        }
        var p=box.origin,s=box.size
        guard front==pid,!Task.isCancelled,
              AXUIElementSetAttributeValue(w,"AXSize" as CFString,AXValueCreate(.cgSize,&s)!) == .success,
              front==pid,!Task.isCancelled,
              AXUIElementSetAttributeValue(w,"AXPosition" as CFString,AXValueCreate(.cgPoint,&p)!) == .success else {throw Fault("Window cannot be moved")}
    }
}

actor Index {
    private var pid:pid_t = -1
    private var saved = [Target]()
    private var updated = 0.0
    private var frame = CGRect.zero
    func clear() {saved=[]; updated=0}
    func list(_ id:pid_t,refresh:Bool = false) throws -> [Target] {
        guard AX.allowed(id), let w=AX.window(id),let bounds=AX.rect(w) else {return []}
        if !refresh,id==pid,frame==bounds,now()-updated<1.6 {return saved}
        let start=now()
        var results = [Target]()
        var queue:[(AXUIElement,Int?)]=[(w,nil)]
        var cursor=0
        while cursor<queue.count && cursor<1300 && results.count<240 && now()-start<0.7 {
            try Task.checkCancellation()
            let (node,parent)=queue[cursor]
            let index=cursor
            cursor+=1
            let role=AX.string(node,"AXRole")
            if role.isEmpty || ["AXStaticText","AXScrollBar","AXMenuBar"].contains(role) {continue}
            guard AX.safe(node) else {continue}
            if (AX.get(node,"AXHidden") as? Bool)==true {continue}
            let interesting=["AXButton","AXMenuButton","AXPopUpButton","AXLink","AXCheckBox","AXTextField","AXTextArea","AXSearchField","AXRadioButton","AXComboBox","AXDisclosureTriangle","AXTab","AXMenuItem","AXSwitch","AXSlider"].contains(role)
            var actions:CFArray?
            if interesting || ["AXGroup","AXImage","AXCell"].contains(role) {
                AXUIElementCopyActionNames(node,&actions)
                let names=actions as? [String] ?? []
                if interesting || names.contains("AXPress"), var item=AX.describe(node,pid:id), bounds.contains(item.rect.center) {
                    item.actions=names; item.selected=AX.get(node,"AXSelected") as? Bool ?? false; item.parent=parent
                    results.append(item)
                }
            }
            if !interesting || role=="AXComboBox" {
                let children = (AX.get(node,"AXVisibleChildren") as? [AXUIElement]) ?? (AX.get(node,"AXChildren") as? [AXUIElement]) ?? []
                for child in children.prefix(300) where queue.count<2000 {queue.append((child,index))}
            }
        }
        try Task.checkCancellation()
        results.sort { ($0.rect.minY,$0.rect.minX)<($1.rect.minY,$1.rect.minX) }
        pid=id; saved=results; frame=bounds; updated=now()
        return results
    }
}
