import AppKit
import SwiftUI
import WebKit

/// A visible benchmark browser. No Accessibility grants, desktop events, persistent cookies,
/// script message handlers or access to the user's other windows.
@MainActor final class TaskBrowser: NSObject, ObservableObject, WKNavigationDelegate {
  @Published var index = 0
  @Published var immersive = false
  @Published var address = ""
  @Published var tabNames = [String]()
  let container = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
  private var tabs = [WKWebView]()
  private var view: WKWebView { tabs[index] }
  private func current(_ tab: WKWebView) -> Bool {
    tabs.indices.contains(index) && tabs[index] === tab
  }
  private let store = WKWebsiteDataStore.nonPersistent()
  private var allowedHosts = Set<String>()
  private var finished: WKNavigation?
  private var failure: String?
  private var navigations = 0
  private var lastDestination: URL?
  let isPublic: Bool
  init(isPublic: Bool) {
    self.isPublic = isPublic
    super.init()
    addTab()
  }
  func stop() {
    for tab in tabs { tab.stopLoading() }
    if isPublic { discardTabs() }
  }
  private func discardTabs() {
    allowedHosts = []
    for tab in tabs {
      tab.navigationDelegate = nil
      tab.removeFromSuperview()
    }
    tabs = []
    index = 0
    tabNames = []
    address = isPublic ? "Public page closed" : ""
  }
  private func addTab() {
    let c = WKWebViewConfiguration()
    c.websiteDataStore = store
    c.preferences.javaScriptCanOpenWindowsAutomatically = false
    c.mediaTypesRequiringUserActionForPlayback = .all
    if !isPublic { c.setURLSchemeHandler(BrowserFixture(), forURLScheme: "wisp-test") }
    let tab = WKWebView(frame: container.bounds, configuration: c)
    tab.navigationDelegate = self
    tab.autoresizingMask = [.width, .height]
    tab.allowsBackForwardNavigationGestures = false
    tabs.append(tab)
    tabNames.append("New tab")
    select(tabs.count - 1)
  }
  private func select(_ slot: Int) {
    container.subviews.forEach { $0.removeFromSuperview() }
    index = slot
    view.frame = container.bounds
    container.addSubview(view)
    address = tabNames[slot]
  }
  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard current(webView), action.targetFrame?.isMainFrame == true, let url = action.request.url,
      action.request.httpMethod == "GET", url.user == nil, url.password == nil, url.port == nil
    else {
      decisionHandler(.cancel)
      return
    }
    let valid =
      isPublic
      ? (url.scheme == "https" && allowedHosts.contains(url.host?.lowercased() ?? ""))
      : url.scheme == "wisp-test"
    if !valid {
      failure =
        ["consent.google.com", "consent.youtube.com"].contains(url.host ?? "")
        ? "Consent redirect blocked, no interaction" : "Redirect outside allowed sites"
    }
    decisionHandler(valid ? .allow : .cancel)
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    if current(webView) {
      finished = navigation
      navigations += 1
    }
  }
  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    failed(webView, error)
  }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    failed(webView, error)
  }
  private func failed(_ webView: WKWebView, _ error: Error) {
    let code = (error as NSError).code
    if current(webView), code != NSURLErrorCancelled, failure == nil {
      failure = "WebKit navigation failed (\(code))"
    }
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    if current(webView) { failure = "Web content process ended" }
  }

  /// Evaluate fixed instrumentation in an isolated content world. Data is passed separately.
  private func js(_ source: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
    try Task.checkCancellation()
    let tab = view
    let response: Any?
    do {
      response = try await tab.callAsyncJavaScript(
        source, arguments: arguments, in: nil, contentWorld: .defaultClient)
    } catch { throw Fault("Could not inspect the test document") }
    try Task.checkCancellation()
    guard tab === view else { throw Fault("Tab changed") }
    return response
  }
  private func navigate(_ operation: () -> WKNavigation?) async throws {
    try Task.checkCancellation()
    failure = nil
    finished = nil
    guard let navigation = operation() else { throw Fault("Navigation unavailable") }
    let start = now()
    while finished !== navigation {
      try Task.checkCancellation()
      if let failure { throw Fault(failure) }
      if now() - start > (isPublic ? 14 : 2) {
        view.stopLoading()
        throw Fault("Timed out loading the page")
      }
      try await Task.sleep(for: .milliseconds(isPublic ? 60 : 12))
    }
    try Task.checkCancellation()
    guard let url = view.url, view.superview === container, view.window != nil else {
      throw Fault("Missing browser surface")
    }
    tabNames[index] =
      url.host == "reader" ? "Article " + url.lastPathComponent : (url.host ?? "Page")
    address = isPublic ? (url.host ?? "Website") : url.absoluteString
  }
  private func reader(_ number: Int) async throws {
    let url = URL(string: "wisp-test://reader/page/\(number)")!
    try await navigate { view.load(URLRequest(url: url)) }
    try await checkReader(number)
  }
  private func checkReader(_ number: Int) async throws {
    let marker = try await js("return document.body.dataset.page") as? String
    guard marker == String(number), view.url?.lastPathComponent == marker else {
      throw Fault("Unexpected article")
    }
  }
  private func scrollState() async throws -> (Double, Double) {
    guard
      let values = try await js(
        "return [scrollY,document.scrollingElement.scrollHeight-innerHeight]") as? [Double],
      values.count == 2, values[1] > 300
    else { throw Fault("Missing scroll range") }
    return (values[0], values[1])
  }
  private func scroll(_ delta: Int) async throws -> String {
    let (old, _) = try await scrollState()
    _ = try await js("window.scrollBy(0,dy);return true", ["dy": delta])
    try await Task.sleep(for: .milliseconds(45))
    let (new, _) = try await scrollState()
    guard abs(new - old - Double(delta)) < 3 else {
      throw Fault("Scroll did not reach requested offset")
    }
    return "Scroll \(Int(old)) → \(Int(new))"
  }
  /// Set up real history, nontrivial starting offsets and distinct neighboring documents.
  func prepare(_ plan: TaskPlan) async throws {
    try Task.checkCancellation()
    immersive = false
    lastDestination = nil
    for tab in tabs { tab.stopLoading() }
    discardTabs()
    addTab()
    guard !isPublic else { return }
    let navigation = plan.steps.contains("key:next") || plan.steps.contains("key:previous")
    if navigation {
      try await reader(1)
      addTab()
    }
    try await reader(1)
    if plan.steps.contains("key:back") || plan.steps.contains("key:forward") {
      try await reader(2)
      if plan.steps.contains("key:forward") {
        try await reader(3)
        try await navigate { view.goBack() }
        try await checkReader(2)
      }
    } else if navigation {
      try await reader(2)
    }
    if navigation {
      addTab()
      try await reader(3)
    }
    for tab in tabs {
      _ = try await tab.callAsyncJavaScript(
        "window.scrollTo(0,720);return true", arguments: [:], in: nil, contentWorld: .defaultClient)
    }
    if navigation { select(1) }
    try Task.checkCancellation()
  }
  private func shortcut(_ key: Key) async throws -> String {
    guard !isPublic else { throw Fault("Public test is read-only") }
    switch key {
    case .newTab:
      let count = tabs.count
      let previous = view
      addTab()
      guard previous !== view, tabs.count == count + 1, index == count, view.superview === container
      else { throw Fault("New tab missing") }
      return "New tab \(tabs.count)"
    case .next, .previous:
      let slot = index + (key == .next ? 1 : -1)
      guard tabs.indices.contains(slot) else { throw Fault("No adjacent tab") }
      select(slot)
      try await checkReader(slot + 1)
      return "Selected tab \(slot+1)"
    case .back, .forward:
      try await navigate { key == .back ? view.goBack() : view.goForward() }
      try await checkReader(key == .back ? 1 : 3)
      return key == .back ? "Back to article 1" : "Forward to article 3"
    case .refresh:
      let url = view.url
      let before = navigations
      _ = try await js("window.wispBeforeReload = true;return true")
      try await navigate { view.reload() }
      let fresh = try await js("return !window.wispBeforeReload") as? Bool
      guard fresh == true, navigations == before + 1, view.url == url else {
        throw Fault("Reload did not replace document")
      }
      return "Reloaded"
    case .zoomIn, .zoomOut:
      let before = view.pageZoom
      let width = try await js("return innerWidth") as? Int ?? 0
      view.pageZoom = before * (key == .zoomIn ? 1.15 : 0.85)
      try await Task.sleep(for: .milliseconds(75))
      let after = try await js("return innerWidth") as? Int ?? 0
      guard after > 0, width > 0, key == .zoomIn ? after < width : after > width else {
        throw Fault("Page zoom unchanged")
      }
      return "Zoom \(Int(round(view.pageZoom*100)))%"
    case .fullscreen:
      let size = view.bounds
      immersive = true
      try await Task.sleep(for: .milliseconds(160))
      guard view.bounds.width > size.width + 50 || view.bounds.height > size.height + 30 else {
        throw Fault("Browser viewport did not expand")
      }
      return "Expanded in window"
    case .top, .bottom:
      _ = try await js(
        "window.scrollTo(0,bottom ? document.scrollingElement.scrollHeight : 0);return true",
        ["bottom": key == .bottom])
      try await Task.sleep(for: .milliseconds(45))
      let (position, end) = try await scrollState()
      guard abs(position - (key == .bottom ? end : 0)) < 3 else {
        throw Fault("Page edge not reached")
      }
      return key == .bottom ? "At bottom" : "At top"
    default: throw Fault("Unsupported shortcut")
    }
  }

  func execute(_ plan: TaskPlan, _ reviewed: ReviewedPlan) async throws -> String {
    var evidence = [String]()
    var routes = reviewed.route[...]
    for (i, step) in plan.steps.enumerated() {
      try Task.checkCancellation()
      // The desktop compiler folds an explicit new tab into an external URL open.
      // This embedded browser owns its tabs and must verify the new one separately.
      if step == "key:newTab", i + 1 < plan.steps.count,
        plan.steps[i + 1].hasPrefix("visit:") || plan.steps[i + 1].hasPrefix("search:")
      {
        evidence.append(try await shortcut(.newTab))
        continue
      }
      guard let route = routes.popFirst() else { throw Fault("Missing browser operation") }
      switch route {
      case .visit(let url): evidence.append(try await visit(url))
      case .shortcut(let key): evidence.append(try await shortcut(key))
      case .nudge(let n): evidence.append(try await scroll(n * 132))
      case .badges(_, let mode): evidence.append(try await badges(mode))
      case .video(let query, let ordinal): evidence.append(try await video(query, ordinal))
      default: throw Fault("Desktop operation excluded")
      }
    }
    guard routes.isEmpty else { throw Fault("Unexpected extra operation") }
    return evidence.joined(separator: " · ")
  }
}

extension TaskBrowser {
  private func visit(_ url: URL) async throws -> String {
    guard BrowserLaunch.approved(url), let host = url.host else {
      throw Fault("Unsupported destination")
    }
    let site = host.split(separator: ".").dropLast().last.map(String.init) ?? ""
    let topic =
      URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value ?? ""
    if isPublic {
      allowedHosts = [host]
      if host == "www.github.com" { allowedHosts.insert("github.com") }
    }
    let target = isPublic ? url : try BrowserFixture.local(url)
    try await navigate { view.load(URLRequest(url: target, timeoutInterval: 12)) }
    try Task.checkCancellation()
    guard let loaded = view.url, let page = isPublic ? loaded : BrowserFixture.web(loaded) else {
      throw Fault("No document URL")
    }
    guard matches(page, requested: url, topic: topic) else {
      throw Fault("Unexpected redirect or different search")
    }
    lastDestination = url
    if !isPublic {
      let ok =
        try await js(
          """
            return document.body.dataset.site===site && document.body.dataset.query===q &&
              document.querySelector('#search')?.value===q && document.querySelectorAll('main .cards a').length>=3 &&
              !!document.querySelector('header h1')?.getClientRects().length
          """, ["q": topic, "site": site]) as? Bool
      guard ok == true else { throw Fault("Wrong search or missing results") }
    } else {
      try await checkPublic(site, topic)
      try Task.checkCancellation()
      guard let final = view.url, matches(final, requested: url, topic: topic), failure == nil
      else {
        throw Fault("Destination changed during verification")
      }
    }
    return topic.isEmpty ? "Verified " + site + " home" : "Verified " + site + " results"
  }

  // Wikipedia may canonicalize “the <title>” to “<title>”. Require the same
  // article path and a matching visible heading. No desktop permissions change.
  private func matches(_ page: URL, requested: URL, topic: String) -> Bool {
    if BrowserLaunch.matches(page, requested: requested) { return true }
    guard isPublic, requested.host == "en.wikipedia.org", topic.hasPrefix("the "),
      page.scheme == "https", page.host == requested.host, page.path.hasPrefix("/wiki/"),
      page.port == nil, page.user == nil, page.password == nil, page.query == nil
    else { return false }
    let title = page.path.dropFirst(6).replacingOccurrences(of: "_", with: " ").lowercased()
    return title == String(topic.dropFirst(4))
  }

  /// Inspect only result structure, never emit third-party text. Consent and
  /// challenge pages are reported as failures and left untouched.
  private func checkPublic(_ site: String, _ topic: String) async throws {
    let _: Bool = try await Readiness.wait(seconds: 4, timeout: "Expected results were not visible")
    {
      let result =
        try await self.js(
          """
          const norm=s=>(s||'').trim().toLowerCase().replace(/\\s+/g,' ');
          const visible=e=>{
            if(!e || !e.checkVisibility({opacityProperty:true,visibilityProperty:true}))return false;
            return Array.from(e.getClientRects()).some(r=>{
              const x=Math.max(0,r.left),y=Math.max(0,r.top);
              const w=Math.min(innerWidth,r.right)-x,h=Math.min(innerHeight,r.bottom)-y;
              return w>2 && h>2 && e.contains(document.elementFromPoint(x+w/2,y+h/2));
            });
          };
          const any=s=>Array.from(document.querySelectorAll(s)).some(visible);
          if(any('iframe[src*="recaptcha"],form[action*="captcha"],form[action*="consent.google"],ytd-consent-bump-v2-lightbox,[role="dialog"][aria-modal="true"]'))return 'blocked';
          if(!q) return document.title.toLowerCase().includes(site) && any('a[href]') && any('main, [role=main], #searchInput')?'ok':'missing';
          const contains=norm(document.title).includes(q);
          switch(site) {
            case 'youtube': return contains && any('ytd-video-renderer a[href*="/watch?"],a#video-title[href*="/watch?"]')?'ok':'missing';
            case 'google': return contains && any('#search a h3,#rso a h3')?'ok':'missing';
            case 'wikipedia': {
              const heading=document.querySelector('h1');
              const exact=visible(heading) && [q,q.replace(/^the /,'')].includes(norm(heading.textContent));
              return (exact && any('#mw-content-text p')) || (contains && any('.mw-search-result-heading a'))?'ok':'missing';
            }
            case 'github': return any('[data-testid="results-list"] a, [data-testid="results-list"] h3') &&
              (contains || Array.from(document.querySelectorAll('h1,[data-target="qbsearch-input.inputButtonText"]')).some(e=>norm(e.textContent).includes(q)))?'ok':'missing';
            default: return 'missing';
          }
          """, ["q": topic, "site": site]) as? String
      if result == "blocked" { throw Fault("Consent or challenge page, no interaction") }
      return result == "ok" ? true : nil
    }
  }

  private func badges(_ mode: OverlayMode) async throws -> String {
    try Task.checkCancellation()
    guard let requested = lastDestination, let url = view.url,
      let page = isPublic ? url : BrowserFixture.web(url),
      BrowserLaunch.matches(page, requested: requested)
    else { throw Fault("Document changed") }
    let count =
      try await js(
        """
          const grid=kind==='grid';
          const selector=kind==='links'?'a[href]':kind==='buttons'?'button:enabled':'a[href],button:enabled,input:not([type=hidden]):enabled';
          const dest=document.createElement('div');
          dest.id='wisp-observed-overlays';
          dest.style.cssText='position:fixed;inset:0;pointer-events:none;z-index:2147483647';
          const cells=grid ? Array.from({length:9},(_,i)=>({left:i%3*innerWidth/3,top:Math.floor(i/3)*innerHeight/3,width:innerWidth/3,height:innerHeight/3})):
            Array.from(document.querySelectorAll(selector)).map(e=>e.getBoundingClientRect())
            .filter(r=>r.width>8 && r.height>8 && r.top>=0 && r.left>=0 && r.left<innerWidth-24 && r.top<innerHeight-24).slice(0,24);
          cells.forEach((r,i)=>{
            const el=document.createElement('span');
            el.textContent=String(i+1);
            el.style.cssText='position:absolute;display:grid;place-items:center;box-sizing:border-box;left:'+r.left+'px;top:'+r.top+'px;'+
              (grid?'width:'+r.width+'px;height:'+r.height+'px;background:#0753ad33;border:1px solid #5ccfff;color:#fff;text-shadow:0 1px 5px #000;font:bold 29px -apple-system;':
               'width:23px;height:23px;font:bold 12px -apple-system;border-radius:8px;color:white;background:#0753ad;border:1px solid white;box-shadow:0 1px 6px #0004;');
            dest.appendChild(el);
          });
          document.documentElement.appendChild(dest);
          return cells.length
        """, ["kind": mode.rawValue]) as? Int ?? 0
    try await Task.sleep(for: .milliseconds(100))
    let painted =
      try await js(
        """
          const labels=document.querySelectorAll('#wisp-observed-overlays > span');
          return Array.from(labels).filter((e,i)=>e.textContent===String(i+1) && e.getBoundingClientRect().width>15 && e.getBoundingClientRect().height>15).length;
        """) as? Int
    guard count > 0, painted == count, mode != .grid || count == 9 else {
      throw Fault("Overlay was not visible")
    }
    return "Displayed \(count) \(mode.rawValue)"
  }

  private struct Link: Decodable {
    let name, href: String
    let x, y, w, h: Double
    var target: Target {
      Target(
        pid: getpid(), name: name, role: "AXLink", rect: CGRect(x: x, y: y, width: w, height: h))
    }
  }
  private func video(_ query: String, _ n: Int) async throws -> String {
    guard !isPublic, let url = view.url, let page = BrowserFixture.web(url),
      VideoResults.verifiedPage(page, query: query)
    else { throw Fault("Video selection restricted to test results") }
    let raw =
      try await js(
        """
          return JSON.stringify(Array.from(document.querySelectorAll('a[href]')).map(a=>{
            const r=a.getBoundingClientRect();
            return {href:a.href,name:a.getAttribute('aria-label')||a.innerText,x:r.x,y:r.y,w:r.width,h:r.height}
          }).filter(r=>r.y>=0&&r.y<innerHeight&&r.w>0))
        """) as? String ?? "[]"
    let links = try JSONDecoder().decode([Link].self, from: Data(raw.utf8))
    let ranked = VideoResults.ranked(links.map(\.target), page: page, query: query) { item in
      links.first { $0.target.rect == item.rect && $0.name == item.name }.flatMap {
        URL(string: $0.href)
      }.flatMap { BrowserFixture.web($0) }
    }
    guard ranked.indices.contains(n - 1) else {
      throw Fault("Not enough qualifying visible videos")
    }
    let selected = ranked[n - 1]
    let before = navigations
    let href =
      try await js(
        """
          const a=document.elementFromPoint(x,y)?.closest('a');
          if(!a || Number(a.dataset.ordinal)!==n || a.protocol!=='wisp-test:')return '';
          const dest=a.href; a.click(); return dest;
        """, ["x": selected.rect.midX, "y": selected.rect.midY, "n": n]) as? String
    guard let href, !href.isEmpty, let target = URL(string: href),
      let video = BrowserFixture.web(target),
      VideoResults.checkedVideo(video),
      let id = URLComponents(url: video, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
    else {
      throw Fault("Selected video did not match the requested ordinal")
    }
    let _: Bool = try await Readiness.wait(seconds: 2, timeout: "Watch page missing") {
      self.navigations == before + 1 && self.view.url == target ? true : nil
    }
    guard try await js("return document.body.dataset.video") as? String == id else {
      throw Fault("Wrong watch page")
    }
    address = target.absoluteString
    return "Opened sample video \(n) · watch ID verified, no playback"
  }
}
